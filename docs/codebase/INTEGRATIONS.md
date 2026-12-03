# External Integrations

## Core Sections (Required)

### 1) Integration Inventory

| System | Type (API/DB/Queue/etc) | Purpose | Auth model | Criticality | Evidence |
|--------|---------------------------|---------|------------|-------------|----------|
| Hugging Face Hub | HTTPS API/download | Search models, inspect blob metadata and download pinned GGUF weights | Public requests or optional read token from Keychain; gated downloads are detected and blocked | high | `ios/KoinoAI/HubClient.swift`, `ModelStore.swift`, `SettingsView.swift` |
| SwiftLlama | Swift Package/native runtime | Local GGUF generation | Package dependency, no app credential | high | `ios/project.yml`, `ios/KoinoAI/InferenceEngine.swift`, `ios/KoinoAI/RustCoreBridge.swift` |
| MLX Swift / MLX Swift LM | Swift Package + Metal runtime | Local safetensors generation and streaming chat | Public Hugging Face repository or the package cache; no app credential beyond Hugging Face’s own optional token path | high | `ios/project.yml`, `ios/KoinoAI/MLXInferenceEngine.swift`, `MLXHuggingFaceAdapters.swift` |
| Hugging Face Swift packages | Swift Package | MLX snapshot download and tokenizer loading | Public Hub client; no hardcoded credential | high | `ios/KoinoAI/MLXHuggingFaceAdapters.swift` |
| Rust C ABI/server | Static library + bridging header | Validate requests, run the embedded loopback Axum server and invoke the real SwiftLlama stream through an owned callback context | API token is supplied by Swift Keychain; callback context is owned by Swift; app-level shutdown is coordinated by `InferenceCoordinator` | high | `core/include/koino_core.h`, `core/src/ffi.rs`, `core/src/server.rs`, `ios/KoinoAI/RustCoreBridge.swift`, `ios/KoinoAI/InferenceCoordinator.swift`, `scripts/build-rust-ffi.sh` |
| Rust `InferenceEngine` | In-process trait boundary | Convert validated OpenAI requests into real engine calls | No production implementation; `NoEngine` is explicit | high | `core/src/lib.rs`, `core/src/request.rs` |
| Rust HTTP server | HTTP/OpenAI-compatible API | Swift health/model connectivity and authenticated chat/SSE transport | `KOINO_API_KEY`; bind address is loopback unless `KOINO_BIND_ADDRESS` is set | high | `core/src/main.rs`, `ios/KoinoAI/ServerClient.swift` |
| crates.io | Cargo registry | Resolve Rust dependencies at build time | Cargo/network | medium | `core/Cargo.toml`, generated `core/Cargo.lock` |
| Tailscale | Private network policy/lifecycle | Swift classifies loopback, MagicDNS `*.ts.net`, tailnet IPv4 `100.64.0.0/10`, tailnet IPv6 `fd7a:115c:a1e0::/48` and HTTPS; arbitrary remote HTTP is rejected | Installed separately; VPN/ACL/device reachability and lifecycle are not implemented; no embedded auth key | high | `ios/KoinoAI/ServerClient.swift`, `ios/KoinoAI/ServerView.swift`, `docs/SPECIFICATIONS.md` |

### 2) Data Stores

| Store | Role | Access layer | Key risk | Evidence |
|-------|------|--------------|----------|----------|
| Application Support/KoinoModels | Installed GGUF and metadata | `ModelStore` | Large files, incomplete recovery and no quota | `ios/KoinoAI/ModelStore.swift` |
| Keychain | Hugging Face read-token storage | `HFTokenStore` | Token lifecycle and rotation UX are minimal | `ios/KoinoAI/ModelStore.swift`, `SettingsView.swift` |
| Keychain | Rust server API-token storage | `ServerTokenStore` | Token lifecycle and chat transport are not yet integrated | `ios/KoinoAI/ServerClient.swift`, `ServerView.swift` |
| SQLite/SwiftData | Intended metadata option | Not implemented | Library metadata is currently JSON files | `docs/SPECIFICATIONS.md`, `ModelStore.swift` |

### 3) Secrets and Credentials Handling

- Credential sources: `KOINO_API_KEY` environment variable for the desktop Rust binary; optional Hugging Face read token in the iOS Keychain.
- Hardcoding checks: no committed secret or weight was found by the initial tree and `.gitignore`; runtime credential audit is `[TODO]`.
- Rotation or lifecycle notes: Rust accepts one process-start token; rotation is `[TODO]`.

### 4) Reliability and Failure Behavior

- Retry/backoff behavior: none in `HubClient` or `ModelStore`; integrity failures fail before publication.
- Timeout policy: `HubClient` sets a 30-second request timeout; foreground URLSession resume data is persisted, while background timeout/recovery is `[TODO]`. MLX uses the Hugging Face package cache and has no app-level download timeout wrapper yet.
- Circuit-breaker or fallback behavior: none; Tailscale endpoint policy is implemented, but failover and real tailnet reachability are `[TODO]`.

### 5) Observability for Integrations

- Logging around external calls: no structured integration logging is present.
- Metrics/tracing coverage: none; dashboard metrics are `[TODO]`.
- Missing visibility gaps: embedded server readiness after asynchronous startup, remote chat runtime status, physical Tailscale/VPN evidence, MLX model download/runtime status, download recovery, license-acceptance state, queue, thermal state, TTFT and tokens/s are not exposed by the current integration layer.

### 6) Evidence

- `ios/KoinoAI/HubClient.swift`
- `ios/KoinoAI/ModelStore.swift`
- `ios/project.yml`
- `docs/SPECIFICATIONS.md`
