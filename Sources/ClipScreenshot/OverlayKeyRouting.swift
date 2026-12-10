import AppKit
import Carbon.HIToolbox

/// O que uma tecla significa para o overlay de captura de área.
enum OverlayKeyAction: Equatable {
    case copy
    case cancel
}

enum OverlayKeyRouting {
    /// Esc → cancelar; Enter/Return e ⌘C → copiar (o mesmo que o botão Copiar). Qualquer outra combinação: `nil`.
    /// `isEditingText`: há um campo de texto de anotação com foco — ele cuida das próprias teclas.
    static func action(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, isEditingText: Bool = false) -> OverlayKeyAction? {
        if isEditingText { return nil }
        let mods = modifiers.intersection([.command, .shift, .option, .control])
        switch Int(keyCode) {
        case kVK_Escape where mods.isEmpty: return .cancel
        case kVK_Return, kVK_ANSI_KeypadEnter: return mods.isEmpty ? .copy : nil
        case kVK_ANSI_C where mods == .command: return .copy
        default: return nil
        }
    }
}

/// Rede de segurança: enquanto o overlay existe e o Clip NÃO é o app ativo (app de barra de menus acionado por atalho
/// global; o macOS pode recusar a ativação), o teclado nunca chega à janela. Registra Esc, Return e ⌘C como atalhos
/// globais (Carbon: sem permissão extra) só nessa situação; é desligado ao ficar ativo e ao fechar o overlay.
@MainActor
final class OverlayGlobalKeys {
    private var refs: [EventHotKeyRef] = []
    private var handlerRef: EventHandlerRef?
    private var onAction: ((OverlayKeyAction) -> Void)?
    nonisolated(unsafe) private static var current: OverlayGlobalKeys?

    var isRegistered: Bool { !refs.isEmpty }

    func install(_ onAction: @escaping (OverlayKeyAction) -> Void) {
        self.onAction = onAction
        Self.current = self
        guard handlerRef == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hk = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &hk)
            guard hk.signature == OSType(0x434C4F56) else { return OSStatus(eventNotHandledErr) }
            let action: OverlayKeyAction = hk.id == 1 ? .cancel : .copy
            DispatchQueue.main.async { MainActor.assumeIsolated { OverlayGlobalKeys.current?.onAction?(action) } }
            return noErr
        }, 1, &spec, nil, &handlerRef)
    }

    func setEnabled(_ on: Bool) {
        if on, refs.isEmpty {
            let keys: [(UInt32, Int, Int)] = [(1, kVK_Escape, 0), (2, kVK_Return, 0), (3, kVK_ANSI_KeypadEnter, 0), (4, kVK_ANSI_C, cmdKey)]
            for (id, code, mods) in keys {
                var ref: EventHotKeyRef?
                if RegisterEventHotKey(UInt32(code), UInt32(mods), EventHotKeyID(signature: OSType(0x434C4F56), id: id), GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
                    refs.append(ref)
                }
            }
        } else if !on {
            refs.forEach { UnregisterEventHotKey($0) }
            refs.removeAll()
        }
    }

    func teardown() {
        setEnabled(false)
        if let h = handlerRef { RemoveEventHandler(h); handlerRef = nil }
        onAction = nil
        if Self.current === self { Self.current = nil }
    }
}
