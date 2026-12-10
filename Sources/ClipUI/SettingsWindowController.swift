import AppKit
import ServiceManagement
import ClipCore
import ClipCapture

final class FlippedView: NSView { override var isFlipped: Bool { true } }

/// Ajustes mínimos (AppKit puro, sem SwiftUI): atalho, captura por tipo, privacidade, apps ignorados,
/// abrir no login, pausar e Erase History. Janela criada ao abrir e liberada ao fechar.
@MainActor
public final class SettingsWindowController: NSObject, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    public struct Hooks {
        public var settingsChanged: () -> Void
        /// Tenta registrar o novo atalho; `false` = recusado (combinação já tomada) e o anterior é mantido.
        public var applyShortcut: (KeyShortcut) -> Bool
        public var isPaused: () -> Bool
        public var setPaused: (Bool) -> Void
        public var eraseHistory: () -> Void
        public var itemCount: () -> Int
        /// Troca o atalho de um modo de captura de tela; `false` = recusado. `nil` = seção oculta.
        public var applyCaptureShortcut: ((CaptureMode, KeyShortcut) -> Bool)?
        public init(settingsChanged: @escaping () -> Void, applyShortcut: @escaping (KeyShortcut) -> Bool,
                    isPaused: @escaping () -> Bool, setPaused: @escaping (Bool) -> Void,
                    eraseHistory: @escaping () -> Void, itemCount: @escaping () -> Int) {
            self.settingsChanged = settingsChanged; self.applyShortcut = applyShortcut
            self.isPaused = isPaused; self.setPaused = setPaused
            self.eraseHistory = eraseHistory; self.itemCount = itemCount
        }
    }

    private let store = SettingsStore()
    private let hooks: Hooks
    private var window: NSWindow?
    private let shortcutButton = NSButton()
    private var recorder: Any?
    private let table = NSTableView()
    private var apps: [(id: String, isDefault: Bool)] = []
    private let countLabel = NSTextField(labelWithString: "")
    private var kindChecks: [NSButton] = []
    private var captureSection: CaptureSettingsSection?

    public init(hooks: Hooks) { self.hooks = hooks }

    public func show() {
        if let w = window { NSApp.activate(); w.makeKeyAndOrderFront(nil); return }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 640),
                         styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        w.title = "Ajustes do Clip"
        w.isReleasedWhenClosed = false
        w.delegate = self
        w.contentView = buildContent()
        w.contentMinSize = NSSize(width: 540, height: 320)
        // Cabe em telas baixas (13" com Dock): o resto rola.
        w.setContentSize(NSSize(width: 540, height: min(640, max(320, (NSScreen.main?.visibleFrame.height ?? 700) - 80))))
        w.center()
        window = w
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
    }

    public func windowWillClose(_ notification: Notification) {
        stopRecording()
        captureSection?.stop()
        captureSection = nil
        window?.contentView = nil
        window = nil
        kindChecks = []
    }

    // MARK: Conteúdo

    private func label(_ text: String, bold: Bool = false, secondary: Bool = false) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: text)
        l.font = bold ? .boldSystemFont(ofSize: 13) : .systemFont(ofSize: secondary ? 11 : 13)
        if secondary { l.textColor = .secondaryLabelColor }
        return l
    }

    private func check(_ title: String, on: Bool, action: Selector) -> NSButton {
        let b = NSButton(checkboxWithTitle: title, target: self, action: action)
        b.state = on ? .on : .off
        return b
    }

    func buildContent() -> NSView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)

        // Atalho
        stack.addArrangedSubview(label("Atalho para abrir o painel", bold: true))
        shortcutButton.bezelStyle = .rounded
        shortcutButton.title = store.shortcut.displayString
        shortcutButton.target = self
        shortcutButton.action = #selector(recordShortcut)
        shortcutButton.setAccessibilityLabel("Atalho global. Clique para gravar um novo atalho.")
        let reset = NSButton(title: "Restaurar ⇧⌘V", target: self, action: #selector(resetShortcut))
        let row = NSStackView(views: [shortcutButton, reset])
        row.spacing = 8
        stack.addArrangedSubview(row)
        stack.addArrangedSubview(label("Clique no botão e pressione a nova combinação (precisa de ⌘, ⌃ ou ⌥). Esc cancela.", secondary: true))

        // Captura de tela (atalhos por modo)
        if let applyCapture = hooks.applyCaptureShortcut {
            let section = CaptureSettingsSection(panelShortcut: { [store] in store.shortcut }, apply: applyCapture)
            captureSection = section
            stack.addArrangedSubview(separator())
            section.build().forEach { stack.addArrangedSubview($0) }
        }

        // Geral
        stack.addArrangedSubview(separator())
        stack.addArrangedSubview(label("Geral", bold: true))
        let login = check("Abrir o Clip ao iniciar a sessão", on: SMAppService.mainApp.status == .enabled, action: #selector(toggleLogin(_:)))
        stack.addArrangedSubview(login)
        stack.addArrangedSubview(check("Pausar a captura", on: hooks.isPaused(), action: #selector(togglePause(_:))))

        // Captura
        stack.addArrangedSubview(separator())
        stack.addArrangedSubview(label("O que o Clip guarda", bold: true))
        stack.addArrangedSubview(check("Captura universal (chave mestra)", on: store.captureUniversal, action: #selector(toggleMaster(_:))))
        kindChecks = []
        for (i, g) in SettingsStore.kindGroups.enumerated() {
            let c = check(g.title, on: store.isKindGroupEnabled(g.kinds), action: #selector(toggleKind(_:)))
            c.tag = i
            c.identifier = NSUserInterfaceItemIdentifier("kind")
            kindChecks.append(c)
            let wrap = NSStackView(views: [c])
            wrap.edgeInsets = NSEdgeInsets(top: 0, left: 18, bottom: 0, right: 0)
            stack.addArrangedSubview(wrap)
        }
        let sizeRow = NSStackView()
        sizeRow.spacing = 8
        sizeRow.addArrangedSubview(label("Tamanho máximo por item:"))
        let pop = NSPopUpButton()
        for mb in SettingsStore.maxItemChoicesMB { pop.addItem(withTitle: "\(mb) MB") }
        if !SettingsStore.maxItemChoicesMB.contains(store.maxItemMB) { pop.addItem(withTitle: "\(store.maxItemMB) MB") }
        pop.selectItem(withTitle: "\(store.maxItemMB) MB")
        pop.target = self
        pop.action = #selector(changeMaxSize(_:))
        sizeRow.addArrangedSubview(pop)
        stack.addArrangedSubview(sizeRow)
        stack.addArrangedSubview(label("Itens maiores que o limite são guardados parcialmente (ou só metadados) e marcados como “parcial”.", secondary: true))

        // Privacidade
        stack.addArrangedSubview(separator())
        stack.addArrangedSubview(label("Privacidade", bold: true))
        stack.addArrangedSubview(check("Ignorar conteúdo confidencial (senhas de gerenciadores)", on: store.ignoreConcealed, action: #selector(toggleConcealed(_:))))
        stack.addArrangedSubview(check("Ignorar conteúdo transitório / gerado automaticamente", on: store.ignoreTransient, action: #selector(toggleTransient(_:))))
        stack.addArrangedSubview(label("Apps ignorados (nada copiado neles é guardado):"))
        reloadApps()
        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("app"))
        col.width = 440
        table.addTableColumn(col)
        table.headerView = nil
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 20
        table.setAccessibilityLabel("Apps ignorados")
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.heightAnchor.constraint(equalToConstant: 110).isActive = true
        scroll.widthAnchor.constraint(equalToConstant: 470).isActive = true
        stack.addArrangedSubview(scroll)
        let add = NSButton(title: "Adicionar app…", target: self, action: #selector(addApp(_:)))
        let remove = NSButton(title: "Remover selecionado", target: self, action: #selector(removeApp))
        let appRow = NSStackView(views: [add, remove])
        appRow.spacing = 8
        stack.addArrangedSubview(appRow)

        // Dados
        stack.addArrangedSubview(separator())
        stack.addArrangedSubview(label("Dados", bold: true))
        countLabel.stringValue = countText()
        stack.addArrangedSubview(countLabel)
        let erase = NSButton(title: "Apagar histórico…", target: self, action: #selector(eraseHistory))
        erase.hasDestructiveAction = true
        stack.addArrangedSubview(erase)

        // Tudo dentro de uma área rolável: documentView "flipped" (origem no topo) com a altura do stack.
        let doc = FlippedView()
        doc.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        doc.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: doc.leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: doc.trailingAnchor),
            stack.topAnchor.constraint(equalTo: doc.topAnchor),
            stack.bottomAnchor.constraint(equalTo: doc.bottomAnchor),
        ])
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.documentView = doc
        let clip = scrollView.contentView
        NSLayoutConstraint.activate([
            doc.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
            doc.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            doc.topAnchor.constraint(equalTo: clip.topAnchor),
        ])
        scrollView.setAccessibilityLabel("Ajustes")
        return scrollView
    }

    private func separator() -> NSView {
        let b = NSBox()
        b.boxType = .separator
        b.translatesAutoresizingMaskIntoConstraints = false
        b.widthAnchor.constraint(equalToConstant: 470).isActive = true
        return b
    }

    private func countText() -> String {
        let n = hooks.itemCount()
        return n == 1 ? "1 item no histórico." : "\(n) itens no histórico."
    }

    // MARK: Atalho

    @objc private func recordShortcut() {
        if recorder != nil { stopRecording(); return }
        shortcutButton.title = "Pressione a combinação…"
        recorder = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            nonisolated(unsafe) let ev = event
            let consumed = MainActor.assumeIsolated { self?.captureShortcut(ev) ?? false }
            return consumed ? nil : event
        }
    }

    private func captureShortcut(_ e: NSEvent) -> Bool {
        if e.keyCode == 53 { stopRecording(); return true } // Esc cancela
        var mods: UInt32 = 0
        let f = e.modifierFlags
        if f.contains(.command) { mods |= KeyShortcut.cmdKey }
        if f.contains(.shift) { mods |= KeyShortcut.shiftKey }
        if f.contains(.option) { mods |= KeyShortcut.optionKey }
        if f.contains(.control) { mods |= KeyShortcut.controlKey }
        let candidate = KeyShortcut(keyCode: UInt32(e.keyCode), modifiers: mods)
        guard candidate.isValid else { NSSound.beep(); return true }
        stopRecording()
        if hooks.applyShortcut(candidate) {
            store.shortcut = candidate
        } else {
            let a = NSAlert()
            a.messageText = "Esse atalho não está disponível"
            a.informativeText = "Outro app ou o sistema já usa \(candidate.displayString). Escolha outra combinação."
            a.runModal()
        }
        shortcutButton.title = store.shortcut.displayString
        return true
    }

    private func stopRecording() {
        if let r = recorder { NSEvent.removeMonitor(r) }
        recorder = nil
        shortcutButton.title = store.shortcut.displayString
    }

    @objc private func resetShortcut() {
        stopRecording()
        if hooks.applyShortcut(.default) { store.shortcut = .default }
        shortcutButton.title = store.shortcut.displayString
    }

    // MARK: Interruptores

    @objc private func toggleLogin(_ s: NSButton) {
        do {
            if s.state == .on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            s.state = s.state == .on ? .off : .on
            let a = NSAlert()
            a.messageText = "Não foi possível alterar “Abrir ao iniciar a sessão”"
            a.informativeText = "\(error.localizedDescription)\nInstale o app em ~/Applications ou /Applications (Scripts/build-app.sh) e tente de novo. Também dá para ativar em Ajustes do Sistema › Geral › Itens de Início."
            a.runModal()
        }
    }
    @objc private func togglePause(_ s: NSButton) { hooks.setPaused(s.state == .on) }
    @objc private func toggleMaster(_ s: NSButton) { store.captureUniversal = s.state == .on; hooks.settingsChanged() }
    @objc private func toggleKind(_ s: NSButton) {
        store.setKindGroup(SettingsStore.kindGroups[s.tag].kinds, enabled: s.state == .on)
        hooks.settingsChanged()
    }
    @objc private func toggleConcealed(_ s: NSButton) { store.ignoreConcealed = s.state == .on; hooks.settingsChanged() }
    @objc private func toggleTransient(_ s: NSButton) { store.ignoreTransient = s.state == .on; hooks.settingsChanged() }
    @objc private func changeMaxSize(_ s: NSPopUpButton) {
        if let mb = Int(s.titleOfSelectedItem?.split(separator: " ").first ?? "") { store.maxItemMB = mb; hooks.settingsChanged() }
    }

    // MARK: Apps ignorados

    private func reloadApps() {
        let defaults = PrivacyFilter.defaultExcludedApps.sorted().map { (id: $0, isDefault: true) }
        let extra = store.extraExcludedApps.map { (id: $0, isDefault: false) }
        apps = extra + defaults
        table.reloadData()
    }

    public func numberOfRows(in tableView: NSTableView) -> Int { apps.count }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let a = apps[row]
        let t = NSTextField(labelWithString: a.isDefault ? "\(a.id)   (padrão)" : a.id)
        t.font = .systemFont(ofSize: 12)
        t.textColor = a.isDefault ? .secondaryLabelColor : .labelColor
        return t
    }

    @objc private func addApp(_ sender: NSButton) {
        let menu = NSMenu()
        let running = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil && $0 != NSRunningApplication.current }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
        for app in running {
            let item = NSMenuItem(title: app.localizedName ?? app.bundleIdentifier!, action: #selector(addRunningApp(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = app.bundleIdentifier
            if let icon = app.icon { icon.size = NSSize(width: 16, height: 16); item.image = icon }
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let choose = NSMenuItem(title: "Escolher um .app…", action: #selector(chooseApp), keyEquivalent: "")
        choose.target = self
        menu.addItem(choose)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height), in: sender)
    }

    @objc private func addRunningApp(_ s: NSMenuItem) {
        guard let id = s.representedObject as? String else { return }
        addExcluded(id)
    }

    @objc private func chooseApp() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.applicationBundle]
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        p.allowsMultipleSelection = false
        if p.runModal() == .OK, let url = p.url, let id = Bundle(url: url)?.bundleIdentifier { addExcluded(id) }
    }

    private func addExcluded(_ id: String) {
        store.extraExcludedApps = store.extraExcludedApps + [id]
        reloadApps()
        hooks.settingsChanged()
    }

    @objc private func removeApp() {
        let row = table.selectedRow
        guard apps.indices.contains(row), !apps[row].isDefault else { NSSound.beep(); return }
        store.extraExcludedApps = store.extraExcludedApps.filter { $0 != apps[row].id }
        reloadApps()
        hooks.settingsChanged()
    }

    // MARK: Erase History

    @objc private func eraseHistory() {
        let alert = NSAlert()
        alert.messageText = "Apagar todo o histórico?"
        alert.informativeText = "Remove \(hooks.itemCount()) itens, seus arquivos em disco e os itens fixados. Os pinboards (vazios) permanecem. Não dá para desfazer."
        alert.alertStyle = .critical
        alert.addButton(withTitle: "Apagar tudo")
        alert.addButton(withTitle: "Cancelar")
        alert.buttons[0].hasDestructiveAction = true
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        hooks.eraseHistory()
        countLabel.stringValue = countText()
    }
}
