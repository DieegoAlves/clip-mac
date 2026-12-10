import AppKit
import ClipCore

/// Seção “Captura de tela” dos Ajustes: um gravador de atalho por modo (área, janela, tela cheia).
/// Autocontida: dona do próprio monitor de teclas, liberado ao fechar a janela.
@MainActor
final class CaptureSettingsSection: NSObject {
    private let store = CaptureShortcutStore()
    private let apply: (CaptureMode, KeyShortcut) -> Bool
    private let panelShortcut: () -> KeyShortcut
    private var buttons: [CaptureMode: NSButton] = [:]
    private var recording: CaptureMode?
    private var monitor: Any?

    init(panelShortcut: @escaping () -> KeyShortcut, apply: @escaping (CaptureMode, KeyShortcut) -> Bool) {
        self.panelShortcut = panelShortcut
        self.apply = apply
    }

    func build() -> [NSView] {
        var views: [NSView] = []
        let title = NSTextField(labelWithString: "Captura de tela")
        title.font = .boldSystemFont(ofSize: 13)
        views.append(title)
        for mode in CaptureMode.allCases {
            let name = NSTextField(labelWithString: mode.title)
            name.widthAnchor.constraint(equalToConstant: 150).isActive = true
            let b = NSButton(title: store.shortcut(for: mode).displayString, target: self, action: #selector(record(_:)))
            b.bezelStyle = .rounded
            b.tag = CaptureMode.allCases.firstIndex(of: mode)!
            b.setAccessibilityLabel("Atalho de \(mode.title). Clique para gravar um novo atalho.")
            buttons[mode] = b
            let reset = NSButton(title: "Restaurar", target: self, action: #selector(restore(_:)))
            reset.tag = b.tag
            let row = NSStackView(views: [name, b, reset])
            row.spacing = 8
            views.append(row)
        }
        let help = NSTextField(wrappingLabelWithString: "A imagem entra no histórico (etiqueta “Captura”) e é copiada. Clique com o botão direito no card para “Copiar texto da imagem” (OCR) ou “Anotar imagem…”. Padrões ⌃⌥⌘ 4/5/3 não colidem com ⇧⌘3/4/5 do macOS.")
        help.font = .systemFont(ofSize: 11)
        help.textColor = .secondaryLabelColor
        help.preferredMaxLayoutWidth = 470
        views.append(help)
        return views
    }

    func stop() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        recording = nil
        refresh()
    }

    private func refresh() { for (m, b) in buttons { b.title = store.shortcut(for: m).displayString } }

    @objc private func record(_ s: NSButton) {
        let mode = CaptureMode.allCases[s.tag]
        let wasRecording = recording != nil
        stop()
        if wasRecording && recording == mode { return }
        recording = mode
        s.title = "Pressione a combinação…"
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            nonisolated(unsafe) let ev = event
            let consumed = MainActor.assumeIsolated { self?.capture(ev) ?? false }
            return consumed ? nil : event
        }
    }

    private func capture(_ e: NSEvent) -> Bool {
        guard let mode = recording else { return false }
        if e.keyCode == 53 { stop(); return true }
        var mods: UInt32 = 0
        let f = e.modifierFlags
        if f.contains(.command) { mods |= KeyShortcut.cmdKey }
        if f.contains(.shift) { mods |= KeyShortcut.shiftKey }
        if f.contains(.option) { mods |= KeyShortcut.optionKey }
        if f.contains(.control) { mods |= KeyShortcut.controlKey }
        let candidate = KeyShortcut(keyCode: UInt32(e.keyCode), modifiers: mods)
        guard candidate.isValid else { NSSound.beep(); return true }
        stop()
        if let reason = store.validate(candidate, for: mode, panel: panelShortcut()) {
            alert("Esse atalho não pode ser usado", reason)
        } else if apply(mode, candidate) {
            store.set(candidate, for: mode)
        } else {
            alert("Esse atalho não está disponível", "Outro app ou o sistema já usa \(candidate.displayString). Escolha outra combinação.")
        }
        refresh()
        return true
    }

    @objc private func restore(_ s: NSButton) {
        stop()
        let mode = CaptureMode.allCases[s.tag]
        if apply(mode, mode.defaultShortcut) { store.reset(mode) } else { alert("Atalho indisponível", "\(mode.defaultShortcut.displayString) está em uso por outro app.") }
        refresh()
    }

    private func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }
}
