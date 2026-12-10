import AppKit
import Foundation
import ClipCore
import ClipStorage
import ClipCapture

/// Pasteboard falso: nenhuma dependência do clipboard real do usuário.
final class FakePasteboard: PasteboardReading, @unchecked Sendable {
    private let lock = NSLock()
    private var _changeCount = 0
    private var _reps: [RawRepresentation] = []
    private var _reads = 0
    private var _access: PasteboardAccess = .allowed

    var changeCount: Int { lock.lock(); defer { lock.unlock() }; return _changeCount }
    var access: PasteboardAccess { get { lock.lock(); defer { lock.unlock() }; return _access } set { lock.lock(); _access = newValue; lock.unlock() } }
    var readCount: Int { lock.lock(); defer { lock.unlock() }; return _reads }

    func copy(_ reps: [RawRepresentation]) {
        lock.lock(); defer { lock.unlock() }
        _reps = reps
        _changeCount += 1
    }
    func currentTypes() -> [String] {
        lock.lock(); defer { lock.unlock() }
        var seen = Set<String>()
        return _reps.map(\.uti).filter { seen.insert($0).inserted }
    }
    func readRepresentations() -> [RawRepresentation] {
        lock.lock(); defer { lock.unlock() }
        _reads += 1
        return _reps
    }
}

func rep(_ uti: String, _ s: String, item: Int = 0, order: Int = 0) -> RawRepresentation {
    RawRepresentation(itemIndex: item, typeOrder: order, uti: uti, data: Data(s.utf8))
}

func tempPaths() -> StoragePaths {
    StoragePaths(root: FileManager.default.temporaryDirectory.appendingPathComponent("clip-cap-\(UUID().uuidString)", isDirectory: true))
}

/// PNG 1x1 válido (bytes reais).
let pngBytes = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")!
let pdfBytes = Data("%PDF-1.4\n1 0 obj<</Type/Catalog>>endobj\ntrailer<</Root 1 0 R>>\n%%EOF".utf8)

func waitUntil(timeout: TimeInterval = 3, _ condition: () -> Bool) async -> Bool {
    let end = Date().addingTimeInterval(timeout)
    while Date() < end {
        if condition() { return true }
        try? await Task.sleep(nanoseconds: 20_000_000)
    }
    return condition()
}

var fastConfig: ClipboardMonitor.Config {
    var c = ClipboardMonitor.Config()
    c.baseInterval = 0.02
    c.steps = []
    c.debounce = 0.01
    return c
}
