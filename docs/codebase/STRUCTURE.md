# Codebase Structure

## Core Sections (Required)

### 1) Top-Level Map

| Path | Purpose | Evidence |
|------|---------|----------|
| `core/` | Rust HTTP bootstrap and request validation | `core/Cargo.toml`, `core/src/` |
| `ios/` | SwiftUI application specification, views, storage and tests | `ios/project.yml`, `ios/KoinoAI/`, `ios/KoinoAITests/` |
| `docs/` | Product specifications, roadmap and generated codebase map | `docs/SPECIFICATIONS.md`, `docs/ROADMAP.md`, `docs/codebase/` |
| `AGENTS.md` | Repository operating constraints | `AGENTS.md` |
| `README.md` | Project intent and status | `README.md` |
| `PROGRESS.md` | Audited development status and proof log | `PROGRESS.md` |

### 2) Entry Points

- Main runtime entry: `core/src/main.rs` for the desktop Rust smoke server; `ios/KoinoAI/KoinoAIApp.swift` for the iOS app.
- Secondary entry points: `core/src/lib.rs::router`; SwiftUI tabs in `ios/KoinoAI/KoinoAIApp.swift`.
- How entry is selected: Cargo binary convention for Rust; `@main` and the XcodeGen target declaration for iOS. The `.xcodeproj` is not generated in the repository.

### 3) Module Boundaries

| Boundary | What belongs here | What must not be here |
|----------|-------------------|------------------------|
| `core/src/` | HTTP routing, auth, JSON contract and Rust runtime bootstrap | iOS UI or model files |
| `ios/KoinoAI/` | SwiftUI views, HF client, local model storage and SwiftLlama call site | Rust server implementation or secrets |
| `ios/KoinoAITests/` | XCTest coverage for URL/catalogue/path behavior | Production persistence or network side effects |
| `docs/` | Stated requirements, roadmap and evidence-backed architecture notes | Runtime code or model weights |

### 4) Naming and Organization Rules

- File naming pattern: PascalCase for Swift types/files (`ModelStore.swift`), snake_case for Rust modules (`request.rs`), uppercase Markdown documents (`README.md`).
- Directory organization pattern: top-level by platform/runtime (`core`, `ios`), with Swift source and tests separated.
- Import aliasing or path conventions: no aliases or custom module paths are configured; Swift uses module imports and Rust uses crate-local modules.

### 5) Evidence

- `docs/codebase/.codebase-scan.txt`
- `core/src/main.rs`
- `ios/project.yml`
- `ios/KoinoAI/KoinoAIApp.swift`
