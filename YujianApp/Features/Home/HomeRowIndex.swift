/// A value snapshot for one ordered projection. Keep the first match for
/// duplicate legacy IDs, as the previous first(where:) lookups did.
struct HomeRowIndex {
    let ids: [String]
    let digests: [String?]
    private let offsets: [String: Int]

    init(ids: [String], digests: [String?]) {
        precondition(ids.count == digests.count)
        self.ids = ids
        self.digests = digests
        offsets = Dictionary(zip(ids, ids.indices), uniquingKeysWith: { first, _ in first })
    }

    subscript(id: String) -> Int? { offsets[id] }

    func photoOffset(_ key: String) -> Int? {
        guard key.hasPrefix("photo:") else { return nil }
        return offsets[String(key.dropFirst(6))]
    }
}
