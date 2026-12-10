import AppKit
import ClipCore
import ClipStorage
import ClipCapture
import ClipPaste
import ClipScreenshot
import ClipUI

/// App de menu bar (agente, sem Dock): captura em segundo plano + painel (⇧⌘V) + ajustes.
/// Só abre o banco e registra hotkey/timer no lançamento; manutenção pesada fica 30 s depois, em `.background`.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var repository: ClipRepository!
    private var thumbs: ThumbnailStore!
    private var pipeline: CapturePipeline!
    private var monitor: ClipboardMonitor!
    private var panel: PanelController!
    private var settingsWindow: SettingsWindowController!
    private var captureController: CaptureController!
    private let hotKey = HotKeyManager()
    private let store = SettingsStore()
    private var signalSources: [DispatchSourceSignal] = []
    private let countItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let pauseItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let openItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let cancelCaptureItem = NSMenuItem(title: "Cancelar captura", action: nil, keyEquivalent: "")
    private let accessWarnItem = NSMenuItem(title: "⚠︎ Clip não consegue ler a área de transferência — abrir Ajustes", action: nil, keyEquivalent: "")
    private var captureItems: [NSMenuItem] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Instância única: uma segunda cópia só abriria o mesmo banco em paralelo.
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 {
            NSApp.terminate(nil)
            return
        }
        let paths = StoragePaths.default()
        do {
            repository = try ClipRepository(paths: paths)
        } catch {
            let alert = NSAlert()
            alert.messageText = "Clip não conseguiu abrir o histórico"
            alert.informativeText = "\(error)"
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        thumbs = ThumbnailStore(root: paths.thumbs)
        pipeline = CapturePipeline(repository: repository, settings: store.pipelineSettings())
        monitor = ClipboardMonitor(pipeline: pipeline)

        let paste = PasteService(repository: repository, markOwnWrite: { [weak monitor] cc in monitor?.markOwnWrite(changeCount: cc) })
        panel = PanelController(repository: repository, thumbs: thumbs, pasteService: paste)
        captureController = CaptureController(
            repository: repository, markOwnWrite: { [weak monitor] cc in monitor?.markOwnWrite(changeCount: cc) },
            message: { Toast.show($0, duration: 4) })
        captureController.setMaxItemBytes(Int64(store.maxItemMB) * 1024 * 1024)
        panel.itemActions = { [weak self] item in
            (self?.captureController.actions(for: item) ?? []).map { a in PanelItemAction(title: a.title, run: a.run) }
        }
        var settingsHooks = SettingsWindowController.Hooks(
            settingsChanged: { [weak self] in self?.applySettings() },
            applyShortcut: { [weak self] sc in self?.registerHotKey(sc) ?? false },
            isPaused: { [weak self] in self?.monitor.isPaused ?? false },
            setPaused: { [weak self] p in self?.setPaused(p) },
            eraseHistory: { [weak self] in self?.eraseHistory() },
            itemCount: { [weak self] in (try? self?.repository.count()) ?? 0 }
        )
        settingsHooks.applyCaptureShortcut = { [weak self] mode, sc in self?.captureController.apply(sc, for: mode) ?? false }
        settingsWindow = SettingsWindowController(hooks: settingsHooks)

        monitor.onAccessChange = { [weak self] _ in DispatchQueue.main.async { MainActor.assumeIsolated { self?.refreshState() } } }
        buildStatusItem()
        monitor.start()
        if !registerHotKey(store.shortcut) {
            Toast.show("O atalho \(store.shortcut.displayString) está em uso por outro app — troque em Ajustes.", duration: 6)
        }
        let refused = captureController.start()
        if !refused.isEmpty {
            Toast.show("Atalho de captura em uso por outro app (\(refused.map(\.title).joined(separator: ", "))) — troque em Ajustes.", duration: 6)
        }
        installDevSignals()

        // Manutenção pesada fora do caminho de lançamento (plano 3.14.2): 30 s depois, em .background.
        let repo = repository!, th = thumbs!
        DispatchQueue.global(qos: .background).asyncAfter(deadline: .now() + 30) {
            try? repo.purgeSoftDeleted() // exclusões cuja janela de desfazer acabou com o app anterior
            th.trim()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKey.unregister()
        captureController?.stop()
        monitor?.stop()
    }

    // MARK: - Ações

    @discardableResult
    private func registerHotKey(_ sc: KeyShortcut) -> Bool {
        let ok = hotKey.register(sc) { [weak self] in self?.panel.toggle() }
        if !ok, let previous = Optional(store.shortcut), previous != sc { hotKey.register(previous) { [weak self] in self?.panel.toggle() } }
        refreshState()
        return ok
    }

    private func applySettings() {
        pipeline.settings = store.pipelineSettings()
        captureController.setMaxItemBytes(Int64(store.maxItemMB) * 1024 * 1024)
    }

    private func setPaused(_ paused: Bool) {
        if paused { monitor.pause() } else { monitor.resume() }
        refreshState()
    }

    private func eraseHistory() {
        try? repository.eraseAll()
        thumbs.removeAll()
        refreshState()
    }

    /// Ganchos de desenvolvimento/teste, sem custo em repouso (sinal do SO, não timer):
    /// `kill -USR1 <pid>` alterna o painel (o mesmo caminho do atalho); `kill -USR2 <pid>` roda o benchmark de
    /// abrir/fechar (`CLIP_BENCH_N` vezes, resultado em `CLIP_BENCH_OUT`) — ver Scripts/verify-panel.sh.
    private func installDevSignals() {
        func source(_ sig: Int32, _ handler: @escaping @MainActor () -> Void) {
            signal(sig, SIG_IGN)
            let s = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            s.setEventHandler { MainActor.assumeIsolated { handler() } }
            s.resume()
            signalSources.append(s)
        }
        source(SIGUSR1) { [weak self] in self?.panel.toggle() }
        source(SIGUSR2) { [weak self] in self?.runBenchmark() }
        source(SIGURG) { [weak self] in self?.captureController.capture(.area) } // `kill -URG <pid>` = captura de área (testes)
    }

    private func runBenchmark() {
        let env = ProcessInfo.processInfo.environment
        let n = Int(env["CLIP_BENCH_N"] ?? "") ?? 50
        let out = env["CLIP_BENCH_OUT"]
        Task { @MainActor in
            var samples: [Double] = []
            panel.onOpenMeasured = { samples.append($0 * 1000) }
            for _ in 0..<n {
                panel.show()
                try? await Task.sleep(nanoseconds: 220_000_000) // deixa a animação e o carregamento de thumbnails correrem
                panel.hide()
                try? await Task.sleep(nanoseconds: 60_000_000)
            }
            panel.onOpenMeasured = nil
            let sorted = samples.sorted()
            func pct(_ p: Double) -> Double { sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * p))] }
            let line = String(format: "opens=%d first_frame_ms min=%.1f p50=%.1f p95=%.1f max=%.1f first=%.1f\n",
                              samples.count, sorted.first ?? 0, pct(0.5), pct(0.95), sorted.last ?? 0, samples.first ?? 0)
            if let out { try? line.write(toFile: out, atomically: true, encoding: .utf8) }
        }
    }

    // MARK: - Menu bar

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        countItem.isEnabled = false
        openItem.target = self
        openItem.action = #selector(openPanel)
        let newBoard = NSMenuItem(title: "Novo pinboard…", action: #selector(newPinboard), keyEquivalent: "")
        newBoard.target = self
        pauseItem.target = self
        pauseItem.action = #selector(togglePause)
        let settings = NSMenuItem(title: "Ajustes…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        let quit = NSMenuItem(title: "Sair do Clip", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        accessWarnItem.target = self
        accessWarnItem.action = #selector(openPasteboardSettings)
        cancelCaptureItem.target = self
        cancelCaptureItem.action = #selector(cancelCapture)
        cancelCaptureItem.isHidden = true
        menu.addItem(cancelCaptureItem)
        menu.addItem(accessWarnItem)
        menu.addItem(openItem)
        for mode in CaptureMode.allCases {
            let mi = NSMenuItem(title: mode.title, action: #selector(captureFromMenu(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = mode.rawValue
            captureItems.append(mi)
            menu.addItem(mi)
        }
        menu.addItem(newBoard)
        menu.addItem(.separator())
        menu.addItem(countItem)
        menu.addItem(pauseItem)
        menu.addItem(.separator())
        menu.addItem(settings)
        menu.addItem(quit)
        statusItem.menu = menu
        refreshState()
    }

    func menuWillOpen(_ menu: NSMenu) { refreshState() }

    /// Só consulta o banco quando o menu abre — nenhum timer/observer de UI em repouso.
    private func refreshState() {
        guard statusItem != nil else { return }
        let n = (try? repository.count()) ?? 0
        countItem.title = n == 1 ? "1 item no histórico" : "\(n) itens no histórico"
        openItem.title = "Abrir painel (\(hotKey.registered?.displayString ?? store.shortcut.displayString))"
        monitor?.refreshAccess()
        cancelCaptureItem.isHidden = !(captureController?.isCapturingArea ?? false)
        accessWarnItem.isHidden = !(monitor?.isAccessBlocked ?? false)
        for mi in captureItems {
            if let m = (mi.representedObject as? String).flatMap(CaptureMode.init(rawValue:)) {
                mi.title = "\(m.title) (\(captureController?.displayShortcut(for: m) ?? m.defaultShortcut.displayString))"
            }
        }
        let paused = monitor?.isPaused ?? false
        pauseItem.title = paused ? "Retomar captura" : "Pausar captura"
        let symbol = paused ? "pause.circle" : "paperclip"
        let button = statusItem.button
        button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: paused ? "Clip (captura pausada)" : "Clip")
        button?.toolTip = paused ? "Clip — captura pausada" : "Clip — captura ativa"
    }

    @objc private func captureFromMenu(_ s: NSMenuItem) {
        if let m = (s.representedObject as? String).flatMap(CaptureMode.init(rawValue:)) { captureController.capture(m) }
    }
    /// Saída garantida do overlay de captura de área (funciona mesmo sem teclado/ativação).
    @objc private func cancelCapture() { captureController.cancelAreaCapture() }
    @objc private func openPanel() { panel.show() }
    @objc private func newPinboard() { panel.createPinboardFlow(pinning: nil) }
    @objc private func openSettings() { settingsWindow.show() }
    @objc private func togglePause() { setPaused(!monitor.isPaused) }
    /// Painel "Colar de outros apps" (Privacidade e Segurança); sem âncora confirmada, abre a raiz de Privacidade e Segurança.
    @objc private func openPasteboardSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security")!)
    }
    @objc private func quit() { NSApp.terminate(nil) }
}
