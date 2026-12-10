import Testing
import Foundation
import CoreGraphics
@testable import ClipCore

@Suite struct SelectionGeometryTests {
    let bounds = CGRect(x: 0, y: 0, width: 1000, height: 800)
    let r = CGRect(x: 100, y: 100, width: 200, height: 100)

    @Test func dragRectAnyDirectionClamped() {
        let a = SelectionGeometry.rect(from: CGPoint(x: 1100, y: 900), to: CGPoint(x: 900, y: 700), within: bounds)
        #expect(a == CGRect(x: 900, y: 700, width: 100, height: 100))
    }

    @Test func handlePointsAndHitTest() {
        #expect(SelectionGeometry.handlePoint(.topLeft, in: r) == CGPoint(x: 100, y: 100))
        #expect(SelectionGeometry.handlePoint(.bottomRight, in: r) == CGPoint(x: 300, y: 200))
        #expect(SelectionGeometry.handlePoint(.top, in: r) == CGPoint(x: 200, y: 100))
        #expect(SelectionGeometry.handlePoint(.left, in: r) == CGPoint(x: 100, y: 150))
        #expect(SelectionGeometry.hitTest(CGPoint(x: 102, y: 98), rect: r, radius: 8) == .handle(.topLeft))
        #expect(SelectionGeometry.hitTest(CGPoint(x: 200, y: 103), rect: r, radius: 8) == .handle(.top))
        #expect(SelectionGeometry.hitTest(CGPoint(x: 200, y: 150), rect: r, radius: 8) == .inside)
        #expect(SelectionGeometry.hitTest(CGPoint(x: 600, y: 600), rect: r, radius: 8) == .outside)
    }

    @Test func moveIsClampedAndKeepsSize() {
        let m = SelectionGeometry.move(r, by: CGVector(dx: 5000, dy: -5000), within: bounds)
        #expect(m.size == r.size)
        #expect(m.maxX == 1000 && m.minY == 0)
    }

    @Test func resizeCornersAndSides() {
        let c = SelectionGeometry.resize(r, handle: .bottomRight, to: CGPoint(x: 400, y: 300), within: bounds)
        #expect(c == CGRect(x: 100, y: 100, width: 300, height: 200))
        let s = SelectionGeometry.resize(r, handle: .left, to: CGPoint(x: 50, y: 999), within: bounds)
        #expect(s == CGRect(x: 50, y: 100, width: 250, height: 100)) // só a borda esquerda mexe
        let t = SelectionGeometry.resize(r, handle: .top, to: CGPoint(x: 0, y: -50), within: bounds)
        #expect(t.minY == 0 && t.maxY == 200)
    }

    @Test func resizeNeverBelowMinimumNorOutside() {
        let small = SelectionGeometry.resize(r, handle: .topLeft, to: CGPoint(x: 999, y: 999), within: bounds, minSide: 8)
        #expect(small.width == 8 && small.height == 8 && small.maxX == 300 && small.maxY == 200)
        let big = SelectionGeometry.resize(r, handle: .bottomRight, to: CGPoint(x: 5000, y: 5000), within: bounds)
        #expect(big.maxX == 1000 && big.maxY == 800)
    }

    @Test func dimensionsLabel() {
        #expect(SelectionGeometry.dimensionsLabel(CGRect(x: 0, y: 0, width: 1280, height: 719.6)) == "1280 × 720")
    }

    @Test func toolbarPlacement() {
        let size = CGSize(width: 400, height: 44)
        let below = SelectionGeometry.toolbarFrame(for: r, size: size, within: bounds)
        #expect(below.minY == 210 && below.minX == 0) // alinhada à direita da seleção, presa à borda
        let wide = SelectionGeometry.toolbarFrame(for: CGRect(x: 100, y: 100, width: 600, height: 100), size: size, within: bounds)
        #expect(wide.maxX == 700)
        let low = CGRect(x: 100, y: 700, width: 200, height: 90)
        let above = SelectionGeometry.toolbarFrame(for: low, size: size, within: bounds)
        #expect(above.maxY == 690)
        let full = SelectionGeometry.toolbarFrame(for: bounds, size: size, within: bounds)
        #expect(bounds.contains(full)) // seleção cobre tudo → fica dentro, no rodapé
        let left = SelectionGeometry.toolbarFrame(for: CGRect(x: 0, y: 0, width: 100, height: 100), size: size, within: bounds)
        #expect(left.minX == 0)
    }
}

