import SwiftData
import XCTest
@testable import BetterMusic

final class TikTokLinkTests: XCTestCase {

    func testExtractsShortLinkFromSharedText() {
        let text = "Check out this edit! https://vm.tiktok.com/ZMabc123/ #gym"
        XCTAssertEqual(TikTokResolver.extractTikTokURL(from: text)?.absoluteString, "https://vm.tiktok.com/ZMabc123/")
    }

    func testExtractsFullLink() {
        let text = "https://www.tiktok.com/@creator/video/7312345678901234567?is_from_webapp=1"
        let url = TikTokResolver.extractTikTokURL(from: text)
        XCTAssertNotNil(url)
        XCTAssertEqual(TikTokResolver.videoID(from: url!), "7312345678901234567")
    }

    func testAcceptsLinkWithoutScheme() {
        XCTAssertNotNil(TikTokResolver.extractTikTokURL(from: "vt.tiktok.com/ZSxyz/"))
    }

    func testRejectsOtherSites() {
        XCTAssertNil(TikTokResolver.extractTikTokURL(from: "https://www.youtube.com/watch?v=abc"))
        XCTAssertNil(TikTokResolver.extractTikTokURL(from: "https://nottiktok.com/video/1"))
        XCTAssertNil(TikTokResolver.extractTikTokURL(from: "hello there"))
    }

    func testPhotoPostID() {
        let url = URL(string: "https://www.tiktok.com/@a/photo/7400000000000000000")!
        XCTAssertEqual(TikTokResolver.videoID(from: url), "7400000000000000000")
    }

    func testStripQuery() {
        let url = URL(string: "https://www.tiktok.com/@a/video/1?_r=1&_t=abc#x")!
        XCTAssertEqual(TikTokResolver.stripQuery(url).absoluteString, "https://www.tiktok.com/@a/video/1")
    }

    func testCleanTitleRemovesTrailingHashtags() {
        XCTAssertEqual(TikTokResolver.cleanTitle("this edit goes hard 🔥 #gym #fyp #viral"), "this edit goes hard 🔥")
        XCTAssertNil(TikTokResolver.cleanTitle("#fyp #gym"))
        XCTAssertNil(TikTokResolver.cleanTitle("   "))
    }
}

final class TikTokPageParsingTests: XCTestCase {

    func testParsesUniversalDataFormat() {
        let json = """
        {"__DEFAULT_SCOPE__":{"webapp.video-detail":{"statusCode":0,"itemInfo":{"itemStruct":{
          "desc":"gym edit #fyp",
          "author":{"uniqueId":"liftclips","nickname":"Lift Clips"},
          "video":{"playAddr":"https://v16.tiktokcdn.com/video.mp4","cover":"https://p16.tiktokcdn.com/c.jpg"},
          "music":{"playUrl":"https://sf16.tiktokcdn.com/sound.mp3","title":"original sound"}
        }}}}}
        """
        let html = "<html><head><script id=\"__UNIVERSAL_DATA_FOR_REHYDRATION__\" type=\"application/json\">\(json)</script></head></html>"
        let page = TikTokResolver.parsePage(html)
        XCTAssertEqual(page?.statusCode, 0)
        XCTAssertEqual(page?.videoURL, "https://v16.tiktokcdn.com/video.mp4")
        XCTAssertEqual(page?.musicURL, "https://sf16.tiktokcdn.com/sound.mp3")
        XCTAssertEqual(page?.coverURL, "https://p16.tiktokcdn.com/c.jpg")
        XCTAssertEqual(page?.authorID, "liftclips")
        XCTAssertEqual(page?.description, "gym edit #fyp")
    }

    func testReportsUnavailableStatus() {
        let json = #"{"__DEFAULT_SCOPE__":{"webapp.video-detail":{"statusCode":10204,"statusMsg":"item doesn't exist"}}}"#
        let html = "<script id=\"__UNIVERSAL_DATA_FOR_REHYDRATION__\" type=\"application/json\">\(json)</script>"
        XCTAssertEqual(TikTokResolver.parsePage(html)?.statusCode, 10204)
    }

    func testParsesLegacySigiState() {
        let json = #"{"ItemModule":{"123":{"desc":"slowed + reverb","author":"someone","video":{"downloadAddr":"https://x/v.mp4"},"music":{"playUrl":"https://x/m.mp3"}}}}"#
        let html = "<script id=\"SIGI_STATE\" type=\"application/json\">\(json)</script>"
        let page = TikTokResolver.parsePage(html)
        XCTAssertEqual(page?.videoURL, "https://x/v.mp4")
        XCTAssertEqual(page?.musicURL, "https://x/m.mp3")
        XCTAssertEqual(page?.authorID, "someone")
    }

