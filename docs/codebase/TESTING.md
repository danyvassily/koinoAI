# Testing Patterns

## Core Sections (Required)

### 1) Test Stack and Commands

- Primary test framework: Rust built-in test harness and XCTest (Swift version not separately pinned).
- Assertion/mocking tools: Rust `assert!`; XCTest assertions; no network mocking dependency.
- Commands:

```bash
cd core && cargo test
cd core && cargo test --all-targets
cd core && cargo clippy --all-targets --all-features -- -D warnings
cd ios && xcodegen generate && xcodebuild test -scheme KoinoAI -destination 'platform=iOS Simulator,name=iPhone 17'
```

The simulator test bundle compiles with `build-for-testing`; runtime XCTest execution is currently unavailable because CoreSimulator returns `Connection refused` on the audit host.

### 2) Test Layout

- Test file placement pattern: Rust inline `#[cfg(test)]` modules; Swift tests in `ios/KoinoAITests/`.
- Naming convention: `*Tests.swift` for XCTest classes; descriptive Rust function names.
- Setup files and where they run: none present.

### 3) Test Scope Matrix

| Scope | Covered? | Typical target | Notes |
|-------|----------|----------------|-------|
| Unit | yes | request validation, C-layout FFI validation and callbacks, Swift-to-Rust request validation, engine-request mapping, bearer auth, route status/response behavior, OpenAI SSE mapping with test adapter, Swift URL/path/GGUF-header-metadata/checksum/inference-request/server-client/chat/Tailscale endpoint fixtures, MLX model/repository identifier validation | Rust suite passed 20 tests; Swift test bundle compiled for arm64/x86_64 but did not execute. |
| Integration | partial | Rust embedded server loopback `/health`, authenticated `/v1/models`, OpenAI SSE callback and stop; real HF transfer, SwiftLlama device generation and MLX model load/generation | Rust loopback integration passed; device/runtime portions remain `[TODO]` |
| E2E | no | device generation and Mac/Tailscale streaming | `[TODO]` |

### 4) Mocking and Isolation Strategy

- Main mocking approach: pure values and temporary files; `HubClient` is injectable by `URLSession` but no mock protocol exists.
- Isolation guarantees: tests use local JSON and a unique temporary file; no shared external state is asserted.
- Common failure mode in tests: network/device tests cannot run without Xcode, simulator/device and external service access.

### 5) Coverage and Quality Signals

- Coverage tool + threshold: `[TODO]`; no configuration found.
- Current reported coverage: `[TODO]`.
- Known gaps/flaky areas: real HF transfer/resume interruption, Keychain runtime behavior, download cancellation/race, background URLSession recovery, remote server/device integration, runtime SwiftLlama callback cancellation, memory/thermal lifecycle, device LAN/Tailscale paths.

### 6) Evidence

- `core/src/lib.rs`
- `core/src/request.rs`
- `ios/KoinoAITests/HubClientTests.swift`
- `ios/KoinoAITests/ModelPathsTests.swift`
- `ios/KoinoAITests/MLXInferenceEngineTests.swift`
- `PROGRESS.md`
