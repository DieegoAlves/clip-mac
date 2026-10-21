import Testing
import Foundation
import ClipCore

@Suite("PastePlanner — seleção de UTIs no recolar")
struct PastePlannerTests {
    let rich = [
        rep(PasteboardTypes.html, "<b>negrito</b>", order: 0),
        rep(PasteboardTypes.rtf, "{\\rtf1 negrito}", order: 1),
        rep(PasteboardTypes.utf8Text, "negrito", order: 2),
    ]

    @Test func originalModeKeepsEveryUTIInOriginalOrder() {
        let reps = rich + [rep("com.vendor.blob", "x", item: 1, order: 0)]
        guard case .representations(let out) = PastePlanner.plan(reps: reps, mode: .original) else {
            Issue.record("esperava representations"); return
        }
        #expect(out == reps)
    }

    @Test func plainModeOnRichTextWritesOnlyTheString() {
        #expect(PastePlanner.plan(reps: rich, mode: .plainText) == .plainText("negrito"))
    }

    @Test func plainModeKeepsTextExactlyWithoutTrimming() {
        let reps = [rep(PasteboardTypes.utf8Text, "  linha 1\n\tlinha 2 \n")]
        #expect(PastePlanner.plan(reps: reps, mode: .plainText) == .plainText("  linha 1\n\tlinha 2 \n"))
    }

    @Test func plainModeOnFilesPastesTheirPaths() {
        let reps = [fileURLRep("/tmp/a.pdf", item: 0), fileURLRep("/tmp/b.docx", item: 1)]
        #expect(PastePlanner.plan(reps: reps, mode: .plainText) == .plainText("/tmp/a.pdf\n/tmp/b.docx"))
    }

    @Test func plainModeWithoutTextFallsBackToOriginalRepresentations() {
        let image = [RawRepresentation(itemIndex: 0, typeOrder: 0, uti: PasteboardTypes.png, data: Data([1, 2, 3]))]
        #expect(PastePlanner.plan(reps: image, mode: .plainText) == .representations(image))
    }
}

@Suite("KeyShortcut")
struct KeyShortcutTests {
    @Test func defaultIsShiftCommandV() {
        #expect(KeyShortcut.default.displayString == "⇧⌘V")
        #expect(KeyShortcut.default.isValid)
    }

    @Test func storedRoundTrips() {
        let s = KeyShortcut(keyCode: 8, modifiers: KeyShortcut.cmdKey | KeyShortcut.optionKey)
        #expect(KeyShortcut(stored: s.stored) == s)
        #expect(s.displayString == "⌥⌘C")
    }

    @Test func shortcutWithoutCommandControlOrOptionIsRejected() {
        #expect(!KeyShortcut(keyCode: 9, modifiers: KeyShortcut.shiftKey).isValid)
        #expect(KeyShortcut(stored: "9:512") == nil)
        #expect(KeyShortcut(stored: "lixo") == nil)
    }
}

@Suite("TextHeuristics")
struct TextHeuristicsTests {
    @Test func detectsCodeButNotProse() {
        #expect(TextHeuristics.looksLikeCode("func f() {\n    let x = 1\n    return x\n}"))
        #expect(TextHeuristics.looksLikeCode("<div class=\"a\">oi</div>"))
        #expect(!TextHeuristics.looksLikeCode("Receita de bolo de cenoura.\nMisture tudo e asse por 40 minutos."))
        #expect(!TextHeuristics.looksLikeCode("olá"))
    }

    @Test func stripHTMLKeepsVisibleTextOnly() {
        #expect(TextHeuristics.stripHTML("<p>Olá <b>mundo</b>&nbsp;&amp; cia</p>") == "Olá mundo & cia")
        #expect(TextHeuristics.stripHTML("<br><hr>") == nil)
    }

    @Test func hexColorParsesShortAndLongForms() throws {
        let c = try #require(TextHeuristics.hexColor("#f80"))
        #expect(abs(c.r - 1) < 0.001 && abs(c.g - 0.533) < 0.01 && c.b == 0 && c.a == 1)
        #expect(TextHeuristics.hexColor("#11223344")?.a == 0x44 / 255.0)
        #expect(TextHeuristics.hexColor("123456") == nil)
        #expect(TextHeuristics.hexColor("#12") == nil)
    }
}
