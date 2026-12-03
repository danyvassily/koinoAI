# iOS application

Requires macOS, Xcode with the iOS SDK and XcodeGen when `ios/project.yml` changes. The generated `KoinoAI.xcodeproj` is checked in so it can also be opened directly in Xcode.

```bash
cd ios
xcodegen generate
xcodebuild -project KoinoAI.xcodeproj -scheme KoinoAI -sdk iphoneos -configuration Debug \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
```

For a compile-only test build:

```bash
xcodebuild -project KoinoAI.xcodeproj -scheme KoinoAI -sdk iphonesimulator \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build-for-testing
```

The native app and test bundle compile on Xcode 27.2 with the iOS 27.2 SDK. XCTest execution requires an available CoreSimulator runtime or physical device; this checkout’s host currently reports `CoreSimulatorService ... Connection refused`.

The Xcode target runs `scripts/build-rust-ffi.sh` before linking. It builds `koino-core` as a static library for the active device or simulator architectures and links the checked-in C header through the Swift bridging header.

## Implemented in source
- Public Hugging Face model search and repository file listing.
- Single foreground GGUF download, progress observation and cancellation.
- Foreground cancellation persists URLSession resume data and retries the same model from Application Support.
- Downloads pinned to a commit SHA; validated path segments, GGUF version/metadata, catalog size and LFS SHA-256 when provided.
- Optional Hugging Face read token stored in Keychain; authorization is stripped from redirects outside Hugging Face hosts.
- Gated repositories are detected and kept blocked until a future license-acceptance flow exists.
- A local inference contract now owns GGUF load/unload, streaming generation, cancellation and reported capabilities around SwiftLlama.
- The Swift request boundary calls the linked Rust C ABI for bounded request validation; the ABI also defines a callback gateway for the later SwiftLlama-to-Rust engine connection.
- Local Chat can start an embedded loopback Axum server on an ephemeral port; it uses the same loaded SwiftLlama callback, Keychain server token and controlled stop path. `InferenceCoordinator` owns that server at app scope and stops it when the scene enters the background.
- The Server tab calls the Rust `/health` and authenticated `/v1/models` endpoints with a configurable base URL, then sends OpenAI chat completions and consumes SSE when a ready model is exposed; the server API token is stored in Keychain.
- Server endpoints are classified as loopback, Tailscale MagicDNS (`*.ts.net`), Tailscale IPv4 (`100.64.0.0/10`), Tailscale IPv6 (`fd7a:115c:a1e0::/48`) or HTTPS remote; arbitrary remote HTTP remains rejected. The app uses a separately installed Tailscale VPN and never embeds a Tailscale auth key.
- MLX Swift tab loads public Hugging Face safetensors models through `MLXLLM`/`MLXLMCommon` and streams replies with `ChatSession`; direct app adapters preserve the official Hugging Face snapshot and tokenizer implementations without the optional SwiftSyntax macro product. GGUF remains on the SwiftLlama path.
- Persistent model library in Application Support, excluded from backup; atomic directory publication and confirmed deletion.

## Limitations
No physical-device or runtime inference verification yet. The local engine contract and embedded loopback HTTP server use the real SwiftLlama callback, but no real GGUF generation or MLX model download/generation has run on this host. The desktop Rust binary still uses `NoEngine`; the embedded iOS server is app-scoped through `InferenceCoordinator` and stops on scene background, but is not a background execution service. The remote chat path compiles but has not run against a ready engine or a physical network path. GGUF validation parses the bounded header/metadata needed to require `general.architecture`, but does not yet inspect the complete tensor index or prove runtime architecture compatibility. Remote URL policy rejects arbitrary HTTP and allows loopback, HTTPS, MagicDNS `*.ts.net` or Tailscale address ranges; Tailscale installation, VPN lifecycle, ACLs and device reachability remain unverified. There is no background URLSession recovery, multipart assembly or disk quota. Gated-model license acceptance is not implemented. A suspended app may interrupt a foreground transfer; cancellation may still race a completed transfer.

Tests are included for search/detail URL construction, catalog and GGUF metadata decoding, path validation, revision pinning, identity, header, size and checksum checking, plus MLX model/repository identifier validation before network access. The iPhoneOS application and iphonesimulator XCTest bundle compile with the MLX Metal sources; runtime execution remains pending an available simulator or device.
