import AppKit
import ImageIO
import Darwin
import ClipCore
import ClipStorage
import ClipCapture

/// Orquestra captura → histórico → área de transferência, OCR sob demanda e anotação.
/// Em repouso só guarda 3 atalhos Carbon registrados no sistema; nada de timers, observers nem frameworks pesados
/// carregados (Vision/ImageIO só entram em ação quando o usuário aciona).
@MainActor
public final class CaptureController {
    public struct ItemAction {
        public let title: String
        public let run: @MainActor () -> Void
    }

    private let repository: ClipRepository
    private let store: CaptureStore
    private let hotKeys = CaptureHotKeys()
    private let shortcuts: CaptureShortcutStore
    private let defaults: UserDefaults
    private let markOwnWrite: (Int) -> Void
    private let message: (String) -> Void
    private var busy = false
    private var annotation: AnnotationWindowController?
    private var overlay: CaptureOverlayController?

    /// `markOwnWrite(changeCount)`: avisa o monitor da área de transferência que a escrita é nossa (sem item duplicado).
    public init(repository: ClipRepository, shortcuts: CaptureShortcutStore = CaptureShortcutStore(), defaults: UserDefaults = .standard,
                markOwnWrite: @escaping (Int) -> Void, message: @escaping (String) -> Void) {
        self.repository = repository
        self.shortcuts = shortcuts
        self.defaults = defaults
        self.markOwnWrite = markOwnWrite
        self.message = message
        store = CaptureStore(repository: repository)
    }

    public func setMaxItemBytes(_ bytes: Int64) { store.maxItemBytes = bytes }

    // MARK: Atalhos

    /// Registra os três atalhos; devolve os modos cuja combinação o sistema recusou.
    @discardableResult
    public func start() -> [CaptureMode] {
        hotKeys.setHandler { [weak self] mode in self?.capture(mode) }
        return CaptureMode.allCases.filter { !hotKeys.register($0, shortcuts.shortcut(for: $0)) }
    }

    public func stop() { hotKeys.unregisterAll() }

    /// Troca o atalho de um modo; `false` = recusado pelo sistema e o anterior é mantido.
    public func apply(_ shortcut: KeyShortcut, for mode: CaptureMode) -> Bool {
        let previous = shortcuts.shortcut(for: mode)
        if hotKeys.register(mode, shortcut) { return true }
        hotKeys.register(mode, previous)
        return false
    }

    public func displayShortcut(for mode: CaptureMode) -> String { (hotKeys.registered[mode] ?? shortcuts.shortcut(for: mode)).displayString }

    // MARK: Captura

