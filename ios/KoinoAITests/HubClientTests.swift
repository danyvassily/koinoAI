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

    func testDetailRequestsBlobMetadata() throws {
        let url = try HubClient.detailURL("org/model")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        XCTAssertEqual(items?.first(where: { $0.name == "blobs" })?.value, "true")
    }

    func testDecodeCatalog() throws {
        let data = Data(#"[{"id":"org/model","downloads":12,"tags":["gguf"],"gated":false}]"#.utf8)
        let models = try JSONDecoder().decode([HubModel].self, from: data)
        XCTAssertEqual(models.first?.id, "org/model")
        XCTAssertEqual(models.first?.isGGUFCandidate, true)
        XCTAssertEqual(models.first?.requiresLicenseAcceptance, false)
    }

    func testDecodeGGUFMetadata() throws {
        let data = Data(#"{"id":"org/model","sha":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","gated":"manual","siblings":[{"rfilename":"Q4.gguf","size":4,"lfs":{"size":4,"sha256":"deadbeef"}}]}"#.utf8)
        let detail = try JSONDecoder().decode(HubDetail.self, from: data)
        XCTAssertEqual(detail.gated?.isGated, true)
        XCTAssertEqual(detail.siblings?.first?.expectedBytes, 4)
        XCTAssertEqual(detail.siblings?.first?.expectedSHA256, "deadbeef")
    }
}
