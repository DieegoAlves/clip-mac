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

    public static var settingsURL: URL {
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
    }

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
