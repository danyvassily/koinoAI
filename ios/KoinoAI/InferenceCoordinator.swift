import Combine
import Foundation

@MainActor
final class InferenceCoordinator: ObservableObject {
    let engine = LocalInferenceEngine()

    @Published private(set) var localServerPort: Int?
    @Published private(set) var localServerError: String?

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

    func shutdown() {
        Task {
            await engine.stopServer()
            await engine.cancel()
            await engine.unload()
            localServerPort = nil
        }
    }
}
