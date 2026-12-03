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

The API now has route-level tests for public health, bearer protection, malformed JSON and honest `503` behavior when no inference engine is connected. Chat still returns `503` until a real engine backend is integrated. It is not exposed on LAN, has no SSE or FFI, and is not an iOS build.
