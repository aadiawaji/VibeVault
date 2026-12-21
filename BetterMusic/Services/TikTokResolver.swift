import Foundation
import UIKit

/// OPTIONAL CONVENIENCE: tries to fetch the audio behind a TikTok link.
///
/// This depends on TikTok's public web page. The format is undocumented and can
/// change without notice, so this whole file is a best-effort extra:
/// - one straightforward attempt per link, with no retry loops, signing tricks or third-party services;
/// - every failure becomes a short, honest message, and the UI then offers
///   "Import saved video instead";
/// - nothing else in the app depends on it.
///
/// Metadata (title, creator, cover) comes from TikTok's public oEmbed endpoint,
/// which is the official way to get it, and is passed to the fallback import
/// when the audio itself can't be fetched.
enum TikTokResolver {

    enum Preference {
        /// The audio as heard in the video (voice-over and all).
        case videoAudio
        /// The TikTok "sound" on its own.
        case soundOnly
    }

    struct Result {
        let fileURL: URL
        let metadata: PresetMetadata
    }

    struct Failure: Error {
        let message: String
        /// Whatever metadata was found, to prefill the saved-video import.
        let metadata: PresetMetadata?
    }

    /// The media links found in a TikTok page.
    struct ParsedPage: Equatable {
        var statusCode: Int?
        var videoURL: String?
        var musicURL: String?
        var coverURL: String?
        var description: String?
        var authorID: String?
        var authorName: String?
        var musicTitle: String?
    }

    private static let userAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15"

    // MARK: Main entry point

    static func fetch(
        from text: String,
        preference: Preference,
        status: @escaping @MainActor (String) -> Void
    ) async throws -> Result {
        guard let link = extractTikTokURL(from: text) else {
            throw Failure(message: "That isn't a TikTok link. In TikTok, tap Share, then Copy link.", metadata: nil)
        }

        // Ephemeral: cookies last only for this attempt, and nothing is stored.
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 90
        config.httpAdditionalHeaders = [
            "User-Agent": userAgent,
            "Accept-Language": "en-US,en;q=0.9"
        ]
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        // 1. Load the page. This also follows vm.tiktok.com / vt.tiktok.com short links.
        await status("Opening TikTok link…")
        let html: String
        let canonical: URL
        do {
            var request = URLRequest(url: link)
            request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
            let (data, response) = try await session.data(for: request)
            canonical = Self.stripQuery(response.url ?? link)
            html = String(decoding: data, as: UTF8.self)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw Failure(message: "Couldn't reach TikTok. Check your connection and try again.", metadata: nil)
        }

        // 2. Official metadata (good to have even if the audio fails).
        try Task.checkCancellation()
        await status("Reading details…")
        let oembed = await fetchOEmbed(for: canonical, session: session)
        let parsed = parsePage(html)

        var metadata = PresetMetadata(
            title: cleanTitle(oembed?.title ?? parsed?.description ?? parsed?.musicTitle),
            creator: oembed?.authorName ?? parsed?.authorName ?? parsed?.authorID.map { "@\($0)" },
            artwork: nil,
            sourceURL: canonical.absoluteString
        )
        let coverString = oembed?.thumbnailURL ?? parsed?.coverURL
        if let coverString, let coverURL = URL(string: coverString) {
            metadata.artwork = await downloadImage(coverURL, session: session)
        }

        guard let parsed else {
            throw Failure(message: "TikTok didn't share the audio for this link (its page format may have changed).", metadata: metadata)
        }
        if let code = parsed.statusCode, code != 0 {
            throw Failure(message: "This TikTok is private, deleted, or not available in your region.", metadata: metadata)
        }

        // 3. Pick the media URL(s) to try, in the order the user prefers.
        var candidates: [(String, String)] = []   // (url, label)
        switch preference {
        case .videoAudio:
            if let v = parsed.videoURL { candidates.append((v, "video")) }
            if let m = parsed.musicURL { candidates.append((m, "sound")) }
        case .soundOnly:
            if let m = parsed.musicURL { candidates.append((m, "sound")) }
            if let v = parsed.videoURL { candidates.append((v, "video")) }
        }
        guard !candidates.isEmpty else {
            throw Failure(message: "TikTok didn't include a downloadable audio for this post.", metadata: metadata)
        }

        // 4. Download: one attempt per candidate.
        for (urlString, label) in candidates {
            try Task.checkCancellation()
            guard let url = URL(string: urlString) else { continue }
            await status(label == "video" ? "Downloading video audio…" : "Downloading sound…")
            if let file = await download(url, session: session) {
                return Result(fileURL: file, metadata: metadata)
            }
        }
        throw Failure(message: "TikTok refused the download for this video.", metadata: metadata)
    }

