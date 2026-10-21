import AppKit
import Carbon.HIToolbox
import ClipCore

/// Atalho global via Carbon `RegisterEventHotKey` (plano 3.6): não exige Input Monitoring nem
/// Acessibilidade e não custa CPU em repouso (o sistema entrega o evento só quando a combinação ocorre).
@MainActor
public final class HotKeyManager {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private var onTrigger: (() -> Void)?
    public private(set) var registered: KeyShortcut?

    // O callback C não captura contexto: roteia por este ponteiro estático (um único atalho no app).
    nonisolated(unsafe) private static var current: HotKeyManager?

    public init() {}

    /// Registra (ou troca) o atalho. Devolve `false` se o sistema recusar (combinação já tomada).
    @discardableResult
    public func register(_ shortcut: KeyShortcut, onTrigger: @escaping () -> Void) -> Bool {
        unregister()
        self.onTrigger = onTrigger
        if handlerRef == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { HotKeyManager.current?.onTrigger?() } }
                return noErr
            }, 1, &spec, nil, &handlerRef)
        }
        Self.current = self
        let id = EventHotKeyID(signature: OSType(0x434C4950) /* 'CLIP' */, id: 1)
        let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, id, GetApplicationEventTarget(), 0, &hotKeyRef)
        guard status == noErr else {
            hotKeyRef = nil
            registered = nil
            return false
        }
        registered = shortcut
        return true
    }

    public func unregister() {
        if let ref = hotKeyRef { UnregisterEventHotKey(ref) }
        hotKeyRef = nil
        registered = nil
    }
}
