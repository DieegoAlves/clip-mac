import Testing
import Foundation
import AppKit
import ImageIO
import ClipCore
@testable import ClipScreenshot

private func baseImage(_ w: Int = 200, _ h: Int = 100) -> CGImage {
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: w / 2, y: 0, width: w / 2, height: h))
    return ctx.makeImage()!
}

private func pixel(_ img: CGImage, _ x: Int, _ y: Int) -> NSColor {
    NSBitmapImageRep(cgImage: img).colorAt(x: x, y: y)!.usingColorSpace(.sRGB)!
}

private func tempDefaults() -> UserDefaults {
    let n = "clip.edtest.\(UUID().uuidString)"
    let d = UserDefaults(suiteName: n)!
    d.removePersistentDomain(forName: n)
    return d
}

@Suite("Renderer do editor") struct RendererTests {
    @MainActor @Test func everyKindRendersAndKeepsSize() throws {
        let base = baseImage()
        let st = AnnotationStyle(color: .blue, lineWidth: 4, fontSize: 20)
        var items: [AnnotationItem] = []
        for k in AnnotationKind.allCases {
            var it = AnnotationItem(kind: k, start: CGPoint(x: 20, y: 20), end: CGPoint(x: 90, y: 60), style: st, text: "ok", number: 1)
            if k == .text || k == .step { it = EditorSessionHelper.measured(it) }
            items.append(it)
        }
        let out = try #require(AnnotationRenderer.render(base: base, items: items))
        #expect(out.width == 200 && out.height == 100)
        let plain = try #require(AnnotationRenderer.render(base: base, items: []))
        #expect(pixel(plain, 195, 5) == pixel(out, 195, 5)) // longe das anotações: igual
    }

    @Test func rectangleStrokeLandsWhereExpected() throws {
        let base = baseImage()
        let r = AnnotationItem(kind: .rectangle, start: CGPoint(x: 10, y: 10), end: CGPoint(x: 60, y: 50), style: AnnotationStyle(color: .red, lineWidth: 4, fontSize: 20))
        let out = try #require(AnnotationRenderer.render(base: base, items: [r]))
        let edge = pixel(out, 11, 30)   // borda esquerda
        #expect(edge.redComponent > 0.9 && edge.blueComponent < 0.4)
        let mid = pixel(out, 35, 30)    // miolo: continua branco
        #expect(mid.redComponent > 0.95 && mid.blueComponent > 0.95)
    }

    @Test func cropExportsSelectionWithAnnotationsTranslated() throws {
        let base = baseImage()
        // seleção da metade direita (preta); retângulo preenchido pelo destaque em cima
        let hl = AnnotationItem(kind: .highlight, start: CGPoint(x: 120, y: 20), end: CGPoint(x: 160, y: 60), style: AnnotationStyle(color: .yellow))
        let out = try #require(AnnotationRenderer.render(base: base, crop: CGRect(x: 100, y: 0, width: 100, height: 100), items: [hl]))
        #expect(out.width == 100 && out.height == 100)
        #expect(pixel(out, 5, 5).redComponent < 0.05)         // fundo preto
        #expect(pixel(out, 40, 40).redComponent > 0.25)       // destaque amarelo sobre preto (em 120-100=20…60)
    }

    @Test func blurAndPixelateChangeOnlyTheirRegion() throws {
        let base = baseImage()
        let edge = CGRect(x: 80, y: 20, width: 40, height: 40) // atravessa a borda branco/preto em x=100
        for k in [AnnotationKind.blur, .pixelate] {
            let it = AnnotationItem(kind: k, start: edge.origin, end: CGPoint(x: edge.maxX, y: edge.maxY), style: AnnotationStyle())
            let out = try #require(AnnotationRenderer.render(base: base, items: [it]))
            let plain = try #require(AnnotationRenderer.render(base: base, items: []))
            #expect(pixel(out, 190, 90) == pixel(plain, 190, 90))
            let mixed = (80..<120).contains { x in abs(pixel(out, x, 40).redComponent - pixel(plain, x, 40).redComponent) > 0.1 }
            #expect(mixed)
        }
    }

    @Test func pngAndJpegEncode() throws {
        let img = baseImage()
        let png = try #require(CaptureFileWriter.encode(img, format: .png))
        let jpg = try #require(CaptureFileWriter.encode(img, format: .jpeg))
        #expect(png.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47]))
        #expect(jpg.prefix(2) == Data([0xFF, 0xD8]))
    }
}

