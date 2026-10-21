// Ferramenta de desenvolvimento: escreve no clipboard REAL (NSPasteboard.general) para testar a captura.
//
//   swift Scripts/dev-pb.swift text "olá"
//   swift Scripts/dev-pb.swift html "<b>negrito</b>" "negrito"        # html + texto puro (como o Safari)
//   swift Scripts/dev-pb.swift image caminho/foto.png                  # public.png + public.tiff
//   swift Scripts/dev-pb.swift pdf caminho/doc.pdf                     # com.adobe.pdf (página/seleção)
//   swift Scripts/dev-pb.swift file caminho/a.docx [outro…]            # file-url, como o Finder ao copiar
//   swift Scripts/dev-pb.swift concealed "senha"                       # texto + org.nspasteboard.ConcealedType
//   swift Scripts/dev-pb.swift transient "token"                       # texto + org.nspasteboard.TransientType
//   swift Scripts/dev-pb.swift custom                                  # tipo proprietário com.vendor.demo
//   swift Scripts/dev-pb.swift dump                                    # lista os tipos/bytes atuais
import AppKit

let args = Array(CommandLine.arguments.dropFirst())
guard let cmd = args.first else { print("uso: dev-pb.swift <text|html|image|pdf|file|concealed|transient|custom|dump> …"); exit(2) }
let pb = NSPasteboard.general
let rest = Array(args.dropFirst())

func type(_ s: String) -> NSPasteboard.PasteboardType { NSPasteboard.PasteboardType(s) }

switch cmd {
case "text":
    pb.clearContents(); pb.setString(rest.first ?? "texto de teste", forType: .string)
case "html":
    let item = NSPasteboardItem()
    item.setString(rest.first ?? "<b>oi</b>", forType: .html)
    item.setString(rest.count > 1 ? rest[1] : "oi", forType: .string)
    pb.clearContents(); pb.writeObjects([item])
case "image":
    guard let p = rest.first, let img = NSImage(contentsOfFile: p) else { print("imagem inválida"); exit(1) }
    pb.clearContents(); pb.writeObjects([img])
case "pdf":
    guard let p = rest.first, let data = FileManager.default.contents(atPath: p) else { print("pdf inválido"); exit(1) }
    let item = NSPasteboardItem()
    item.setData(data, forType: .pdf)
    pb.clearContents(); pb.writeObjects([item])
case "file":
    let urls = rest.map { URL(fileURLWithPath: $0) as NSURL }
    pb.clearContents(); pb.writeObjects(urls)
case "concealed", "transient":
    let item = NSPasteboardItem()
    item.setString(rest.first ?? "segredo", forType: .string)
    item.setData(Data(), forType: type(cmd == "concealed" ? "org.nspasteboard.ConcealedType" : "org.nspasteboard.TransientType"))
    pb.clearContents(); pb.writeObjects([item])
case "custom":
    let item = NSPasteboardItem()
    item.setData(Data([0xCA, 0xFE, 0xBA, 0xBE, 1, 2, 3]), forType: type("com.vendor.demo-proprietary"))
    item.setString("fallback legível", forType: .string)
    pb.clearContents(); pb.writeObjects([item])
case "dump":
    for (i, item) in (pb.pasteboardItems ?? []).enumerated() {
        for t in item.types { print("item \(i)  \(t.rawValue)  \(item.data(forType: t)?.count ?? -1) bytes") }
    }
default:
    print("comando desconhecido: \(cmd)"); exit(2)
}
print("ok: \(cmd) → changeCount \(pb.changeCount)")
