import AppKit
import Carbon.HIToolbox
import ClipCore

/// Atalhos globais de captura (Carbon, ids 2…4; o painel usa o id 1). Zero custo em repouso: o sistema só entrega o
/// evento quando a combinação ocorre.
@MainActor
final class CaptureHotKeys {
    private var refs: [CaptureMode: EventHotKeyRef] = [:]
    private var handlerRef: EventHandlerRef?
    private var onTrigger: ((CaptureMode) -> Void)?
    private(set) var registered: [CaptureMode: KeyShortcut] = [:]

    nonisolated(unsafe) private static var current: CaptureHotKeys?

    private static func id(_ mode: CaptureMode) -> UInt32 {
        switch mode { case .area: 2; case .window: 3; case .fullScreen: 4 }
    }
    private static func mode(forID id: UInt32) -> CaptureMode? { CaptureMode.allCases.first { Self.id($0) == id } }

    func setHandler(_ onTrigger: @escaping (CaptureMode) -> Void) {
        self.onTrigger = onTrigger
        Self.current = self
        guard handlerRef == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &hk)
            guard hk.signature == OSType(0x434C4950), let mode = CaptureHotKeys.mode(forID: hk.id) else {
                return OSStatus(eventNotHandledErr)
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { CaptureHotKeys.current?.onTrigger?(mode) } }
            return noErr
        }, 1, &spec, nil, &handlerRef)
    }

    @discardableResult
    func register(_ mode: CaptureMode, _ shortcut: KeyShortcut) -> Bool {
        unregister(mode)
        var ref: EventHotKeyRef?
        let hkID = EventHotKeyID(signature: OSType(0x434C4950), id: Self.id(mode))
        guard RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, hkID, GetApplicationEventTarget(), 0, &ref) == noErr, let ref else {
            return false
        }
        refs[mode] = ref
        registered[mode] = shortcut
        return true
    }

    func unregister(_ mode: CaptureMode) {
        if let r = refs.removeValue(forKey: mode) { UnregisterEventHotKey(r) }
        registered[mode] = nil
    }

    func unregisterAll() { CaptureMode.allCases.forEach(unregister) }
}
