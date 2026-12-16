/// 最近使った順の ID 列
public struct MRUOrder<ID: Hashable> {
    public private(set) var ids: [ID] = []

    public init() {}

    public mutating func touch(_ id: ID) {
        remove(id)
        ids.insert(id, at: 0)
    }

    public mutating func appendIfMissing(_ id: ID) {
        if !ids.contains(id) { ids.append(id) }
    }

    public mutating func remove(_ id: ID) {
        ids.removeAll { $0 == id }
    }

    /// ids の順に並べる。ids にない要素は末尾に入力順で並べる。
    public func sorted<T>(_ items: [T], id: (T) -> ID) -> [T] {
        var rank: [ID: Int] = [:]
        for (i, x) in ids.enumerated() { rank[x] = i }
        let indexed = items.enumerated().map { (offset: $0.offset, item: $0.element, rank: rank[id($0.element)] ?? Int.max) }
        return indexed.sorted { ($0.rank, $0.offset) < ($1.rank, $1.offset) }.map(\.item)
    }
}
