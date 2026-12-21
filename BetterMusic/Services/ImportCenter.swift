import Foundation
import Observation
import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// A video loaded from the Photos picker, copied into the import work folder.
/// Loading it as a file (not Data) keeps large videos out of memory.
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let copy = FileStore.newWorkURL(extension: ext)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}

/// Details known before importing (for example from a TikTok link), applied to the new sound.
struct PresetMetadata: Equatable {
    var title: String?
    var creator: String?
    var artwork: UIImage?
    var sourceURL: String?

    static func == (lhs: PresetMetadata, rhs: PresetMetadata) -> Bool {
        lhs.title == rhs.title && lhs.creator == rhs.creator && lhs.sourceURL == rhs.sourceURL
            && (lhs.artwork == nil) == (rhs.artwork == nil)
    }
}

/// One item being imported.
@MainActor
@Observable
final class ImportJob: Identifiable {
    enum Source {
        case photo(PhotosPickerItem)
        case file(URL)
        /// Audio/video already downloaded to the work folder (used by link import).
        case downloaded(URL, TrackSource)
    }

    enum State: Equatable {
        case waiting
        case loading        // copying or downloading (iCloud) the original
        case extracting
        case saved
        case failed(String)
    }

    let id = UUID()
    let source: Source
    var title: String
    var creator: String
    var state: State = .waiting
    /// 0...1 while loading from iCloud / copying, nil when unknown.
    var progress: Double?
    var trackID: UUID?
    var preset: PresetMetadata?
    /// Set once the user edits the title, so file metadata doesn't overwrite it.
    var titleEdited = false
    /// Seconds of TikTok end card (logo + "boop") cut from the end, if any.
    var removedOutroSeconds: Double?

    @ObservationIgnored var progressObservation: NSKeyValueObservation?

    init(source: Source, title: String, creator: String = "", preset: PresetMetadata? = nil) {
        self.source = source
        self.title = title
        self.creator = creator
        self.preset = preset
    }

    var isFinished: Bool {
        switch state {
        case .saved, .failed: return true
        default: return false
        }
    }

    var isActive: Bool { !isFinished }

    var failureMessage: String? {
        if case .failed(let message) = state { return message }
        return nil
    }
}

/// Runs all imports in order, one at a time. A failure never stops the rest of the batch.
@MainActor
@Observable
final class ImportCenter {
    /// Settings switch: stop imported videos before TikTok's end card. On unless turned off.
    nonisolated static let autoTrimOutroKey = "vv.autoTrimOutro"
    nonisolated static var autoTrimOutroEnabled: Bool {
        UserDefaults.standard.object(forKey: autoTrimOutroKey) as? Bool ?? true
    }

    private(set) var jobs: [ImportJob] = []

    /// Changes after each successful import (Home shows a "Saved" toast).
    private(set) var lastSavedTrackTitle: String?
    private(set) var savedCounter = 0

    var hasActiveJobs: Bool { jobs.contains { $0.isActive } }
    var activeCount: Int { jobs.filter(\.isActive).count }

    @ObservationIgnored private let context: ModelContext
    @ObservationIgnored private var isProcessing = false

    init(context: ModelContext) {
        self.context = context
    }

    // MARK: Enqueue

    /// Imports videos picked in Photos (e.g. TikToks saved with "Save video").
    func importPhotos(_ items: [PhotosPickerItem], preset: PresetMetadata? = nil) {
        guard !items.isEmpty else { return }
        let base = Self.defaultTitle()
        for (offset, item) in items.enumerated() {
            let title: String
            if let presetTitle = preset?.title, !presetTitle.isEmpty, items.count == 1 {
                title = presetTitle
            } else {
                title = items.count > 1 ? "\(base) (\(offset + 1))" : base
            }
            let job = ImportJob(source: .photo(item), title: title, creator: preset?.creator ?? "", preset: items.count == 1 ? preset : nil)
            if preset?.title != nil && items.count == 1 { job.titleEdited = true }
            jobs.insert(job, at: 0)
        }
        startProcessing()
    }

