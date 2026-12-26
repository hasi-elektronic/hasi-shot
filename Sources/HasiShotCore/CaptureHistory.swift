import Foundation

/// Die letzten Aufnahmen, neueste zuerst, mit fester Obergrenze.
/// Generisch, damit die App ihr Bild samt Annotationen ablegen kann und der Kern ohne AppKit testbar bleibt.
public struct CaptureHistory<Item> {
    public let limit: Int
    public private(set) var items: [Item] = []

    public init(limit: Int = 10) { self.limit = max(1, limit) }

    /// Neu oben einfügen. `sameAs`: ersetzt einen vorhandenen Eintrag derselben Aufnahme statt ihn doppelt zu führen.
    public mutating func push(_ item: Item, sameAs: ((Item) -> Bool)? = nil) {
        if let sameAs, let i = items.firstIndex(where: sameAs) { items.remove(at: i) }
        items.insert(item, at: 0)
        if items.count > limit { items.removeLast(items.count - limit) }
    }

    public var latest: Item? { items.first }
    public var isEmpty: Bool { items.isEmpty }
}
