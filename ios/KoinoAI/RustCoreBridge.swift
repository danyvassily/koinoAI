import Foundation

enum RustCoreBridge {
    static func validate(
        model: String,
        messages: [InferenceMessage],
        temperature: Float,
        maxTokens: UInt32
    ) -> Bool {
        let strings = messages.flatMap { [$0.role.rawValue, $0.content] }
        return withCStringPointers(strings) { pointers in
            var rawMessages = messages.enumerated().map { index, _ in
                KoinoCoreMessage(
                    role: pointers[index * 2],
                    content: pointers[index * 2 + 1]
                )
            }
            return model.withCString { modelPointer in
                rawMessages.withUnsafeMutableBufferPointer { messageBuffer in
                    var request = KoinoCoreRequest(
                        model: modelPointer,
                        messages: messageBuffer.baseAddress,
                        message_count: messageBuffer.count,
                        temperature: temperature,
                        max_tokens: maxTokens
                    )
                    return koino_core_validate_request(&request) == KOINO_CORE_OK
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
