# Codebase Concerns

## Core Sections (Required)

### 1) Top Risks (Prioritized)

| Severity | Concern | Evidence | Impact | Suggested action |
|----------|---------|----------|--------|------------------|
| high | Standalone Rust API still has no production inference implementation and returns 503 for chat | `core/src/main.rs`, `core/src/lib.rs` | Desktop process cannot serve a model; embedded iOS server is separate | Share the embedded callback server lifecycle with the standalone runtime only if platform ownership is explicit; keep 503 when no model is loaded. |
| high | iOS app has no physical-device/runtime inference verification | `ios/README.md`, `PROGRESS.md` | Metal generation or lifecycle issues may remain hidden | Run XCTest and a real GGUF generation smoke test on target hardware. |
| high | Swift and Rust chat path has no runtime/device evidence | `ServerClient.swift`, `ServerView.swift`, `core/src/main.rs` | Compiled transport may still fail on ATS, network reachability or a real engine | Run authenticated chat/SSE integration tests against a ready host and a physical device. |
| medium | GGUF validation does not inspect the complete tensor index or runtime compatibility | `ModelPaths.validateGGUF`, `HubClient.swift` | A correctly hashed but unsupported GGUF can still reach the engine | Parse tensor metadata and verify the selected runtime architecture before publication. |
| medium | Download has no background recovery or license workflow | `ModelStore.swift`, `ExplorerView.swift` | Suspended apps can interrupt large downloads; gated models remain unavailable | Add a background URLSession/recovery state and an explicit license-acceptance flow. |
| medium | Local engine capabilities are conservative and not read from GGUF metadata | `InferenceEngine.swift` | Context/output limits may underuse or misrepresent a model | Parse GGUF metadata and verify runtime-compatible architecture on load. |
| medium | Remote server lifecycle/Tailscale reachability is unverified | `ServerView.swift`, `ServerClient.swift`, `core/src/main.rs` | Classified tailnet addresses may still be unreachable, blocked by VPN/ACLs or unavailable on suspension | Verify a real device-to-host path and add health timeout/failover status; endpoint policy alone does not prove a Tailscale connection. |
| medium | MLX model loading and generation are compile-validated but not hardware-validated | `MLXInferenceEngine.swift`, `MLXChatView.swift` | Apple-Silicon memory, Metal kernels, tokenizer compatibility and real Hub cache behavior may still fail at runtime | Run a small public safetensors model on a physical Apple-Silicon iPhone/iPad and record load, stream, cancellation and memory evidence. |

### 2) Technical Debt

| Debt item | Why it exists | Where | Risk if ignored | Suggested fix |
|-----------|---------------|-------|-----------------|---------------|
| Embedded server lifecycle is app-scoped but not background-capable | `InferenceCoordinator` stops the server on scene background and owns shutdown of the local engine | `ios/KoinoAI/InferenceCoordinator.swift`, `ios/KoinoAI/KoinoAIApp.swift` | A suspended app cannot promise continued service; shutdown races still need device evidence | Verify foreground/background transitions and cancellation on hardware, then evaluate permitted background execution APIs. |
| No Cargo CI or lockfile policy documented | Initial bootstrap omitted CI | `core/Cargo.lock`, `AGENTS.md` | Regressions may be merged unnoticed | Add reproducible CI after platform build contract is fixed. |
| No iOS test execution record | CoreSimulator is unavailable on the audit host | `ios/README.md`, `PROGRESS.md` | Swift runtime behavior can regress silently | Run the compiled test bundle on a simulator or physical device. |
| MLX uses direct Hugging Face adapters instead of macro convenience APIs | Upstream macro target could not resolve SwiftSyntax modules for the simulator build | `ios/KoinoAI/MLXHuggingFaceAdapters.swift`, `ios/project.yml` | Future upstream protocol changes can require a synchronized adapter update | Keep the adapter contract tests and recheck against each pinned MLX Swift LM release. |

### 3) Security Concerns

| Risk | OWASP category (if applicable) | Evidence | Current mitigation | Gap |
|------|--------------------------------|----------|--------------------|-----|
| API auth exists only in desktop process and token lifecycle is static | A07 | `core/src/main.rs`, `core/src/lib.rs` | Bearer token and constant-time comparison | Rotation, secure iOS storage and rate limiting are missing. |
| HF downloads have partial gated/auth coverage | A10 | `HubClient.swift`, `ModelStore.swift`, `SettingsView.swift` | HTTPS, pinned revision, path validation, optional Keychain token, HF-only redirect authorization and checksum validation | License acceptance, token rotation UX and durable resume/recovery are missing. |
| Request body is bounded but concurrency/timeout limits are incomplete | A04 | `core/src/lib.rs`, `request.rs` | 128 KiB body and field limits | Per-request timeout, queue and cancellation are missing. |

### 4) Performance and Scaling Concerns

| Concern | Evidence | Current symptom | Scaling risk | Suggested improvement |
|---------|----------|-----------------|-------------|-----------------------|
| Full local model is loaded by the Swift client with fixed context/batch values | `LocalChatView.swift` | No measured memory or token metrics | Device memory/thermal failures | Expose measured capabilities and adaptive limits. |
| No HTTP concurrency or queue policy | `core/src/lib.rs`, `docs/SPECIFICATIONS.md` | Any future engine would need external serialization | Concurrent generation can exhaust memory | Add one-generation gate, queue status and cancellation. |

### 5) Fragile/High-Churn Areas

| Area | Why fragile | Churn signal | Safe change strategy |
|------|-------------|--------------|----------------------|
| `ios/KoinoAI/ModelStore.swift` | Mixes persistence, URLSession callbacks and publication | Top churn file in scan history | Add focused tests and preserve staging/lock invariants. |
| `ios/KoinoAI/KoinoAIApp.swift` | Owns shared store and tab composition | Top churn file in scan history | Keep dependency injection stable while adding tabs. |
| `core/src/lib.rs` | Contract/auth/route state in one file | Recent history includes API contract changes | Add route-level tests before splitting modules. |

### 6) `[ASK USER]` Questions

1. [ASK USER] Quelle licence de projet doit être publiée dans le dépôt ?
2. [ASK USER] Quels modèles exacts d’iPhone/iPad et versions iOS doivent constituer la matrice appareil obligatoire ?
3. [ASK USER] Le choix iOS 26.0 est-il définitif, ou faut-il définir un minimum compatible avec les appareils cibles ?

### 7) Evidence

- `PROGRESS.md`
- `core/src/lib.rs`
- `core/src/request.rs`
- `ios/KoinoAI/ModelStore.swift`
- `ios/project.yml`
