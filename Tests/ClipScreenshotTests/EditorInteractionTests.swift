import Testing
import Foundation
import AppKit
import ClipCore
@testable import ClipScreenshot

/// Base sintética de “tela” (Retina 2×): janela de app falsa com texto, gráfico e um e-mail para borrar.
@MainActor func fakeScreen(width: Int = 2400, height: Int = 1500) -> CGImage {
    let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let W = CGFloat(width), H = CGFloat(height)
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [CGColor(srgbRed: 0.16, green: 0.2, blue: 0.36, alpha: 1), CGColor(srgbRed: 0.52, green: 0.3, blue: 0.5, alpha: 1)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(grad, start: .zero, end: CGPoint(x: W, y: H), options: [])
    let win = CGRect(x: W * 0.12, y: H * 0.1, width: W * 0.76, height: H * 0.78)
    ctx.setFillColor(CGColor(srgbRed: 0.97, green: 0.97, blue: 0.98, alpha: 1))
    ctx.addPath(CGPath(roundedRect: win, cornerWidth: 28, cornerHeight: 28, transform: nil)); ctx.fillPath()
    ctx.setFillColor(CGColor(srgbRed: 0.88, green: 0.88, blue: 0.9, alpha: 1))
    ctx.fill(CGRect(x: win.minX, y: win.maxY - 90, width: win.width, height: 90))
    for (i, c) in [(1.0, 0.37, 0.34), (1.0, 0.74, 0.18), (0.16, 0.79, 0.25)].enumerated() {
        ctx.setFillColor(CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: win.minX + 36 + CGFloat(i) * 46, y: win.maxY - 62, width: 26, height: 26))
    }
    let prev = NSGraphicsContext.current
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ color: NSColor = NSColor(white: 0.15, alpha: 1), bold: Bool = false) {
        (s as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: bold ? .bold : .regular), .foregroundColor: color])
    }
    text("Relatório de vendas — Dezembro", win.minX + 70, win.maxY - 190, 56, bold: true)
    text("Contato do cliente: maria.souza@exemplo.com.br", win.minX + 70, win.maxY - 290, 40)
    text("Telefone: (11) 91234-5678", win.minX + 70, win.maxY - 360, 40)
    let bars: [CGFloat] = [0.35, 0.55, 0.42, 0.78, 0.6, 0.92]
    for (i, b) in bars.enumerated() {
        ctx.setFillColor(CGColor(srgbRed: 0.25, green: 0.5, blue: 0.9, alpha: 1))
        ctx.fill(CGRect(x: win.minX + 90 + CGFloat(i) * 150, y: win.minY + 90, width: 100, height: 520 * b))
    }
    text("Q1  Q2  Q3  Q4  Q5  Q6", win.minX + 90, win.minY + 40, 34, NSColor.gray)
    text("Meta atingida em 92%", win.maxX - 700, win.minY + 330, 44, NSColor(srgbRed: 0.1, green: 0.5, blue: 0.2, alpha: 1), bold: true)
    NSGraphicsContext.current = prev
    return ctx.makeImage()!
}

@MainActor private struct Rig {
    let session: EditorSession
    let view: CaptureEditorView
    let window: NSWindow
    var copied = 0
    init() {
        let d = UserDefaults(suiteName: "clip.rig.\(UUID().uuidString)")!
        session = EditorSession(base: fakeScreen(width: 1200, height: 750), selectionLocked: false, styleStore: AnnotationStyleStore(d))
        view = CaptureEditorView(session: session, actions: EditorActions(copy: {}, save: {}, saveAs: {}, cancel: {}), mode: .region, scale: 2)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 375), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        view.frame = NSRect(x: 0, y: 0, width: 600, height: 375)
        session.onChange = { [view] in view.refresh() }
    }
    /// Pontos da view (em pontos) → NSEvent.
    func event(_ type: NSEvent.EventType, _ p: CGPoint, clicks: Int = 1) -> NSEvent {
        let w = view.convert(NSPoint(x: p.x, y: p.y), to: nil)
        return NSEvent.mouseEvent(with: type, location: w, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                  context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
    }
    func drag(from a: CGPoint, to b: CGPoint) {
        view.mouseDown(with: event(.leftMouseDown, a))
        let steps = 5
        for i in 1...steps {
            view.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * CGFloat(i) / CGFloat(steps), y: a.y + (b.y - a.y) * CGFloat(i) / CGFloat(steps))))
        }
        view.mouseUp(with: event(.leftMouseUp, b))
    }
}

