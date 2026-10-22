// Posta uma tecla com modificadores via CGEvent (para testar o atalho global/colar). Precisa de Acessibilidade
// para o app que roda este script. swift Scripts/post-key.swift <keycode> [cmd] [shift] [opt] [ctrl]
import CoreGraphics
import Foundation
let a = CommandLine.arguments.dropFirst()
guard let code = a.first.flatMap({ UInt16($0) }) else { print("uso: post-key <keycode> [cmd] [shift] [opt] [ctrl]"); exit(2) }
var flags: CGEventFlags = []
for m in a.dropFirst() {
    switch m { case "cmd": flags.insert(.maskCommand); case "shift": flags.insert(.maskShift)
    case "opt": flags.insert(.maskAlternate); case "ctrl": flags.insert(.maskControl); default: break }
}
print("AXIsProcessTrusted (este processo) via CGPreflightPostEventAccess: \(CGPreflightPostEventAccess())")
let src = CGEventSource(stateID: .hidSystemState)
for down in [true, false] {
    let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down)!
    e.flags = flags
    e.post(tap: .cghidEventTap)
}
