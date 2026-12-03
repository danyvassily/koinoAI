import XCTest
@testable import KoinoAI

final class ModelPathsTests: XCTestCase {
    private let revision = String(repeating: "a", count: 40)

    func testPinnedURL() throws {
        let url = try ModelPaths.downloadURL(repository: "org/model", revision: revision, filename: "weights/Q4.gguf")
        XCTAssertEqual(url.host, "huggingface.co")
        XCTAssertEqual(url.path, "/org/model/resolve/" + revision + "/weights/Q4.gguf")
    }

    func testRejectTraversal() {
        for name in ["../bad.gguf", "x/../bad.gguf", "/bad.gguf", "%2e%2e/bad.gguf", "x\\bad.gguf"] {
            XCTAssertThrowsError(try ModelPaths.downloadURL(repository: "org/model", revision: revision, filename: name))
        }
    }

    func testRejectUnpinnedAndNonGGUF() {
        XCTAssertThrowsError(try ModelPaths.downloadURL(repository: "org/model", revision: "main", filename: "Q4.gguf"))
        XCTAssertThrowsError(try ModelPaths.downloadURL(repository: "org/model", revision: revision, filename: "code.py"))
    }

    func testStableIdentity() {
        let a = ModelPaths.identifier(repository: "org/model", revision: revision, filename: "Q4.gguf")
        XCTAssertEqual(a.count, 64)
        XCTAssertEqual(a, ModelPaths.identifier(repository: "org/model", revision: revision, filename: "Q4.gguf"))
        XCTAssertNotEqual(a, ModelPaths.identifier(repository: "org/model", revision: revision, filename: "Q8.gguf"))
    }

    func testHeaderValidation() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("HTML".utf8).write(to: url)
        XCTAssertThrowsError(try ModelPaths.validateGGUF(url))
        try Data("GGUF".utf8).write(to: url)
        XCTAssertNoThrow(try ModelPaths.validateGGUF(url))
    }
}
