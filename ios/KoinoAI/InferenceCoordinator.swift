import Combine
import Foundation

@MainActor
final class InferenceCoordinator: ObservableObject {
    let engine = LocalInferenceEngine()
    let mlxEngine = MLXInferenceEngine()

    @Published private(set) var localServerPort: Int?
    @Published private(set) var localServerError: String?
    @Published private(set) var mlxModelID: String?

    func reportLocalServerError(_ message: String) {
        localServerError = message
    }

    func startLocalServer(modelURL: URL, useGPU: Bool, apiToken: String) {
        localServerError = nil
        Task {
            do {
                localServerPort = try await engine.startServer(
                    modelURL: modelURL,
                    useGPU: useGPU,
                    apiToken: apiToken
                )
            } catch {
                localServerError = error.localizedDescription
            }
        }
    }

    func stopLocalServer() {
        Task {
            await engine.stopServer()
            localServerPort = nil
        }
    }

    func loadMLX(modelID: String) async throws {
        try await mlxEngine.load(modelID: modelID)
        mlxModelID = await mlxEngine.loadedModelID()
    }

    func streamMLX(_ messages: [InferenceMessage]) async throws -> AsyncThrowingStream<String, Error> {
        try await mlxEngine.stream(messages)
    }

    func cancelMLX() {
        Task {
            await mlxEngine.cancel()
        }
    }

    func unloadMLX() {
        Task {
            await mlxEngine.unload()
            mlxModelID = nil
        }
    }

    func shutdown() {
        Task {
            await engine.stopServer()
            await engine.cancel()
            await engine.unload()
            await mlxEngine.unload()
            localServerPort = nil
            mlxModelID = nil
        }
    }
}
