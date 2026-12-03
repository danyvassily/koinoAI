import Foundation
import SwiftLlama

enum InferenceRequestError: LocalizedError, Equatable {
    case emptyMessages
    case emptyMessage
    case invalidTemperature
    case invalidMaxTokens
    case rustValidationFailed

    var errorDescription: String? {
        switch self {
        case .emptyMessages: "Au moins un message est requis."
        case .emptyMessage: "Un message ne peut pas être vide."
        case .invalidTemperature: "La température doit être comprise entre 0 et 2."
        case .invalidMaxTokens: "Le nombre maximal de tokens doit être compris entre 1 et 2 048."
        case .rustValidationFailed: "La validation Rust de la requête a échoué."
        }
    }
}

struct InferenceMessage: Sendable, Equatable {
    enum Role: String, Sendable {
        case system
        case user
        case assistant
    }

    let role: Role
    let content: String
}

struct InferenceRequest: Sendable, Equatable {
    let messages: [InferenceMessage]
    let temperature: Float
    let maxTokens: UInt32
    let seed: UInt32

    init(
        messages: [InferenceMessage],
        temperature: Float = 0.7,
        maxTokens: UInt32 = 2_048,
        seed: UInt32 = 42
    ) throws {
        guard !messages.isEmpty else { throw InferenceRequestError.emptyMessages }
        guard messages.allSatisfy({ !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            throw InferenceRequestError.emptyMessage
        }
        guard temperature.isFinite, (0...2).contains(temperature) else {
            throw InferenceRequestError.invalidTemperature
        }
        guard (1...2_048).contains(maxTokens) else {
            throw InferenceRequestError.invalidMaxTokens
        }
        guard RustCoreBridge.validate(
            model: "local",
            messages: messages,
            temperature: temperature,
            maxTokens: maxTokens
        ) else {
            throw InferenceRequestError.rustValidationFailed
        }
        self.messages = messages
        self.temperature = temperature
        self.maxTokens = maxTokens
        self.seed = seed
    }

    fileprivate var llamaMessages: [LlamaChatMessage] {
        messages.map { message in
            let role: LlamaChatMessage.Role
            switch message.role {
            case .system: role = .system
            case .user: role = .user
            case .assistant: role = .assistant
            }
            return LlamaChatMessage(role: role, content: message.content)
        }
    }
}

struct InferenceCapabilities: Sendable, Equatable {
    let contextTokenLimit: UInt32
    let maxOutputTokenLimit: UInt32
    let supportsStreaming: Bool
    let supportsGPU: Bool
}

enum LocalInferenceError: LocalizedError, Equatable {
    case invalidModel
    case busy
    case notLoaded

    var errorDescription: String? {
        switch self {
        case .invalidModel: "Le modèle GGUF local est introuvable ou invalide."
        case .busy: "Une génération locale est déjà en cours."
        case .notLoaded: "Aucun modèle local n’est chargé."
        }
    }
}

actor LocalInferenceEngine {
    private struct LoadedModel: Sendable {
        let url: URL
        let useGPU: Bool
        let capabilities: InferenceCapabilities
    }

    private var loadedModel: LoadedModel?
    private var service: LlamaService?
    private var rustBridge: RustLlamaEngineBridge?
    private var localServer: RustCoreServer?
    private var serviceMaxOutputTokens: UInt32?
    private var activeGeneration: UUID?

    func load(modelURL: URL, useGPU: Bool, maxOutputTokens: UInt32 = 2_048) throws -> InferenceCapabilities {
        guard FileManager.default.fileExists(atPath: modelURL.path) else {
            throw LocalInferenceError.invalidModel
        }
        try ModelPaths.validateGGUF(modelURL)
        guard (1...2_048).contains(maxOutputTokens) else {
            throw InferenceRequestError.invalidMaxTokens
        }
        if let loadedModel,
           loadedModel.url == modelURL,
           loadedModel.useGPU == useGPU,
           loadedModel.capabilities.maxOutputTokenLimit == maxOutputTokens {
            return loadedModel.capabilities
        }
        guard activeGeneration == nil else { throw LocalInferenceError.busy }
        localServer?.stop()
        localServer = nil

        let capabilities = InferenceCapabilities(
            contextTokenLimit: 2_048,
            maxOutputTokenLimit: maxOutputTokens,
            supportsStreaming: true,
            supportsGPU: useGPU
        )
        let service = LlamaService(
            modelUrl: modelURL,
            config: .init(batchSize: 128, maxTokenCount: maxOutputTokens, useGPU: useGPU)
        )
        rustBridge = try RustLlamaEngineBridge(service: service)
        self.service = service
        serviceMaxOutputTokens = maxOutputTokens
        loadedModel = LoadedModel(url: modelURL, useGPU: useGPU, capabilities: capabilities)
        return capabilities
    }

    func stream(_ request: InferenceRequest) async throws -> AsyncThrowingStream<String, Error> {
        guard let loadedModel else { throw LocalInferenceError.notLoaded }
        guard activeGeneration == nil else { throw LocalInferenceError.busy }
        guard request.maxTokens <= loadedModel.capabilities.maxOutputTokenLimit else {
            throw InferenceRequestError.invalidMaxTokens
        }
        if serviceMaxOutputTokens != request.maxTokens {
            let service = LlamaService(
                modelUrl: loadedModel.url,
                config: .init(batchSize: 128, maxTokenCount: request.maxTokens, useGPU: loadedModel.useGPU)
            )
            rustBridge = try RustLlamaEngineBridge(service: service)
            self.service = service
            serviceMaxOutputTokens = request.maxTokens
        }
        guard let rustBridge else { throw LocalInferenceError.notLoaded }
        let bridge = rustBridge
        let generationID = UUID()
        activeGeneration = generationID

        let upstream = bridge.stream(request)

        return AsyncThrowingStream { continuation in
            let forwardingTask = Task {
                do {
                    for try await fragment in upstream {
                        try Task.checkCancellation()
                        continuation.yield(fragment)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
                self.finishGeneration(generationID)
            }
            continuation.onTermination = { @Sendable _ in
                forwardingTask.cancel()
                bridge.cancel()
                Task { await self.finishGeneration(generationID) }
            }
        }
    }

    func cancel() async {
        rustBridge?.cancel()
        await service?.stopCompletion()
        activeGeneration = nil
    }

    func startServer(
        modelURL: URL,
        useGPU: Bool,
        apiToken: String,
        modelID: String = "local"
    ) throws -> Int {
        if let localServer, localServer.isRunning {
            return localServer.port
        }
        _ = try load(modelURL: modelURL, useGPU: useGPU)
        guard let rustBridge else { throw LocalInferenceError.notLoaded }
        let server = try rustBridge.startServer(apiToken: apiToken, modelID: modelID)
        localServer = server
        return server.port
    }

    func stopServer() {
        localServer?.stop()
        localServer = nil
    }

    func unload() async {
        localServer?.stop()
        localServer = nil
        rustBridge?.cancel()
        await service?.stopCompletion()
        rustBridge = nil
        service = nil
        serviceMaxOutputTokens = nil
        loadedModel = nil
        activeGeneration = nil
    }

    private func finishGeneration(_ generationID: UUID) {
        guard activeGeneration == generationID else { return }
        activeGeneration = nil
    }
}
