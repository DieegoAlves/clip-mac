import Foundation

/// Atalho global (tecla virtual + modificadores no formato Carbon). Padrão ⇧⌘V.
public struct KeyShortcut: Equatable, Codable, Sendable {
    public static let cmdKey: UInt32 = 0x100
    public static let shiftKey: UInt32 = 0x200
    public static let optionKey: UInt32 = 0x800
    public static let controlKey: UInt32 = 0x1000

    public var keyCode: UInt32
    public var modifiers: UInt32

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public static let `default` = KeyShortcut(keyCode: 9, modifiers: cmdKey | shiftKey) // ⇧⌘V

    /// Exige ao menos ⌘, ⌃ ou ⌥ — sem isso o atalho engoliria digitação normal.
    public var isValid: Bool { modifiers & (Self.cmdKey | Self.controlKey | Self.optionKey) != 0 }

    public var displayString: String {
        var s = ""
        if modifiers & Self.controlKey != 0 { s += "⌃" }
        if modifiers & Self.optionKey != 0 { s += "⌥" }
        if modifiers & Self.shiftKey != 0 { s += "⇧" }
        if modifiers & Self.cmdKey != 0 { s += "⌘" }
        return s + (Self.keyNames[keyCode] ?? "#\(keyCode)")
    }

    /// Codificação para UserDefaults: "keyCode:modifiers".
    public var stored: String { "\(keyCode):\(modifiers)" }

    public init?(stored: String) {
        let parts = stored.split(separator: ":")
        guard parts.count == 2, let k = UInt32(parts[0]), let m = UInt32(parts[1]) else { return nil }
        self.init(keyCode: k, modifiers: m)
        guard isValid else { return nil }
    }

    // Teclas ANSI (códigos virtuais do macOS).
    static let keyNames: [UInt32: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V", 11: "B", 12: "Q", 13: "W",
        14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9",
        26: "7", 27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P", 37: "L", 38: "J",
        39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N", 46: "M", 47: ".", 49: "Espaço",
        36: "↩", 48: "⇥", 51: "⌫", 53: "⎋", 122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
        98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
    ]
}
