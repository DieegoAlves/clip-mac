import AppKit

/// Painel flutuante não-ativante (plano 3.5): recebe teclado (para a busca) sem ativar o app, então o
/// app que estava na frente continua ativo e o ⌘V sintético cai nele.
final class ClipPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 800, height: 300),
                   styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                   backing: .buffered, defer: true)
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isMovable = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        setAccessibilityLabel("Histórico da área de transferência")
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