    // MARK: URL helpers (pure, unit tested)

    /// Finds the first TikTok URL in shared text such as "Check this out! https://vm.tiktok.com/ZM123/".
    static func extractTikTokURL(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        for match in detector.matches(in: trimmed, options: [], range: range) {
            guard var url = match.url else { continue }
            if url.scheme == nil, let fixed = URL(string: "https://\(url.absoluteString)") { url = fixed }
            if isTikTokURL(url) { return url }
        }
        // Without a scheme the detector can miss it ("vm.tiktok.com/abc").
        if trimmed.lowercased().contains("tiktok.com"),
           let url = URL(string: trimmed.hasPrefix("http") ? trimmed : "https://\(trimmed)"),
           isTikTokURL(url) {
            return url
        }
        return nil
    }

    static func isTikTokURL(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "tiktok.com" || host.hasSuffix(".tiktok.com")
    }

    /// The numeric ID in a /video/ or /photo/ URL.
    static func videoID(from url: URL) -> String? {
        let parts = url.pathComponents
        guard let index = parts.firstIndex(where: { $0 == "video" || $0 == "photo" }),
              index + 1 < parts.count else { return nil }
        let id = parts[index + 1]
        return id.allSatisfy(\.isNumber) ? id : nil
    }

    static func stripQuery(_ url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        components.query = nil
        components.fragment = nil
        return components.url ?? url
    }

    // MARK: Page parsing (pure, unit tested)

    /// Reads the JSON TikTok embeds in its page. Tries the current format
    /// (`__UNIVERSAL_DATA_FOR_REHYDRATION__`) and the older one (`SIGI_STATE`).
    static func parsePage(_ html: String) -> ParsedPage? {
        if let json = scriptJSON(id: "__UNIVERSAL_DATA_FOR_REHYDRATION__", in: html),
           let scope = json["__DEFAULT_SCOPE__"] as? [String: Any],
           let detail = scope["webapp.video-detail"] as? [String: Any] {
            var page = ParsedPage()
            page.statusCode = detail["statusCode"] as? Int
            if let item = (detail["itemInfo"] as? [String: Any])?["itemStruct"] as? [String: Any] {
                fill(&page, from: item)
            }
            if page.videoURL != nil || page.musicURL != nil || page.statusCode != nil {
                return page
            }
        }

        if let json = scriptJSON(id: "SIGI_STATE", in: html),
           let items = json["ItemModule"] as? [String: Any],
           let item = items.values.first as? [String: Any] {
            var page = ParsedPage()
            fill(&page, from: item)
            if page.videoURL != nil || page.musicURL != nil { return page }
        }
        return nil
    }

