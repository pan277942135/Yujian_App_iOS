import Foundation

struct HomeEntry: Sendable, Identifiable {
    let id: String
    let server: String?
    let capturedAt: Date
    let speciesID: String?
    let speciesKey: String
    var speciesName = ""
    var imageFileName: String?
    var imageSHA256: String?
    var contourRevision: String?
    var weight: Double?
    var length: Double?
}

struct HomeArchive: Sendable {
    let rows: [HomeEntry]
    let species, days: Int
    let index: HomeRowIndex

    init(_ entries: [HomeEntry]) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        var seen = Set<String>(), clients = Set<String>(), kinds = Set<String>()
        var dates = Set<Date>()
        let sorted = entries.sorted {
            $0.capturedAt == $1.capturedAt ? $0.id < $1.id : $0.capturedAt > $1.capturedAt
        }
        rows = sorted.filter { item in
            let key = item.server.map { "remote:"+$0 } ?? "local:"+item.id
            guard !clients.contains(item.id), seen.insert(key).inserted else { return false }
            clients.insert(item.id)
            let kind = item.speciesID ?? item.speciesKey
            if !kind.isEmpty { kinds.insert(kind) }
            dates.insert(cal.startOfDay(for: item.capturedAt))
            return true
        }
        species = kinds.count
        days = dates.count
        index = HomeRowIndex(ids: rows.map(\.id), digests: rows.map(\.imageSHA256))
    }
}