    /// Imports audio or video files (Files app, "Open in BetterMusic", share sheet).
    func importFiles(_ urls: [URL], preset: PresetMetadata? = nil) {
        guard !urls.isEmpty else { return }
        for url in urls {
            let name = Self.cleanTitle(fromFileName: url.deletingPathExtension().lastPathComponent)
            let title = (urls.count == 1 ? preset?.title : nil) ?? name
            let job = ImportJob(source: .file(url), title: title, creator: preset?.creator ?? "", preset: urls.count == 1 ? preset : nil)
            if urls.count == 1 && preset?.title != nil { job.titleEdited = true }
            jobs.insert(job, at: 0)
        }
        startProcessing()
    }

    /// Imports media already downloaded to the work folder (used by link import).
    func importDownloaded(_ url: URL, kind: TrackSource, preset: PresetMetadata) {
        let job = ImportJob(
            source: .downloaded(url, kind),
            title: preset.title ?? "TikTok sound",
            creator: preset.creator ?? "",
            preset: preset
        )
        job.titleEdited = preset.title != nil
        jobs.insert(job, at: 0)
        startProcessing()
    }

    func retry(_ job: ImportJob) {
        guard case .failed = job.state else { return }
        job.state = .waiting
        job.progress = nil
        startProcessing()
    }

    func dismiss(_ job: ImportJob) {
        guard job.isFinished else { return }
        jobs.removeAll { $0.id == job.id }
    }

    func clearFinished() {
        jobs.removeAll { $0.isFinished }
    }

    /// The saved track for a finished job, if it still exists.
    func track(for job: ImportJob) -> Track? {
        guard let id = job.trackID else { return nil }
        var descriptor = FetchDescriptor<Track>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    /// Renames a job, and its track if it's already saved.
    func rename(_ job: ImportJob, to newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        job.title = trimmed
        job.titleEdited = true
        if let track = track(for: job) {
            track.title = trimmed
            LibraryStore.save(context)
        }
    }

    // MARK: Processing

    private func startProcessing() {
        guard !isProcessing else { return }
        isProcessing = true
        Task { [weak self] in
            await self?.processQueue()
        }
    }

    private func processQueue() async {
        defer { isProcessing = false }
        // Oldest first: jobs are shown newest-first, so process from the end.
        while let job = jobs.last(where: { $0.state == .waiting }) {
            do {
                try await run(job)
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                job.state = .failed(message)
                job.progress = nil
            }
            job.progressObservation = nil
        }
    }

    private func run(_ job: ImportJob) async throws {
        job.state = .loading
        job.progress = nil

        var workFile: URL?
        var kind: TrackSource = .audioFile
        defer { FileStore.remove(workFile) }

        switch job.source {
        case .photo(let item):
            workFile = try await loadFromPhotos(item, job: job)
            kind = .savedVideo
        case .file(let url):
            workFile = try await copyIntoWork(url)
        case .downloaded(let url, let sourceKind):
            // Copy so a retry still has the original download.
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw ImportError.linkFailed("The downloaded file is gone. Paste the link again.")
            }
            workFile = try await copyIntoWork(url)
            kind = sourceKind
        }

        guard let input = workFile else { throw ImportError.unreadable }

        job.state = .extracting
        job.progress = nil
        let extracted = try await MediaExtractor.extract(from: input)
        defer { FileStore.remove(extracted.fileURL) }

        if case .file = job.source {
            kind = extracted.hadVideo ? .videoFile : .audioFile
        }

        let track = try save(extracted, job: job, kind: kind)
        if case .downloaded(let original, _) = job.source {
            FileStore.remove(original)
        }
        job.trackID = track.id
        job.state = .saved
        lastSavedTrackTitle = track.title
        savedCounter += 1
    }

