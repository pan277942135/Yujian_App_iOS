import Foundation
import Security

struct YujianLoginResponse: Decodable, Sendable {
    let accessToken: String

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
    }
}

struct YujianRegisterResponse: Decodable, Sendable {
    let userID: String
    let username: String

    enum CodingKeys: String, CodingKey {
        case userID = "user_id"
        case username
    }
}

struct CatchSyncPayload: Sendable {
    let clientRecordID: String
    let confidence: Double
    let modelVersion: String
    let capturedAt: Date
    let lengthCentimeters: Double?
    let weightKilograms: Double?
    let location: String?
    let story: String?
    let imageJPEG: Data
}

struct RemoteCatchRecord: Decodable, Sendable {
    let id: String
    let imageURL: String
    let speciesID: String
    let speciesName: String
    let confidence: Double
    let modelVersion: String
    let lengthCentimeters: Double?
    let weightKilograms: Double?
    let location: String?
    let story: String?
    let clientRecordID: String?
    let capturedAt: String

    enum CodingKeys: String, CodingKey {
        case id
        case imageURL = "image_url"
        case speciesID = "species_id"
        case speciesName = "species_name"
        case confidence
        case modelVersion = "model_version"
        case lengthCentimeters = "length_cm"
        case weightKilograms = "weight_kg"
        case location
        case story
        case clientRecordID = "client_record_id"
        case capturedAt = "captured_at"
    }
}

private struct LoginRequestBody: Encodable {
    let username: String
    let password: String
}

private struct RegisterRequestBody: Encodable {
    let username: String
    let password: String
    let nickname: String
}

private struct CatchCreateRequestBody: Encodable {
    let imageUploadID: String
    let speciesID: String
    let speciesName: String
    let confidence: Double
    let modelVersion: String
    let capturedAt: Date
    let lengthCM: Double?
    let weightKG: Double?
    let location: String?
    let story: String?
    let clientRecordID: String

    enum CodingKeys: String, CodingKey {
        case imageUploadID = "image_upload_id"
        case speciesID = "species_id"
        case speciesName = "species_name"
        case confidence
        case modelVersion = "model_version"
        case capturedAt = "captured_at"
        case lengthCM = "length_cm"
        case weightKG = "weight_kg"
        case location
        case story
        case clientRecordID = "client_record_id"
    }
}

private struct CatchUploadResponse: Decodable {
    let imageUploadID: String

    enum CodingKeys: String, CodingKey {
        case imageUploadID = "image_upload_id"
    }
}

private struct CatchCreateResponse: Decodable {
    let catchID: String
    let saved: Bool
    let catchRecord: RemoteCatchRecord

    enum CodingKeys: String, CodingKey {
        case catchID = "catch_id"
        case saved
        case catchRecord = "catch"
    }
}

