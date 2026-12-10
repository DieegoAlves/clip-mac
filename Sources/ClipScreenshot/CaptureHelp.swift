import AppKit
import CoreGraphics

/// Tela de ajuda da primeira captura: explica a permissão de Gravação de Tela e o aviso mensal do macOS 15+.
@MainActor
enum CaptureHelp {
    static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!

    /// `true` = seguir com a captura agora.
    static func showFirstCaptureHelp() -> Bool {
        let granted = CGPreflightScreenCaptureAccess()
        let alert = NSAlert()
        alert.messageText = "Antes da primeira captura"
        alert.informativeText = """
            O Clip tira a captura com o utilitário de captura do próprio macOS. Por isso o macOS pode pedir a permissão \
            “Gravação de Tela e Áudio do Sistema” para o Clip. Sem ela, capturas de janelas de outros apps saem só com o fundo de tela.

            • Se aparecer o pedido, escolha “Abrir Ajustes do Sistema” e ative o Clip em Privacidade e Segurança › Gravação de Tela. Depois pode ser preciso reabrir o Clip.
            • No macOS 15 (Sequoia) ou mais novo, o sistema volta a perguntar de tempos em tempos (cerca de uma vez por mês). É um aviso do macOS, não do Clip: escolha “Permitir” de novo.
            • Capturas ficam só neste Mac. Texto da imagem (OCR) só é lido quando você pede, no menu do card.

            Permissão agora: \(granted ? "concedida" : "ainda não concedida")
            """
        alert.addButton(withTitle: "Capturar agora")
        alert.addButton(withTitle: "Abrir Ajustes do Sistema")
        alert.addButton(withTitle: "Cancelar")
        NSApp.activate()
        switch alert.runModal() {
        case .alertFirstButtonReturn: return true
        case .alertSecondButtonReturn:
            NSWorkspace.shared.open(settingsURL)
            return false
        default: return false
        }
    }
}
