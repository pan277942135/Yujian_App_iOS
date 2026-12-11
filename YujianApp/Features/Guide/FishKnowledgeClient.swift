import Foundation
import YujianDomain

enum FishKnowledgeConfiguration {
    static let baseURL: URL = {
        let configuredValue = Bundle.main.object(forInfoDictionaryKey: "YUJIAN_FISH_KNOWLEDGE_BASE_URL") as? String
        if let configuredValue,
           let configuredURL = URL(string: configuredValue),
           configuredURL.scheme?.lowercased() == "https",
           configuredURL.host != nil {
            return configuredURL
        }
        return URL(string: "https://81.71.1.11")!
    }()
}

struct FishGuideSpecies: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let category: String
    let summary: String
    let speciesKey: String?
    let coverURL: URL?

    var isRemote: Bool { speciesKey == nil }

    init(remote: RemoteFishSpecies, baseURL: URL) {
        id = remote.id
        name = remote.nameCN
        category = remote.category
        summary = remote.summary
        speciesKey = nil
        coverURL = remote.coverImage.flatMap { rawURL in
            guard let resolvedURL = URL(string: rawURL, relativeTo: baseURL)?.absoluteURL,
                  resolvedURL.scheme?.lowercased() == "https"
            else {
                return nil
            }
            return resolvedURL
        }
    }

    init(offline species: ModelSpecies) {
        id = species.speciesKey
        name = species.commonNameZh
        category = "离线模型鱼种"
        summary = "此条目来自离线识别模型类别目录。"
        speciesKey = species.speciesKey
        coverURL = nil
    }
}

struct RemoteFishSpecies: Decodable, Sendable {
    let id: String
    let nameCN: String
    let category: String
    let coverImage: String?
    let summary: String

    enum CodingKeys: String, CodingKey {
        case id
        case nameCN = "name_cn"
        case category
        case coverImage = "cover_image"
        case summary
    }
}

struct RemoteFishSpeciesDetail: Decodable, Sendable {
    let species: Species
    let gallery: Gallery
    let profile: Profile
    let fishing: Fishing
    let videos: [Video]
    let similarity: [Similarity]

    struct Species: Decodable, Sendable {
        let id: String
        let nameCN: String
        let alias: [String]
        let scientificName: String?
        let category: String
        let family: String?
        let genus: String?
        let summary: String

        enum CodingKeys: String, CodingKey {
            case id
            case nameCN = "name_cn"
            case alias
            case scientificName = "scientific_name"
            case category
            case family
            case genus
            case summary
        }
    }

    struct Gallery: Decodable, Sendable {
        let images: [Image]
    }

    struct Image: Decodable, Identifiable, Sendable {
        let id: Int
        let url: String
        let title: String?
    }

    struct Profile: Decodable, Sendable {
        let bodyShape: String?
        let features: [String]
        let habitat: [String]
        let food: String?
        let season: [String]

        enum CodingKeys: String, CodingKey {
            case bodyShape = "body_shape"
            case features
            case habitat
            case food
            case season
        }
    }

    struct Fishing: Decodable, Sendable {
        let waterLayer: String?
        let season: [String]
        let bait: [String]
        let method: [String]
        let summary: String

        enum CodingKeys: String, CodingKey {
            case waterLayer = "water_layer"
            case season
            case bait
            case method
            case summary
        }
    }

    struct Video: Decodable, Identifiable, Sendable {
        let id: Int
        let title: String
        let videoURL: String

        enum CodingKeys: String, CodingKey {
            case id
            case title
            case videoURL = "video_url"
        }
    }

    struct Similarity: Decodable, Identifiable, Sendable {
        var id: String { similarSpeciesID }
        let similarSpeciesID: String
        let similarSpeciesNameCN: String
        let difference: String

        enum CodingKeys: String, CodingKey {
            case similarSpeciesID = "similar_species_id"
            case similarSpeciesNameCN = "similar_species_name_cn"
            case difference
        }
    }
}

actor FishKnowledgeClient {
    static let shared = FishKnowledgeClient()

    private let baseURL: URL
    private let session: URLSession

    init(
        baseURL: URL = FishKnowledgeConfiguration.baseURL,
        session: URLSession = .shared
    ) {
        self.baseURL = baseURL
        self.session = session
    }

    func listSpecies() async throws -> [RemoteFishSpecies] {
        try await get([RemoteFishSpecies].self, pathComponents: ["api", "v1", "fish", "species"])
    }

    func detail(for speciesID: String) async throws -> RemoteFishSpeciesDetail {
        let allowedIDCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")
        guard !speciesID.isEmpty,
              speciesID.unicodeScalars.allSatisfy(allowedIDCharacters.contains)
        else {
            throw FishKnowledgeError.invalidSpeciesID
        }
        return try await get(
            RemoteFishSpeciesDetail.self,
            pathComponents: ["api", "v1", "fish", "species", speciesID, "detail"]
        )
    }

    private func get<Response: Decodable>(
        _ type: Response.Type,
        pathComponents: [String]
    ) async throws -> Response {
        let url = pathComponents.reduce(baseURL) { $0.appendingPathComponent($1) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse,
              (200..<300).contains(response.statusCode)
        else {
            throw FishKnowledgeError.invalidResponse
        }
        return try JSONDecoder().decode(type, from: data)
    }
}

private enum FishKnowledgeError: Error {
    case invalidSpeciesID
    case invalidResponse
}