@MainActor @Suite("Interação do editor (eventos reais)") struct InteractionTests {
    @Test func dragSelectsThenMovesThenResizesByHandles() {
        let r = Rig()
        r.drag(from: CGPoint(x: 100, y: 80), to: CGPoint(x: 300, y: 200))        // pontos; escala 2 → pixels
        #expect(r.session.selection == CGRect(x: 200, y: 160, width: 400, height: 240))
        // arrasta pelo miolo: move a seleção, mantendo o tamanho
        r.drag(from: CGPoint(x: 200, y: 140), to: CGPoint(x: 230, y: 160))
        #expect(r.session.selection == CGRect(x: 260, y: 200, width: 400, height: 240))
        // alça inferior direita (canto): redimensiona
        r.drag(from: CGPoint(x: 330, y: 220), to: CGPoint(x: 380, y: 260))
        #expect(r.session.selection == CGRect(x: 260, y: 200, width: 500, height: 320))
        // alça do lado esquerdo: só a borda esquerda
        r.drag(from: CGPoint(x: 130, y: 180), to: CGPoint(x: 100, y: 180))
        #expect(r.session.selection == CGRect(x: 200, y: 200, width: 560, height: 320))
        // clique fora: começa nova seleção
        r.drag(from: CGPoint(x: 20, y: 20), to: CGPoint(x: 60, y: 50))
        #expect(r.session.selection == CGRect(x: 40, y: 40, width: 80, height: 60))
    }

    @Test func drawArrowSelectMoveResizeDeleteUndo() {
        let r = Rig()
        r.drag(from: CGPoint(x: 50, y: 50), to: CGPoint(x: 450, y: 300))
        r.session.tool = .arrow
        r.drag(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 200, y: 100))
        #expect(r.session.items.count == 1 && r.session.items[0].kind == .arrow)
        #expect(r.session.items[0].start == CGPoint(x: 200, y: 200) && r.session.items[0].end == CGPoint(x: 400, y: 200))
        r.session.tool = nil
        // mover pelo corpo da seta
        r.drag(from: CGPoint(x: 150, y: 100), to: CGPoint(x: 150, y: 130))
        #expect(r.session.items[0].start == CGPoint(x: 200, y: 260))
        // redimensionar pela ponta
        #expect(r.session.selectedID != nil)
        r.drag(from: CGPoint(x: 200, y: 130), to: CGPoint(x: 260, y: 160))
        #expect(r.session.items[0].end == CGPoint(x: 520, y: 320))
        // um único desfazer por gesto
        r.session.undo(); #expect(r.session.items[0].end == CGPoint(x: 400, y: 260))
        r.session.undo(); #expect(r.session.items[0].start == CGPoint(x: 200, y: 200))
        r.session.undo(); #expect(r.session.items.isEmpty)
        r.session.redo(); r.session.redo(); r.session.redo()
        #expect(r.session.items[0].end == CGPoint(x: 520, y: 320))
        r.session.selectedID = r.session.items[0].id
        r.session.deleteSelected()
        #expect(r.session.items.isEmpty)
    }

    @Test func drawingIsClippedToSelectionAndTinyShapesDiscarded() {
        let r = Rig()
        r.drag(from: CGPoint(x: 50, y: 50), to: CGPoint(x: 150, y: 150))
        r.session.tool = .rectangle
        r.drag(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 400, y: 300)) // sai da seleção
        #expect(r.session.items[0].bounds.maxX == 300 && r.session.items[0].bounds.maxY == 300) // preso à borda da seleção (px)
        r.drag(from: CGPoint(x: 80, y: 80), to: CGPoint(x: 81, y: 80)) // clique minúsculo
        #expect(r.session.items.count == 1)
    }

    @Test func stepsAreNumberedAndNewSelectionKeepsTheToolbarLogicHidden() {
        let r = Rig()
        r.drag(from: CGPoint(x: 50, y: 50), to: CGPoint(x: 450, y: 300))
        r.session.tool = .step
        r.drag(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 100, y: 100))
        r.drag(from: CGPoint(x: 200, y: 100), to: CGPoint(x: 200, y: 100))
        #expect(r.session.items.map(\.number) == [1, 2])
    }

    @Test func keyboardShortcuts() {
        var copied = 0, cancelled = 0
        let d = UserDefaults(suiteName: "clip.rig.\(UUID().uuidString)")!
        let session = EditorSession(base: fakeScreen(width: 400, height: 300), selectionLocked: true, styleStore: AnnotationStyleStore(d))
        let view = CaptureEditorView(session: session, actions: EditorActions(copy: { copied += 1 }, save: {}, saveAs: {}, cancel: { cancelled += 1 }), mode: .fixed, scale: 2)
        func key(_ code: UInt16, _ chars: String = "", _ mods: NSEvent.ModifierFlags = []) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: 0, windowNumber: 0, context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
        }
        view.keyDown(with: key(36, "\r"))            // Enter = copiar
        view.keyDown(with: key(53, "\u{1b}"))       // Esc = cancelar
        #expect(copied == 1 && cancelled == 1)
        session.add(AnnotationItem(kind: .line, start: .zero, end: CGPoint(x: 20, y: 20), style: session.style))
        #expect(view.performKeyEquivalent(with: key(6, "z", .command)))             // ⌘Z
        #expect(session.items.isEmpty)
        #expect(view.performKeyEquivalent(with: key(6, "z", [.command, .shift])))   // ⇧⌘Z
        #expect(session.items.count == 1)
        session.selectedID = session.items[0].id
        view.keyDown(with: key(51, "\u{7f}"))       // ⌫ apaga a selecionada
        #expect(session.items.isEmpty)
    }
}
