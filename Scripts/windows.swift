// Lista as janelas visíveis de um processo (por nome do dono) via CGWindowList — sem permissões especiais.
// swift Scripts/windows.swift Clip
import CoreGraphics
import Foundation
let owner = CommandLine.arguments.dropFirst().first ?? "Clip"
let info = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []
let mine = info.filter { ($0[kCGWindowOwnerName as String] as? String) == owner }
print("janelas de \(owner) na tela: \(mine.count)")
for w in mine {
    let b = w[kCGWindowBounds as String] as? [String: Any] ?? [:]
    print("  layer=\(w[kCGWindowLayer as String] ?? "?") bounds=\(b["X"] ?? "?"),\(b["Y"] ?? "?") \(b["Width"] ?? "?")x\(b["Height"] ?? "?")")
}
