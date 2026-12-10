import AppKit
import ClipCore

/// Janela simples de anotação: seta, retângulo, texto e desfoque (pixelização). Criada ao abrir e liberada ao fechar —
/// o bitmap só fica em memória enquanto a janela existe.
@MainActor
public final class AnnotationWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var canvas: AnnotationCanvas?
    private var onSave: ((Data) -> Void)?
    private let tools = NSSegmentedControl(labels: ["Seta", "Retângulo", "Texto", "Desfoque"], trackingMode: .selectOne,
                                           target: nil, action: nil)

    public override init() { super.init() }

    public var isOpen: Bool { window != nil }

    /// `onSave` recebe o PNG anotado (resolução original).
    public func open(image: CGImage, title: String = "Anotar captura", onSave: @escaping (Data) -> Void) {
        if let w = window { w.makeKeyAndOrderFront(nil); return }
        self.onSave = onSave
        let canvas = AnnotationCanvas(image: image)
        self.canvas = canvas
        let scroll = NSScrollView()
        scroll.documentView = canvas
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.allowsMagnification = false
        scroll.backgroundColor = .underPageBackgroundColor

        tools.selectedSegment = 0
        tools.target = self
        tools.action = #selector(toolChanged)
        let undo = NSButton(title: "Desfazer", target: self, action: #selector(undo))
        let cancel = NSButton(title: "Cancelar", target: self, action: #selector(cancel))
        cancel.keyEquivalent = "\u{1b}"
        let save = NSButton(title: "Salvar no histórico", target: self, action: #selector(save))
        save.keyEquivalent = "\r"
        save.bezelStyle = .rounded
        let bar = NSStackView(views: [tools, undo, NSView(), cancel, save])
        bar.spacing = 8
        bar.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        bar.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(bar)
        content.addSubview(scroll)
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: content.topAnchor),
            bar.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: bar.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])

        let screen = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1200, height: 800)
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: min(screen.width * 0.8, 1100), height: min(screen.height * 0.8, 760)),
                         styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        w.title = title
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.contentView = content
        w.minSize = NSSize(width: 560, height: 320)
        w.center()
        window = w
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
    }

    public func windowWillClose(_ notification: Notification) {
        window?.contentView = nil
        window = nil
        canvas = nil
        onSave = nil
    }

    @objc private func toolChanged() { canvas?.tool = AnnotationCanvas.Tool(rawValue: tools.selectedSegment) ?? .arrow }
    @objc private func undo() { canvas?.undo() }
    @objc private func cancel() { window?.close() }
    @objc private func save() {
        guard let canvas else { return }
        if let png = AnnotationRenderer.renderPNG(base: canvas.image, annotations: canvas.annotations) { onSave?(png) }
        window?.close()
    }
}

/// Canvas: a imagem inteira (escala 1:1 em pontos = pixels/escala da tela) com as anotações por cima.
@MainActor
final class AnnotationCanvas: NSView {
    enum Tool: Int { case arrow, rectangle, text, pixelate }

    let image: CGImage
    var tool: Tool = .arrow
    private(set) var annotations: [Annotation] = []
    private var dragStart: CGPoint?
    private var dragNow: CGPoint?
    /// Fator pixels da imagem → pontos da view (a captura Retina é 2×).
    private let scale: CGFloat

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    init(image: CGImage) {
        self.image = image
        scale = max(1, NSScreen.main?.backingScaleFactor ?? 2)
        super.init(frame: NSRect(x: 0, y: 0, width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale))
    }
    required init?(coder: NSCoder) { fatalError() }

    func undo() { if !annotations.isEmpty { annotations.removeLast(); needsDisplay = true } }

    private var imageSize: CGSize { CGSize(width: image.width, height: image.height) }
    private func imagePoint(_ e: NSEvent) -> CGPoint {
        let p = convert(e.locationInWindow, from: nil)
        return CGPoint(x: max(0, min(imageSize.width, p.x * scale)), y: max(0, min(imageSize.height, p.y * scale)))
    }

    override func mouseDown(with event: NSEvent) {
        let p = imagePoint(event)
        if tool == .text {
            promptText(at: p)
            return
        }
        dragStart = p
        dragNow = p
    }

    override func mouseDragged(with event: NSEvent) {
        dragNow = imagePoint(event)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let a = dragStart else { return }
        let b = imagePoint(event)
        dragStart = nil
        dragNow = nil
        if let ann = makeAnnotation(from: a, to: b) { annotations.append(ann) }
        needsDisplay = true
    }

    private func makeAnnotation(from a: CGPoint, to b: CGPoint) -> Annotation? {
        switch tool {
        case .arrow: return hypot(b.x - a.x, b.y - a.y) > 4 ? .arrow(from: a, to: b) : nil
        case .rectangle, .pixelate:
            let r = Annotation.normalizedRect(from: a, to: b, within: imageSize)
            guard r.width > 3, r.height > 3 else { return nil }
            return tool == .rectangle ? .rectangle(r) : .pixelate(r)
        case .text: return nil
        }
    }

    private func promptText(at p: CGPoint) {
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        let alert = NSAlert()
        alert.messageText = "Texto da anotação"
        alert.accessoryView = field
        alert.addButton(withTitle: "Adicionar")
        alert.addButton(withTitle: "Cancelar")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let s = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return }
        annotations.append(.text(at: p, s))
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.scaleBy(x: 1 / scale, y: 1 / scale)
        var live = annotations
        if let a = dragStart, let b = dragNow, let ann = makeAnnotation(from: a, to: b) { live.append(ann) }
        AnnotationRenderer.draw(base: image, annotations: live, in: ctx)
        ctx.restoreGState()
    }
}
