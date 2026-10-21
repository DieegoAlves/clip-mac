import Foundation

/// Tipo derivado, só para preview/filtro. Nunca decide se algo é capturado como blob bruto.
public enum ClipKind: String, Codable, Sendable, CaseIterable {
    case text, richText, image, pdf, document, file, link, color, other
}

/// Uma linha por (NSPasteboardItem, UTI) — bytes brutos, sem conversão.
public struct RawRepresentation: Equatable, Sendable {
    public var itemIndex: Int
    public var typeOrder: Int
    public var uti: String
    public var data: Data

    public init(itemIndex: Int, typeOrder: Int, uti: String, data: Data) {
        self.itemIndex = itemIndex
        self.typeOrder = typeOrder
        self.uti = uti
        self.data = data
    }
}

public struct SourceApp: Equatable, Sendable {
    public var bundleID: String?
    public var name: String?
    public init(bundleID: String?, name: String?) {
        self.bundleID = bundleID
        self.name = name
    }
}

/// Metadados de um item do histórico. Não carrega bytes: as representações são lidas só ao colar.
public struct ClipItem: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var createdAt: Date
    public var lastUsedAt: Date
    public var useCount: Int
    public var kind: ClipKind
    public var primaryUTI: String?
    public var isTruncated: Bool
    public var title: String?
    public var previewText: String?
    public var fileName: String?
    public var fileUTI: String?
    public var contentHash: String
    public var sourceBundleID: String?
    public var sourceName: String?
    public var byteSize: Int64

    public init(
        id: UUID = UUID(), createdAt: Date, lastUsedAt: Date, useCount: Int = 1, kind: ClipKind,
        primaryUTI: String?, isTruncated: Bool = false, title: String? = nil, previewText: String? = nil,
        fileName: String? = nil, fileUTI: String? = nil, contentHash: String,
        sourceBundleID: String? = nil, sourceName: String? = nil, byteSize: Int64
    ) {
        self.id = id
        self.createdAt = createdAt
        self.lastUsedAt = lastUsedAt
        self.useCount = useCount
        self.kind = kind
        self.primaryUTI = primaryUTI
        self.isTruncated = isTruncated
        self.title = title
        self.previewText = previewText
        self.fileName = fileName
        self.fileUTI = fileUTI
        self.contentHash = contentHash
        self.sourceBundleID = sourceBundleID
        self.sourceName = sourceName
        self.byteSize = byteSize
    }
}

/// Item novo + os bytes a persistir.
public struct ClipDraft: Sendable {
    public var item: ClipItem
    public var representations: [RawRepresentation]
    public init(item: ClipItem, representations: [RawRepresentation]) {
        self.item = item
        self.representations = representations
    }
}

public struct InsertResult: Sendable {
    public var item: ClipItem
    /// `true` quando o hash já existia: o item existente subiu (lastUsedAt/useCount) e nada novo foi criado.
    public var wasDuplicate: Bool
    public init(item: ClipItem, wasDuplicate: Bool) {
        self.item = item
        self.wasDuplicate = wasDuplicate
    }
}
