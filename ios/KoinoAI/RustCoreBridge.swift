import Foundation
import SwiftLlama

private enum RustCoreStatus {
    static let ok = Int32(KOINO_CORE_OK)
    static let invalidArgument = Int32(KOINO_CORE_INVALID_ARGUMENT)
    static let unavailable = Int32(KOINO_CORE_UNAVAILABLE)
    static let engineFailed = Int32(KOINO_CORE_ENGINE_FAILED)
    static let cancelled = Int32(KOINO_CORE_CANCELLED)
}

enum RustCoreBridge {
    static func validate(
        model: String,
        messages: [InferenceMessage],
        temperature: Float,
        maxTokens: UInt32
    ) -> Bool {
        return withRawRequest(
            messages: messages,
            temperature: temperature,
            maxTokens: maxTokens,
            seed: 0
        ) { request in
            koino_core_validate_request(request) == RustCoreStatus.ok
        }
    }

    fileprivate static func withRawRequest<T>(
        messages: [InferenceMessage],
        temperature: Float,
        maxTokens: UInt32,
        seed: UInt32,
        body: (UnsafePointer<KoinoCoreRequest>) -> T
    ) -> T {
        let strings = messages.flatMap { [$0.role.rawValue, $0.content] }
        return withCStringPointers(strings) { pointers in
            var rawMessages = messages.enumerated().map { index, _ in
                KoinoCoreMessage(
                    role: pointers[index * 2],
                    content: pointers[index * 2 + 1]
                )
            }
            return "local".withCString { modelPointer in
                rawMessages.withUnsafeMutableBufferPointer { messageBuffer in
                    var request = KoinoCoreRequest(
                        model: modelPointer,
                        messages: messageBuffer.baseAddress,
                        message_count: messageBuffer.count,
                        temperature: temperature,
                        max_tokens: maxTokens,
                        seed: seed
                    )
                    return body(&request)
                }
            }
        }
    }

    private static func withCStringPointers<T>(
        _ strings: [String],
        at index: Int = 0,
        pointers: [UnsafePointer<CChar>] = [],
        body: ([UnsafePointer<CChar>]) -> T
    ) -> T {
        guard index < strings.count else { return body(pointers) }
        return strings[index].withCString { pointer in
            withCStringPointers(strings, at: index + 1, pointers: pointers + [pointer], body: body)
        }
    }
}

enum RustCoreBridgeError: LocalizedError, Equatable {
    case unavailable
    case failed
    case cancelled

    var errorDescription: String? {
        switch self {
        case .unavailable: "Le moteur Rust n’est pas disponible."
        case .failed: "Le moteur Rust a échoué pendant la génération."
        case .cancelled: "La génération a été annulée."
        }
    }
}

final class RustCoreServer: @unchecked Sendable {
    private let owner: RustLlamaEngineBridge
    private var handle: OpaquePointer?

    init(
        owner: RustLlamaEngineBridge,
        bindAddress: String,
        apiToken: String,
        modelID: String
    ) throws {
        let callbacks = owner.callbacks
        let handle = bindAddress.withCString { bindPointer in
            apiToken.withCString { tokenPointer in
                modelID.withCString { modelPointer in
                    koino_core_server_start(callbacks, bindPointer, tokenPointer, modelPointer)
                }
            }
        }
        guard let handle else { throw RustCoreBridgeError.unavailable }
        self.owner = owner
        self.handle = handle
    }

    var port: Int {
        guard let handle else { return 0 }
        return Int(koino_core_server_port(handle))
    }

    var isRunning: Bool {
        guard let handle else { return false }
        return koino_core_server_is_running(handle)
    }

    func stop() {
        guard let handle else { return }
        koino_core_server_stop(handle)
        self.handle = nil
    }

    deinit {
        stop()
    }
}

final class RustLlamaEngineBridge: @unchecked Sendable {
    private final class CallbackContext: @unchecked Sendable {
        let service: LlamaService
        private let lock = NSLock()
        private let generationLock = NSLock()
        private var cancelled = false

        init(service: LlamaService) {
            self.service = service
        }

        var isCancelled: Bool {
            lock.withLock { cancelled }
        }

        func reset() {
            lock.withLock { cancelled = false }
        }

        func cancel() {
            lock.withLock { cancelled = true }
        }

        func withGenerationLock<T>(_ body: () -> T) -> T {
            generationLock.lock()
            defer { generationLock.unlock() }
            return body()
        }
    }

    private final class ResultBox: @unchecked Sendable {
        private let lock = NSLock()
        private var value: Int32 = RustCoreStatus.engineFailed

        var result: Int32 {
            lock.withLock { value }
        }

        func set(_ value: Int32) {
            lock.withLock { self.value = value }
        }
    }

    private final class EmissionContext: @unchecked Sendable {
        let continuation: AsyncThrowingStream<String, Error>.Continuation
        let owner: CallbackContext

        init(
            continuation: AsyncThrowingStream<String, Error>.Continuation,
            owner: CallbackContext
        ) {
            self.continuation = continuation
            self.owner = owner
        }

        func emit(bytes: UnsafePointer<UInt8>?, length: Int) -> Bool {
            guard !owner.isCancelled, let bytes else { return false }
            let fragment = String(
                bytes: UnsafeBufferPointer(start: bytes, count: length),
                encoding: .utf8
            )
            guard let fragment else {
                continuation.finish(throwing: RustCoreBridgeError.failed)
                return false
            }
            continuation.yield(fragment)
            return !owner.isCancelled
        }
    }