    func testUnknownPageReturnsNilInsteadOfCrashing() {
        XCTAssertNil(TikTokResolver.parsePage("<html><body>Please verify you are human</body></html>"))
        XCTAssertNil(TikTokResolver.parsePage("<script id=\"__UNIVERSAL_DATA_FOR_REHYDRATION__\">{not json</script>"))
        XCTAssertNil(TikTokResolver.parsePage(""))
    }
}

final class LibraryLogicTests: XCTestCase {

    func testTrimMath() {
        let track = Track(title: "t", audioFileName: "a.m4a", duration: 60, source: .savedVideo)
        XCTAssertEqual(track.playableDuration, 60)
        XCTAssertFalse(track.isTrimmed)

        track.trimStart = 5
        track.trimEnd = 57
        XCTAssertEqual(track.effectiveEnd, 57)
        XCTAssertEqual(track.playableDuration, 52)
        XCTAssertTrue(track.isTrimmed)

        // An invalid end (before the start) falls back to the full length.
        track.trimEnd = 2
        XCTAssertEqual(track.effectiveEnd, 60)
    }

    func testRepeatModeCycles() {
        XCTAssertEqual(RepeatMode.off.next, .all)
        XCTAssertEqual(RepeatMode.all.next, .one)
        XCTAssertEqual(RepeatMode.one.next, .off)
    }

    func testSortByTitleIsNatural() {
        let a = Track(title: "Edit 10", audioFileName: "a", duration: 1, source: .audioFile)
        let b = Track(title: "Edit 2", audioFileName: "b", duration: 1, source: .audioFile)
        let sorted = LibrarySort.title.sorted([a, b])
        XCTAssertEqual(sorted.map(\.title), ["Edit 2", "Edit 10"])
    }

    @MainActor
    func testPlaylistPinsPersistAndSortBeforeRecentEdits() throws {
        let store = try ModelContainer(for: Playlist.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = store.mainContext
        let first = Playlist(name: "First")
        let second = Playlist(name: "Second")
        let recent = Playlist(name: "Recent")
        first.pinnedAt = Date(timeIntervalSince1970: 1)
        second.pinnedAt = Date(timeIntervalSince1970: 2)
        first.updatedAt = Date(timeIntervalSince1970: 3)
        second.updatedAt = Date(timeIntervalSince1970: 4)
        for item in [recent, second, first] { context.insert(item) }
        try context.save()

        let request = FetchDescriptor<Playlist>(sortBy: Playlist.libraryOrder)
        let reader = ModelContext(store)
        let sorted = try reader.fetch(request)
        XCTAssertEqual(sorted.map(\.name), ["Second", "First", "Recent"])
        XCTAssertFalse(recent.isPinned)

        second.pinnedAt = nil
        try context.save()
        let after = try ModelContext(store).fetch(request).map(\.name)
        XCTAssertEqual(after, ["First", "Recent", "Second"])
    }

    func testPlaylistKeepsOrderAndSkipsDeletedTracks() {
        let a = Track(title: "A", audioFileName: "a", duration: 1, source: .audioFile)
        let b = Track(title: "B", audioFileName: "b", duration: 1, source: .audioFile)
        let c = Track(title: "C", audioFileName: "c", duration: 1, source: .audioFile)
        let playlist = Playlist(name: "Gym")
        playlist.add([c, a, b])
        playlist.add(a) // duplicates are ignored
        XCTAssertEqual(playlist.tracks(from: [a, b, c]).map(\.title), ["C", "A", "B"])
        XCTAssertEqual(playlist.tracks(from: [a, c]).map(\.title), ["C", "A"])
        playlist.move(fromOffsets: IndexSet(integer: 0), toOffset: 3)
        XCTAssertEqual(playlist.tracks(from: [a, b, c]).map(\.title), ["A", "B", "C"])
    }

    func testFileNameCleanup() {
        XCTAssertEqual(ImportCenter.cleanTitle(fromFileName: "my_gym_edit (1)"), "my gym edit")
        XCTAssertTrue(ImportCenter.cleanTitle(fromFileName: "3F2504E0-4F89-11D3-9A0C-0305E82C3301").hasPrefix("Saved sound"))
    }

    func testTimeFormatting() {
        XCTAssertEqual(TimeInterval(0).mmss, "0:00")
        XCTAssertEqual(TimeInterval(187).mmss, "3:07")
        XCTAssertEqual(TimeInterval(3725).mmss, "1:02:05")
        XCTAssertEqual(TimeInterval.nan.mmss, "0:00")
    }

    func testGeneratedArtworkIsStable() throws {
        let id = UUID()
        let expected = try XCTUnwrap(GeneratedArtwork.drawCover(seed: id, size: 180).pngData())
        let second = GeneratedArtwork.drawCover(seed: id, size: 180)
        XCTAssertEqual(expected, second.pngData())
        XCTAssertEqual(second.cgImage?.width, 180)
        XCTAssertEqual(second.cgImage?.height, 180)
    }
}

final class RenameTests: XCTestCase {
    func testExistingLibraryMovesOnceWithAllFiles() throws {
        let files = FileManager.default
        let base = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? files.removeItem(at: base) }
        let old = base.appendingPathComponent("VibeVault", isDirectory: true)
        let names = ["Library.store", "Library.store-wal", "Library.store-shm", "Audio/song.m4a", "Artwork/song.jpg"]
        for name in names {
            let url = old.appendingPathComponent(name)
            try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(name.utf8).write(to: url)
        }

