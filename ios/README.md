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

## Implemented in source
- Public Hugging Face model search and repository file listing.
- Single foreground GGUF download, progress observation and cancellation.
- Downloads pinned to a commit SHA; validated path segments and GGUF magic bytes.
- Persistent model library in Application Support, excluded from backup; atomic directory publication and confirmed deletion.

## Limitations
No physical-device or runtime inference verification yet. Header validation is not full GGUF validation or checksum verification. No authenticated/gated downloads, background transfer recovery, resume, multipart assembly, disk quota or server inference. A suspended app may interrupt a download; cancellation may race a completed transfer. Rust desktop bootstrap remains independent until FFI integration. Tailscale and server lifecycle remain unverified.

Tests are included for search URL construction, catalog decoding, path validation, revision pinning, identity and header checking. Their simulator test bundle compilation is verified; runtime execution remains pending an available simulator or device.
