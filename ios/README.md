# iOS bootstrap
Requires macOS, Xcode with iOS 26 SDK, XcodeGen. Run xcodegen generate from ios/, open KoinoAI.xcodeproj, choose simulator or physical device and configure signing.

## Implemented in source
- Public Hugging Face model search and repository file listing.
- Single foreground GGUF download, progress observation and cancellation.
- Downloads pinned to a commit SHA; validated path segments and GGUF magic bytes.
- Persistent model library in Application Support, excluded from backup; atomic directory publication and confirmed deletion.

## Limitations
No build/device verification yet. Header validation is not full GGUF validation or checksum verification. No authenticated/gated downloads, background transfer recovery, resume, multipart assembly, disk quota or inference. A suspended app may interrupt a download; cancellation may race a completed transfer. Rust desktop bootstrap remains independent until FFI integration. Tailscale and server lifecycle remain unverified.

Tests are included for search URL construction, catalog decoding, path validation, revision pinning, identity and header checking. Run them in Xcode. Do not treat source publication as a successful test.