@Suite struct AnnotationModelTests {
    func item(_ k: AnnotationKind, _ a: CGPoint, _ b: CGPoint) -> AnnotationItem { AnnotationItem(kind: k, start: a, end: b, style: AnnotationStyle()) }
    let area = CGRect(x: 0, y: 0, width: 500, height: 400)

    @Test func undoRedoAddDeleteUpdate() {
        var d = AnnotationDocument()
        let a = item(.rectangle, CGPoint(x: 10, y: 10), CGPoint(x: 50, y: 50))
        d.add(a)
        d.add(item(.arrow, .zero, CGPoint(x: 30, y: 30)))
        #expect(d.items.count == 2 && d.canUndo && !d.canRedo)
        d.undo(); #expect(d.items.count == 1 && d.canRedo)
        d.redo(); #expect(d.items.count == 2)
        d.delete(id: a.id); #expect(d.items.count == 1)
        d.undo(); #expect(d.items.count == 2)
        var moved = a; moved.start.x = 99
        d.update(moved); #expect(d.item(id: a.id)?.start.x == 99)
        d.undo(); #expect(d.item(id: a.id)?.start.x == 10)
    }

    @Test func newActionClearsRedo() {
        var d = AnnotationDocument()
        d.add(item(.line, .zero, CGPoint(x: 9, y: 9)))
        d.undo()
        #expect(d.canRedo)
        d.add(item(.line, .zero, CGPoint(x: 5, y: 5)))
        #expect(!d.canRedo)
    }

    @Test func gestureIsOneUndoStep() {
        var d = AnnotationDocument()
        let a = item(.rectangle, CGPoint(x: 10, y: 10), CGPoint(x: 50, y: 50))
        d.add(a)
        d.checkpoint()
        for i in 1...20 { d.replaceLive(a.translated(by: CGVector(dx: CGFloat(i), dy: 0))) }
        d.undo()
        #expect(d.item(id: a.id)?.start.x == 10)
        d.undo()
        #expect(d.items.isEmpty)
    }

    @Test func emptyGestureDiscardsCheckpoint() {
        var d = AnnotationDocument()
        d.add(item(.rectangle, .zero, CGPoint(x: 5, y: 5)))
        d.checkpoint(); d.discardCheckpointIfUnchanged()
        d.undo()
        #expect(d.items.isEmpty) // um único passo desfeito, não dois
    }

    @Test func stepNumbersIncrease() {
        var d = AnnotationDocument()
        #expect(d.nextStepNumber == 1)
        var s = item(.step, .zero, CGPoint(x: 30, y: 30)); s.number = 1
        d.add(s)
        #expect(d.nextStepNumber == 2)
    }

    @Test func hitTestTopmostAndTolerances() {
        var d = AnnotationDocument()
        let r = item(.rectangle, CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 200))
        let h = item(.highlight, CGPoint(x: 90, y: 90), CGPoint(x: 210, y: 210))
        d.add(r); d.add(h)
        #expect(d.hitTest(CGPoint(x: 150, y: 150), tolerance: 4) == h.id) // o de cima
        #expect(d.hitTest(CGPoint(x: 400, y: 300), tolerance: 4) == nil)
        let line = item(.arrow, CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0))
        #expect(line.hit(CGPoint(x: 50, y: 5), tolerance: 4))
        #expect(!line.hit(CGPoint(x: 50, y: 30), tolerance: 4))
        // retângulo só de borda: o miolo não seleciona
        #expect(r.hit(CGPoint(x: 100, y: 150), tolerance: 4))
        #expect(!r.hit(CGPoint(x: 150, y: 150), tolerance: 4))
        let e = item(.ellipse, CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 60))
        #expect(e.hit(CGPoint(x: 50, y: 0), tolerance: 4))
        #expect(!e.hit(CGPoint(x: 50, y: 30), tolerance: 4))
    }

    @Test func moveAndResizeShapes() {
        let r = item(.rectangle, CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 200))
        let m = r.translated(by: CGVector(dx: 10, dy: -20))
        #expect(m.bounds == CGRect(x: 110, y: 80, width: 100, height: 100))
        let rs = r.resized(handle: .bottomRight, to: CGPoint(x: 300, y: 250), within: area)
        #expect(rs.bounds == CGRect(x: 100, y: 100, width: 200, height: 150))
        let rs2 = r.resized(handle: .left, to: CGPoint(x: 40, y: 0), within: area)
        #expect(rs2.bounds == CGRect(x: 40, y: 100, width: 160, height: 100))
        let outside = r.resized(handle: .bottomRight, to: CGPoint(x: 900, y: 900), within: area)
        #expect(outside.bounds.maxX == 500 && outside.bounds.maxY == 400)
    }

    @Test func arrowEndpointsMoveIndependently() {
        let a = item(.arrow, CGPoint(x: 10, y: 10), CGPoint(x: 100, y: 10))
        #expect(a.handles == [.topLeft, .bottomRight])
        let s = a.resized(handle: .topLeft, to: CGPoint(x: 50, y: 60), within: area)
        #expect(s.start == CGPoint(x: 50, y: 60) && s.end == CGPoint(x: 100, y: 10))
        let e = a.resized(handle: .bottomRight, to: CGPoint(x: 300, y: 80), within: area)
        #expect(e.end == CGPoint(x: 300, y: 80) && e.start == a.start)
    }

    @Test func textAndStepResizeScaleFont() {
        var t = item(.text, CGPoint(x: 10, y: 10), CGPoint(x: 110, y: 40))
        t.style.fontSize = 20
        let big = t.resized(handle: .bottomRight, to: CGPoint(x: 210, y: 0), within: area)
        #expect(abs(big.style.fontSize - 40) < 0.001)
        #expect(abs(big.bounds.width - 200) < 0.001 && abs(big.bounds.height - 60) < 0.001)
        var s = item(.step, CGPoint(x: 10, y: 10), CGPoint(x: 40, y: 40))
        s.style.fontSize = 20
        let bs = s.resized(handle: .bottomRight, to: CGPoint(x: 70, y: 70), within: area)
        #expect(bs.bounds.width == 60 && abs(bs.style.fontSize - 40) < 0.001)
    }

    @Test func arrowHeadGeometry() {
        let (l, r) = AnnotationItem.arrowHead(from: .zero, to: CGPoint(x: 100, y: 0), size: 20)!
        #expect(l.x < 100 && r.x < 100 && abs(l.y + r.y) < 0.001)
        #expect(AnnotationItem.arrowHead(from: .zero, to: .zero, size: 20) == nil)
    }
}

