import XCTest
@testable import KoinoAI

final class ServerClientTests: XCTestCase {
    func testEndpointBuildsHealthPath() throws {
        let url = try ServerClient.endpoint(baseURL: "https://example.test:8443/", path: "/health")
        XCTAssertEqual(url.absoluteString, "https://example.test:8443/health")
    }

    func testEndpointRejectsUnsafeBaseURL() {
        XCTAssertThrowsError(try ServerClient.endpoint(baseURL: "file:///tmp/server", path: "/health")) { error in
            XCTAssertEqual(error as? ServerClientError, .invalidBaseURL)
        }
    }

    func testDecodesRustHealthAndModelsPayloads() throws {
        let health = try JSONDecoder().decode(ServerHealth.self, from: Data(#"{"status":"online","inference_ready":false}"#.utf8))
        XCTAssertEqual(health, ServerHealth(status: "online", inferenceReady: false))
        let models = try JSONDecoder().decode([String: [ServerModel]].self, from: Data(#"{"data":[{"id":"local","object":"model","owned_by":"koinoai"}]}"#.utf8))
        XCTAssertEqual(models["data"]?.first?.id, "local")
    }
}
