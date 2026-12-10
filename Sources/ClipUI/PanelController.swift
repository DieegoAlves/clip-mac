import AppKit
import os
import ClipCore
import ClipStorage
import ClipPaste

/// Orquestra o painel: abrir sem ativar o app, teclado, clique fora, colar e liberar tudo ao fechar.
/// Com o painel oculto não existe hosting/collection view, monitor de evento, observer nem timer de UI
/// (plano 3.14.2): só o `NSPanel` vazio e o `PanelModel` sem itens permanecem.
@MainActor
public final class PanelController: NSObject, PanelContentDelegate {
    private let repository: ClipRepository
    private let loader: ThumbnailLoader
    private let pasteService: PasteService
    public let model: PanelModel
    private let panel = ClipPanel()
    private var content: PanelContentView?
    private var previousApp: NSRunningApplication?

    private var keyMonitor: Any?
    private var mouseMonitor: Any?
    private var appObserver: NSObjectProtocol?
    private var memoryPressure: DispatchSourceMemoryPressure?
    private var accessibilityGuideShown = false
    private let accessibilityWatcher = AccessibilityWatcher()
    private let signposter = OSSignposter(subsystem: "app.clip.mac", category: "panel")

    /// Tempo (s) de ⇧⌘V → primeiro frame útil desenhado; usado pelo benchmark e por `--bench`.
    public var onOpenMeasured: ((TimeInterval) -> Void)?
    public var onClosed: (() -> Void)?
    /// Ações extras do menu de contexto por item (capturas: OCR/anotar). Fornecidas pelo app; `nil` = nenhuma.
    public var itemActions: ((ClipItem) -> [PanelItemAction])?

