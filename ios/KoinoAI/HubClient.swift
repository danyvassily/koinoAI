import Foundation

struct HubModel: Decodable, Identifiable, Sendable {
    let id: String
    let downloads: Int?
    let likes: Int?
    let tags: [String]?
    let pipeline_tag: String?
    var isGGUFCandidate: Bool { tags?.contains("gguf") == true }
}

struct HubFile: Decodable, Identifiable, Sendable {
    let rfilename: String
    var id: String { rfilename }
    var isGGUF: Bool { rfilename.lowercased().hasSuffix(".gguf") }
}

struct HubDetail: Decodable, Sendable {
    let id: String
    let sha: String?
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

    func detail(_ id: String) async throws -> HubDetail {
        let parts = id.split(separator: "/", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), parts.allSatisfy({
            !$0.isEmpty && $0 != "." && $0 != ".." &&
            $0.utf8.allSatisfy { (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || [45, 46, 95].contains($0) }
        }) else { throw HubError.invalidURL }
        guard let url = URL(string: "https://huggingface.co/api/models/" + id) else {
            throw HubError.invalidURL
        }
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