@MainActor @Suite("Sessão do editor") struct SessionTests {
    func session() -> EditorSession { EditorSession(base: baseImage(), selectionLocked: false, styleStore: AnnotationStyleStore(tempDefaults())) }

    @Test func styleChangeAppliesToSelectedAndIsRemembered() {
        let d = tempDefaults()
        let s = EditorSession(base: baseImage(), selectionLocked: false, styleStore: AnnotationStyleStore(d))
        let it = AnnotationItem(kind: .rectangle, start: CGPoint(x: 5, y: 5), end: CGPoint(x: 50, y: 50), style: s.style)
        s.add(it)
        s.setColor(.green); s.setLineWidth(10)
        #expect(s.selectedItem?.style.color.hex == RGBAColor.green.hex && s.selectedItem?.style.lineWidth == 10)
        // lembrado numa nova sessão
        let s2 = EditorSession(base: baseImage(), selectionLocked: false, styleStore: AnnotationStyleStore(d))
        #expect(s2.style.color.hex == RGBAColor.green.hex && s2.style.lineWidth == 10)
        // desfazer volta a anotação ao estilo anterior
        s.undo()
        #expect(s.items.first?.style.lineWidth != 10) // voltou ao estilo anterior
        #expect(s.canUndo)
    }

    @Test func fontSizeRemeasuresText() {
        let s = session()
        var t = AnnotationItem(kind: .text, start: CGPoint(x: 5, y: 5), end: CGPoint(x: 5, y: 5), style: s.style, text: "Olá")
        t = s.remeasured(t)
        s.add(t)
        let w1 = s.selectedItem!.bounds.width
        s.setFontSize(56)
        #expect(s.selectedItem!.bounds.width > w1)
    }

    @Test func deleteAndUndoRedo() {
        let s = session()
        s.add(AnnotationItem(kind: .line, start: .zero, end: CGPoint(x: 30, y: 30), style: s.style))
        s.deleteSelected()
        #expect(s.items.isEmpty)
        s.undo(); #expect(s.items.count == 1)
        s.redo(); #expect(s.items.isEmpty)
    }

    @Test func renderSelectionCropsAndLockedUsesWholeImage() throws {
        let s = session()
        s.selection = CGRect(x: 10, y: 10, width: 50, height: 30)
        let out = try #require(s.renderSelection())
        #expect(out.width == 50 && out.height == 30)
        let locked = EditorSession(base: baseImage(), selectionLocked: true, styleStore: AnnotationStyleStore(tempDefaults()))
        #expect(locked.renderSelection()?.width == 200)
    }
}

@Suite("Arquivo salvo") struct FileWriterTests {
    @Test func savesWithDateNameWithoutOverwriting() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("clip-save-\(UUID().uuidString)/sub", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }
        let settings = CaptureSaveSettings(folder: folder, format: .png)
        let now = Date(timeIntervalSince1970: 1_796_908_325)
        let a = try CaptureFileWriter.save(baseImage(), settings: settings, now: now)
        let b = try CaptureFileWriter.save(baseImage(), settings: settings, now: now) // mesmo segundo
        #expect(a != b && b.lastPathComponent.hasSuffix(" 2.png"))
        #expect(a.lastPathComponent.hasPrefix("Clip 20") && a.pathExtension == "png")
        #expect(CaptureStore.pixelSize(of: try Data(contentsOf: a)) == CGSize(width: 200, height: 100))
        var j = settings; j.format = .jpeg
        let c = try CaptureFileWriter.save(baseImage(), settings: j, now: now)
        #expect(c.pathExtension == "jpg")
    }

    @Test func writeToChosenURLPicksFormatFromExtension() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("clip-as-\(UUID().uuidString).jpeg")
        defer { try? FileManager.default.removeItem(at: url) }
        try CaptureFileWriter.write(baseImage(), to: url)
        #expect(try Data(contentsOf: url).prefix(2) == Data([0xFF, 0xD8]))
    }
}

@MainActor enum EditorSessionHelper {
    static func measured(_ it: AnnotationItem) -> AnnotationItem {
        var c = it
        if it.kind == .text {
            let z = AnnotationRenderer.textSize(it.text, fontSize: it.style.fontSize)
            c.end = CGPoint(x: it.start.x + z.width, y: it.start.y + z.height)
        } else {
            let d = AnnotationItem.stepDiameter(for: it.style.fontSize)
            c.end = CGPoint(x: it.start.x + d, y: it.start.y + d)
        }
        return c
    }
}
