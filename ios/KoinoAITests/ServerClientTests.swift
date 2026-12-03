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
        XCTAssertThrowsError(try ServerClient.endpoint(baseURL: "http://192.168.1.20:8080", path: "/health")) { error in
            XCTAssertEqual(error as? ServerClientError, .insecureRemoteURL)
        }
        XCTAssertNoThrow(try ServerClient.endpoint(baseURL: "http://node.tailnet.ts.net", path: "/health"))
    }

    func testClassifiesLoopbackTailscaleAndHTTPSEndpoints() throws {
        XCTAssertEqual(try ServerClient.endpointKind(baseURL: "http://127.0.0.2:8080"), .loopback)
        XCTAssertEqual(try ServerClient.endpointKind(baseURL: "http://node.tailnet.ts.net"), .tailscaleMagicDNS)
        XCTAssertEqual(try ServerClient.endpointKind(baseURL: "http://100.101.2.3:8080"), .tailscaleIPv4)
        XCTAssertEqual(try ServerClient.endpointKind(baseURL: "http://[fd7a:115c:a1e0::1]:8080"), .tailscaleIPv6)
        XCTAssertEqual(try ServerClient.endpointKind(baseURL: "https://server.example.test"), .secureRemote)
        XCTAssertThrowsError(try ServerClient.endpointKind(baseURL: "http://192.168.1.20:8080")) { error in
            XCTAssertEqual(error as? ServerClientError, .insecureRemoteURL)
        }
    }

    func testDecodesRustHealthAndModelsPayloads() throws {
        let health = try JSONDecoder().decode(ServerHealth.self, from: Data(#"{"status":"online","inference_ready":false}"#.utf8))
        XCTAssertEqual(health, ServerHealth(status: "online", inferenceReady: false))
        let models = try JSONDecoder().decode([String: [ServerModel]].self, from: Data(#"{"data":[{"id":"local","object":"model","owned_by":"koinoai"}]}"#.utf8))
        XCTAssertEqual(models["data"]?.first?.id, "local")
    }

    func testBuildsOpenAIChatRequestEndpointAndRequiresToken() throws {
        let url = try ServerClient.endpoint(baseURL: "http://127.0.0.1:8080", path: "/v1/chat/completions")
        XCTAssertEqual(url.path, "/v1/chat/completions")
        XCTAssertThrowsError(try ServerClient().streamCompletion(
            baseURL: url.deletingLastPathComponent().deletingLastPathComponent().absoluteString,
            token: "",
            model: "local",
            messages: [ServerChatMessage(role: "user", content: "hello")]
        )) { error in
            XCTAssertEqual(error as? ServerClientError, .missingToken)
        }
    }
}
