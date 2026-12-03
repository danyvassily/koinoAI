import XCTest
@testable import KoinoAI

final class InferenceEngineTests: XCTestCase {
    func testRequestRejectsEmptyMessages() {
        XCTAssertThrowsError(try InferenceRequest(messages: [])) { error in
            XCTAssertEqual(error as? InferenceRequestError, .emptyMessages)
        }
    }

    func testRequestRejectsInvalidSamplingLimits() {
        XCTAssertThrowsError(try InferenceRequest(messages: [.init(role: .user, content: "hello")], temperature: 3)) { error in
            XCTAssertEqual(error as? InferenceRequestError, .invalidTemperature)
        }
        XCTAssertThrowsError(try InferenceRequest(messages: [.init(role: .user, content: "hello")], maxTokens: 0)) { error in
            XCTAssertEqual(error as? InferenceRequestError, .invalidMaxTokens)
        }
    }

    func testRequestKeepsMessagesAndSamplingValues() throws {
        let request = try InferenceRequest(
            messages: [
                .init(role: .system, content: "system"),
                .init(role: .user, content: "hello")
            ],
            temperature: 0.4,
            maxTokens: 128,
            seed: 7
        )
        XCTAssertEqual(request.messages.count, 2)
        XCTAssertEqual(request.temperature, 0.4)
        XCTAssertEqual(request.maxTokens, 128)
        XCTAssertEqual(request.seed, 7)
    }

    func testRustBridgeAcceptsValidatedRequest() {
        XCTAssertTrue(RustCoreBridge.validate(
            model: "local",
            messages: [.init(role: .user, content: "hello")],
            temperature: 0.7,
            maxTokens: 128
        ))
    }

    func testRustBridgeRejectsEmptyContent() {
        XCTAssertFalse(RustCoreBridge.validate(
            model: "local",
            messages: [.init(role: .user, content: "")],
            temperature: 0.7,
            maxTokens: 128
        ))
    }
}