    private let callbackContext: CallbackContext
    private let handle: OpaquePointer

    fileprivate var callbacks: KoinoCoreCallbacks {
        KoinoCoreCallbacks(
            context: Unmanaged.passUnretained(callbackContext).toOpaque(),
            is_ready: Self.isReadyCallback,
            complete: Self.completeCallback
        )
    }

    init(service: LlamaService) throws {
        let callbackContext = CallbackContext(service: service)
        let callbacks = KoinoCoreCallbacks(
            context: Unmanaged.passUnretained(callbackContext).toOpaque(),
            is_ready: Self.isReadyCallback,
            complete: Self.completeCallback
        )
        guard let handle = koino_core_engine_create(callbacks) else {
            throw RustCoreBridgeError.unavailable
        }
        self.callbackContext = callbackContext
        self.handle = handle
    }

    deinit {
        koino_core_engine_destroy(handle)
    }

    func stream(_ request: InferenceRequest) -> AsyncThrowingStream<String, Error> {
        callbackContext.reset()
        return AsyncThrowingStream { continuation in
            let emissionContext = EmissionContext(continuation: continuation, owner: callbackContext)
            let task = Task.detached { [weak self] in
                guard let self else {
                    continuation.finish(throwing: RustCoreBridgeError.unavailable)
                    return
                }
                let status = RustCoreBridge.withRawRequest(
                    messages: request.messages,
                    temperature: request.temperature,
                    maxTokens: request.maxTokens,
                    seed: request.seed
                ) { rawRequest in
                    koino_core_engine_complete(
                        self.handle,
                        rawRequest,
                        Self.emitCallback,
                        Unmanaged.passUnretained(emissionContext).toOpaque()
                    )
                }
                switch status {
                case RustCoreStatus.ok:
                    continuation.finish()
                case RustCoreStatus.cancelled:
                    continuation.finish(throwing: RustCoreBridgeError.cancelled)
                case RustCoreStatus.unavailable:
                    continuation.finish(throwing: RustCoreBridgeError.unavailable)
                default:
                    continuation.finish(throwing: RustCoreBridgeError.failed)
                }
            }
            continuation.onTermination = { @Sendable [weak self] _ in
                self?.cancel()
                task.cancel()
            }
        }
    }

    func cancel() {
        callbackContext.cancel()
        Task {
            await callbackContext.service.stopCompletion()
            callbackContext.reset()
        }
    }

    func startServer(
        bindAddress: String = "127.0.0.1:0",
        apiToken: String,
        modelID: String = "local"
    ) throws -> RustCoreServer {
        try RustCoreServer(
            owner: self,
            bindAddress: bindAddress,
            apiToken: apiToken,
            modelID: modelID
        )
    }

    private static let isReadyCallback: KoinoCoreIsReadyFn = { context in
        guard let context else { return false }
        _ = Unmanaged<CallbackContext>.fromOpaque(context).takeUnretainedValue()
        return true
    }

    private static let emitCallback: KoinoCoreEmitFn = { context, bytes, length in
        guard let context else { return false }
        let emissionContext = Unmanaged<EmissionContext>.fromOpaque(context).takeUnretainedValue()
        return emissionContext.emit(bytes: bytes, length: length)
    }

    private static let completeCallback: KoinoCoreCompleteFn = { context, request, emit, emitContext in
        guard let context, let request, let emit else { return RustCoreStatus.invalidArgument }
        let callbackContext = Unmanaged<CallbackContext>.fromOpaque(context).takeUnretainedValue()
        return callbackContext.withGenerationLock {
            callbackContext.reset()
            guard !callbackContext.isCancelled else { return RustCoreStatus.cancelled }

            let rawRequest = request.pointee
            guard let messages = makeMessages(from: rawRequest) else {
                return RustCoreStatus.invalidArgument
            }
            let result = ResultBox()
            let semaphore = DispatchSemaphore(value: 0)
            Task {
                defer { semaphore.signal() }
                do {
                    let stream = try await callbackContext.service.streamCompletion(
                        of: messages,
                        samplingConfig: .init(temperature: rawRequest.temperature, seed: rawRequest.seed)
                    )
                    for try await fragment in stream {
                        guard !callbackContext.isCancelled else {
                            await callbackContext.service.stopCompletion()
                            result.set(RustCoreStatus.cancelled)
                            return
                        }
                        let bytes = Array(fragment.utf8)
                        let keepGoing = bytes.withUnsafeBufferPointer { buffer in
                            emit(
                                emitContext,
                                buffer.baseAddress,
                                buffer.count
                            )
                        }
                        guard keepGoing else {
                            await callbackContext.service.stopCompletion()
                            result.set(RustCoreStatus.cancelled)
                            return
                        }
                    }
                    result.set(RustCoreStatus.ok)
                } catch {
                    result.set(RustCoreStatus.engineFailed)
                }
            }
            semaphore.wait()
            return result.result
        }
    }

    private static func makeMessages(from request: KoinoCoreRequest) -> [LlamaChatMessage]? {
        guard let messages = request.messages else { return nil }
        return UnsafeBufferPointer(start: messages, count: request.message_count).compactMap { message in
            guard let role = message.role, let content = message.content else { return nil }
            let parsedRole: LlamaChatMessage.Role
            switch String(cString: role) {
            case "system": parsedRole = .system
            case "user": parsedRole = .user
            case "assistant": parsedRole = .assistant
            default: return nil
            }
            return LlamaChatMessage(role: parsedRole, content: String(cString: content))
        }
    }
}
