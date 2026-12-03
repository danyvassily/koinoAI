import Foundation

struct HubModel: Decodable, Identifiable, Sendable {
    let id: String
    let downloads: Int?
    let likes: Int?
    let tags: [String]?
    let pipeline_tag: String?
    let gated: HubGatedStatus?
    var isGGUFCandidate: Bool { tags?.contains("gguf") == true }
    var requiresLicenseAcceptance: Bool { gated?.isGated == true }
}

enum HubGatedStatus: Decodable, Sendable {
    case boolean(Bool)
    case mode(String)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Bool.self) {
            self = .boolean(value)
        } else {
            self = .mode(try container.decode(String.self))
        }
    }

    var isGated: Bool {
        switch self {
        case .boolean(let value): value
        case .mode: true
        }
    }
}

struct HubLFS: Decodable, Sendable {
    let sha256: String?
    let size: Int64?
}

struct HubFile: Decodable, Identifiable, Sendable {
    let rfilename: String
    let size: Int64?
    let sha: String?
    let lfs: HubLFS?
    var id: String { rfilename }
    var isGGUF: Bool { rfilename.lowercased().hasSuffix(".gguf") }
    var expectedBytes: Int64? { lfs?.size ?? size }
    var expectedSHA256: String? { lfs?.sha256 }
}

struct HubDetail: Decodable, Sendable {
    let id: String
    let sha: String?
    let gated: HubGatedStatus?
    let siblings: [HubFile]?
}

enum HubError: Error, LocalizedError {
    case invalidURL, invalidResponse, http(Int)
    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Adresse Hugging Face invalide."
        case .invalidResponse: return "Réponse réseau invalide."
        case .http(let code): return "Hugging Face : erreur HTTP \(code)."
        }
    }
}

struct HubClient: Sendable {
    let session: URLSession
    init(session: URLSession = .shared) { self.session = session }

    static func searchURL(query: String, ggufOnly: Bool) throws -> URL {
        var c = URLComponents()
        c.scheme = "https"
        c.host = "huggingface.co"
        c.path = "/api/models"
        c.queryItems = [
            .init(name: "search", value: query),
            .init(name: "limit", value: "30"),
            .init(name: "sort", value: "downloads"),
            .init(name: "direction", value: "-1")
        ]
        if ggufOnly { c.queryItems?.append(.init(name: "filter", value: "gguf")) }
        guard let url = c.url else { throw HubError.invalidURL }
        return url
    }

    func search(_ query: String, ggufOnly: Bool) async throws -> [HubModel] {
        try await get(Self.searchURL(query: query, ggufOnly: ggufOnly))
    }

    static func detailURL(_ id: String) throws -> URL {
        let parts = id.split(separator: "/", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), parts.allSatisfy({
            !$0.isEmpty && $0 != "." && $0 != ".." &&
            $0.utf8.allSatisfy { (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || [45, 46, 95].contains($0) }
        }) else { throw HubError.invalidURL }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "huggingface.co"
        components.path = "/api/models/" + id
        components.queryItems = [.init(name: "blobs", value: "true")]
        guard let url = components.url else {
            throw HubError.invalidURL
        }
        return url
    }

    func detail(_ id: String) async throws -> HubDetail {
        let url = try Self.detailURL(id)
        return try await get(url)
    }

    private func get<T: Decodable>(_ url: URL) async throws -> T {
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw HubError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw HubError.http(http.statusCode) }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