    private func save(_ extracted: ExtractedAudio, job: ImportJob, kind: TrackSource) throws -> Track {
        let id = UUID()
        let fileName = "\(id.uuidString).\(extracted.fileExtension)"
        let destination = FileStore.audioURL(for: fileName)
        do {
            try FileManager.default.moveItem(at: extracted.fileURL, to: destination)
        } catch {
            throw ImportError.exportFailed("couldn't save the file: \(error.localizedDescription)")
        }

        var artworkName: String?
        if let image = job.preset?.artwork ?? extracted.artwork {
            artworkName = FileStore.saveArtwork(image.musicSquareCropped(), name: id.uuidString)
        }

        var title = job.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !job.titleEdited, let metaTitle = extracted.title, kind != .savedVideo {
            title = metaTitle
        }
        if title.isEmpty { title = "Untitled sound" }
        job.title = title

        var creator = job.creator.trimmingCharacters(in: .whitespacesAndNewlines)
        if creator.isEmpty, let artist = extracted.artist { creator = artist }

        let track = Track(
            id: id,
            title: title,
            creator: creator,
            audioFileName: fileName,
            artworkFileName: artworkName,
            duration: extracted.duration,
            source: kind,
            sourceURL: job.preset?.sourceURL
        )
        // Non-destructive: the file keeps the end card, playback just stops before it.
        if Self.autoTrimOutroEnabled, let outro = extracted.outroStart {
            track.trimEnd = outro
            job.removedOutroSeconds = extracted.duration - outro
        } else {
            job.removedOutroSeconds = nil
        }
        context.insert(track)
        do {
            try context.save()
        } catch {
            context.delete(track)
            FileStore.deleteAudio(fileName)
            FileStore.deleteArtwork(artworkName)
            throw ImportError.exportFailed("couldn't update the library: \(error.localizedDescription)")
        }
        return track
    }

    // MARK: Loading sources

    private func loadFromPhotos(_ item: PhotosPickerItem, job: ImportJob) async throws -> URL {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
            let progress = item.loadTransferable(type: PickedMovie.self) { result in
                switch result {
                case .success(let movie?):
                    continuation.resume(returning: movie.url)
                case .success(nil):
                    continuation.resume(throwing: ImportError.photoUnavailable)
                case .failure(let error):
                    continuation.resume(throwing: ImportError.photoLoadFailed(error.localizedDescription))
                }
            }
            // Shows iCloud download progress for videos that aren't on the device yet.
            job.progressObservation = progress.observe(\.fractionCompleted, options: [.new]) { [weak job] observed, _ in
                let fraction = observed.fractionCompleted
                Task { @MainActor in
                    guard let job, job.state == .loading else { return }
                    job.progress = fraction
                }
            }
        }
    }

    /// Copies a (possibly security-scoped) file into the work folder, off the main thread.
    private func copyIntoWork(_ url: URL) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            guard FileManager.default.isReadableFile(atPath: url.path) else {
                throw ImportError.fileAccessDenied
            }
            do {
                return try FileStore.copyToWork(url)
            } catch {
                throw ImportError.exportFailed(error.localizedDescription)
            }
        }.value
    }

    // MARK: Naming

    nonisolated static func defaultTitle(date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d, h:mm a"
        return "Saved sound · \(formatter.string(from: date))"
    }

    /// "my_gym_edit-final" becomes "my gym edit final".
    nonisolated static func cleanTitle(fromFileName name: String) -> String {
        var title = name.replacingOccurrences(of: "_", with: " ")
        // Strip common auto-generated suffixes like "(1)" or long hex IDs.
        title = title.replacingOccurrences(of: #"\s*\(\d+\)$"#, with: "", options: .regularExpression)
        title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if title.isEmpty || title.range(of: #"^[0-9A-Fa-f\-]{16,}$"#, options: .regularExpression) != nil {
            return defaultTitle()
        }
        return title
    }
}