        let root = FileStore.libraryRoot(in: base)
        XCTAssertEqual(root.lastPathComponent, "BetterMusic")
        XCTAssertFalse(files.fileExists(atPath: old.path))
        XCTAssertEqual(FileStore.libraryRoot(in: base), root)
        for name in names {
            XCTAssertEqual(try Data(contentsOf: root.appendingPathComponent(name)), Data(name.utf8))
        }
    }

    @MainActor
    func testNewAndLegacyImportLinks() throws {
        let store = try ModelContainer(for: Track.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let importer = ImportCenter(context: store.mainContext)
        for scheme in ["bettermusic", "vibevault"] {
            let router = AppRouter()
            let url = try XCTUnwrap(URL(string: "\(scheme)://import?url=https%3A%2F%2Fvm.tiktok.com%2Fexample"))
            router.handle(url: url, importCenter: importer)
            XCTAssertEqual(router.pendingLink, "https://vm.tiktok.com/example")
            XCTAssertTrue(router.showAdd)
            XCTAssertTrue(router.autoStartPendingLink)
        }
    }
}

final class OutroDetectorTests: XCTestCase {
    /// Frames every 1/30 s from `from` to `end`, marked as end card from `cardStart` on.
    private func frames(from: Double, to end: Double, cardStart: Double?) -> [OutroDetector.FrameSample] {
        stride(from: from, to: end, by: 1.0 / 30).map { time in
            OutroDetector.FrameSample(time: time, isEndCard: cardStart.map { time >= $0 } ?? false)
        }
    }

    func testCutsJustBeforeTheEndCard() throws {
        // Measured on a real saved TikTok: 22 s video, card from 17.97 s.
        let cut = try XCTUnwrap(OutroDetector.cutPoint(samples: frames(from: 14, to: 22, cardStart: 17.97), videoEnd: 22))
        XCTAssertEqual(cut, 17.92, accuracy: 0.04)
    }

    func testNoCardMeansNoCut() {
        XCTAssertNil(OutroDetector.cutPoint(samples: frames(from: 4, to: 12, cardStart: nil), videoEnd: 12))
    }

    func testCardMustReachTheEnd() {
        // Navy frames in the middle, then the video carries on: not an end card.
        var samples = frames(from: 4, to: 12, cardStart: nil)
        samples = samples.map { .init(time: $0.time, isEndCard: $0.time > 6 && $0.time < 9) }
        XCTAssertNil(OutroDetector.cutPoint(samples: samples, videoEnd: 12))
    }

    func testIgnoresTooShortOrAllNavyEndings() {
        // A brief navy flash at the very end isn't the card.
        XCTAssertNil(OutroDetector.cutPoint(samples: frames(from: 4, to: 12, cardStart: 11.5), videoEnd: 12))
        // Navy for the whole window: no visible switch to the card, so don't guess.
        XCTAssertNil(OutroDetector.cutPoint(samples: frames(from: 4, to: 12, cardStart: 0), videoEnd: 12))
    }

    func testEndCardColour() {
        // Colours measured from two real end cards.
        XCTAssertTrue(OutroDetector.isEndCardColor(red: 13, green: 16, blue: 24))
        XCTAssertTrue(OutroDetector.isEndCardColor(red: 10, green: 13, blue: 23))
        // Pure black (black-background videos), dark grey, and dark red are not the card.
        XCTAssertFalse(OutroDetector.isEndCardColor(red: 0, green: 0, blue: 0))
        XCTAssertFalse(OutroDetector.isEndCardColor(red: 20, green: 20, blue: 20))
        XCTAssertFalse(OutroDetector.isEndCardColor(red: 30, green: 5, blue: 10))
    }
}
