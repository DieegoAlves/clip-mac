import AppKit

/// Aviso rápido não-ativante (some sozinho). Criado e destruído a cada uso — nada residente.
@MainActor
public enum Toast {
    private static var current: NSPanel?

    public static func show(_ message: String, duration: TimeInterval = 2.4) {
        current?.orderOut(nil)
        let label = NSTextField(labelWithString: message)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .labelColor
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail
        label.sizeToFit()
        let size = NSSize(width: min(520, label.frame.width + 40), height: 38)
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        let box = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        box.material = .hudWindow
        box.blendingMode = .behindWindow
        box.state = .active
        box.wantsLayer = true
        box.layer?.cornerRadius = 10
        label.frame = NSRect(x: 20, y: (size.height - label.frame.height) / 2, width: size.width - 40, height: label.frame.height)
        box.addSubview(label)
        panel.contentView = box
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let vf = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: vf.midX - size.width / 2, y: vf.minY + 120))
        }
        panel.orderFrontRegardless()
        current = panel
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
            if current === panel { panel.orderOut(nil); panel.contentView = nil; current = nil }
        }
    }
}
