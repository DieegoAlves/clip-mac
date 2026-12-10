import Testing
import Foundation
import ClipCore
import ClipStorage
import ClipCapture

@Suite("Acesso ao pasteboard (macOS 15.4+/27) — decisão e monitor", .serialized)
struct PasteboardAccessTests {
    @Test func policyMonitorsOnlyWhenAllowed() {
        #expect(PasteboardAccessPolicy.shouldMonitor(.allowed))
        #expect(!PasteboardAccessPolicy.shouldMonitor(.ask))
        #expect(!PasteboardAccessPolicy.shouldMonitor(.denied))
    }

    func make(_ access: PasteboardAccess) throws -> (FakePasteboard, ClipRepository, ClipboardMonitor, StoragePaths) {
        let paths = tempPaths()
        let repo = try ClipRepository(paths: paths)
        let pb = FakePasteboard()
        pb.access = access
        let m = ClipboardMonitor(pasteboard: pb, pipeline: CapturePipeline(repository: repo), config: fastConfig,
                                 sourceResolver: { SourceApp(bundleID: nil, name: nil) })
        return (pb, repo, m, paths)
    }

    @Test(arguments: [PasteboardAccess.ask, .denied])
    func blockedMonitorNeverReads(_ access: PasteboardAccess) async throws {
        let (pb, repo, m, paths) = try make(access)
        defer { m.stop(); try? FileManager.default.removeItem(at: paths.root) }
        m.start()
        pb.copy([rep(PasteboardTypes.utf8Text, "não deve ser lido")])
        m.pollNow()
        try await Task.sleep(nanoseconds: 300_000_000)
        #expect(m.isAccessBlocked)
        #expect(pb.readCount == 0)
        #expect(try repo.count() == 0)
    }

    @Test func resumesByItselfWhenAccessReturnsAndSkipsWhatWasCopiedWhileBlocked() async throws {
        let (pb, repo, m, paths) = try make(.denied)
        defer { m.stop(); try? FileManager.default.removeItem(at: paths.root) }
        let changes = ChangeLog()
        m.onAccessChange = { changes.add($0) }
        m.start()
        pb.copy([rep(PasteboardTypes.utf8Text, "copiado durante o bloqueio")])
        try await Task.sleep(nanoseconds: 150_000_000)
        #expect(pb.readCount == 0)

        pb.access = .allowed
        m.refreshAccess() // o que o app faz ao ativar/abrir o menu
        #expect(await waitUntil { !m.isAccessBlocked })
        pb.copy([rep(PasteboardTypes.utf8Text, "depois de liberar")])
        #expect(await waitUntil { (try? repo.count()) == 1 })
        #expect(try repo.recent().first?.previewText?.contains("depois") == true)
        #expect(changes.values == [true, false])
    }

    @Test func blocksAgainWhenAccessIsRevoked() async throws {
        let (pb, repo, m, paths) = try make(.allowed)
        defer { m.stop(); try? FileManager.default.removeItem(at: paths.root) }
        m.start()
        pb.copy([rep(PasteboardTypes.utf8Text, "um")])
        #expect(await waitUntil { (try? repo.count()) == 1 })
        pb.access = .ask
        m.refreshAccess()
        #expect(await waitUntil { m.isAccessBlocked })
        let reads = pb.readCount
        pb.copy([rep(PasteboardTypes.utf8Text, "dois")])
        try await Task.sleep(nanoseconds: 250_000_000)
        #expect(pb.readCount == reads)
    }
}

final class ChangeLog: @unchecked Sendable {
    private let lock = NSLock(); private var v: [Bool] = []
    func add(_ b: Bool) { lock.lock(); v.append(b); lock.unlock() }
    var values: [Bool] { lock.lock(); defer { lock.unlock() }; return v }
}
