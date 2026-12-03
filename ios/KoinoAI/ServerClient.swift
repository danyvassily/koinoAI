import Foundation
import Security

struct ServerHealth: Decodable, Sendable, Equatable {
    let status: String
    let inferenceReady: Bool

    enum CodingKeys: String, CodingKey {
        case status
        case inferenceReady = "inference_ready"
    }
}

struct ServerModel: Decodable, Sendable, Identifiable, Equatable {
    let id: String
    let object: String?
    let ownedBy: String?

    enum CodingKeys: String, CodingKey {
        case id
        case object
        case ownedBy = "owned_by"
    }
}

private struct ServerModelsResponse: Decodable, Sendable {
    let data: [ServerModel]
}

enum ServerClientError: LocalizedError, Equatable {
    case invalidBaseURL
    case missingToken
    case invalidResponse
    case httpStatus(Int)

    var errorDescription: String? {
        switch self {
        case .invalidBaseURL: "URL du serveur invalide. Utilisez http:// ou https:// avec un hôte."
        case .missingToken: "Un token API est requis pour lister les modèles."
        case .invalidResponse: "Réponse du serveur invalide."
        case .httpStatus(let status): "Le serveur a répondu avec le statut HTTP \(status)."
        }
    }
}

struct ServerClient: Sendable {
    let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    static func endpoint(baseURL: String, path: String) throws -> URL {
        let value = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: value),
              components.user == nil,
              components.password == nil,
              ["http", "https"].contains(components.scheme?.lowercased()),
              components.host != nil else {
            throw ServerClientError.invalidBaseURL
        }
        let prefix = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        components.path = "/" + (prefix.isEmpty ? "" : prefix + "/") + path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        components.query = nil
        components.fragment = nil
        guard let url = components.url else { throw ServerClientError.invalidBaseURL }
        return url
    }

    func health(baseURL: String) async throws -> ServerHealth {
        let request = URLRequest(url: try Self.endpoint(baseURL: baseURL, path: "/health"))
        return try await decode(request)
    }

    func models(baseURL: String, token: String) async throws -> [ServerModel] {
        let normalizedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedToken.isEmpty else { throw ServerClientError.missingToken }
        var request = URLRequest(url: try Self.endpoint(baseURL: baseURL, path: "/v1/models"))
        request.setValue("Bearer \(normalizedToken)", forHTTPHeaderField: "Authorization")
        let payload: ServerModelsResponse = try await decode(request)
        return payload.data
    }

    private func decode<T: Decodable>(_ request: URLRequest) async throws -> T {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ServerClientError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw ServerClientError.httpStatus(http.statusCode)
        }
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw ServerClientError.invalidResponse }
    }
}

struct ServerTokenStore: Sendable {
    private static let service = "studio.koino.ai.server"
    private static let account = "api-token"

    func read() throws -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw Error.status(status) }
        guard let data = result as? Data, let value = String(data: data, encoding: .utf8) else {
            throw Error.invalidData
        }
        return value
    }

    func save(_ token: String) throws {
        let normalized = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty, normalized.count <= 4096, let data = normalized.data(using: .utf8) else {
            throw Error.invalidToken
        }
        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if updateStatus == errSecItemNotFound {
            var item = baseQuery
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let addStatus = SecItemAdd(item as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw Error.status(addStatus) }
        } else if updateStatus != errSecSuccess {
            throw Error.status(updateStatus)
        }
    }

    func delete() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Error.status(status) }
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: Self.account
        ]
    }

    enum Error: LocalizedError {
        case invalidToken
        case invalidData
        case status(OSStatus)

        var errorDescription: String? {
            switch self {
            case .invalidToken: "Le token du serveur est vide ou trop long."
            case .invalidData: "Le token du serveur enregistré est illisible."
            case .status(let status): "Keychain : erreur \(status)."
            }
        }
    }
}
