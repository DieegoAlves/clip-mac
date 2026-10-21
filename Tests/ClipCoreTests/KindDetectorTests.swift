import Testing
import Foundation
@testable import ClipCore

@Suite("KindDetector — 4 tipos de primeira classe + demais")
struct KindDetectorTests {
    @Test func plainTextIsText() {
        #expect(KindDetector.detect([rep(PasteboardTypes.utf8Text, "olá mundo")]) == .text)
    }

    @Test func textWithHTMLIsRichText() {
        let reps = [rep(PasteboardTypes.html, "<b>oi</b>", order: 0), rep(PasteboardTypes.utf8Text, "oi", order: 1)]
        #expect(KindDetector.detect(reps) == .richText)
    }

    @Test func pngAndTiffAreImage() {
        let reps = [RawRepresentation(itemIndex: 0, typeOrder: 0, uti: PasteboardTypes.png, data: Data([0x89, 0x50])),
                    RawRepresentation(itemIndex: 0, typeOrder: 1, uti: PasteboardTypes.tiff, data: Data([0x49, 0x49]))]
        #expect(KindDetector.detect(reps) == .image)
    }

    @Test func pdfPageIsPDF() {
        let reps = [RawRepresentation(itemIndex: 0, typeOrder: 0, uti: PasteboardTypes.pdf, data: Data("%PDF-1.4".utf8))]
        #expect(KindDetector.detect(reps) == .pdf)
    }

    @Test func pdfFileFromFinderIsPDF() {
        #expect(KindDetector.detect([fileURLRep("/Users/x/Docs/contrato.pdf")]) == .pdf)
    }

    @Test(arguments: ["relatorio.docx", "apresentacao.key", "planilha.xlsx", "texto.pages", "numeros.numbers", "slides.pptx"])
    func documentFileFromFinderIsDocument(name: String) {
        // Finder também põe ícone/nome em outras UTIs; file-url decide.
        let reps = [fileURLRep("/Users/x/Docs/\(name)", order: 0), rep("NSFilenamesPboardType", "<plist/>", order: 1)]
        #expect(KindDetector.detect(reps) == .document)
    }

    @Test func imageFileFromFinderIsImage() {
        #expect(KindDetector.detect([fileURLRep("/Users/x/foto.png")]) == .image)
    }

    @Test func genericFileAndMixedFiles() {
        #expect(KindDetector.detect([fileURLRep("/Users/x/dados.bin")]) == .file)
        #expect(KindDetector.detect([fileURLRep("/x/a.docx", item: 0), fileURLRep("/x/b.pdf", item: 1)]) == .file)
        #expect(KindDetector.detect([fileURLRep("/x/a.docx", item: 0), fileURLRep("/x/b.pages", item: 1)]) == .document)
    }

    @Test func appContentProprietaryTypesAreDocument() {
        let reps = [rep("com.apple.iWork.pages.sffpages-clipboard", "x"), rep(PasteboardTypes.utf8Text, "trecho", order: 1)]
        #expect(KindDetector.detect(reps) == .document)
        #expect(KindDetector.detect([rep("com.microsoft.Word-bin", "x")]) == .document)
    }

    @Test func linkColorAndOther() {
        #expect(KindDetector.detect([rep(PasteboardTypes.utf8Text, "https://example.com/a?b=1")]) == .link)
        #expect(KindDetector.detect([rep(PasteboardTypes.url, "https://example.com")]) == .link)
        #expect(KindDetector.detect([rep(PasteboardTypes.utf8Text, "veja https://example.com")]) == .text)
        #expect(KindDetector.detect([rep(PasteboardTypes.utf8Text, "#1A2b3C")]) == .color)
        #expect(KindDetector.detect([rep(PasteboardTypes.utf8Text, "facade")]) == .text)
        #expect(KindDetector.detect([rep("com.figma.clipboard", "blob")]) == .other)
        #expect(KindDetector.detect([rep("dyn.ah62d4rv4gu8y6y4grf0gn5xbrzw1gydcr7u1e3cytf2gn", "x")]) == .other)
    }
}
