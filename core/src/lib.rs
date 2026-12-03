//! OpenAI-compatible HTTP boundary with an explicit, pluggable inference engine.
mod ffi;
mod request;
mod server;
use axum::response::sse::{Event, KeepAlive, Sse};
use axum::{
    extract::{rejection::JsonRejection, DefaultBodyLimit, State},
    http::{HeaderMap, StatusCode},
    response::{IntoResponse, Response},
    routing::{get, post},
    Json, Router,
};
use futures_util::{stream, Stream, StreamExt};
use request::ChatRequest;
use serde_json::json;
use std::{
    future::Future,
    pin::Pin,
    sync::Arc,
    time::{SystemTime, UNIX_EPOCH},
};
use subtle::ConstantTimeEq;

pub use request::{EngineMessage, EngineRequest};

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum EngineError {
    Unavailable,
    Failed(String),
}

pub type EngineFuture = Pin<Box<dyn Future<Output = Result<String, EngineError>> + Send>>;
pub type EngineStream = Pin<Box<dyn Stream<Item = Result<String, EngineError>> + Send>>;
pub type EngineStreamFuture =
    Pin<Box<dyn Future<Output = Result<EngineStream, EngineError>> + Send>>;

pub trait InferenceEngine: Send + Sync {
    fn is_ready(&self) -> bool;
    fn model_ids(&self) -> Vec<String>;
    fn stream(&self, request: EngineRequest) -> EngineStreamFuture;
    fn complete(&self, request: EngineRequest) -> EngineFuture;
}

struct NoEngine;

impl InferenceEngine for NoEngine {
    fn is_ready(&self) -> bool {
        false
    }

    fn model_ids(&self) -> Vec<String> {
        Vec::new()
    }

    fn stream(&self, _request: EngineRequest) -> EngineStreamFuture {
        Box::pin(async { Err(EngineError::Unavailable) })
    }

    fn complete(&self, _request: EngineRequest) -> EngineFuture {
        Box::pin(async { Err(EngineError::Unavailable) })
    }
}

#[derive(Clone)]
struct ApiState {
    token: String,
    engine: Arc<dyn InferenceEngine>,
}

pub fn router(token: String) -> Result<Router, &'static str> {
    router_with_engine(token, Arc::new(NoEngine))
}

pub fn router_with_engine(
    token: String,
    engine: Arc<dyn InferenceEngine>,
) -> Result<Router, &'static str> {
    if token.len() < 32 {
        return Err("API token must contain at least 32 bytes");
    }
    Ok(Router::new()
        .route("/health", get(health))
        .route("/v1/models", get(models))
        .route("/v1/chat/completions", post(chat))
        .layer(DefaultBodyLimit::max(128 * 1024))
        .with_state(ApiState { token, engine }))
}

async fn health(State(state): State<ApiState>) -> Json<serde_json::Value> {
    Json(json!({"status":"online","inference_ready":state.engine.is_ready()}))
}

fn authorized(headers: &HeaderMap, state: &ApiState) -> bool {
    headers
        .get("authorization")
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.strip_prefix("Bearer "))
        .map(|v| bool::from(v.as_bytes().ct_eq(state.token.as_bytes())))
        .unwrap_or(false)
}

fn error(status: StatusCode, message: &str, code: &str) -> Response {
    (
        status,
        Json(json!({"error":{"message":message,"type":"api_error","code":code}})),
    )
        .into_response()
}

async fn models(State(state): State<ApiState>, headers: HeaderMap) -> Response {
    if !authorized(&headers, &state) {
        return error(
            StatusCode::UNAUTHORIZED,
            "Invalid API key",
            "invalid_api_key",
        );
    }
    let data = state
        .engine
        .model_ids()
        .into_iter()
        .map(|id| json!({"id": id, "object": "model", "owned_by": "koinoai"}))
        .collect::<Vec<_>>();
    Json(json!({"object":"list","data":data})).into_response()
}