    public func capture(_ mode: CaptureMode) {
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            defer { busy = false }
            if !defaults.bool(forKey: Self.helpSeenKey) {
                defaults.set(true, forKey: Self.helpSeenKey)
                guard CaptureHelp.showFirstCaptureHelp() else { return }
            }
            if mode == .area { await captureAreaInteractive(); return }
            do {
                guard let png = try await ScreenCaptureRunner.capture(mode) else { return } // cancelado
                let stored = try await Task.detached(priority: .userInitiated) { [store] in try store.store(png: png) }.value
                deliver(stored)
            } catch let e as CaptureStore.StoreError {
                switch e {
                case .tooLarge(let n): message("Captura grande demais (\(ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file))) para o limite por item dos Ajustes.")
                case .notAnImage: message("A captura não gerou uma imagem válida.")
                }
            } catch {
                message("Não foi possível capturar a tela: \(error)")
            }
        }
    }

    static let helpSeenKey = "captureHelpSeen"

    /// Devolve ao sistema as páginas livres dos buffers de imagem (PNG/bitmap) pouco depois da ação: o pico de RAM
    /// de uma captura não fica retido no processo em repouso.
    private func relaxMemory() {
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2) { _ = malloc_zone_pressure_relief(nil, 0) }
    }

    /// Há um overlay de captura de área aberto (para o item “Cancelar captura” do menu).
    public var isCapturingArea: Bool { overlay?.isActive ?? false }
    /// Fecha o overlay de captura de área, se aberto (saída garantida mesmo sem teclado).
    public func cancelAreaCapture() { overlay?.cancel() }

    private func deliver(_ s: CaptureStore.Stored) {
        defer { relaxMemory() }
        let cc = PasteboardWriter().write([s.representation])
        markOwnWrite(cc)
        var text = s.wasDuplicate ? "Captura idêntica já estava no histórico — copiada." : "Captura salva no histórico e copiada."
        if s.evicted > 0 { text += " \(s.evicted) captura(s) antiga(s) removida(s) pelo teto de espaço." }
        message(text)
    }

    // MARK: Ações no card

    public func actions(for item: ClipItem) -> [ItemAction] {
        guard item.kind == .image else { return [] }
        return [
            ItemAction(title: "Copiar texto da imagem") { [weak self] in self?.copyText(of: item) },
            ItemAction(title: "Editar imagem…") { [weak self] in self?.annotate(item) },
        ]
    }

    /// OCR sob demanda (Vision `fast`). O texto também vai para o índice de busca do item.
    public func copyText(of item: ClipItem) {
        Task { @MainActor in
            let repo = repository
            let result: Result<String, Error> = await Task.detached(priority: .utility) {
                do {
                    if let cached = try repo.item(id: item.id)?.previewText, !cached.isEmpty { return .success(cached) }
                    let sources = try repo.sources(of: item.id) { PasteboardTypes.imageTypes.contains($0) }
                    guard let src = sources.first else { return .success("") }
                    let text: String
                    switch src.location {
                    case .blob(let url): text = try TextRecognizer.recognize(url: url)
                    case .inline(let data): text = try TextRecognizer.recognize(data: data)
                    }
                    try repo.setRecognizedText(text, for: item.id)
                    return .success(text)
                } catch { return .failure(error) }
            }.value
            relaxMemory()
            switch result {
            case .success(let text) where text.isEmpty: message("Nenhum texto encontrado na imagem.")
            case .success(let text):
                PasteboardWriter().writePlainText(text) // o monitor guarda como item de texto normal
                message("Texto copiado (\(text.count) caracteres) e indexado na busca.")
            case .failure(let e): message("OCR falhou: \(e)")
            }
        }
    }

    /// Captura de área própria: congela cada monitor, abre o overlay com seleção ajustável e anotações.
    private func captureAreaInteractive() async {
        do {
            let frozen = try await ScreenFreezer.freeze()
            let o = CaptureOverlayController()
            overlay = o
            o.present(frozen) { [weak self] outcome in
                guard let self else { return }
                self.overlay = nil
                self.handle(outcome)
            }
        } catch {
            message("Não foi possível congelar a tela para selecionar a área: \(error). Confira a permissão de Gravação de Tela.")
        }
    }

    /// Copiar / Salvar / Salvar como: sempre registra no histórico (a mesma imagem) e libera a memória depois.
    func handle(_ outcome: EditorOutcome) {
        defer { relaxMemory() }
        switch outcome {
        case .cancelled: return
        case .failed(let why): message(why)
        case .copy(let img):
            guard let png = AnnotationRenderer.png(img) else { return message("Não foi possível gerar a imagem.") }
            storeAndDeliver(png: png, prefix: nil)
        case .save(let img):
            let settings = CaptureSaveSettings.load(defaults)
            do {
                let url = try CaptureFileWriter.save(img, settings: settings)
                guard let png = AnnotationRenderer.png(img) else { return }
                storeAndDeliver(png: png, prefix: "Salva em \(Self.shortPath(url))", copy: false)
            } catch { message("Não foi possível salvar o arquivo: \(error)") }
        case .saveAs(let img):
            let settings = CaptureSaveSettings.load(defaults)
            let panel = NSSavePanel()
            panel.allowedContentTypes = [settings.format == .png ? .png : .jpeg]
            panel.nameFieldStringValue = SaveNaming.fileName(date: Date(), format: settings.format)
            panel.directoryURL = settings.folder
            panel.canCreateDirectories = true
            NSApp.activate()
            guard panel.runModal() == .OK, let url = panel.url else { return }
            do {
                try CaptureFileWriter.write(img, to: url, jpegQuality: settings.jpegQuality)
                guard let png = AnnotationRenderer.png(img) else { return }
                storeAndDeliver(png: png, prefix: "Salva em \(Self.shortPath(url))", copy: false)
            } catch { message("Não foi possível salvar o arquivo: \(error)") }
        }
    }

    static func shortPath(_ url: URL) -> String { (url.path as NSString).abbreviatingWithTildeInPath }

    private func storeAndDeliver(png: Data, prefix: String?, copy: Bool = true) {
        Task { @MainActor in
            do {
                let stored = try await Task.detached(priority: .userInitiated) { [store] in try store.store(png: png) }.value
                if copy { deliver(stored) } else {
                    var text = (prefix ?? "Salva") + " e registrada no histórico."
                    if stored.evicted > 0 { text += " \(stored.evicted) captura(s) antiga(s) removida(s) pelo teto de espaço." }
                    message(text)
                }
            } catch let e as CaptureStore.StoreError {
                if case .tooLarge = e { message("Captura grande demais para o limite por item dos Ajustes.") } else { message("A captura não gerou uma imagem válida.") }
            } catch { message("Não foi possível registrar no histórico: \(error)") }
            relaxMemory()
        }
    }

    /// Abre uma imagem do histórico no mesmo editor (barra no topo, imagem inteira).
    public func annotate(_ item: ClipItem) {
        guard let reps = try? repository.representations(of: item.id),
              let rep = reps.first(where: { PasteboardTypes.imageTypes.contains($0.uti) }),
              let src = CGImageSourceCreateWithData(rep.data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            message("Não foi possível abrir a imagem para editar.")
            return
        }
        let win = AnnotationWindowController()
        annotation = win
        win.open(image: image) { [weak self] outcome in
            guard let self else { return }
            self.handle(outcome)
            self.annotation = nil
        }
    }
}
