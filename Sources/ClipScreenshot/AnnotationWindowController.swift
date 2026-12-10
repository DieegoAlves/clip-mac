import AppKit
import ClipCore

/// Janela de edição de uma imagem já existente (ex.: captura do histórico): mesmo editor do overlay, com a barra no topo
/// e a imagem inteira como região. Criada ao abrir e liberada ao fechar.
@MainActor
public final class AnnotationWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var toolbar: EditorToolbarView?
    private var session: EditorSession?
    private var onOutcome: ((EditorOutcome) -> Void)?

    public override init() { super.init() }
    public var isOpen: Bool { window != nil }

    /// `onOutcome` recebe copiar/salvar/salvar como com a imagem já anotada; a janela fecha depois.
    public func open(image: CGImage, scale: CGFloat? = nil, title: String = "Editar captura", onOutcome: @escaping (EditorOutcome) -> Void) {
        if let w = window { w.makeKeyAndOrderFront(nil); return }
        self.onOutcome = onOutcome
        let session = EditorSession(base: image, selectionLocked: true)
        self.session = session
        let actions = EditorActions(
            copy: { [weak self] in self?.complete { .copy($0) } },
            save: { [weak self] in self?.complete { .save($0) } },
            saveAs: { [weak self] in self?.complete { .saveAs($0) } },
            cancel: { [weak self] in self?.window?.close() })
        let s = scale ?? max(1, NSScreen.main?.backingScaleFactor ?? 2)
        let view = EditorCanvas(session: session, actions: actions, mode: .fixed, scale: s)
        let bar = EditorToolbarView(session: session, actions: actions)
        toolbar = bar
        session.onChange = { [weak view, weak bar] in view?.editor.refresh(); bar?.refresh() }

        let scroll = NSScrollView()
        scroll.documentView = view
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.backgroundColor = .underPageBackgroundColor
        scroll.translatesAutoresizingMaskIntoConstraints = false
        bar.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(scroll)
        content.addSubview(bar)
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: content.topAnchor, constant: 8),
            bar.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            scroll.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        let screen = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1200, height: 800)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: min(screen.width * 0.8, max(760, view.frame.width + 2)), height: min(screen.height * 0.85, view.frame.height + 130)),
                         styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        w.title = title
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.contentView = content
        w.contentMinSize = NSSize(width: 700, height: 320)
        w.center()
        window = w
        CaptureOverlayController.activateApp()
        w.makeKeyAndOrderFront(nil)
        w.makeFirstResponder(view.editor)
    }

    private func complete(_ make: (CGImage) -> EditorOutcome) {
        guard let img = session?.renderSelection() else { return }
        let cb = onOutcome
        window?.close()
        cb?(make(img))
    }

    public func windowWillClose(_ notification: Notification) {
        toolbar?.teardown()
        session?.onChange = nil
        window?.contentView = nil
        window = nil
        toolbar = nil
        session = nil
        onOutcome = nil
    }

    var currentSession: EditorSession? { session }
    var currentWindow: NSWindow? { window }
}
