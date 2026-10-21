import Testing
import Foundation
import ClipCore
import ClipStorage
import ClipCapture

@Suite("ClipboardMonitor — changeCount, pausa, escrita própria", .serialized)
struct MonitorTests {
    func setup() throws -> (FakePasteboard, ClipRepository, ClipboardMonitor, StoragePaths) {
        let paths = tempPaths()
        let repo = try ClipRepository(paths: paths)
        let pb = FakePasteboard()
        let monitor = ClipboardMonitor(
            pasteboard: pb, pipeline: CapturePipeline(repository: repo), config: fastConfig,
            sourceResolver: { SourceApp(bundleID: "com.apple.TextEdit", name: "TextEdit") }
        )
        return (pb, repo, monitor, paths)
    }

    @Test func capturesChangesAndRecordsSourceApp() async throws {
        let (pb, repo, monitor, paths) = try setup()
        defer { monitor.stop(); try? FileManager.default.removeItem(at: paths.root) }
        monitor.start()
        pb.copy([rep(PasteboardTypes.utf8Text, "primeira cópia")])
        #expect(await waitUntil { (try? repo.count()) == 1 })
        let item = try #require(try repo.recent().first)
        #expect(item.sourceName == "TextEdit" && item.kind == .text)
    }

    @Test func doesNotReadWhenChangeCountIsUnchanged() async throws {
        let (pb, repo, _, paths) = try setup()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        pb.copy([rep(PasteboardTypes.utf8Text, "já estava lá")]) // antes de existir o monitor: não é capturado
        let monitor = ClipboardMonitor(pasteboard: pb, pipeline: CapturePipeline(repository: repo), config: fastConfig,
                                       sourceResolver: { SourceApp(bundleID: nil, name: nil) })
        defer { monitor.stop() }
        monitor.start()
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(pb.readCount == 0)
        #expect(try repo.count() == 0)
    }

    @Test func pausedMonitorStoresNothingAndResumeSkipsWhatWasCopiedMeanwhile() async throws {
        let (pb, repo, monitor, paths) = try setup()
        defer { monitor.stop(); try? FileManager.default.removeItem(at: paths.root) }
        monitor.start()
        monitor.pause()
        #expect(monitor.isPaused)
        pb.copy([rep(PasteboardTypes.utf8Text, "copiado em pausa")])
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(try repo.count() == 0 && pb.readCount == 0)
        monitor.resume()
        try await Task.sleep(nanoseconds: 200_000_000)
        #expect(try repo.count() == 0)  // o que veio durante a pausa nunca entra
        pb.copy([rep(PasteboardTypes.utf8Text, "depois de retomar")])
        #expect(await waitUntil { (try? repo.count()) == 1 })
        #expect(try repo.recent().first?.previewText == "depois de retomar")
    }

    @Test func ownWriteIsNotRecaptured() async throws {
        let (pb, repo, monitor, paths) = try setup()
        defer { monitor.stop(); try? FileManager.default.removeItem(at: paths.root) }
        monitor.start()
        pb.copy([rep(PasteboardTypes.utf8Text, "recolado pelo Clip")])
        monitor.markOwnWrite(changeCount: pb.changeCount)
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(try repo.count() == 0)
    }

    @Test func rapidCopiesCoalesceToTheLastOne() async throws {
        let (pb, repo, monitor, paths) = try setup()
        defer { monitor.stop(); try? FileManager.default.removeItem(at: paths.root) }
        var c = fastConfig
        c.debounce = 0.15
        let slow = ClipboardMonitor(pasteboard: pb, pipeline: CapturePipeline(repository: repo), config: c,
                                    sourceResolver: { SourceApp(bundleID: nil, name: nil) })
        defer { slow.stop() }
        slow.start()
        pb.copy([rep(PasteboardTypes.utf8Text, "a")])
        try await Task.sleep(nanoseconds: 60_000_000)
        pb.copy([rep(PasteboardTypes.utf8Text, "b")])
        #expect(await waitUntil { (try? repo.count()) ?? 0 >= 1 })
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(try repo.recent().map(\.previewText) == ["b"])
    }

    @Test func adaptiveIntervalBackoffDoesNotBreakCapture() async throws {
        let paths = tempPaths()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        let repo = try ClipRepository(paths: paths)
        let pb = FakePasteboard()
        var c = fastConfig
        c.steps = [(0.1, 0.1), (0.2, 0.2)] // alonga rápido
        let monitor = ClipboardMonitor(pasteboard: pb, pipeline: CapturePipeline(repository: repo), config: c,
                                       sourceResolver: { SourceApp(bundleID: nil, name: nil) })
        defer { monitor.stop() }
        monitor.start()
        try await Task.sleep(nanoseconds: 600_000_000) // já no degrau lento
        pb.copy([rep(PasteboardTypes.utf8Text, "depois do backoff")])
        #expect(await waitUntil(timeout: 3) { (try? repo.count()) == 1 })
    }
}
