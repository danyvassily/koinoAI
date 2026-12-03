# Rust API bootstrap

Desktop smoke-test only. Requires Rust and Cargo.

```bash
cargo fmt --check
cargo test
cargo clippy --all-targets --all-features -- -D warnings
export KOINO_API_KEY="$(openssl rand -hex 32)"
cargo run
```

In another shell using the same key:

```bash
curl http://127.0.0.1:8080/health
curl -H "Authorization: Bearer $KOINO_API_KEY" http://127.0.0.1:8080/v1/models
```

The API now has route-level tests for public health, bearer protection, malformed JSON and honest `503` behavior when no inference engine is connected. The static library also exports a C ABI for bounded request validation and callback-based engine invocation; it does not fabricate inference output. Chat still returns `503` in the desktop binary until a real engine backend is integrated. The iOS build script compiles this library for device and simulator architectures.