@Suite struct StyleAndSaveTests {
    func defaults() -> UserDefaults {
        let name = "clip.test.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    @Test func colorHexRoundTrip() {
        let c = RGBAColor(r: 0.2, g: 0.4, b: 0.6, a: 0.5)
        let back = RGBAColor(hex: c.hex)!
        #expect(abs(back.r - 0.2) < 0.01 && abs(back.a - 0.5) < 0.01)
        #expect(RGBAColor(hex: "#FF0000")!.r == 1)
        #expect(RGBAColor(hex: "zz") == nil)
    }

    @Test func styleIsRemembered() {
        let d = defaults()
        let store = AnnotationStyleStore(d)
        #expect(store.load() == AnnotationStyle()) // padrão
        store.save(AnnotationStyle(color: .blue, lineWidth: 10, fontSize: 40))
        let s = AnnotationStyleStore(d).load()
        #expect(abs(s.color.b - 1) < 0.01 && s.lineWidth == 10 && s.fontSize == 40)
    }

    @Test func fileNameFromDate() {
        let utc = TimeZone(identifier: "UTC")!
        let date = Date(timeIntervalSince1970: 1_796_908_325) // 2026-12-10 13.12.05 UTC
        #expect(SaveNaming.fileName(date: date, format: .png, timeZone: utc) == "Clip 2026-12-10 13.12.05.png")
        #expect(SaveNaming.fileName(date: date, format: .jpeg, timeZone: utc).hasSuffix(".jpg"))
    }

    @Test func uniqueURLNeverOverwrites() {
        let folder = URL(fileURLWithPath: "/x")
        var taken: Set<String> = ["/x/Clip a.png", "/x/Clip a 2.png"]
        let u = SaveNaming.uniqueURL(in: folder, fileName: "Clip a.png") { taken.contains($0.path) }
        #expect(u.path == "/x/Clip a 3.png")
        taken = []
        #expect(SaveNaming.uniqueURL(in: folder, fileName: "Clip a.png") { taken.contains($0.path) }.path == "/x/Clip a.png")
    }

    @Test func saveSettingsDefaultsAndPersist() {
        let d = defaults()
        let home = URL(fileURLWithPath: "/Users/fulano")
        var s = CaptureSaveSettings.load(d, home: home)
        #expect(s.folder.path == "/Users/fulano/Pictures/Clip" && s.format == .png)
        s.folder = URL(fileURLWithPath: "/tmp/capturas"); s.format = .jpeg
        s.save(d)
        let r = CaptureSaveSettings.load(d, home: home)
        #expect(r.folder.path == "/tmp/capturas" && r.format == .jpeg)
    }
}
