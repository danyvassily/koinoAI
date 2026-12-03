# Technology Stack

## Core Sections (Required)

### 1) Runtime Summary

| Area | Value | Evidence |
|------|-------|----------|
| Primary language | Swift for the iOS app; Rust for the HTTP core | `ios/KoinoAI/*.swift`, `core/src/*.rs` |
| Runtime + version | Swift 6.4.2 / Xcode 27.2 on the audit host; Rust 1.94.1; iOS deployment target 26.0 | `ios/project.yml`; audit terminal output; `core/Cargo.toml` |
| Package manager | Cargo for Rust; Swift Package Manager dependency declaration | `core/Cargo.toml`, `ios/project.yml` |
| Module/build system | Cargo crate/static library and Xcode project generated from XcodeGen specification | `core/Cargo.toml`, `core/include/koino_core.h`, `ios/project.yml`, `ios/KoinoAI.xcodeproj/project.pbxproj` |

### 2) Production Frameworks and Dependencies

| Dependency | Version | Role in system | Evidence |
|------------|---------|----------------|----------|
| axum | `0.8` | Rust HTTP routing and responses | `core/Cargo.toml`, `core/src/lib.rs` |
| tokio | `1`, `net`, `rt-multi-thread`, `macros` | Rust async runtime and TCP listener | `core/Cargo.toml`, `core/src/main.rs` |
| serde / serde_json | `1` | JSON request decoding and response encoding | `core/Cargo.toml`, `core/src/request.rs` |
| subtle | `2` | Constant-time bearer token comparison | `core/Cargo.toml`, `core/src/lib.rs` |
| SwiftLlama | exact `1.2.0` | Native GGUF generation from Swift | `ios/project.yml`, `ios/KoinoAI/LocalChatView.swift` |
| Rust C ABI | checked-in header + Cargo static library | Swift request validation and future callback engine bridge | `core/include/koino_core.h`, `core/src/ffi.rs`, `scripts/build-rust-ffi.sh` |

### 3) Development Toolchain

| Tool | Purpose | Evidence |
|------|---------|----------|
| `cargo fmt` | Rust formatting | `core/src/*.rs`; `AGENTS.md` |
| `cargo clippy` | Rust linting | `AGENTS.md`, audit command |
| `cargo test` | Rust unit tests | `core/src/lib.rs`, `core/src/request.rs` |
| XCTest | Swift unit tests | `ios/KoinoAITests/*.swift` |
| XcodeGen 2.49.0 | Regenerates the checked-in iOS project | `ios/project.yml`, `ios/KoinoAI.xcodeproj/project.pbxproj`, audit command |

### 4) Key Commands

```bash
cd core && cargo fmt --check
cd core && cargo test
cd core && cargo clippy --all-targets --all-features -- -D warnings
cd ios && xcodegen generate
```

### 5) Environment and Config

- Config sources: `core/Cargo.toml`, `ios/project.yml`, `.gitignore`.
- Required env vars: `KOINO_API_KEY` for the desktop Rust binary; iOS runtime secrets are not implemented.
- Deployment/runtime constraints: Rust binary binds loopback `127.0.0.1:8080`; iOS target is declared as 26.0; no physical-device validation exists.

### 6) Evidence

- `core/Cargo.toml`
- `ios/project.yml`
- `AGENTS.md`
- `ios/KoinoAI.xcodeproj/project.pbxproj`
