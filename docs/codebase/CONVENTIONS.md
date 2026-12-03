# Coding Conventions

## Core Sections (Required)

### 1) Naming Rules

| Item | Rule | Example | Evidence |
|------|------|---------|----------|
| Files | PascalCase for Swift, snake_case for Rust, uppercase for top-level docs | `ModelStore.swift`, `request.rs` | `ios/KoinoAI/`, `core/src/`, root files |
| Functions/methods | Swift lower camel case; Rust snake_case | `weightsURL(for:)`, `validate` | `ios/KoinoAI/ModelStore.swift`, `core/src/request.rs` |
| Types/interfaces | PascalCase | `InstalledModel`, `ChatRequest`, `HubError` | representative Swift/Rust sources |
| Constants/env vars | Swift type members/camel case; environment variables uppercase snake case | `KOINO_API_KEY` | `core/src/main.rs` |

### 2) Formatting and Linting

- Formatter: `rustfmt`, no checked-in configuration file.
- Linter: Clippy for Rust, no checked-in Swift lint configuration.
- Most relevant enforced rules: formatting; audit commands use `cargo clippy --all-targets --all-features -- -D warnings`.
- Run commands: `cd core && cargo fmt --check`; `cd core && cargo clippy --all-targets --all-features -- -D warnings`.

### 3) Import and Module Conventions

- Import grouping/order: standard library or platform imports followed by external modules; no explicit grouping rule is configured.
- Alias vs relative import policy: no aliases; Rust declares `mod request`, Swift imports `Foundation`, `SwiftUI`, `SwiftLlama` as needed.
- Public exports/barrel policy: Rust exposes `router` from `lib.rs`; Swift has no barrel files.

### 4) Error and Logging Conventions

- Error strategy by layer: Swift uses typed `LocalizedError` values and view-local error text; Rust maps auth/validation failures to structured JSON HTTP errors.
- Logging style and required context fields: no application logging library or structured logging configuration is present.
- Sensitive-data redaction rules: requirements prohibit secrets/logs in Git, but runtime redaction is `[TODO]`.

### 5) Testing Conventions

- Test file naming/location rule: Rust tests are inline; Swift tests are in `ios/KoinoAITests/*Tests.swift`.
- Mocking strategy norm: current tests use pure URL/JSON/file fixtures; network mocking is `[TODO]`.
- Coverage expectation: `[TODO]`; no threshold or coverage configuration is present.

### 6) Evidence

- `core/src/lib.rs`
- `core/src/request.rs`
- `ios/KoinoAI/HubClient.swift`
- `ios/KoinoAITests/HubClientTests.swift`
