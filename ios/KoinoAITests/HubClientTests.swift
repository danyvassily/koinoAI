import XCTest
@testable import KoinoAI

final class HubClientTests: XCTestCase {
    func testSearchEscapesQuery() throws {
        let url = try HubClient.searchURL(query: "a&b + c", ggufOnly: true)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        XCTAssertEqual(items?.first(where: { $0.name == "search" })?.value, "a&b + c")
        XCTAssertEqual(items?.first(where: { $0.name == "filter" })?.value, "gguf")
        XCTAssertEqual(url.host, "huggingface.co")
    }

    func testAllModelsOmitsFilter() throws {
        let url = try HubClient.searchURL(query: "", ggufOnly: false)
        XCTAssertFalse(URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.contains(where: { $0.name == "filter" }) ?? true)
    }

    func testDecodeCatalog() throws {
        let data = Data(#"[{"id":"org/model","downloads":12,"tags":["gguf"]}]"#.utf8)
        let models = try JSONDecoder().decode([HubModel].self, from: data)
        XCTAssertEqual(models.first?.id, "org/model")
        XCTAssertEqual(models.first?.isGGUFCandidate, true)
    }
}
