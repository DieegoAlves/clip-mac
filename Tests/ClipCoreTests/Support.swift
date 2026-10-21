import Foundation
import ClipCore

func rep(_ uti: String, _ s: String, item: Int = 0, order: Int = 0) -> RawRepresentation {
    RawRepresentation(itemIndex: item, typeOrder: order, uti: uti, data: Data(s.utf8))
}

func fileURLRep(_ path: String, item: Int = 0, order: Int = 0) -> RawRepresentation {
    rep(PasteboardTypes.fileURL, URL(fileURLWithPath: path).absoluteString, item: item, order: order)
}
