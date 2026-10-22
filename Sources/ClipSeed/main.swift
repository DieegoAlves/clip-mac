import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import ClipCore
import ClipStorage

// clip-seed <dir> <count>            gera <count> itens sintéticos mistos em <dir> (banco novo ou existente)
// clip-seed <dir> --search-bench     mede a busca FTS5 no banco de <dir>
// Mistura: texto 55 %, rich/HTML 12 %, imagem 12 %, PDF 5 %, arquivo (docx/pdf/pages/xlsx/key) 8 %, proprietário 8 %.

let args = CommandLine.arguments
guard args.count >= 3 else {
    FileHandle.standardError.write(Data("uso: clip-seed <dir> <count> | clip-seed <dir> --search-bench\n".utf8))
    exit(2)
}
let dir = URL(fileURLWithPath: args[1], isDirectory: true)
let repo = try ClipRepository(paths: StoragePaths(root: dir))

func now() -> Double { Date().timeIntervalSince1970 }

if args[2] == "--search-bench" {
    let total = try repo.count()
    var rows: [String] = []
    for term in ["relatorio", "receita", "invoice", "reuniao", "Preview", "contrato.pdf", "zzzzqq", "pro", "bolo cenoura"] {
        var times: [Double] = []
        var hits = 0
        for _ in 0..<15 {
            let t0 = now()
            hits = try repo.list(query: term, limit: 41).count
            times.append((now() - t0) * 1000)
        }
        times.sort()
        rows.append(String(format: "  %-14@ hits=%2d  p50=%.1f ms  max=%.1f ms", term as NSString, hits, times[times.count / 2], times.last!))
    }
    var recent: [Double] = []
    for _ in 0..<15 { let t0 = now(); _ = try repo.list(limit: 41); recent.append((now() - t0) * 1000) }
    print("itens=\(total)")
    print(rows.joined(separator: "\n"))
    print(String(format: "  primeira página (sem busca) p50=%.1f ms", recent.sorted()[recent.count / 2]))
    exit(0)
}

guard let count = Int(args[2]) else { exit(2) }
let words = ["relatório", "receita", "reunião", "invoice", "contrato", "bolo", "cenoura", "projeto", "orçamento", "planilha",
             "apresentação", "cliente", "proposta", "senha", "endereço", "telefone", "viagem", "passagem", "fatura", "deploy",
             "branch", "commit", "erro", "log", "token", "pedido", "entrega", "coração", "ação", "pão"]
let apps: [(String, String)] = [("com.apple.Safari", "Safari"), ("com.apple.Notes", "Notas"), ("com.apple.dt.Xcode", "Xcode"),
                                ("com.apple.finder", "Finder"), ("com.apple.Preview", "Preview"), ("com.tinyspeck.slackmacgap", "Slack"),
                                ("com.microsoft.Excel", "Excel"), ("com.apple.iWork.Pages", "Pages")]

func sentence(_ n: Int) -> String { (0..<n).map { _ in words.randomElement()! }.joined(separator: " ") }

func png(_ i: Int) -> Data {
    let w = 96, h = 64
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(red: CGFloat(i % 255) / 255, green: CGFloat((i / 7) % 255) / 255, blue: CGFloat((i / 31) % 255) / 255, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    let out = NSMutableData()
    let d = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, ctx.makeImage()!, nil)
    CGImageDestinationFinalize(d)
    return out as Data
}

func pdf(_ i: Int) -> Data {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 200, height: 280)
    let ctx = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
    ctx.beginPDFPage(nil)
    ctx.setFillColor(CGColor(gray: CGFloat(i % 9) / 10, alpha: 1))
    ctx.fill(CGRect(x: 20, y: 20, width: 160, height: 30))
    ctx.endPDFPage(); ctx.closePDF()
    return data as Data
}

func r(_ uti: String, _ data: Data, order: Int = 0) -> RawRepresentation { RawRepresentation(itemIndex: 0, typeOrder: order, uti: uti, data: data) }

let start = now()
let base = Date().addingTimeInterval(-Double(count) * 30)
var stored = 0
for i in 0..<count {
    let app = apps[i % apps.count]
    let when = base.addingTimeInterval(Double(i) * 30)
    let roll = Double(i % 100)
    var reps: [RawRepresentation]
    switch roll {
    case 0..<55:
        reps = [r(PasteboardTypes.utf8Text, Data("\(sentence(Int.random(in: 3...40))) #\(i)".utf8))]
    case 55..<67:
        let t = "\(sentence(8)) #\(i)"
        reps = [r(PasteboardTypes.html, Data("<p><b>\(t)</b></p>".utf8)), r(PasteboardTypes.rtf, Data("{\\rtf1 \(t)}".utf8), order: 1), r(PasteboardTypes.utf8Text, Data(t.utf8), order: 2)]
    case 67..<79:
        reps = [r(PasteboardTypes.png, png(i))]
    case 79..<84:
        reps = [r(PasteboardTypes.pdf, pdf(i))]
    case 84..<92:
        let ext = ["docx", "pdf", "pages", "xlsx", "key", "numbers"][i % 6]
        let url = URL(fileURLWithPath: "/Users/teste/Documentos/\(words[i % words.count])-\(i).\(ext)")
        reps = [r(PasteboardTypes.fileURL, Data(url.absoluteString.utf8))]
    default:
        var blob = Data(count: Int.random(in: 1_000...120_000))
        blob.withUnsafeMutableBytes { p in for j in stride(from: 0, to: p.count, by: 997) { p[j] = UInt8(truncatingIfNeeded: i &+ j) } }
        reps = [r("com.vendor.proprietary-\(i % 5)", blob), r(PasteboardTypes.utf8Text, Data("célula \(i)".utf8), order: 1)]
    }
    guard let draft = ClipBuilder.makeDraft(from: reps, source: SourceApp(bundleID: app.0, name: app.1), now: when) else { continue }
    _ = try repo.insertOrBump(draft, now: when)
    stored += 1
    if i % 2000 == 1999 { FileHandle.standardError.write(Data("  \(i + 1)/\(count)\n".utf8)) }
}
print(String(format: "gerados %d itens em %.1f s → %@", stored, now() - start, dir.path))
