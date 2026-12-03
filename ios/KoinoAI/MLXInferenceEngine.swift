import Foundation
import HuggingFace
import MLXLLM
import MLXLMCommon
import Tokenizers

enum MLXInferenceError: LocalizedError, Equatable {
    case invalidModelID
    case notLoaded
    case busy

    var errorDescription: String? {
        switch self {
        case .invalidModelID: "L’identifiant MLX Hugging Face est invalide."
        case .notLoaded: "Aucun modèle MLX n’est chargé."
        case .busy: "Une génération MLX est déjà en cours."
        }
    }
}

actor MLXInferenceEngine {
    private var container: ModelContainer?
    private var modelID: String?
    private var activeTask: Task<Void, Never>?
    private var activeGenerationID: UUID?

    func load(modelID: String, revision: String = "main") async throws {
        let normalizedID = modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedRevision = revision.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isValidModelID(normalizedID), !normalizedRevision.isEmpty else {
            throw MLXInferenceError.invalidModelID
        }
        guard activeTask == nil else { throw MLXInferenceError.busy }

        activeTask?.cancel()
        activeTask = nil
        activeGenerationID = nil
        container = nil
        self.modelID = nil

        let configuration = ModelConfiguration(id: normalizedID, revision: normalizedRevision)
        let loaded = try await LLMModelFactory.shared.loadContainer(
            from: KoinoMLXDownloader(HuggingFace.HubClient()),
            using: KoinoMLXTokenizerLoader(),
            configuration: configuration
        )
        container = loaded
        self.modelID = normalizedID
    }

    func unload() {
        activeTask?.cancel()
        activeTask = nil
        activeGenerationID = nil
        container = nil
        modelID = nil
    }

    func loadedModelID() -> String? { modelID }

    func stream(_ messages: [InferenceMessage]) throws -> AsyncThrowingStream<String, Error> {
        guard let container else { throw MLXInferenceError.notLoaded }
        guard activeTask == nil else { throw MLXInferenceError.busy }
        guard !messages.isEmpty else { throw InferenceRequestError.emptyMessages }

        let chatMessages = messages.map { message in
            Chat.Message(role: Self.role(for: message.role), content: message.content)
        }
        let session = ChatSession(container)
        let upstream = session.streamResponse(to: chatMessages)
        let (stream, continuation) = AsyncThrowingStream<String, Error>.makeStream()
        let generationID = UUID()
        let task = Task { [weak self] in
            do {
                for try await fragment in upstream {
                    try Task.checkCancellation()
                    continuation.yield(fragment)
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
            await session.synchronize()
            await self?.finishGeneration(id: generationID)
        }
        activeTask = task
        activeGenerationID = generationID
        continuation.onTermination = { @Sendable _ in task.cancel() }
        return stream
    }

    func cancel() {
        activeTask?.cancel()
        activeTask = nil
        activeGenerationID = nil
    }

    private func finishGeneration(id: UUID) {
        guard activeGenerationID == id else { return }
        activeTask = nil
        activeGenerationID = nil
    }

    private static func role(for role: InferenceMessage.Role) -> Chat.Message.Role {
        switch role {
        case .system: .system
        case .user: .user
        case .assistant: .assistant
        }
    }

    private static func isValidModelID(_ value: String) -> Bool {
        guard value.count <= 256,
              value.rangeOfCharacter(from: .controlCharacters) == nil,
              value.split(separator: "/").count == 2 else { return false }
        return value.split(separator: "/").allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }
}
