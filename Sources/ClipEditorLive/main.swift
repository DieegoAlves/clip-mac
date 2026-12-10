// Ferramenta de desenvolvimento (não vai no .app): abre o overlay de captura de área de verdade, sem o Clip.app,
// sem atalho global e sem tocar no banco. Imprime a decisão tomada e, se der, grava o PNG resultante.
//   swift run clip-editor-live [saida.png]
import AppKit
import ClipScreenshot

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let out = CommandLine.arguments.dropFirst().first
    let overlay = CaptureOverlayController()
    Task { @MainActor in
        do {
            let frozen = try await ScreenFreezer.freeze()
            print("congelou \(frozen.count) tela(s): " + frozen.map { "\($0.image.width)x\($0.image.height) @\(Int($0.scale))x" }.joined(separator: ", "))
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                print("ativo: \(NSApp.isActive) · janela-chave: \(NSApp.keyWindow != nil)")
                fflush(stdout)
            }
            overlay.present(frozen) { outcome in
                switch outcome {
                case .cancelled: print("resultado: cancelado")
                case .failed(let why): print("resultado: falhou — \(why)")
                case .copy(let i): print("resultado: copiar \(i.width)x\(i.height)"); write(i, out)
                case .save(let i): print("resultado: salvar \(i.width)x\(i.height)"); write(i, out)
                case .saveAs(let i): print("resultado: salvar como \(i.width)x\(i.height)"); write(i, out)
                }
                exit(0)
            }
        } catch { print("falhou ao congelar: \(error)"); exit(1) }
    }
    app.run()
}

@MainActor func write(_ image: CGImage, _ path: String?) {
    guard let path, let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return }
    try? png.write(to: URL(fileURLWithPath: path))
    print("gravou \(path)")
}
