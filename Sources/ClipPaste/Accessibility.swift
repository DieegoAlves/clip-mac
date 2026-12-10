import AppKit
import ApplicationServices

public protocol AccessibilityChecking: Sendable {
    var isTrusted: Bool { get }
}

/// Permissão de Acessibilidade (necessária só para o ⌘V sintético). Sem ela o item é copiado e o
/// usuário é guiado a conceder — a captura e o painel funcionam normalmente.
public struct AccessibilityPermission: AccessibilityChecking {
    public init() {}

    public var isTrusted: Bool { AXIsProcessTrusted() }

    /// Mostra o diálogo do sistema "Clip quer controlar este computador" (uma vez por pedido).
    @discardableResult
    public static func requestPrompt() -> Bool {
        let key = "AXTrustedCheckOptionPrompt" // kAXTrustedCheckOptionPrompt (constante C não é Sendable)
        return AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// Painel de Ajustes a abrir. Até o macOS 27.2 a âncora `Privacy_Accessibility` é a lista certa.
    /// A partir do 27.3 a Apple dividiu "Dispositivo e Acesso a Dados" em "Proteção de Sistema/Apps" e
    /// "Acessibilidade" e NÃO há URL/âncora confirmada para o novo painel (nem sabemos em qual lista um app
    /// que cola por ⌘V cairá) — então abrimos Privacidade e Segurança (raiz) e o texto guia o resto.
    /// NÃO TESTADO no 27.3 (esta máquina é 27.2.1). Rever quando a Apple documentar os entitlements.
    public static func settingsURL(for os: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) -> URL {
        let splitPanes = (os.majorVersion, os.minorVersion) >= (27, 3)
        return URL(string: splitPanes
            ? "x-apple.systempreferences:com.apple.preference.security"
            : "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
    }

    public static var settingsURL: URL { settingsURL() }

    /// Texto do aviso (sem insistir: o item já está copiado; o usuário aperta ⌘V).
    public static let guideText = "Para o Clip colar sozinho no app da frente, conceda a permissão em Ajustes do Sistema › Privacidade e Segurança › Acessibilidade (ative “Clip”). No macOS 27.3 ou mais novo esse painel foi reorganizado: procure “Acessibilidade” ou “Proteção de Sistema e de Apps” dentro de Privacidade e Segurança. Depois de ativar, não precisa reiniciar o app."

    @MainActor public static func openSettings() { NSWorkspace.shared.open(settingsURL) }
}

/// Espera a concessão sem reiniciar o app: polling leve (1 s) que SÓ existe enquanto aguarda e
/// termina ao conceder ou após `timeout`.
@MainActor
public final class AccessibilityWatcher {
    private var timer: Timer?
    public init() {}

    public func waitForGrant(checking: AccessibilityChecking = AccessibilityPermission(), timeout: TimeInterval = 180,
                             onGranted: @escaping @MainActor () -> Void) {
        stop()
        let deadline = Date().addingTimeInterval(timeout)
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if checking.isTrusted { self.stop(); onGranted() }
                else if Date() > deadline { self.stop() }
            }
        }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    public func stop() { timer?.invalidate(); timer = nil }
    public var isWaiting: Bool { timer != nil }
}
