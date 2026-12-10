import AppKit
import ClipCore

/// Raiz com origem no topo (mesmas coordenadas do editor) para posicionar a barra.
final class FlippedRootView: NSView { override var isFlipped: Bool { true } }

final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// O que o usuário decidiu no overlay.
public enum EditorOutcome {
    case copy(CGImage)
    case save(CGImage)
    case saveAs(CGImage)
    case cancelled
}

/// Overlay de captura de área: uma janela em tela cheia por monitor, com a imagem congelada. O usuário arrasta a seleção,
/// ajusta (mover/alças), anota com a barra de ferramentas e escolhe copiar/salvar. Tudo é criado ao acionar e destruído ao fechar.
@MainActor
public final class CaptureOverlayController {
    private struct Panel {
        let window: OverlayWindow
        let view: EditorCanvas
        let toolbar: EditorToolbarView
        let session: EditorSession
    }
    private var panels: [Panel] = []
    private var finish: ((EditorOutcome) -> Void)?
    private var previousPolicy: NSApplication.ActivationPolicy?

    public init() {}
    public var isActive: Bool { !panels.isEmpty }

    public func present(_ frozen: [FrozenScreen], finish: @escaping (EditorOutcome) -> Void) {
        guard !isActive else { return }
        self.finish = finish
        for f in frozen {
            let session = EditorSession(base: f.image, selectionLocked: false)
            let actions = EditorActions(
                copy: { [weak self] in self?.complete(session) { .copy($0) } },
                save: { [weak self] in self?.complete(session) { .save($0) } },
                saveAs: { [weak self] in self?.complete(session) { .saveAs($0) } },
                cancel: { [weak self] in self?.close(.cancelled) })
            let w = OverlayWindow(contentRect: f.screen.frame, styleMask: .borderless, backing: .buffered, defer: false, screen: f.screen)
            w.level = .screenSaver
            w.isOpaque = true
            w.hasShadow = false
            w.backgroundColor = .black
            w.isReleasedWhenClosed = false
            w.acceptsMouseMovedEvents = true
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
            let view = EditorCanvas(session: session, actions: actions, mode: .region, scale: f.scale)
            view.frame = NSRect(origin: .zero, size: f.screen.frame.size)
            view.autoresizingMask = [.width, .height]
            let toolbar = EditorToolbarView(session: session, actions: actions)
            toolbar.isHidden = true
            let root = FlippedRootView(frame: view.frame)
            root.addSubview(view)
            root.addSubview(toolbar)
            w.contentView = root
            toolbar.setFrameSize(toolbar.preferredSize)
            session.onChange = { [weak view, weak toolbar] in view?.editor.refresh(); toolbar?.refresh() }
            view.editor.onSelectionStarted = { [weak self, weak session] in self?.clearOthers(except: session) }
            view.editor.onSelectionSettled = { [weak view, weak toolbar] rect, dragging in
                guard let view, let toolbar else { return }
                if dragging || rect == nil { toolbar.isHidden = true; return }
                Self.placeToolbar(toolbar, in: view, selection: rect!)
            }
            panels.append(Panel(window: w, view: view, toolbar: toolbar, session: session))
        }
        Self.activateApp()
        for p in panels { p.window.orderFrontRegardless() }
        if let key = panels.first(where: { $0.window.screen == NSScreen.main || $0.window.frame.contains(NSEvent.mouseLocation) }) ?? panels.first {
            key.window.makeKeyAndOrderFront(nil)
            key.window.makeFirstResponder(key.view.editor)
        }
    }

    /// App de barra de menus (accessory) disparado por atalho global não vira ativo sozinho: sem isso não há janela-chave
    /// e Esc/Enter/⌘Z/texto não chegam. Tenta ativar; se o sistema recusar, vira app “regular” só enquanto o overlay existe.
    static func activateApp() {
        NSApp.activate()
        if !NSApp.isActive { NSApp.activate(ignoringOtherApps: true) }
    }

    private static func placeToolbar(_ toolbar: EditorToolbarView, in view: EditorCanvas, selection: CGRect) {
        let s = CGRect(x: selection.minX / view.scale, y: selection.minY / view.scale, width: selection.width / view.scale, height: selection.height / view.scale)
        let size = toolbar.preferredSize
        toolbar.frame = SelectionGeometry.toolbarFrame(for: s, size: size, within: view.bounds.insetBy(dx: 8, dy: 8))
        toolbar.refresh()
        toolbar.isHidden = false
    }

    /// Outra tela começou uma seleção: limpa as demais (só uma região por vez).
    private func clearOthers(except s: EditorSession?) {
        for p in panels where p.session !== s {
            p.session.selection = nil
            p.toolbar.isHidden = true
            p.view.editor.refresh()
        }
    }

    private func complete(_ session: EditorSession, _ make: (CGImage) -> EditorOutcome) {
        guard let sel = session.selection, sel.width >= 1, sel.height >= 1 else { NSSound.beep(); return }
        guard let img = session.renderSelection() else { close(.cancelled); return }
        close(make(img))
    }

    func close(_ outcome: EditorOutcome) {
        let done = finish
        finish = nil
        for p in panels {
            p.toolbar.teardown()
            p.session.onChange = nil
            p.view.editor.onSelectionSettled = nil
            p.view.editor.onSelectionStarted = nil
            p.window.contentView = nil
            p.window.orderOut(nil)
        }
        panels.removeAll()
        done?(outcome)
    }

    /// Para testes/ferramenta de desenvolvimento: sessões vivas.
    var sessions: [EditorSession] { panels.map(\.session) }
    var windows: [NSWindow] { panels.map(\.window) }
}
