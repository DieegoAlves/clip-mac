import AppKit
import ClipCore

/// Polling adaptativo do `changeCount` (plano 3.2/3.14.2): um único `DispatchSourceTimer` em fila
/// `.utility` com leeway ≥ 25 %, intervalo que alonga em inatividade e volta ao base com atividade,
/// suspenso com tela/sessão inativa ou pausa do usuário. Só lê conteúdo quando o `changeCount` muda.
public final class ClipboardMonitor: @unchecked Sendable {
    public struct Config: Sendable {
        public var baseInterval: TimeInterval = 0.4
        /// (inatividade em segundos, intervalo). O último degrau cujo `after` já passou vale.
        public var steps: [(after: TimeInterval, interval: TimeInterval)] = [(120, 0.8), (300, 1.5), (600, 2.0)]
        public var lowPowerInterval: TimeInterval = 2.0
        public var debounce: TimeInterval = 0.05
        public var leewayFraction: Double = 0.25
        public init() {}
    }

    private let pasteboard: PasteboardReading
    private let pipeline: CapturePipeline
    private let sourceResolver: @Sendable () -> SourceApp
    private let onOutcome: @Sendable (CaptureOutcome) -> Void
    private let config: Config
    private let queue = DispatchQueue(label: "app.clip.monitor", qos: .utility)

    // Estado: só tocado na `queue`, exceto os flags lidos pela UI (state lock).
    private var timer: DispatchSourceTimer?
    private var currentInterval: TimeInterval = 0
    private var lastChangeCount: Int
    private var lastActivity = Date()
    private var systemSuspended = false
    private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    private var processPending = false
    private var ownWrites: [Int] = []   // changeCounts das nossas próprias escritas (recolar)
    private var detectedSource = SourceApp(bundleID: nil, name: nil)
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    private let stateLock = NSLock()
    private var _paused = false
    private var _running = false
    private var _accessBlocked = false
    private var _onAccessChange: (@Sendable (Bool) -> Void)?

    public init(
        pasteboard: PasteboardReading = SystemPasteboard(), pipeline: CapturePipeline,
        config: Config = Config(),
        sourceResolver: @escaping @Sendable () -> SourceApp = ClipboardMonitor.frontmostApp,
        onOutcome: @escaping @Sendable (CaptureOutcome) -> Void = { _ in }
    ) {
        self.pasteboard = pasteboard
        self.pipeline = pipeline
        self.config = config
        self.sourceResolver = sourceResolver
        self.onOutcome = onOutcome
        self.lastChangeCount = pasteboard.changeCount
    }

    /// Lido na main (NSWorkspace é orientado à main thread): uma leitura de propriedade por cópia
    /// detectada, custo desprezível. Com a sessão bloqueada o app da frente é `loginwindow`.
    public static let frontmostApp: @Sendable () -> SourceApp = {
        func read() -> SourceApp {
            let app = NSWorkspace.shared.frontmostApplication
            return SourceApp(bundleID: app?.bundleIdentifier, name: app?.localizedName)
        }
        return Thread.isMainThread ? read() : DispatchQueue.main.sync(execute: read)
    }

    public var isPaused: Bool { stateLock.lock(); defer { stateLock.unlock() }; return _paused }
    public var isRunning: Bool { stateLock.lock(); defer { stateLock.unlock() }; return _running }

    /// `true` enquanto o macOS nega/pergunta o acesso ao pasteboard: o monitor fica parado (sem timer, sem leitura).
    public var isAccessBlocked: Bool { stateLock.lock(); defer { stateLock.unlock() }; return _accessBlocked }

    /// Chamado (em fila interna) quando o bloqueio muda; o parâmetro é o novo `isAccessBlocked`.
    public var onAccessChange: (@Sendable (Bool) -> Void)? {
        get { stateLock.lock(); defer { stateLock.unlock() }; return _onAccessChange }
        set { stateLock.lock(); _onAccessChange = newValue; stateLock.unlock() }
    }

    /// Reavalia a permissão (leitura de uma propriedade). Chamar ao ativar o app / abrir o menu.
    public func refreshAccess() { queue.async { [self] in evaluateAccess() } }

    // MARK: - Controle

    public func start() {
        stateLock.lock(); _running = true; stateLock.unlock()
        queue.async { [self] in
            // Itens já no clipboard ao criar o monitor não são capturados (`lastChangeCount` vem do init).
            lastActivity = Date()
            installObservers()
            evaluateAccess(reconcileAlways: true)
        }
    }

    public func stop() {
        stateLock.lock(); _running = false; stateLock.unlock()
        // async (não sync): o resolvedor de app pode estar esperando a main — sync na main travaria.
        queue.async { [self] in
            cancelTimer()
            for (center, token) in observers { center.removeObserver(token) }
            observers.removeAll()
        }
    }