actor YujianAccountAPI {
    static let shared = YujianAccountAPI()

    private let baseURL: URL
    private let session: URLSession

    init(baseURL: URL = FishKnowledgeConfiguration.baseURL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
    }

    func login(username: String, password: String) async throws -> YujianLoginResponse {
        let body = try JSONEncoder().encode(LoginRequestBody(username: username, password: password))
        return try await send(
            YujianLoginResponse.self,
            method: "POST",
            pathComponents: ["api", "v1", "auth", "login"],
            body: body
        )
    }

    func register(username: String, password: String, nickname: String) async throws -> YujianRegisterResponse {
        let body = try JSONEncoder().encode(RegisterRequestBody(
            username: username,
            password: password,
            nickname: nickname
        ))
        return try await send(
            YujianRegisterResponse.self,
            method: "POST",
            pathComponents: ["api", "v1", "auth", "register"],
            body: body
        )
    }

    func syncCatch(
        token: String,
        payload: CatchSyncPayload,
        species: RemoteFishSpecies
    ) async throws -> RemoteCatchRecord {
        if let existing = try await findCatch(token: token, clientRecordID: payload.clientRecordID) {
            try validate(existing, payload: payload, species: species)
            let reread = try await readCatch(token: token, catchID: existing.id)
            try validate(reread, payload: payload, species: species)
            guard reread.imageURL == existing.imageURL else { throw YujianAPIError.readbackMismatch }
            return reread
        }

        let upload = try await uploadImage(token: token, jpeg: payload.imageJPEG)
        let body = CatchCreateRequestBody(
            imageUploadID: upload.imageUploadID,
            speciesID: species.id,
            speciesName: species.nameCN,
            confidence: payload.confidence,
            modelVersion: payload.modelVersion,
            capturedAt: payload.capturedAt,
            lengthCM: payload.lengthCentimeters,
            weightKG: payload.weightKilograms,
            location: payload.location,
            story: payload.story,
            clientRecordID: payload.clientRecordID
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let encodedBody = try encoder.encode(body)
        let response = try await send(
            CatchCreateResponse.self,
            method: "POST",
            pathComponents: ["api", "v1", "catches"],
            token: token,
            body: encodedBody
        )
        guard response.saved, response.catchID == response.catchRecord.id else {
            throw YujianAPIError.invalidResponse
        }
        try validate(response.catchRecord, payload: payload, species: species)

        let reread = try await readCatch(token: token, catchID: response.catchID)
        try validate(reread, payload: payload, species: species)
        guard reread.imageURL == response.catchRecord.imageURL else { throw YujianAPIError.readbackMismatch }
        return reread
    }

    private func uploadImage(token: String, jpeg: Data) async throws -> CatchUploadResponse {
        guard !jpeg.isEmpty, jpeg.count <= 25 * 1024 * 1024 else {
            throw YujianAPIError.imageSizeRejected
        }
        let boundary = "YujianCatch-\(UUID().uuidString)"
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"image\"; filename=\"catch.jpg\"\r\n".utf8))
        body.append(Data("Content-Type: image/jpeg\r\n\r\n".utf8))
        body.append(jpeg)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))

        var request = URLRequest(
            url: endpoint(["api", "v1", "catches", "upload-image"]),
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 90
        )
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = body
        return try await decode(CatchUploadResponse.self, request: request)
    }

    private func findCatch(token: String, clientRecordID: String) async throws -> RemoteCatchRecord? {
        guard isSafePathComponent(clientRecordID) else { throw YujianAPIError.invalidResponse }
        var request = URLRequest(
            url: endpoint(["api", "v1", "catches", "by-client-record", clientRecordID]),
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 20
        )
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw YujianAPIError.invalidResponse }
        if response.statusCode == 404 { return nil }
        guard (200..<300).contains(response.statusCode) else {
            throw YujianAPIError.httpStatus(response.statusCode)
        }
        return try JSONDecoder().decode(RemoteCatchRecord.self, from: data)
    }

    private func readCatch(token: String, catchID: String) async throws -> RemoteCatchRecord {
        guard isSafePathComponent(catchID) else { throw YujianAPIError.invalidResponse }
        var request = URLRequest(
            url: endpoint(["api", "v1", "catches", catchID]),
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 20
        )
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return try await decode(RemoteCatchRecord.self, request: request)
    }

    private func send<Response: Decodable>(
        _ type: Response.Type,
        method: String,
        pathComponents: [String],
        token: String? = nil,
        body: Data
    ) async throws -> Response {
        var request = URLRequest(
            url: endpoint(pathComponents),
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 30
        )
        request.httpMethod = method
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return try await decode(type, request: request)
    }

    private func decode<Response: Decodable>(
        _ type: Response.Type,
        request: URLRequest
    ) async throws -> Response {
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw YujianAPIError.invalidResponse }
        guard (200..<300).contains(response.statusCode) else {
            throw YujianAPIError.httpStatus(response.statusCode)
        }
        return try JSONDecoder().decode(type, from: data)
    }

    private func endpoint(_ components: [String]) -> URL {
        components.reduce(baseURL) { $0.appendingPathComponent($1) }
    }

    private func isSafePathComponent(_ value: String) -> Bool {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")
        return !value.isEmpty && value.unicodeScalars.allSatisfy(allowed.contains)
    }

    private func validate(
        _ record: RemoteCatchRecord,
        payload: CatchSyncPayload,
        species: RemoteFishSpecies
    ) throws {
        guard record.clientRecordID == payload.clientRecordID,
              record.speciesID == species.id,
              record.speciesName == species.nameCN,
              record.modelVersion == payload.modelVersion,
              abs(record.confidence - payload.confidence) < 0.000_001,
              record.lengthCentimeters == payload.lengthCentimeters,
              record.weightKilograms == payload.weightKilograms,
              record.location == payload.location,
              record.story == payload.story,
              capturedDate(record.capturedAt, matches: payload.capturedAt),
              !record.imageURL.isEmpty
        else {
            throw YujianAPIError.readbackMismatch
        }
    }

    private func capturedDate(_ value: String, matches expected: Date) -> Bool {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        guard let actual = fractional.date(from: value) ?? standard.date(from: value) else { return false }
        return abs(actual.timeIntervalSince(expected)) < 1
    }
}

enum YujianAPIError: Error {
    case httpStatus(Int)
    case invalidResponse
    case invalidLocalPhoto
    case imageSizeRejected
    case readbackMismatch

    var userMessage: String {
        switch self {
        case .httpStatus(401): "账号或密码错误，或登录已失效。请检查账号后重试。"
        case .httpStatus(409): "服务器检测到重复项。新账号请换用户名；同步冲突请核对客户端记录 ID。"
        case .httpStatus(413): "服务端拒绝了过大的照片；请使用较小的照片后重试。"
        case .httpStatus(let status): "服务端请求失败（HTTP \(status)）。"
        case .invalidResponse: "服务器返回的数据无法确认，请稍后查看远端记录。"
        case .invalidLocalPhoto: "本机照片无法解码或转换为 JPEG，鱼获仍保留在本机。"
        case .imageSizeRejected: "照片为空或超过 25 MB，无法上传。"
        case .readbackMismatch: "服务端保存后的鱼获数据与本地记录不一致，未标记同步完成。"
        }
    }
}

enum AccountTokenKeychain {
    private static let service = "com.yujian.ai.ios.account"
    private static let account = "access-token"

    static func load() throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess,
              let data = result as? Data,
              let token = String(data: data, encoding: .utf8)
        else {
            throw AccountTokenError.keychain(status)
        }
        return token
    }

    static func save(_ token: String) throws {
        let data = Data(token.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var insert = query
            insert[kSecValueData as String] = data
            let insertStatus = SecItemAdd(insert as CFDictionary, nil)
            guard insertStatus == errSecSuccess else { throw AccountTokenError.keychain(insertStatus) }
        } else if status != errSecSuccess {
            throw AccountTokenError.keychain(status)
        }
    }

    static func delete() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw AccountTokenError.keychain(status)
        }
    }
}

private enum AccountTokenError: Error {
    case keychain(OSStatus)
}
