import Foundation

public struct LogSpyRingBuffer<Element: Sendable>: Sendable {
    public struct Entry: Sendable {
        public let id: String
        public let item: Element
    }

    public let maxItems: Int
    private var entries: [Entry] = []

    public init(maxItems: Int = 5000) {
        self.maxItems = max(0, maxItems)
    }

    public var count: Int {
        entries.count
    }

    public mutating func append(id: String, item: Element) {
        guard maxItems > 0 else { return }
        entries.append(Entry(id: id, item: item))
        if entries.count > maxItems {
            entries.removeFirst(entries.count - maxItems)
        }
    }

    public func since(latestId: String?) -> [Element] {
        guard let latestId, !latestId.isEmpty,
              let index = entries.firstIndex(where: { $0.id == latestId }) else {
            return entries.map(\.item)
        }
        let next = entries.index(after: index)
        guard next < entries.endIndex else { return [] }
        return entries[next...].map(\.item)
    }

    public mutating func clear() {
        entries.removeAll(keepingCapacity: false)
    }
}
