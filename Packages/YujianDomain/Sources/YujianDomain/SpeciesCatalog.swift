import Foundation

public struct ModelSpecies: Codable, Equatable, Identifiable, Sendable {
    public let classIndex: Int
    public let speciesKey: String
    public let commonNameZh: String
    public let commonNameEn: String?
    public let status: String

    public var id: String { speciesKey }

    enum CodingKeys: String, CodingKey {
        case classIndex = "class_index"
        case speciesKey = "species_key"
        case commonNameZh = "common_name_zh"
        case commonNameEn = "common_name_en"
        case status
    }
}

public struct ClassMapDocument: Decodable, Sendable {
    public let datasetVersion: String
    public let classes: [ModelSpecies]

    enum CodingKeys: String, CodingKey {
        case datasetVersion = "dataset_version"
        case classes
    }

    public func validatedClasses() throws -> [ModelSpecies] {
        let ordered = classes.sorted { $0.classIndex < $1.classIndex }
        let indexes = ordered.map(\.classIndex)
        let speciesKeys = ordered.map(\.speciesKey)

        guard !datasetVersion.isEmpty,
              !ordered.isEmpty,
              indexes == Array(0..<ordered.count),
              Set(speciesKeys).count == speciesKeys.count,
              ordered.allSatisfy({ !$0.speciesKey.isEmpty && !$0.commonNameZh.isEmpty })
        else {
            throw ModelContractError.invalidClassMap
        }

        return ordered
    }
}

public enum ModelContractError: Error, Equatable {
    case classMapUnavailable
    case invalidClassMap
}

public enum FishClassCatalog {
    public static func load() throws -> ClassMapDocument {
        guard let url = Bundle.module.url(forResource: "class_map", withExtension: "json") else {
            throw ModelContractError.classMapUnavailable
        }

        let data = try Data(contentsOf: url)
        let document = try JSONDecoder().decode(ClassMapDocument.self, from: data)
        _ = try document.validatedClasses()
        return document
    }
}