    private static func fill(_ page: inout ParsedPage, from item: [String: Any]) {
        if let video = item["video"] as? [String: Any] {
            page.videoURL = nonEmpty(video["playAddr"] as? String) ?? nonEmpty(video["downloadAddr"] as? String)
            page.coverURL = nonEmpty(video["originCover"] as? String) ?? nonEmpty(video["cover"] as? String)
        }
        if let music = item["music"] as? [String: Any] {
            page.musicURL = nonEmpty(music["playUrl"] as? String)
            page.musicTitle = nonEmpty(music["title"] as? String)
            if page.coverURL == nil { page.coverURL = nonEmpty(music["coverLarge"] as? String) }
        }
        page.description = nonEmpty(item["desc"] as? String)
        if let author = item["author"] as? [String: Any] {
            page.authorID = nonEmpty(author["uniqueId"] as? String)
            page.authorName = nonEmpty(author["nickname"] as? String)
        } else if let authorID = item["author"] as? String {
            page.authorID = nonEmpty(authorID)
        }
    }

    private static func scriptJSON(id: String, in html: String) -> [String: Any]? {
        guard let idRange = html.range(of: "id=\"\(id)\"") else { return nil }
        guard let open = html.range(of: ">", range: idRange.upperBound..<html.endIndex),
              let close = html.range(of: "</script>", range: open.upperBound..<html.endIndex) else { return nil }
        let body = html[open.upperBound..<close.lowerBound]
        guard let data = body.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return object
    }

    private static func nonEmpty(_ string: String?) -> String? {
        guard let string, !string.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return string
    }

    /// Turns a caption like "this edit 🔥 #gym #fyp" into "this edit 🔥".
    static func cleanTitle(_ raw: String?) -> String? {
        guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        text = text.replacingOccurrences(of: #"(\s*#[^\s#]+)+\s*$"#, with: "", options: .regularExpression)
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return nil }
        if text.count > 80 { text = String(text.prefix(77)) + "…" }
        return text
    }

    // MARK: Network helpers

    private struct OEmbed {
        let title: String?
        let authorName: String?
        let thumbnailURL: String?
    }

    private static func fetchOEmbed(for url: URL, session: URLSession) async -> OEmbed? {
        var components = URLComponents(string: "https://www.tiktok.com/oembed")
        components?.queryItems = [URLQueryItem(name: "url", value: url.absoluteString)]
        guard let endpoint = components?.url,
              let fetched = try? await session.data(from: endpoint),
              (fetched.1 as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: fetched.0) as? [String: Any] else { return nil }
        let author = (json["author_unique_id"] as? String).map { "@\($0)" } ?? (json["author_name"] as? String)
        return OEmbed(title: json["title"] as? String,
                      authorName: author,
                      thumbnailURL: json["thumbnail_url"] as? String)
    }

    private static func downloadImage(_ url: URL, session: URLSession) async -> UIImage? {
        guard let fetched = try? await session.data(from: url),
              (fetched.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return UIImage(data: fetched.0)
    }

    /// Downloads media into the work folder. Returns nil if TikTok refuses or returns something that isn't media.
    private static func download(_ url: URL, session: URLSession) async -> URL? {
        var request = URLRequest(url: url)
        request.setValue("https://www.tiktok.com/", forHTTPHeaderField: "Referer")
        request.setValue("*/*", forHTTPHeaderField: "Accept")
        guard let downloaded = try? await session.download(for: request),
              let http = downloaded.1 as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else { return nil }
        let tempURL = downloaded.0

        let mime = (http.mimeType ?? "").lowercased()
        guard mime.hasPrefix("audio/") || mime.hasPrefix("video/") || mime == "application/octet-stream" || mime.isEmpty else {
            try? FileManager.default.removeItem(at: tempURL)
            return nil
        }
        let size = (try? tempURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size > 10_000 else {
            try? FileManager.default.removeItem(at: tempURL)
            return nil
        }

        let ext: String
        switch mime {
        case "audio/mpeg", "audio/mp3": ext = "mp3"
        case "audio/mp4", "audio/x-m4a", "audio/aac": ext = "m4a"
        default: ext = "mp4"
        }
        let destination = FileStore.newWorkURL(extension: ext)
        do {
            try FileManager.default.moveItem(at: tempURL, to: destination)
            return destination
        } catch {
            return nil
        }
    }
}