    public func pause() {
        stateLock.lock(); _paused = true; stateLock.unlock()
        queue.async { [self] in reconcile() }
    }

    public func resume() {
        stateLock.lock(); _paused = false; stateLock.unlock()
        queue.async { [self] in
            lastChangeCount = pasteboard.changeCount // o que foi copiado durante a pausa não entra
            lastActivity = Date()
            reconcile()
        }
    }

    /// Chame depois de escrever no clipboard (recolar) para a própria escrita não virar item novo.
    public func markOwnWrite(changeCount: Int) {
        queue.async { [self] in
            ownWrites.append(changeCount)
            if ownWrites.count > 8 { ownWrites.removeFirst() }
            lastChangeCount = changeCount
        }
    }

    /// Faz um tick imediato (útil em testes e no retorno de suspensão).
    public func pollNow() { queue.async { [self] in tick() } }

    // MARK: - Timer (queue)

    private func reconcile() {
        let shouldRun = isRunning && !isPaused && !systemSuspended && !isAccessBlocked
        if shouldRun {
            if timer == nil { scheduleTimer(interval: desiredInterval()) }
            tick() // pega qualquer mudança ocorrida durante uma suspensão do sistema
        } else {
            cancelTimer()
        }
    }

    /// Na queue. Ao liberar, descarta o que mudou enquanto bloqueado (como em `resume`).
    private func evaluateAccess(reconcileAlways: Bool = false) {
        let blocked = !PasteboardAccessPolicy.shouldMonitor(pasteboard.access)
        stateLock.lock()
        let changed = _accessBlocked != blocked
        _accessBlocked = blocked
        let callback = _onAccessChange
        stateLock.unlock()
        if changed {
            if !blocked { lastChangeCount = pasteboard.changeCount; lastActivity = Date() }
            callback?(blocked)
        }
        if changed || reconcileAlways { reconcile() }
    }

    private func desiredInterval() -> TimeInterval {
        if lowPower { return config.lowPowerInterval }
        let idle = Date().timeIntervalSince(lastActivity)
        return config.steps.last(where: { idle >= $0.after })?.interval ?? config.baseInterval
    }

    private func scheduleTimer(interval: TimeInterval) {
        cancelTimer()
        currentInterval = interval
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(Int(interval * config.leewayFraction * 1000)))
        t.setEventHandler { [weak self] in self?.tick() }
        timer = t
        t.resume()
    }

    private func cancelTimer() {
        timer?.cancel()
        timer = nil
    }

    private func tick() {
        let cc = pasteboard.changeCount
        if cc == lastChangeCount {
            let want = desiredInterval()
            if timer != nil, abs(want - currentInterval) > 0.001 { scheduleTimer(interval: want) }
            return
        }
        lastChangeCount = cc
        noteActivity()
        guard !processPending else { return }
        processPending = true
        detectedSource = sourceResolver() // app da frente no instante da detecção (aproximação documentada)
        settle(retries: 5)
    }

    /// Debounce de 50 ms: espera o changeCount estabilizar antes de ler (cópias rápidas coalescem).
    private func settle(retries: Int) {
        queue.asyncAfter(deadline: .now() + config.debounce) { [self] in
            let cc = pasteboard.changeCount
            if cc != lastChangeCount && retries > 0 {
                lastChangeCount = cc
                settle(retries: retries - 1)
                return
            }
            processPending = false
            if !isRunning || isPaused || isAccessBlocked { return }
            if ownWrites.contains(cc) { return } // escrita própria chegou durante o debounce
            let outcome = pipeline.process(pasteboard, source: detectedSource)
            onOutcome(outcome)
        }
    }

    private func noteActivity() {
        lastActivity = Date()
        if timer != nil, abs(currentInterval - config.baseInterval) > 0.001, !lowPower {
            scheduleTimer(interval: config.baseInterval)
        }
    }

    // MARK: - Observers de sistema (registrados uma vez; sem custo em repouso)

    private func installObservers() {
        guard observers.isEmpty else { return }
        let ws = NSWorkspace.shared.notificationCenter
        let nc = NotificationCenter.default
        func add(_ center: NotificationCenter, _ name: Notification.Name, _ handler: @escaping @Sendable (ClipboardMonitor) -> Void) {
            let token = center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                guard let self else { return }
                self.queue.async { handler(self) }
            }
            observers.append((center, token))
        }
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.willSleepNotification] {
            add(ws, name) { $0.systemSuspended = true; $0.reconcile() }
        }
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification, NSWorkspace.didWakeNotification] {
            add(ws, name) { $0.systemSuspended = false; $0.reconcile() }
        }
        add(ws, NSWorkspace.didActivateApplicationNotification) { $0.noteActivity(); $0.evaluateAccess() }
        add(nc, .NSProcessInfoPowerStateDidChange) { m in
            m.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            if m.timer != nil { m.scheduleTimer(interval: m.desiredInterval()) }
        }
    }
}
