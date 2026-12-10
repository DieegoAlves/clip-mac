import AppKit
import ClipCore

/// Tela do editor: a imagem-base (camada), o escurecimento fora da seleção, a seleção com alças e dimensões,
/// as anotações e a edição direta de texto. Funciona em dois modos: `.region` (overlay: a seleção pode ser movida
/// e redimensionada) e `.fixed` (janela de edição: a imagem inteira é a região).
@MainActor
final class CaptureEditorView: NSView, NSTextFieldDelegate {
    enum Mode { case region, fixed }

    let session: EditorSession
    let actions: EditorActions
    let mode: Mode
    /// Pixels da imagem por ponto da view.
    let scale: CGFloat
    /// A seleção está sendo criada/movida/redimensionada (a barra some) ou terminou (a barra aparece).
    var onSelectionSettled: ((CGRect?, Bool) -> Void)?
    var onSelectionStarted: (() -> Void)?

    private enum Drag {
        case none
        case newSelection(origin: CGPoint)
        case moveSelection(last: CGPoint)
        case resizeSelection(SelectionHandle)
        case drawing(UUID, origin: CGPoint)
        case moveItem(UUID, last: CGPoint)
        case resizeItem(UUID, SelectionHandle)
    }
    private var drag: Drag = .none
    private var editor: NSTextField?
    private var editingID: UUID?
    private var editingOrigin = CGPoint.zero
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    /// O overlay não pode engolir o 1º clique (janela ainda não-chave / app recém-ativado).
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var isOpaque: Bool { false }

    init(session: EditorSession, actions: EditorActions, mode: Mode, scale: CGFloat) {
        self.session = session
        self.actions = actions
        self.mode = mode
        self.scale = max(1, scale)
        let size = NSSize(width: CGFloat(session.base.width) / self.scale, height: CGFloat(session.base.height) / self.scale)
        super.init(frame: NSRect(origin: .zero, size: size))
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: Conversões (a sessão fala em pixels; a view em pontos)

    private func px(_ p: NSPoint) -> CGPoint { CGPoint(x: p.x * scale, y: p.y * scale) }
    private func pt(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x / scale, y: p.y / scale) }
    private func pt(_ r: CGRect) -> CGRect { CGRect(x: r.minX / scale, y: r.minY / scale, width: r.width / scale, height: r.height / scale) }
    private func location(_ e: NSEvent) -> CGPoint { px(convert(e.locationInWindow, from: nil)) }
    private var handleRadius: CGFloat { 9 * scale }
    private var hitTolerance: CGFloat { 5 * scale }

