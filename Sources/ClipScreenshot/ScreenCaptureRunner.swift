import Foundation
import ClipCore

/// Captura via utilitário do sistema `/usr/sbin/screencapture` (o mesmo do ⇧⌘4): processo auxiliar que só existe
/// durante a captura (nada em repouso) e traz o seletor nativo de área/janela de graça.
public enum ScreenCaptureRunner {
    public enum Failure: Error, Equatable { case launchFailed(String), failed(Int32) }

    /// `nil` = o usuário cancelou (Esc) — o `screencapture` sai sem criar arquivo.
    public static func capture(_ mode: CaptureMode, tool: String = "/usr/sbin/screencapture") async throws -> Data? {
        try await run(arguments: mode.screencaptureArguments, tool: tool)
    }

    /// Tela inteira de UM monitor (`-D n`, 1 = principal), sem som e sem cursor: usada para “congelar” a tela no editor.
    public static func captureDisplay(index: Int, tool: String = "/usr/sbin/screencapture") async throws -> Data? {
        try await run(arguments: ["-x", "-D", String(index), "-t", "png"], tool: tool)
    }

    static func run(arguments: [String], tool: String) async throws -> Data? {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("clip-capture-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        let status: Int32 = try await withCheckedThrowingContinuation { cont in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: tool)
            p.arguments = arguments + [file.path]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            p.terminationHandler = { cont.resume(returning: $0.terminationStatus) }
            do { try p.run() } catch { cont.resume(throwing: Failure.launchFailed("\(error)")) }
        }
        guard status == 0 else { throw Failure.failed(status) }
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let data = try Data(contentsOf: file)
        return data.isEmpty ? nil : data
    }
}
