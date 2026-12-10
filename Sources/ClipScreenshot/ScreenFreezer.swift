import AppKit
import ImageIO

/// Imagem congelada de um monitor: pixels reais + fator pixels/ponto (Retina = 2).
public struct FrozenScreen {
    public let screen: NSScreen
    public let image: CGImage
    public var scale: CGFloat { CGFloat(image.width) / max(1, screen.frame.width) }
}

/// “Congela” a tela antes do overlay: um `screencapture -x -D n` por monitor (mesma permissão da captura de hoje; nada novo).
public enum ScreenFreezer {
    public enum Failure: Error { case noScreens, allFailed }

    /// Posição (1-based) de cada NSScreen na lista de displays ativos — a mesma ordem que o `-D` do screencapture usa.
    @MainActor static func displayIndexes() -> [(NSScreen, Int)] {
        var count: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &count)
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        CGGetActiveDisplayList(count, &ids, &count)
        let screens = NSScreen.screens
        let numbers = screens.map { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber).map { CGDirectDisplayID($0.uint32Value) } }
        return displayIndexes(screenNumbers: numbers, active: ids).map { (screens[$0.screen], $0.index) }
    }

    /// Mapeamento puro: para cada tela (pela ordem de `NSScreen.screens`, com seu NSScreenNumber), o índice 1-based do
    /// display na lista ativa (o `-D n` do screencapture). Telas sem número ou fora da lista ativa são omitidas.
    static func displayIndexes(screenNumbers: [CGDirectDisplayID?], active: [CGDirectDisplayID]) -> [(screen: Int, index: Int)] {
        screenNumbers.enumerated().compactMap { (s, n) in
            guard let n, let i = active.firstIndex(of: n) else { return nil }
            return (s, i + 1)
        }
    }

    @MainActor
    public static func freeze() async throws -> [FrozenScreen] {
        let targets = displayIndexes()
        guard !targets.isEmpty else { throw Failure.noScreens }
        var out: [FrozenScreen] = []
        try await withThrowingTaskGroup(of: (Int, Data?).self) { group in
            for (n, (_, idx)) in targets.enumerated() {
                group.addTask { (n, try await ScreenCaptureRunner.captureDisplay(index: idx)) }
            }
            var datas: [Int: Data] = [:]
            for try await (n, d) in group { if let d { datas[n] = d } }
            for (n, (screen, _)) in targets.enumerated() {
                guard let d = datas[n], let img = decode(d) else { continue }
                out.append(FrozenScreen(screen: screen, image: img))
            }
        }
        guard !out.isEmpty else { throw Failure.allFailed }
        return out
    }

    static func decode(_ data: Data) -> CGImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
}
