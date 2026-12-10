import AppKit
import ClipCore

/// Raiz com origem no topo (mesmas coordenadas do editor) para posicionar a barra.
final class FlippedRootView: NSView { override var isFlipped: Bool { true } }

final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    /// Janela exatamente sobre `frame` (coordenadas GLOBAIS de tela). Não passar `screen:` ao inicializador: com ele o
    /// `contentRect` é relativo à origem daquela tela, e o frame global era somado de novo — em monitores fora da origem
    /// (ex.: x = -1920) a janela caía em x = -3840, sobre outro monitor ou fora de todos.
    static func make(frame: NSRect) -> OverlayWindow {
        let w = OverlayWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.setFrame(frame, display: false)
        return w
    }
}

/// O que o usuário decidiu no overlay.
public enum EditorOutcome {
    case copy(CGImage)
    case save(CGImage)
    case saveAs(CGImage)
    case cancelled
    /// A sessão falhou (ex.: não foi possível gerar a imagem): fecha o overlay e avisa.
    case failed(String)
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
    private var localKeyMonitor: Any?
    private var activationObservers: [NSObjectProtocol] = []
    private let globalKeys = OverlayGlobalKeys()

    public init() {}
    public var isActive: Bool { !panels.isEmpty }

    public func present(_ frozen: [FrozenScreen], finish: @escaping (EditorOutcome) -> Void) {
        guard !isActive else { return }
        self.finish = finish
        for f in frozen { addPanel(image: f.image, frame: f.screen.frame, scale: f.scale) }
        previousPolicy = NSApp.activationPolicy()
        Self.activateApp()
        installKeyRouting()
        for p in panels { p.window.orderFrontRegardless() }
        if let key = panels.first(where: { $0.window.screen == NSScreen.main || $0.window.frame.contains(NSEvent.mouseLocation) }) ?? panels.first {
            key.window.makeKeyAndOrderFront(nil)
            key.window.makeFirstResponder(key.view.editor)
        }
    }

    private func addPanel(image: CGImage, frame: NSRect, scale: CGFloat) {
        let session = EditorSession(base: image, selectionLocked: false)
        let actions = EditorActions(
            copy: { [weak self] in self?.complete(session) { .copy($0) } },
            save: { [weak self] in self?.complete(session) { .save($0) } },
            saveAs: { [weak self] in self?.complete(session) { .saveAs($0) } },
            cancel: { [weak self] in self?.close(.cancelled) })
        let w = OverlayWindow.make(frame: frame)
        w.level = .screenSaver
        w.isOpaque = true
        w.hasShadow = false
        w.backgroundColor = .black
        w.isReleasedWhenClosed = false
        w.acceptsMouseMovedEvents = true
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        let view = EditorCanvas(session: session, actions: actions, mode: .region, scale: scale)
        view.frame = NSRect(origin: .zero, size: frame.size)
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

    /// Só para testes: um painel sintético, sem teclado global nem política de ativação.
    func testOpen(width: Int, height: Int) {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        addPanel(image: ctx.makeImage()!, frame: NSRect(x: 0, y: 0, width: width, height: height), scale: 1)
    }
    var testFinish: ((EditorOutcome) -> Void)? { get { finish } set { finish = newValue } }

    /// App de barra de menus (accessory) disparado por atalho global não vira ativo sozinho: sem isso não há janela-chave
    /// e Esc/Enter/⌘Z/texto não chegam. Tenta ativar; se o sistema recusar, vira app “regular” só enquanto o overlay existe.
    /// No macOS 14+ a ativação é cooperativa: um app `accessory` acionado por atalho global é recusado e o overlay ficava
    /// sem janela-chave (sem teclado, e o 1º clique era engolido). Virar `.regular` enquanto o overlay existe faz o
    /// sistema aceitar; `close` restaura a política anterior.
    static func activateApp() {
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        NSApp.activate()
        if !NSApp.isActive { NSApp.activate(ignoringOtherApps: true) }
    }

    // MARK: Teclado (só enquanto o overlay existe)

    private func installKeyRouting() {
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, self.isActive else { return e }
            let editing = (e.window?.firstResponder is NSText)
            guard let action = OverlayKeyRouting.action(keyCode: e.keyCode, modifiers: e.modifierFlags, isEditingText: editing) else { return e }
            self.perform(action)
            return nil
        }
        globalKeys.install { [weak self] in self?.perform($0) }
        globalKeys.setEnabled(!NSApp.isActive)
        let nc = NotificationCenter.default
        activationObservers = [
            nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.globalKeys.setEnabled(false) }
            },
            nc.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if self?.isActive == true { self?.globalKeys.setEnabled(true) } }
            },
        ]
    }

    private func removeKeyRouting() {
        if let m = localKeyMonitor { NSEvent.removeMonitor(m); localKeyMonitor = nil }
        activationObservers.forEach(NotificationCenter.default.removeObserver)
        activationObservers.removeAll()
        globalKeys.teardown()
    }

    /// Mesmo caminho do botão Copiar / do Esc da barra.
    func perform(_ action: OverlayKeyAction) {
        guard isActive else { return }
        switch action {
        case .cancel: close(.cancelled)
        case .copy:
            if let p = panels.first(where: { $0.session.selection != nil }) { complete(p.session) { .copy($0) } } else { NSSound.beep() }
        }
    }

    /// Para o item “Cancelar captura” do menu da barra e para o app: fecha sempre, mesmo sem teclado/ativação.
    public func cancel() { close(.cancelled) }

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
        guard let img = session.renderSelection() else { close(.failed("Não foi possível gerar a imagem da área selecionada.")); return }
        close(make(img))
    }

    func close(_ outcome: EditorOutcome) {
        removeKeyRouting()
        if let policy = previousPolicy { NSApp.setActivationPolicy(policy); previousPolicy = nil }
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
