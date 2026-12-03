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
    case remoteError(String)
    case insecureRemoteURL

    var errorDescription: String? {
        switch self {
        case .invalidBaseURL: "URL du serveur invalide. Utilisez http:// ou https:// avec un hôte."
        case .missingToken: "Un token API est requis pour lister les modèles."
        case .invalidResponse: "Réponse du serveur invalide."
        case .httpStatus(let status): "Le serveur a répondu avec le statut HTTP \(status)."
        case .remoteError(let message): message
        case .insecureRemoteURL: "Une adresse HTTP distante doit passer par Tailscale (*.ts.net) ou HTTPS."
        }
    }
}

enum ServerEndpointKind: Equatable {
    case loopback
    case tailscaleMagicDNS
    case tailscaleIPv4
    case tailscaleIPv6
    case secureRemote

    var label: String {
        switch self {
        case .loopback: "Boucle locale"
        case .tailscaleMagicDNS: "Tailscale · MagicDNS"
        case .tailscaleIPv4: "Tailscale · IPv4 tailnet"
        case .tailscaleIPv6: "Tailscale · IPv6 tailnet"
        case .secureRemote: "HTTPS distant"
        }
    }

    var symbol: String {
        switch self {
        case .loopback: "internaldrive"
        case .tailscaleMagicDNS, .tailscaleIPv4, .tailscaleIPv6: "network"
        case .secureRemote: "lock.shield"
        }
    }
}

struct ServerChatMessage: Encodable, Sendable, Equatable {
    let role: String
    let content: String
}

private struct ServerChatRequest: Encodable {
    let model: String
    let messages: [ServerChatMessage]
    let stream: Bool
    let temperature: Float
    let maxTokens: UInt32

    enum CodingKeys: String, CodingKey {
        case model
        case messages
        case stream
        case temperature
        case maxTokens = "max_tokens"
    }
}

private struct ServerChatResponse: Decodable {
    struct Choice: Decodable {
        struct Message: Decodable { let content: String? }
        let message: Message
    }
    let choices: [Choice]
}

private struct ServerChatChunk: Decodable {
    struct Choice: Decodable {
        struct Delta: Decodable { let content: String? }
        let delta: Delta
    }
    struct RemoteError: Decodable { let message: String }
    let choices: [Choice]?
    let error: RemoteError?
}

struct ServerClient: Sendable {
    let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    static func endpointKind(baseURL: String) throws -> ServerEndpointKind {
        let components = try baseComponents(baseURL: baseURL)
        let host = normalizedHost(components.host ?? "")
        if isLoopback(host) { return .loopback }
        if host.hasSuffix(".ts.net") { return .tailscaleMagicDNS }
        if isTailscaleIPv4(host) { return .tailscaleIPv4 }
        if isTailscaleIPv6(host) { return .tailscaleIPv6 }
        if components.scheme?.lowercased() == "https" { return .secureRemote }
        throw ServerClientError.insecureRemoteURL
    }

    static func endpoint(baseURL: String, path: String) throws -> URL {
        var components = try baseComponents(baseURL: baseURL)
        _ = try endpointKind(baseURL: baseURL)
        let prefix = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        components.path = "/" + (prefix.isEmpty ? "" : prefix + "/") + path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        components.query = nil
        components.fragment = nil
        guard let url = components.url else { throw ServerClientError.invalidBaseURL }
        return url
    }

    private static func baseComponents(baseURL: String) throws -> URLComponents {
        let value = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: value),
              components.user == nil,
              components.password == nil,
              ["http", "https"].contains(components.scheme?.lowercased()),
              components.host != nil else {
            throw ServerClientError.invalidBaseURL
        }
        return components
    }

    private static func normalizedHost(_ host: String) -> String {
        host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }

    private static func isLoopback(_ host: String) -> Bool {
        if ["localhost", "::1"].contains(host) { return true }
        let octets = host.split(separator: ".").compactMap { Int($0) }
        return octets.count == 4 && octets.allSatisfy({ (0...255).contains($0) }) && octets[0] == 127
    }

    private static func isTailscaleIPv4(_ host: String) -> Bool {
        let octets = host.split(separator: ".").compactMap { Int($0) }
        guard octets.count == 4, octets.allSatisfy({ (0...255).contains($0) }) else { return false }
        return octets[0] == 100 && (64...127).contains(octets[1])
    }

    private static func isTailscaleIPv6(_ host: String) -> Bool {
        host.hasPrefix("fd7a:115c:a1e0:")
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

    func complete(
        baseURL: String,
        token: String,
        model: String,
        messages: [ServerChatMessage],
        temperature: Float = 0.7,
        maxTokens: UInt32 = 2_048
    ) async throws -> String {
        let normalizedToken = try normalizedToken(token)
        let request = try chatRequest(baseURL: baseURL, token: normalizedToken, model: model, messages: messages,
                                      stream: false, temperature: temperature, maxTokens: maxTokens)
        let response: ServerChatResponse = try await decode(request)
        guard let content = response.choices.first?.message.content else { throw ServerClientError.invalidResponse }
        return content
    }

    func streamCompletion(
        baseURL: String,
        token: String,
        model: String,
        messages: [ServerChatMessage],
        temperature: Float = 0.7,
        maxTokens: UInt32 = 2_048
    ) throws -> AsyncThrowingStream<String, Error> {
        let normalizedToken = try normalizedToken(token)
        let request = try chatRequest(baseURL: baseURL, token: normalizedToken, model: model, messages: messages,
                                      stream: true, temperature: temperature, maxTokens: maxTokens)
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (bytes, response) = try await session.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else { throw ServerClientError.invalidResponse }
                    guard (200..<300).contains(http.statusCode) else { throw ServerClientError.httpStatus(http.statusCode) }
                    for try await line in bytes.lines {
                        guard line.hasPrefix("data:") else { continue }
                        let data = line.dropFirst("data:".count).trimmingCharacters(in: .whitespaces)
                        if data == "[DONE]" { break }
                        let chunk = try JSONDecoder().decode(ServerChatChunk.self, from: Data(data.utf8))
                        if let remoteError = chunk.error { throw ServerClientError.remoteError(remoteError.message) }
                        for choice in chunk.choices ?? [] {
                            if let content = choice.delta.content { continuation.yield(content) }
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { @Sendable _ in task.cancel() }
        }
    }

    private func normalizedToken(_ token: String) throws -> String {
        let value = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw ServerClientError.missingToken }
        return value
    }

    private func chatRequest(
        baseURL: String,
        token: String,
        model: String,
        messages: [ServerChatMessage],
        stream: Bool,
        temperature: Float,
        maxTokens: UInt32
    ) throws -> URLRequest {
        var request = URLRequest(url: try Self.endpoint(baseURL: baseURL, path: "/v1/chat/completions"))
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(ServerChatRequest(model: model, messages: messages, stream: stream,
                                                                        temperature: temperature, maxTokens: maxTokens))
        return request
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
