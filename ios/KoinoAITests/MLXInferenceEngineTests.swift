import XCTest
@testable import KoinoAI
import HuggingFace

final class MLXInferenceEngineTests: XCTestCase {
    func testRejectsInvalidModelIdentifierBeforeNetworkAccess() async {
        let engine = MLXInferenceEngine()

        do {
            try await engine.load(modelID: "Qwen3")
            XCTFail("Expected invalid model identifier")
        } catch let error as MLXInferenceError {
            XCTAssertEqual(error, .invalidModelID)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testDownloaderRejectsInvalidRepositoryIdentifierBeforeNetworkAccess() async {
        let downloader = KoinoMLXDownloader(HuggingFace.HubClient())

        do {
            _ = try await downloader.download(
                id: "invalid",
                revision: "main",
                matching: [],
                useLatest: false,
                progressHandler: { _ in }
            )
            XCTFail("Expected invalid repository identifier")
        } catch let error as KoinoMLXDownloaderError {
            XCTAssertEqual(error, .invalidRepositoryID("invalid"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
