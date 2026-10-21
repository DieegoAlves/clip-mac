import AppKit
import ClipCore
import ClipStorage
import ClipCapture

/// App de menu bar (agente, sem Dock): contador de itens, pausar/retomar, sair. Sem painel no F1.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var repository: ClipRepository!
    private var monitor: ClipboardMonitor!
    private let countItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let pauseItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Instância única: uma segunda cópia só abriria o mesmo banco em paralelo.
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 {
            NSApp.terminate(nil)
            return
        }
        do {
            repository = try ClipRepository(paths: .default())
        } catch {
            let alert = NSAlert()
            alert.messageText = "Clip não conseguiu abrir o histórico"
            alert.informativeText = "\(error)"
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        let pipeline = CapturePipeline(repository: repository, settings: AppSettings.load())
        monitor = ClipboardMonitor(pipeline: pipeline)
        buildStatusItem()
        monitor.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor?.stop()
    }

    // MARK: - Menu bar

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        countItem.isEnabled = false
        pauseItem.target = self
        pauseItem.action = #selector(togglePause)
        let quit = NSMenuItem(title: "Sair do Clip", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(countItem)
        menu.addItem(.separator())
        menu.addItem(pauseItem)
        menu.addItem(.separator())
        menu.addItem(quit)
        statusItem.menu = menu
        refreshState()
    }

    func menuWillOpen(_ menu: NSMenu) { refreshState() }

    /// Só consulta o banco quando o menu abre — nenhum timer/observer de UI em repouso.
    private func refreshState() {
        let n = (try? repository.count()) ?? 0
        countItem.title = n == 1 ? "1 item no histórico" : "\(n) itens no histórico"
        let paused = monitor?.isPaused ?? false
        pauseItem.title = paused ? "Retomar captura" : "Pausar captura"
        let symbol = paused ? "pause.circle" : "paperclip"
        let button = statusItem.button
        button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: paused ? "Clip (captura pausada)" : "Clip")
        button?.toolTip = paused ? "Clip — captura pausada" : "Clip — captura ativa"
    }

    @objc private func togglePause() {
        if monitor.isPaused { monitor.resume() } else { monitor.pause() }
        refreshState()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