    // MARK: Ciclo de vida

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect, .cursorUpdate], owner: self, userInfo: nil)
        addTrackingArea(t)
        tracking = t
    }

    func refresh() { needsDisplay = true }

    // MARK: Desenho

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let sel = session.selection
        if mode == .region {
            // Escurece tudo menos a seleção.
            ctx.saveGState()
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.5).cgColor)
            let path = CGMutablePath()
            path.addRect(bounds)
            if let s = sel { path.addRect(pt(s)) }
            ctx.addPath(path)
            ctx.fillPath(using: .evenOdd)
            ctx.restoreGState()
            if sel == nil { drawHint(ctx) }
        }
        // Anotações (em pixels), recortadas à seleção.
        ctx.saveGState()
        if let s = sel { ctx.clip(to: pt(s)) }
        ctx.scaleBy(x: 1 / scale, y: 1 / scale)
        let hidden = editingID
        AnnotationRenderer.drawItems(session.items.filter { $0.id != hidden }, base: session.base, in: ctx)
        ctx.restoreGState()

        if mode == .region, let s = sel { drawSelectionChrome(s, ctx) }
        if let it = session.selectedItem, it.id != editingID { drawItemChrome(it, ctx) }
    }

    private func drawHint(_ ctx: CGContext) {
        let text = "Arraste para selecionar a área  ·  Esc cancela" as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: NSColor.white]
        let z = text.size(withAttributes: attrs)
        let r = NSRect(x: bounds.midX - z.width / 2 - 14, y: bounds.midY - z.height / 2 - 8, width: z.width + 28, height: z.height + 16)
        NSColor.black.withAlphaComponent(0.7).setFill()
        NSBezierPath(roundedRect: r, xRadius: 10, yRadius: 10).fill()
        text.draw(at: NSPoint(x: r.minX + 14, y: r.minY + 8), withAttributes: attrs)
    }

    private func drawSelectionChrome(_ s: CGRect, _ ctx: CGContext) {
        let r = pt(s)
        let accent = NSColor.white
        accent.setStroke()
        let border = NSBezierPath(rect: r)
        border.lineWidth = 1
        border.stroke()
        NSColor.controlAccentColor.setStroke()
        let dash = NSBezierPath(rect: r)
        dash.lineWidth = 1
        dash.setLineDash([5, 4], count: 2, phase: 0)
        dash.stroke()
        // Alças (cantos e lados).
        if !session.selectionLocked {
            for h in SelectionHandle.allCases { drawHandle(SelectionGeometry.handlePoint(h, in: r)) }
        }
        // Dimensões em pixels.
        let label = SelectionGeometry.dimensionsLabel(s) as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: NSColor.white]
        let z = label.size(withAttributes: attrs)
        let box = NSSize(width: z.width + 14, height: z.height + 6)
        var o = NSPoint(x: r.minX, y: r.minY - box.height - 6)
        if o.y < 2 { o.y = r.minY + 6; o.x = r.minX + 6 }
        let chip = NSRect(origin: o, size: box)
        NSColor.black.withAlphaComponent(0.72).setFill()
        NSBezierPath(roundedRect: chip, xRadius: 6, yRadius: 6).fill()
        label.draw(at: NSPoint(x: chip.minX + 7, y: chip.minY + 3), withAttributes: attrs)
    }

    private func drawHandle(_ p: CGPoint) {
        let r = NSRect(x: p.x - 4.5, y: p.y - 4.5, width: 9, height: 9)
        NSColor.white.setFill()
        NSBezierPath(roundedRect: r, xRadius: 2, yRadius: 2).fill()
        NSColor.controlAccentColor.setStroke()
        let b = NSBezierPath(roundedRect: r, xRadius: 2, yRadius: 2)
        b.lineWidth = 1.5
        b.stroke()
    }

    private func drawItemChrome(_ it: AnnotationItem, _ ctx: CGContext) {
        if !it.kind.isLinear {
            NSColor.controlAccentColor.withAlphaComponent(0.9).setStroke()
            let p = NSBezierPath(rect: pt(it.bounds).insetBy(dx: -2, dy: -2))
            p.lineWidth = 1
            p.setLineDash([4, 3], count: 2, phase: 0)
            p.stroke()
        }
        for h in it.handles { drawHandle(pt(it.handlePoint(h))) }
    }

    // MARK: Mouse

    override func cursorUpdate(with event: NSEvent) { updateCursor(location(event)) }
    override func mouseMoved(with event: NSEvent) { updateCursor(location(event)) }

    private func updateCursor(_ p: CGPoint) {
        if case .handle(let h) = hitHandle(p) { Self.cursor(for: h).set(); return }
        if let s = session.selection, !session.selectionLocked, session.tool == nil, s.contains(p) { NSCursor.openHand.set(); return }
        (session.tool == nil && mode == .fixed ? NSCursor.arrow : NSCursor.crosshair).set()
    }

    static func cursor(for h: SelectionHandle) -> NSCursor {
        if #available(macOS 15, *) {
            switch h {
            case .topLeft: return .frameResize(position: .topLeft, directions: .all)
            case .topRight: return .frameResize(position: .topRight, directions: .all)
            case .bottomLeft: return .frameResize(position: .bottomLeft, directions: .all)
            case .bottomRight: return .frameResize(position: .bottomRight, directions: .all)
            case .top: return .frameResize(position: .top, directions: .all)
            case .bottom: return .frameResize(position: .bottom, directions: .all)
            case .left: return .frameResize(position: .left, directions: .all)
            case .right: return .frameResize(position: .right, directions: .all)
            }
        }
        switch h {
        case .top, .bottom: return .resizeUpDown
        case .left, .right: return .resizeLeftRight
        default: return .crosshair
        }
    }

    /// Alça da anotação selecionada tem prioridade; depois, a da seleção.
    private func hitHandle(_ p: CGPoint) -> SelectionHit {
        if let it = session.selectedItem {
            for h in it.handles where hypot(p.x - it.handlePoint(h).x, p.y - it.handlePoint(h).y) <= handleRadius { return .handle(h) }
        }
        if mode == .region, !session.selectionLocked, let s = session.selection {
            let hit = SelectionGeometry.hitTest(p, rect: s, radius: handleRadius)
            if case .handle = hit { return hit }
        }
        return .outside
    }

    override func mouseDown(with event: NSEvent) {
        if editor != nil { commitEditing() }
        window?.makeFirstResponder(self)
        let p = location(event)
        let bounds = session.imageBounds

        // 1) Alça da anotação selecionada.
        if let it = session.selectedItem {
            for h in it.handles where hypot(p.x - it.handlePoint(h).x, p.y - it.handlePoint(h).y) <= handleRadius {
                session.beginGesture(); drag = .resizeItem(it.id, h); return
            }
        }
        // 2) Alça da seleção.
        if mode == .region, !session.selectionLocked, let s = session.selection {
            if case .handle(let h) = SelectionGeometry.hitTest(p, rect: s, radius: handleRadius) {
                drag = .resizeSelection(h); onSelectionSettled?(nil, true); return
            }
        }
        let area = session.selection ?? bounds
        let inside = area.contains(p)
        // 3) Modo seleção: pega anotação.
        if session.tool == nil {
            if let id = session.hitTest(p, tolerance: hitTolerance), area.insetBy(dx: -hitTolerance, dy: -hitTolerance).contains(p) {
                session.selectedID = id
                session.changed()
                if event.clickCount == 2, let it = session.selectedItem, it.kind == .text { beginEditing(item: it); return }
                session.beginGesture(); drag = .moveItem(id, last: p); return
            }
            if session.selectedID != nil { session.selectedID = nil; session.changed() }
            if mode == .region, !session.selectionLocked, let s = session.selection, s.contains(p) {
                drag = .moveSelection(last: p); onSelectionSettled?(nil, true); NSCursor.closedHand.set(); return
            }
        }
        // 4) Ferramenta de desenho dentro da seleção.
        if let tool = session.tool, inside {
            session.selectedID = nil
            switch tool {
            case .text:
                beginEditing(item: nil, at: p); return
            case .step:
                let d = AnnotationItem.stepDiameter(for: session.style.fontSize)
                var it = AnnotationItem(kind: .step, start: CGPoint(x: p.x - d / 2, y: p.y - d / 2), end: CGPoint(x: p.x + d / 2, y: p.y + d / 2),
                                        style: session.style, number: session.nextStepNumber)
                it = session.remeasured(it)
                session.add(it); return
            default:
                session.beginGesture()
                let it = AnnotationItem(kind: tool, start: p, end: p, style: session.style)
                session.liveAppend(it)
                drag = .drawing(it.id, origin: p); return
            }
        }
        // 5) Nova seleção (overlay).
        if mode == .region, !session.selectionLocked {
            onSelectionStarted?()
            session.selection = nil
            session.selectedID = nil
            drag = .newSelection(origin: p)
            onSelectionSettled?(nil, true)
            session.changed()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let p = location(event)
        let bounds = session.imageBounds
        switch drag {
        case .none: break
        case .newSelection(let o):
            session.selection = SelectionGeometry.rect(from: o, to: p, within: bounds)
            session.changed()
        case .moveSelection(let last):
            guard let s = session.selection else { return }
            session.selection = SelectionGeometry.move(s, by: CGVector(dx: p.x - last.x, dy: p.y - last.y), within: bounds)
            drag = .moveSelection(last: p)
            session.changed()
        case .resizeSelection(let h):
            guard let s = session.selection else { return }
            session.selection = SelectionGeometry.resize(s, handle: h, to: p, within: bounds)
            session.changed()
        case .drawing(let id, let o):
            guard var it = session.items.first(where: { $0.id == id }) else { return }
            var q = p
            if event.modifierFlags.contains(.shift) { q = Self.constrained(from: o, to: p, square: !it.kind.isLinear) }
            let area = session.selection ?? bounds
            q = CGPoint(x: max(area.minX, min(area.maxX, q.x)), y: max(area.minY, min(area.maxY, q.y)))
            it.end = q
            session.liveReplace(it)
        case .moveItem(let id, let last):
            guard let it = session.items.first(where: { $0.id == id }) else { return }
            session.liveReplace(it.translated(by: CGVector(dx: p.x - last.x, dy: p.y - last.y)))
            drag = .moveItem(id, last: p)
        case .resizeItem(let id, let h):
            guard let it = session.items.first(where: { $0.id == id }) else { return }
            session.liveReplace(it.resized(handle: h, to: p, within: session.selection ?? bounds))
        }
    }

    /// ⇧ = 45° para setas/linhas, quadrado/círculo para formas.
    static func constrained(from o: CGPoint, to p: CGPoint, square: Bool) -> CGPoint {
        let dx = p.x - o.x, dy = p.y - o.y
        if square {
            let m = max(abs(dx), abs(dy))
            return CGPoint(x: o.x + (dx < 0 ? -m : m), y: o.y + (dy < 0 ? -m : m))
        }
        let len = hypot(dx, dy)
        let a = (atan2(dy, dx) / (.pi / 4)).rounded() * (.pi / 4)
        return CGPoint(x: o.x + len * cos(a), y: o.y + len * sin(a))
    }

    override func mouseUp(with event: NSEvent) {
        defer { drag = .none }
        switch drag {
        case .newSelection, .moveSelection, .resizeSelection:
            if let s = session.selection, s.width < SelectionGeometry.minimumSide || s.height < SelectionGeometry.minimumSide, case .newSelection = drag {
                session.selection = nil
            }
            onSelectionSettled?(session.selection, false)
            session.changed()
        case .drawing(let id, _):
            if let it = session.items.first(where: { $0.id == id }) {
                let tiny = it.kind.isLinear ? hypot(it.end.x - it.start.x, it.end.y - it.start.y) < 6 : (it.bounds.width < 4 || it.bounds.height < 4)
                if tiny { session.liveRemove(id) } else { session.selectedID = id }
            }
            session.endGesture()
        case .moveItem, .resizeItem:
            session.endGesture()
        case .none: break
        }
        updateCursor(location(event))
    }

    // MARK: Texto

    private func beginEditing(item: AnnotationItem?, at p: CGPoint = .zero) {
        let style = item?.style ?? session.style
        editingID = item?.id
        editingOrigin = item?.start ?? p
        let f = NSTextField(string: item?.text ?? "")
        f.font = AnnotationRenderer.font(style.fontSize / scale)
        f.textColor = style.color.nsColor
        f.isBordered = false
        f.drawsBackground = true
        f.backgroundColor = NSColor.black.withAlphaComponent(style.color.luminance > 0.55 ? 0.45 : 0.1)
        f.focusRingType = .none
        f.placeholderString = "Texto"
        f.wantsLayer = true
        f.layer?.borderColor = NSColor.controlAccentColor.cgColor
        f.layer?.borderWidth = 1
        f.delegate = self
        f.target = self
        f.action = #selector(commitEditing)
        let o = pt(editingOrigin)
        f.frame = NSRect(x: o.x, y: o.y, width: max(120, 200), height: ceil(style.fontSize / scale * 1.3))
        addSubview(f)
        editor = f
        window?.makeFirstResponder(f)
        needsDisplay = true
    }

    @objc private func commitEditing() {
        guard let f = editor else { return }
        let text = f.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = editingID
        let origin = editingOrigin
        editor = nil
        editingID = nil
        f.delegate = nil
        f.removeFromSuperview()
        window?.makeFirstResponder(self)
        if !text.isEmpty {
            if let id, var it = session.items.first(where: { $0.id == id }) {
                it.text = text
                session.update(session.remeasured(it))
            } else {
                var it = AnnotationItem(kind: .text, start: origin, end: origin, style: session.style, text: text)
                it = session.remeasured(it)
                session.add(it)
            }
        } else if let id { session.deleteSelectedIfID(id) }
        session.changed()
    }

    private func cancelEditing() {
        editor?.delegate = nil
        editor?.removeFromSuperview()
        editor = nil
        editingID = nil
        window?.makeFirstResponder(self)
        session.changed()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.cancelOperation(_:)) { cancelEditing(); return true }
        return false
    }

    func controlTextDidChange(_ obj: Notification) {
        guard let f = editor else { return }
        let w = (f.stringValue as NSString).size(withAttributes: [.font: f.font as Any]).width + 24
        f.frame.size.width = max(120, w)
    }

    // MARK: Teclado

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 53: actions.cancel()                              // Esc
        case 36, 76: actions.copy()                            // Return / Enter
        case 51, 117: session.deleteSelected()                 // ⌫ / ⌦
        case 123, 124, 125, 126: nudge(event)                  // setas
        default: super.keyDown(with: event)
        }
    }

    private func nudge(_ e: NSEvent) {
        guard let it = session.selectedItem else { return }
        let step: CGFloat = (e.modifierFlags.contains(.shift) ? 10 : 1) * scale
        let d: CGVector
        switch e.keyCode {
        case 123: d = CGVector(dx: -step, dy: 0)
        case 124: d = CGVector(dx: step, dy: 0)
        case 125: d = CGVector(dx: 0, dy: step)
        default: d = CGVector(dx: 0, dy: -step)
        }
        session.update(it.translated(by: d))
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard editor == nil, event.modifierFlags.contains(.command), let c = event.charactersIgnoringModifiers?.lowercased() else { return false }
        let shift = event.modifierFlags.contains(.shift)
        switch c {
        case "z": shift ? session.redo() : session.undo(); return true
        case "c": actions.copy(); return true
        case "s": shift ? actions.saveAs() : actions.save(); return true
        default: return false
        }
    }
}

extension EditorSession {
    func deleteSelectedIfID(_ id: UUID) { selectedID = id; deleteSelected() }
}

/// Imagem-base (camada, barata de redesenhar) por baixo + o editor transparente por cima.
@MainActor
final class EditorCanvas: NSView {
    let editor: CaptureEditorView
    private let baseView = NSView()

    override var isFlipped: Bool { true }
    var scale: CGFloat { editor.scale }

    init(session: EditorSession, actions: EditorActions, mode: CaptureEditorView.Mode, scale: CGFloat) {
        editor = CaptureEditorView(session: session, actions: actions, mode: mode, scale: scale)
        super.init(frame: editor.frame)
        baseView.wantsLayer = true
        baseView.layer?.contents = session.base
        baseView.layer?.contentsGravity = .resize
        baseView.layer?.contentsScale = editor.scale
        baseView.frame = bounds
        baseView.autoresizingMask = [.width, .height]
        addSubview(baseView)
        editor.frame = bounds
        editor.autoresizingMask = [.width, .height]
        addSubview(editor)
    }
    required init?(coder: NSCoder) { fatalError() }
}
