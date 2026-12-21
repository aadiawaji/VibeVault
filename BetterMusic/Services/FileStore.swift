import Foundation
import UIKit

/// Owns BetterMusic's on-device folders:
///
///   Application Support/BetterMusic/Audio      the saved sounds (kept forever, usable offline)
///   Application Support/BetterMusic/Artwork    cover images
///   Application Support/BetterMusic/Library.store   SwiftData database
///   Caches/ImportWork                        temporary files used during import (safe to purge)
enum FileStore {
    static let root: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return libraryRoot(in: base)
    }()

    /// Move the whole library before SwiftData opens it, including SQLite sidecars.
    /// If the move fails, keep using the existing library and retry on next launch.
    static func libraryRoot(in base: URL) -> URL {
        let current = base.appendingPathComponent("BetterMusic", isDirectory: true)
        let legacy = base.appendingPathComponent("VibeVault", isDirectory: true)
        let files = FileManager.default
        guard !files.fileExists(atPath: current.path), files.fileExists(atPath: legacy.path) else {
            return current
        }
        do {
            try files.moveItem(at: legacy, to: current)
            return current
        } catch {
            return legacy
        }
    }

    static let audioDirectory = root.appendingPathComponent("Audio", isDirectory: true)
    static let artworkDirectory = root.appendingPathComponent("Artwork", isDirectory: true)
    static let databaseURL = root.appendingPathComponent("Library.store")

    static let workDirectory: URL = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appendingPathComponent("ImportWork", isDirectory: true)
    }()

    /// Creates folders on launch and clears leftovers from any import that was interrupted.
    static func prepare() {
        let fm = FileManager.default
        for dir in [root, audioDirectory, artworkDirectory, workDirectory] {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        // Temp files from imports that never finished (app killed mid-import).
        if let leftovers = try? fm.contentsOfDirectory(at: workDirectory, includingPropertiesForKeys: nil) {
            for url in leftovers { try? fm.removeItem(at: url) }
        }
        // Clean up the system Inbox used by "Open in…" hand-offs.
        let inbox = fm.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Inbox")
        if let items = try? fm.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil) {
            for url in items { try? fm.removeItem(at: url) }
        }
    }

    static func audioURL(for fileName: String) -> URL {
        audioDirectory.appendingPathComponent(fileName)
    }

    static func artworkURL(for fileName: String) -> URL {
        artworkDirectory.appendingPathComponent(fileName)
    }

    /// A fresh, unique path in the temporary work folder.
    static func newWorkURL(extension ext: String) -> URL {
        let clean = ext.isEmpty ? "tmp" : ext.lowercased()
        return workDirectory.appendingPathComponent("\(UUID().uuidString).\(clean)")
    }

    /// Copies a file into the work folder. Use while a security-scoped URL is accessible.
    static func copyToWork(_ source: URL) throws -> URL {
        let destination = newWorkURL(extension: source.pathExtension)
        try FileManager.default.copyItem(at: source, to: destination)
        return destination
    }

    /// Saves a JPEG cover image (downscaled) and returns its file name.
    @discardableResult
    static func saveArtwork(_ image: UIImage, name: String = UUID().uuidString) -> String? {
        let resized = image.musicResized(maxDimension: 1000)
        guard let data = resized.jpegData(compressionQuality: 0.88) else { return nil }
        let fileName = "\(name).jpg"
        do {
            try data.write(to: artworkURL(for: fileName), options: .atomic)
            ArtworkCache.shared.invalidate(fileName)
            return fileName
        } catch {
            return nil
        }
    }

    static func deleteAudio(_ fileName: String) {
        guard !fileName.isEmpty else { return }
        try? FileManager.default.removeItem(at: audioURL(for: fileName))
    }

    static func deleteArtwork(_ fileName: String?) {
        guard let fileName, !fileName.isEmpty else { return }
        ArtworkCache.shared.invalidate(fileName)
        try? FileManager.default.removeItem(at: artworkURL(for: fileName))
    }

    static func remove(_ url: URL?) {
        guard let url else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Total bytes used by saved audio and artwork.
    static func storageUsed() -> Int64 {
        [audioDirectory, artworkDirectory].reduce(Int64(0)) { sum, dir in
            let files = (try? FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? []
            return sum + files.reduce(Int64(0)) { partial, url in
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                return partial + Int64(size)
            }
        }
    }

    static func audioFileNamesOnDisk() -> [String] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: audioDirectory, includingPropertiesForKeys: nil)) ?? []
        return files.map(\.lastPathComponent).filter { !$0.hasPrefix(".") }
    }
}

extension UIImage {
    /// Downscales so the longest side is at most `maxDimension`. Never upscales.
    func musicResized(maxDimension: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxDimension, longest > 0 else { return self }
        let scale = maxDimension / longest
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }

    /// Crops to a centered square (TikTok frames are portrait).
    func musicSquareCropped() -> UIImage {
        guard let cg = cgImage else { return self }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        let side = min(w, h)
        let rect = CGRect(x: (w - side) / 2, y: (h - side) / 2, width: side, height: side).integral
        guard let cropped = cg.cropping(to: rect) else { return self }
        return UIImage(cgImage: cropped, scale: scale, orientation: imageOrientation)
    }
}