async fn chat(
    State(state): State<ApiState>,
    headers: HeaderMap,
    payload: Result<Json<ChatRequest>, JsonRejection>,
) -> Response {
    if !authorized(&headers, &state) {
        return error(
            StatusCode::UNAUTHORIZED,
            "Invalid API key",
            "invalid_api_key",
        );
    }
    let Json(request) = match payload {
        Ok(v) => v,
        Err(_) => {
            return error(
                StatusCode::BAD_REQUEST,
                "Invalid or unsupported request",
                "invalid_request",
            )
        }
    };
    if let Err(message) = request.validate() {
        return error(StatusCode::BAD_REQUEST, message, "invalid_request");
    }
    if !state.engine.is_ready() {
        let message = if request.stream {
            "No streaming inference engine connected"
        } else {
            "No inference engine connected"
        };
        return error(
            StatusCode::SERVICE_UNAVAILABLE,
            message,
            "engine_unavailable",
        );
    }
    let streaming = request.stream;
    let model = request.model.clone();
    let engine_request = request.into_engine_request();
    if streaming {
        let fragments = match state.engine.stream(engine_request).await {
            Ok(fragments) => fragments,
            Err(EngineError::Unavailable) => {
                return error(
                    StatusCode::SERVICE_UNAVAILABLE,
                    "Inference engine became unavailable",
                    "engine_unavailable",
                )
            }
            Err(EngineError::Failed(message)) => {
                return error(StatusCode::INTERNAL_SERVER_ERROR, &message, "engine_failed")
            }
        };
        let created = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|duration| duration.as_secs())
            .unwrap_or_default();
        let events = fragments.map(move |fragment| {
            let data = match fragment {
                Ok(content) => json!({
                    "id": "chatcmpl-koinoai",
                    "object": "chat.completion.chunk",
                    "created": created,
                    "model": model,
                    "choices": [{"index": 0, "delta": {"role": "assistant", "content": content}, "finish_reason": null}]
                }),
                Err(EngineError::Unavailable) => json!({
                    "error": {"message": "Inference engine became unavailable", "type": "api_error", "code": "engine_unavailable"}
                }),
                Err(EngineError::Failed(message)) => json!({
                    "error": {"message": message, "type": "api_error", "code": "engine_failed"}
                }),
            };
            Ok::<Event, std::convert::Infallible>(Event::default().data(data.to_string()))
        });
        let done = stream::once(async {
            Ok::<Event, std::convert::Infallible>(Event::default().data("[DONE]"))
        });
        return Sse::new(events.chain(done))
            .keep_alive(KeepAlive::default())
            .into_response();
    }
    match state.engine.complete(engine_request).await {
        Ok(content) => {
            let created = SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .map(|duration| duration.as_secs())
                .unwrap_or_default();
            Json(json!({
                "id": "chatcmpl-koinoai",
                "object": "chat.completion",
                "created": created,
                "model": model,
                "choices": [{
                    "index": 0,
                    "message": {"role": "assistant", "content": content},
                    "finish_reason": "stop"
                }]
            }))
            .into_response()
        }
        Err(EngineError::Unavailable) => error(
            StatusCode::SERVICE_UNAVAILABLE,
            "Inference engine became unavailable",
            "engine_unavailable",
        ),
        Err(EngineError::Failed(message)) => {
            error(StatusCode::INTERNAL_SERVER_ERROR, &message, "engine_failed")
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use axum::{body::Body, http::Request};
    use tower::ServiceExt;

    struct TestEngine;

    impl InferenceEngine for TestEngine {
        fn is_ready(&self) -> bool {
            true
        }

        fn model_ids(&self) -> Vec<String> {
            vec!["test-model".into()]
        }

        fn stream(&self, request: EngineRequest) -> EngineStreamFuture {
            Box::pin(async move {
                assert_eq!(request.model, "test-model");
                let fragments: EngineStream = Box::pin(stream::iter(vec![Ok(
                    "real engine output from test adapter".into(),
                )]));
                Ok(fragments)
            })
        }

        fn complete(&self, request: EngineRequest) -> EngineFuture {
            Box::pin(async move {
                assert_eq!(request.model, "test-model");
                Ok("real engine output from test adapter".into())
            })
        }
    }
    #[test]
    fn rejects_short_token() {
        assert!(router("short".into()).is_err());
    }
    #[test]
    fn accepts_long_token() {
        assert!(router("a".repeat(32)).is_ok());
    }
    #[test]
    fn auth_checks_bearer() {
        let state = ApiState {
            token: "a".repeat(32),
            engine: Arc::new(NoEngine),
        };
        let mut h = HeaderMap::new();
        assert!(!authorized(&h, &state));
        h.insert(
            "authorization",
            format!("Bearer {}", state.token).parse().unwrap(),
        );
        assert!(authorized(&h, &state));
        h.insert("authorization", "Bearer wrong".parse().unwrap());
        assert!(!authorized(&h, &state));
    }

    #[tokio::test]
    async fn health_is_public() {
        let app = router("a".repeat(32)).unwrap();
        let response = app
            .oneshot(
                Request::builder()
                    .uri("/health")
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(response.status(), StatusCode::OK);
    }

    #[tokio::test]
    async fn ready_engine_is_exposed_without_production_simulation() {
        let app = router_with_engine("a".repeat(32), Arc::new(TestEngine)).unwrap();
        let response = app
            .oneshot(
                Request::builder()
                    .method("POST")
                    .uri("/v1/chat/completions")
                    .header("authorization", format!("Bearer {}", "a".repeat(32)))
                    .header("content-type", "application/json")
                    .body(Body::from(
                        r#"{"model":"test-model","messages":[{"role":"user","content":"hello"}]}"#,
                    ))
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(response.status(), StatusCode::OK);
        let body = axum::body::to_bytes(response.into_body(), usize::MAX)
            .await
            .unwrap();
        let body = String::from_utf8(body.to_vec()).unwrap();
        assert!(body.contains("real engine output from test adapter"));
    }

    #[tokio::test]
    async fn ready_engine_streams_openai_sse_chunks() {
        let app = router_with_engine("a".repeat(32), Arc::new(TestEngine)).unwrap();
        let response = app
            .oneshot(
                Request::builder()
                    .method("POST")
                    .uri("/v1/chat/completions")
                    .header("authorization", format!("Bearer {}", "a".repeat(32)))
                    .header("content-type", "application/json")
                    .body(Body::from(
                        r#"{"model":"test-model","messages":[{"role":"user","content":"hello"}],"stream":true}"#,
                    ))
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(response.status(), StatusCode::OK);
        assert_eq!(response.headers()["content-type"], "text/event-stream");
        let body = axum::body::to_bytes(response.into_body(), usize::MAX)
            .await
            .unwrap();
        let body = String::from_utf8(body.to_vec()).unwrap();
        assert!(body.contains("real engine output from test adapter"));
        assert!(body.contains("data: [DONE]"));
    }

    #[tokio::test]
    async fn models_require_bearer_token() {
        let app = router("a".repeat(32)).unwrap();
        let response = app
            .oneshot(
                Request::builder()
                    .uri("/v1/models")
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(response.status(), StatusCode::UNAUTHORIZED);
    }

    #[tokio::test]
    async fn valid_chat_reports_missing_engine_without_simulation() {
        let token = "a".repeat(32);
        let app = router(token.clone()).unwrap();
        let response = app
            .oneshot(
                Request::builder()
                    .method("POST")
                    .uri("/v1/chat/completions")
                    .header("authorization", format!("Bearer {token}"))
                    .header("content-type", "application/json")
                    .body(Body::from(
                        r#"{"model":"local","messages":[{"role":"user","content":"hello"}],"stream":true}"#,
                    ))
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(response.status(), StatusCode::SERVICE_UNAVAILABLE);
    }

    #[tokio::test]
    async fn malformed_chat_is_bad_request() {
        let token = "a".repeat(32);
        let app = router(token.clone()).unwrap();
        let response = app
            .oneshot(
                Request::builder()
                    .method("POST")
                    .uri("/v1/chat/completions")
                    .header("authorization", format!("Bearer {token}"))
                    .header("content-type", "application/json")
                    .body(Body::from("not-json"))
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(response.status(), StatusCode::BAD_REQUEST);
    }
}
