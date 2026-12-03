import XCTest
import CryptoKit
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

    func testResumeURLIsHiddenAndStable() {
        let root = URL(fileURLWithPath: "/tmp/KoinoModels", isDirectory: true)
        let identifier = String(repeating: "b", count: 64)
        let resume = ModelPaths.resumeURL(root: root, identifier: identifier)
        XCTAssertEqual(resume.lastPathComponent, ".resume-\(identifier).data")
    }

    func testHeaderValidation() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("HTML".utf8).write(to: url)
        XCTAssertThrowsError(try ModelPaths.validateGGUF(url))
        try minimalGGUF().write(to: url)
        XCTAssertNoThrow(try ModelPaths.validateGGUF(url))
    }

    func testSizeAndChecksumValidation() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let data = minimalGGUF()
        try data.write(to: url)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        XCTAssertNoThrow(try ModelPaths.validateGGUF(url, expectedBytes: Int64(data.count), expectedSHA256: digest))
        XCTAssertThrowsError(try ModelPaths.validateGGUF(url, expectedBytes: Int64(data.count + 1)))
        XCTAssertThrowsError(try ModelPaths.validateGGUF(url, expectedSHA256: String(repeating: "0", count: 64)))
    }

    func testMetadataIsRequired() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        var data = Data("GGUF".utf8)
        appendUInt32(3, to: &data)
        appendUInt64(1, to: &data)
        appendUInt64(0, to: &data)
        try data.write(to: url)
        XCTAssertThrowsError(try ModelPaths.validateGGUF(url))
    }

    private func minimalGGUF() -> Data {
        var data = Data("GGUF".utf8)
        appendUInt32(3, to: &data)
        appendUInt64(1, to: &data)
        appendUInt64(1, to: &data)
        appendString("general.architecture", to: &data)
        appendUInt32(8, to: &data)
        appendString("llama", to: &data)
        return data
    }

    private func appendString(_ value: String, to data: inout Data) {
        let bytes = Data(value.utf8)
        appendUInt64(UInt64(bytes.count), to: &data)
        data.append(bytes)
    }

    private func appendUInt32(_ value: UInt32, to data: inout Data) {
        data.append(contentsOf: withUnsafeBytes(of: value.littleEndian, Array.init))
    }

    private func appendUInt64(_ value: UInt64, to data: inout Data) {
        data.append(contentsOf: withUnsafeBytes(of: value.littleEndian, Array.init))
    }
}
