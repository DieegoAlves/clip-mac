import Foundation

/// Coleção nomeada de itens fixados (referências; o conteúdo continua no histórico).
public struct Pinboard: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var position: Int
    public var createdAt: Date

    public init(id: UUID = UUID(), name: String, position: Int = 0, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.position = position
        self.createdAt = createdAt
    }
}
