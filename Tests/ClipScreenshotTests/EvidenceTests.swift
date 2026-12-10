import Testing
import Foundation
import AppKit
import ClipCore
@testable import ClipScreenshot

/// Gera as imagens de evidência do editor (só quando CLIP_EVIDENCE_DIR está definido):
/// `CLIP_EVIDENCE_DIR=docs/captura-editor swift test --filter EvidenceTests`
@MainActor @Suite("Evidência visual (opcional)") struct EvidenceTests {
    static var dir: URL? { ProcessInfo.processInfo.environment["CLIP_EVIDENCE_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) } }

    @MainActor final class Scene {
        let session: EditorSession
        let view: EditorCanvas
        let toolbar: EditorToolbarView
        let window: NSWindow
        init() {
            let d = UserDefaults(suiteName: "clip.evidence.\(UUID().uuidString)")!
            session = EditorSession(base: fakeScreen(), selectionLocked: false, styleStore: AnnotationStyleStore(d))
            let actions = EditorActions(copy: {}, save: {}, saveAs: {}, cancel: {})
            view = EditorCanvas(session: session, actions: actions, mode: .region, scale: 2)
            toolbar = EditorToolbarView(session: session, actions: actions)
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 750), styleMask: .borderless, backing: .buffered, defer: false)
            let root = FlippedRootView(frame: NSRect(x: 0, y: 0, width: 1200, height: 750))
            view.frame = root.bounds
            root.addSubview(view); root.addSubview(toolbar)
            window.contentView = root
            session.onChange = { [view, toolbar] in view.editor.refresh(); toolbar.refresh() }
        }
        func placeToolbar() {
            guard let s = session.selection else { return }
            let r = CGRect(x: s.minX / 2, y: s.minY / 2, width: s.width / 2, height: s.height / 2)
            let size = toolbar.preferredSize
            toolbar.frame = SelectionGeometry.toolbarFrame(for: r, size: size, within: view.bounds.insetBy(dx: 8, dy: 8))
            toolbar.refresh()
        }
        func png() -> Data? {
            let root = window.contentView!
            root.layoutSubtreeIfNeeded()
            guard let rep = root.bitmapImageRepForCachingDisplay(in: root.bounds) else { return nil }
            root.cacheDisplay(in: root.bounds, to: rep)
            let out = NSImage(size: root.bounds.size)
            out.addRepresentation(rep)
            guard let tiff = out.tiffRepresentation, let r = NSBitmapImageRep(data: tiff) else { return nil }
            return r.representation(using: .png, properties: [:])
        }
    }

    @Test func writeEvidence() throws {
        guard let dir = Self.dir else { return }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let s = Scene()
        // 1) Seleção ajustável: arrasta, depois mexe pelas alças.
        func ev(_ type: NSEvent.EventType, _ p: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: s.view.convert(NSPoint(x: p.x, y: p.y), to: nil), modifierFlags: [], timestamp: 0,
                               windowNumber: s.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        func drag(_ a: CGPoint, _ b: CGPoint) {
            s.view.editor.mouseDown(with: ev(.leftMouseDown, a))
            s.view.editor.mouseDragged(with: ev(.leftMouseDragged, b))
            s.view.editor.mouseUp(with: ev(.leftMouseUp, b))
        }
        drag(CGPoint(x: 160, y: 120), CGPoint(x: 720, y: 520))
        drag(CGPoint(x: 720, y: 520), CGPoint(x: 800, y: 560)) // alça do canto
        s.placeToolbar()
        try #require(s.png()).write(to: dir.appendingPathComponent("01-overlay-selecao-ajustavel.png"))

        // 2) Ferramentas: seta, retângulo, elipse, destaque, desfoque, texto, passos 1-2-3.
        func shape(_ k: AnnotationKind, _ a: CGPoint, _ b: CGPoint, color: RGBAColor? = nil, width: CGFloat? = nil) {
            s.session.tool = k            // trocar de ferramenta solta a seleção; o estilo vale para a próxima forma
            if let color { s.session.setColor(color) }
            if let width { s.session.setLineWidth(width) }
            drag(a, b)
        }
        shape(.blur, CGPoint(x: 245, y: 250), CGPoint(x: 560, y: 286))
        shape(.highlight, CGPoint(x: 232, y: 176), CGPoint(x: 560, y: 224), color: .yellow)
        shape(.rectangle, CGPoint(x: 560, y: 360), CGPoint(x: 760, y: 440), color: .red, width: 4)
        shape(.ellipse, CGPoint(x: 280, y: 340), CGPoint(x: 400, y: 410), color: .blue, width: 4)
        shape(.arrow, CGPoint(x: 620, y: 300), CGPoint(x: 566, y: 358), color: .red, width: 6)
        s.session.tool = .text
        s.session.setColor(.red); s.session.setFontSize(40)
        s.view.editor.mouseDown(with: ev(.leftMouseDown, CGPoint(x: 440, y: 470)))
        // o campo de texto aparece; simula digitação + Enter
        if let f = s.view.editor.subviews.compactMap({ $0 as? NSTextField }).first { f.stringValue = "Aqui!"; f.sendAction(f.action, to: f.target) }
        s.session.tool = .step
        s.session.setColor(.green)
        for p in [CGPoint(x: 252, y: 372), CGPoint(x: 600, y: 336), CGPoint(x: 700, y: 490)] { drag(p, p) }
        s.session.tool = nil
        s.session.selectedID = s.session.items.first { $0.kind == .rectangle }?.id
        s.session.changed()
        s.placeToolbar()
        try #require(s.png()).write(to: dir.appendingPathComponent("02-ferramentas-anotacoes.png"))

        // 3) Seletor de cor do sistema.
        s.toolbar.customColor()
        let panel = NSColorPanel.shared
        panel.setFrameOrigin(NSPoint(x: 100, y: 100))
        panel.contentView?.layoutSubtreeIfNeeded()
        if let cv = panel.contentView?.superview ?? panel.contentView, let rep = cv.bitmapImageRepForCachingDisplay(in: cv.bounds) {
            cv.cacheDisplay(in: cv.bounds, to: rep)
            try #require(rep.representation(using: .png, properties: [:])).write(to: dir.appendingPathComponent("03-seletor-de-cor-sistema.png"))
        }
        s.toolbar.teardown()
    }
}
