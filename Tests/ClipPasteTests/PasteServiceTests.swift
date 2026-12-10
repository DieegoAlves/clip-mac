import AppKit
import Testing
import Foundation
import ClipCore
import ClipStorage
import ClipCapture
@testable import ClipPaste

final class FakePoster: KeyEventPosting, @unchecked Sendable {
    let lock = NSLock()
    private var _count = 0
    var count: Int { lock.lock(); defer { lock.unlock() }; return _count }
    func postCommandV() { lock.lock(); _count += 1; lock.unlock() }
}

struct FakeAX: AccessibilityChecking { var isTrusted: Bool }

private func tempPaths() -> StoragePaths {
    StoragePaths(root: FileManager.default.temporaryDirectory.appendingPathComponent("clip-paste-\(UUID().uuidString)", isDirectory: true))
}

private func rep(_ uti: String, _ s: String, item: Int = 0, order: Int = 0) -> RawRepresentation {
    RawRepresentation(itemIndex: item, typeOrder: order, uti: uti, data: Data(s.utf8))
}

@MainActor
@Suite("PasteService — recolar fiel, texto puro e fallback sem Acessibilidade", .serialized)
struct PasteServiceTests {
    struct Fixture {
        let repo: ClipRepository
        let paths: StoragePaths
        let pb: NSPasteboard
        let poster = FakePoster()
        let own = OwnWrites()
    }
    final class OwnWrites: @unchecked Sendable {
        private let lock = NSLock()
        private var values: [Int] = []
        func add(_ v: Int) { lock.lock(); values.append(v); lock.unlock() }
        var all: [Int] { lock.lock(); defer { lock.unlock() }; return values }
    }

    func makeFixture() throws -> Fixture {
        let paths = tempPaths()
        let pb = NSPasteboard(name: NSPasteboard.Name("app.clip.tests.paste.\(UUID().uuidString)"))
        return Fixture(repo: try ClipRepository(paths: paths), paths: paths, pb: pb)
    }

    func service(_ f: Fixture, trusted: Bool) -> PasteService {
        PasteService(repository: f.repo, writer: PasteboardWriter(f.pb), markOwnWrite: { [own = f.own] in own.add($0) },
                     accessibility: FakeAX(isTrusted: trusted), poster: f.poster, settleDelay: 0)
    }

    func store(_ f: Fixture, _ reps: [RawRepresentation]) throws -> UUID {
        let draft = ClipBuilder.makeDraft(from: reps, source: SourceApp(bundleID: "com.apple.Safari", name: "Safari"))!
        return try f.repo.insertOrBump(draft).item.id
    }

    @Test func returnPastesEveryOriginalUTIInOrderAndPostsCommandV() async throws {
        let f = try makeFixture()
        defer { try? FileManager.default.removeItem(at: f.paths.root); f.pb.releaseGlobally() }
        let reps = [rep("public.html", "<b>oi</b>", order: 0), rep("com.vendor.x", "blob", order: 1), rep("public.utf8-plain-text", "oi", order: 2)]
        let id = try store(f, reps)
        var closed = false
        let result = await service(f, trusted: true).paste(itemID: id, mode: .original) { closed = true }
        #expect(result == .pasted && closed)
        #expect(f.poster.count == 1)
        #expect(SystemPasteboard(f.pb).readRepresentations() == reps)
        #expect(f.own.all == [f.pb.changeCount])           // escrita própria marcada p/ o monitor não recapturar
    }

    @Test func shiftReturnPastesPlainTextOnly() async throws {
        let f = try makeFixture()
        defer { try? FileManager.default.removeItem(at: f.paths.root); f.pb.releaseGlobally() }
        let id = try store(f, [rep("public.html", "<b>negrito</b>", order: 0), rep("public.utf8-plain-text", "negrito", order: 1)])
        let result = await service(f, trusted: true).paste(itemID: id, mode: .plainText)
        #expect(result == .pasted)
        let back = SystemPasteboard(f.pb).readRepresentations()
        #expect(back.count == 1 && back[0].uti == "public.utf8-plain-text" && back[0].data == Data("negrito".utf8))
    }

    @Test func withoutAccessibilityItemIsCopiedButNothingIsPosted() async throws {
        let f = try makeFixture()
        defer { try? FileManager.default.removeItem(at: f.paths.root); f.pb.releaseGlobally() }
        let id = try store(f, [rep("public.utf8-plain-text", "copiado")])
        var closed = false
        let result = await service(f, trusted: false).paste(itemID: id, mode: .original) { closed = true }
        #expect(result == .copiedNeedsAccessibility && closed)
        #expect(f.poster.count == 0)
        #expect(f.pb.string(forType: .string) == "copiado")      // o usuário só precisa apertar ⌘V
    }

    @Test func missingItemReportsAndLeavesPasteboardUntouched() async throws {
        let f = try makeFixture()
        defer { try? FileManager.default.removeItem(at: f.paths.root); f.pb.releaseGlobally() }
        f.pb.clearContents(); f.pb.setString("intacto", forType: .string)
        let result = await service(f, trusted: true).paste(itemID: UUID(), mode: .original)
        #expect(result == .itemMissing && f.poster.count == 0)
        #expect(f.pb.string(forType: .string) == "intacto")
    }

    @Test func largeBlobItemsAreRepastedByteIdentical() async throws {
        let f = try makeFixture()
        defer { try? FileManager.default.removeItem(at: f.paths.root); f.pb.releaseGlobally() }
        let big = Data((0..<300_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        let reps = [RawRepresentation(itemIndex: 0, typeOrder: 0, uti: "com.adobe.pdf", data: big)]
        let id = try store(f, reps)
        _ = await service(f, trusted: true).paste(itemID: id, mode: .original)
        #expect(SystemPasteboard(f.pb).readRepresentations() == reps)
    }
}

@MainActor
@Suite("HotKeyManager")
struct HotKeyTests {
    @Test func registersAndUnregistersTheDefaultShortcut() {
        let m = HotKeyManager()
        // Combinação improvável de estar tomada por outro app; o objetivo é exercitar a API Carbon.
        let sc = KeyShortcut(keyCode: 9, modifiers: KeyShortcut.cmdKey | KeyShortcut.shiftKey | KeyShortcut.optionKey | KeyShortcut.controlKey)
        #expect(m.register(sc) {})
        #expect(m.registered == sc)
        m.unregister()
        #expect(m.registered == nil)
    }
}

import AppKit
@Suite("Acessibilidade — painel de Ajustes por versão do macOS")
struct AccessibilitySettingsURLTests {
    @Test func usesDirectAnchorBefore273AndSecurityRootFrom273() {
        let pre = AccessibilityPermission.settingsURL(for: OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 1))
        let post = AccessibilityPermission.settingsURL(for: OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0))
        #expect(pre.absoluteString.hasSuffix("Privacy_Accessibility"))
        #expect(post.absoluteString == "x-apple.systempreferences:com.apple.preference.security")
    }
}
