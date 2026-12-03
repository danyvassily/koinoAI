# Architecture

## Core Sections (Required)

### 1) Architectural Style

- Primary style: modular platform split with thin UI/service modules and a separate Rust HTTP layer.
- Why this classification: SwiftUI views call `HubClient`, `ModelStore` and `SwiftLlama`; the Rust crate independently exposes an Axum router and request module (`ios/KoinoAI/*.swift`, `core/src/lib.rs`, `core/src/request.rs`).
- Primary constraints: one local model is intended to be active; models are stored under Application Support; the Rust server currently binds loopback and has no inference backend.

### 2) System Flow

```text
[SwiftUI Explorer] -> [HubClient] -> [Hugging Face API]
[ModelDetailView] -> [ModelStore] -> [pinned GGUF file / Application Support]
[LocalChatView] -> [InferenceCoordinator] -> [LocalInferenceEngine] -> [Rust C ABI validation] -> [SwiftLlama] -> [streamed local text]
[MLXChatView] -> [InferenceCoordinator] -> [MLXInferenceEngine] -> [MLXLLM/ChatSession] -> [MLX/Metal] -> [streamed MLX text]
[InferenceCoordinator] -> [RustCoreServer] -> [Axum /health + OpenAI SSE] -> [same SwiftLlama callback]
[scenePhase.background] -> [InferenceCoordinator.shutdown] -> [RustCoreServer + SwiftLlama stop]
[ServerView] -> [ServerClient] -> [Rust /health + /v1/models + /v1/chat/completions SSE]
[Rust main] -> [Axum router] -> [auth + request validation] -> [InferenceEngine boundary] -> [503 until real engine]
```

The iOS explorer searches and loads repository metadata through `HubClient`, requesting blob metadata when inspecting a repository. A selected non-gated GGUF is downloaded with an optional Keychain token to a staging directory, checked for GGUF magic, catalog size and SHA-256 when available, then atomically published by `ModelStore`. `LocalChatView` asks the app-scoped `InferenceCoordinator` to pass the published path to `LocalInferenceEngine`; the coordinator owns the local server lifecycle and stops it on scene background. The engine validates requests through the linked Rust C ABI, owns the `LlamaService` lifecycle, registers the callback gateway around the real SwiftLlama stream, and propagates cancellation and fragments. Separately, `core/src/main.rs` binds a loopback listener and routes requests through `core/src/lib.rs`; chat validates the JSON contract, converts it to the shared `EngineRequest`, and invokes the `InferenceEngine` boundary. Production desktop/server startup currently uses `NoEngine` and therefore returns service unavailable; the iOS local path now uses the callback adapter, while a test-only Rust adapter proves HTTP response mapping without fabricating production output.

`MLXChatView` is a separate safetensors path from GGUF. `MLXInferenceEngine` uses the real `LLMModelFactory` and `ChatSession` APIs. `MLXHuggingFaceAdapters` implements the public `Downloader` and `TokenizerLoader` contracts directly around the official Hugging Face snapshot cache and `AutoTokenizer`, avoiding the optional macro-plugin target that cannot resolve SwiftSyntax reliably in this build environment.

### 3) Layer/Module Responsibilities

| Layer or module | Owns | Must not own | Evidence |
|-----------------|------|--------------|----------|
| SwiftUI views | Navigation, user input, progress and presentation | Direct URL construction or file publication | `ios/KoinoAI/ExplorerView.swift`, `LibraryView.swift` |
| `HubClient` | HF URL construction, HTTP status handling and decoding | Model persistence or UI state | `ios/KoinoAI/HubClient.swift` |
| `ModelStore` / `ModelPaths` | Model identity, safe download paths, staging, metadata and deletion lock | Inference generation | `ios/KoinoAI/ModelStore.swift` |
| `InferenceCoordinator` | App-scoped engine/server ownership and scene-background shutdown | Model persistence or HTTP protocol | `ios/KoinoAI/InferenceCoordinator.swift`, `ios/KoinoAI/KoinoAIApp.swift` |
| SwiftLlama call site | Native local generation request and cancellation task | HTTP auth or catalogue search | `ios/KoinoAI/LocalChatView.swift` |
| `LocalInferenceEngine` | GGUF lifecycle, sampling request validation, streaming and cancellation boundary | Rust HTTP transport or UI presentation | `ios/KoinoAI/InferenceEngine.swift` |
| `MLXInferenceEngine` | MLX safetensors lifecycle, `ChatSession` streaming and cancellation | GGUF storage, Rust HTTP transport or UI presentation | `ios/KoinoAI/MLXInferenceEngine.swift`, `MLXHuggingFaceAdapters.swift` |
| Rust C ABI/server | Stable C-layout request validation, callback engine gateway and embedded server lifecycle | Ownership of Swift actors or model memory | `core/include/koino_core.h`, `core/src/ffi.rs`, `core/src/server.rs`, `ios/KoinoAI/RustCoreBridge.swift` |
| `InferenceEngine` | Rust-side model listing, completion and fragment-stream boundary | Swift lifecycle or Metal implementation | `core/src/lib.rs`, `core/src/request.rs` |
| `ServerClient` | Swift HTTP health/model/chat calls, URL validation, JSON and SSE decoding | Local inference, token persistence or server lifecycle | `ios/KoinoAI/ServerClient.swift` |
| Rust router/request modules | Bearer auth, bounded JSON contract, HTTP errors | iOS lifecycle and Metal state | `core/src/lib.rs`, `core/src/request.rs` |

### 4) Reused Patterns

| Pattern | Where found | Why it exists |
|---------|-------------|---------------|
| Adapter/client | `HubClient` | Isolate HF URL and decoding behavior from views. |
| Staging plus atomic publication | `ModelStore.download` | Avoid exposing incomplete model directories. |
| Repository-style local store | `ModelStore` | Centralize installed model metadata and mutation. |
| Explicit router state | `ApiState` in `core/src/lib.rs` | Share the bearer token with protected handlers. |

### 5) Known Architectural Risks

- The Rust C ABI is linked, used for Swift request validation and registered around local SwiftLlama generation, but the production Rust HTTP server still uses `NoEngine`.
- The Swift client now has the authenticated chat/SSE transport, but it has not yet been exercised against a ready model or physical network path.
- The Rust route exposes an injectable `InferenceEngine` contract, and the C ABI now provides an embedded iOS server using the Swift callback; the standalone desktop binary still uses `NoEngine`.
- Model validation checks magic, GGUF version/counters, bounded metadata including `general.architecture`, catalog size and SHA-256 when Hugging Face supplies them, but does not yet inspect the complete tensor index or verify runtime architecture compatibility.
- `LocalInferenceEngine` reports a conservative fixed context limit until GGUF metadata parsing is implemented.
- `ModelStore` uses a foreground `URLSession` with persisted resume data, but has no background-session recovery or multipart assembly.
- Physical-device execution and runtime inference remain unverified even though the generated iOS project and simulator test bundle compile.
- MLX compilation now succeeds for iPhoneOS and iphonesimulator without `MLXHuggingFace` macros; actual Apple-Silicon model loading, download and generation remain unverified until hardware and network access are available.

### 6) Evidence

- `ios/KoinoAI/ModelStore.swift`
- `ios/KoinoAI/LocalChatView.swift`
- `core/src/lib.rs`
- `core/src/main.rs`
- `docs/SPECIFICATIONS.md`