    public init(repository: ClipRepository, thumbs: ThumbnailStore, pasteService: PasteService) {
        self.repository = repository
        self.loader = ThumbnailLoader(repository: repository, disk: thumbs)
        self.pasteService = pasteService
        self.model = PanelModel(repository: repository)
        super.init()
        // Fonte de pressão de memória: dormente (custo zero) até o sistema sinalizar.
        let src = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        src.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.loader.releaseMemory(); AppIcons.clear() }
        }
        src.resume()
        memoryPressure = src
    }

    public var isVisible: Bool { content != nil && panel.isVisible }

    public func toggle() { isVisible ? hide() : show() }

    // MARK: Abrir

    public func show() {
        guard !isVisible else { return }
        let t0 = CFAbsoluteTimeGetCurrent()
        let sp = signposter.beginInterval("open")

        let me = NSRunningApplication.current
        if let front = NSWorkspace.shared.frontmostApplication, front != me { previousApp = front }

        model.open() // 1ª página síncrona: o primeiro frame já tem cards
        let view = PanelContentView(model: model, loader: loader)
        view.delegate = self
        content = view

        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main ?? NSScreen.screens[0]
        let vf = screen.visibleFrame
        let target = NSRect(x: vf.minX, y: vf.minY, width: vf.width, height: PanelContentView.panelHeight)
        panel.contentView = view
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.setFrame(reduce ? target : target.offsetBy(dx: 0, dy: -20), display: false)
        panel.orderFrontRegardless()
        panel.makeKey()
        view.focusSearch()
        view.layoutSubtreeIfNeeded()
        panel.displayIfNeeded()
        if !reduce {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrame(target, display: true)
            }
        }
        installMonitors()
        let dt = CFAbsoluteTimeGetCurrent() - t0
        signposter.endInterval("open", sp)
        onOpenMeasured?(dt)
    }

    // MARK: Fechar

    public func hide() {
        guard content != nil else { return }
        removeMonitors()
        panel.orderOut(nil)
        panel.contentView = nil // hosting/collection view liberados; só o NSPanel vazio fica "quente"
        content = nil
        model.release()
        loader.releaseMemory()
        onClosed?()
    }

    // MARK: Monitores (só com o painel visível)

    private func installMonitors() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            nonisolated(unsafe) let ev = event // o monitor local roda na main; NSEvent não é Sendable
            let consumed = MainActor.assumeIsolated { self.handleKey(ev) }
            return consumed ? nil : event
        }
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.panel.frame.contains(NSEvent.mouseLocation) else { return }
                self.hide()
            }
        }
        appObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let self, app != NSRunningApplication.current else { return }
                self.hide() // trocou de app (⌘Tab, clique em outra janela): fecha
            }
        }
    }

    private func removeMonitors() {
        if let k = keyMonitor { NSEvent.removeMonitor(k) }
        if let m = mouseMonitor { NSEvent.removeMonitor(m) }
        if let o = appObserver { NSWorkspace.shared.notificationCenter.removeObserver(o) }
        keyMonitor = nil; mouseMonitor = nil; appObserver = nil
    }

    // MARK: Teclado

    /// `true` = evento consumido (não segue para o campo de busca).
    private func handleKey(_ e: NSEvent) -> Bool {
        guard let content, e.window === panel else { return false }
        let cmd = e.modifierFlags.contains(.command)
        let shift = e.modifierFlags.contains(.shift)
        let ctrlOpt = !e.modifierFlags.intersection([.control, .option]).isEmpty
        if content.searchHasMarkedText { return false } // composição de acento/IME: não interceptar
        switch e.keyCode {
        case 53: hide(); return true                                   // Esc
        case 123, 124:                                                  // ← →
            let d = e.keyCode == 123 ? -1 : 1
            if cmd { model.cyclePinboard(by: d) } else { model.moveSelection(by: d) }
            return true
        case 36, 76:                                                    // Return / Enter
            if let item = model.selectedItem { paste(item, mode: shift ? .plainText : .original) }
            return true
        case 51, 117:                                                   // ⌫ / ⌦
            if cmd || content.searchIsEmpty { model.deleteSelected(); return true }
            return false
        case 6 where cmd && !shift && !ctrlOpt:                         // ⌘Z
            return model.undoDelete()
        case 3 where cmd:                                               // ⌘F
            content.focusSearch(selectAll: true)
            return true
        default:
            if !cmd, panel.firstResponder !== content.searchField.currentEditor() { content.focusSearch() }
            return false
        }
    }

    // MARK: Colar

    private func paste(_ item: ClipItem, mode: PasteMode) {
        Task { @MainActor in
            let previous = previousApp
            let result = await pasteService.paste(itemID: item.id, mode: mode) { [weak self] in
                self?.hide()
                // O painel é não-ativante, então o app anterior deveria seguir ativo; garantia extra.
                if let previous, NSWorkspace.shared.frontmostApplication != previous { previous.activate() }
            }
            switch result {
            case .pasted: break
            case .copiedNeedsAccessibility: guideAccessibility()
            case .itemMissing: Toast.show("Esse item não está mais disponível.")
            }
        }
    }

    /// Sem Acessibilidade: o item já está copiado. 1ª vez por execução: aviso guiado com atalho para a permissão;
    /// depois: só um aviso rápido (não incomoda a cada colagem).
    private func guideAccessibility() {
        guard !accessibilityGuideShown else {
            Toast.show("Copiado — aperte ⌘V. (Sem permissão de Acessibilidade o Clip não cola sozinho.)")
            return
        }
        accessibilityGuideShown = true
        let alert = NSAlert()
        alert.messageText = "Copiado — aperte ⌘V para colar"
        alert.informativeText = "Para o Clip colar sozinho no app da frente, conceda a permissão de Acessibilidade: Ajustes do Sistema › Privacidade e Segurança › Acessibilidade › ative “Clip”. Depois de ativar, não precisa reiniciar o app."
        alert.addButton(withTitle: "Conceder permissão…")
        alert.addButton(withTitle: "Agora não")
        let previous = previousApp
        NSApp.activate()
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            AccessibilityPermission.requestPrompt()
            AccessibilityPermission.openSettings()
            accessibilityWatcher.waitForGrant { Toast.show("Acessibilidade concedida — o Clip já pode colar sozinho.") }
        } else {
            previous?.activate()
        }
    }

    // MARK: PanelContentDelegate

    func panelPaste(_ item: ClipItem, mode: PasteMode) { paste(item, mode: mode) }
    func panelItemActions(for item: ClipItem) -> [PanelItemAction] { itemActions?(item) ?? [] }

    func panelNewPinboard(for item: ClipItem?) {
        createPinboardFlow(pinning: item)
    }

    func panelDeletePinboard(_ board: Pinboard) {
        hide()
        let alert = NSAlert()
        alert.messageText = "Apagar o pinboard “\(board.name)”?"
        alert.informativeText = "Os itens continuam no histórico; só deixam de estar fixados nesse pinboard."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Apagar")
        alert.addButton(withTitle: "Cancelar")
        let previous = previousApp
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn { try? repository.deletePinboard(id: board.id) }
        previous?.activate()
    }

    /// Pede o nome num diálogo (o painel fecha, o app ativa por causa do diálogo e devolve o foco depois).
    public func createPinboardFlow(pinning item: ClipItem?) {
        let wasOpen = isVisible
        if wasOpen { hide() }
        let alert = NSAlert()
        alert.messageText = "Novo pinboard"
        alert.informativeText = "Dê um nome (ex.: Trabalho, Senhas de teste, Textos prontos)."
        alert.addButton(withTitle: "Criar")
        alert.addButton(withTitle: "Cancelar")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = "Nome do pinboard"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        let previous = previousApp
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn,
           let board = try? repository.createPinboard(name: field.stringValue), let item {
            try? repository.pin(item: item.id, to: board.id)
        }
        previous?.activate()
    }
}
