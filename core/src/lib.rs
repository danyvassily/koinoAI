//! Initial HTTP contract. No inference backend is connected yet.
mod request;
use axum::{
    extract::{rejection::JsonRejection, DefaultBodyLimit, State},
    http::{HeaderMap, StatusCode},
    response::{IntoResponse, Response},
    routing::{get, post},
    Json, Router,
};
use request::ChatRequest;
use serde_json::json;
use subtle::ConstantTimeEq;

#[derive(Clone)]
struct ApiState {
    token: String,
}

pub fn router(token: String) -> Result<Router, &'static str> {
    if token.len() < 32 {
        return Err("API token must contain at least 32 bytes");
    }
    Ok(Router::new()
        .route("/health", get(health))
        .route("/v1/models", get(models))
        .route("/v1/chat/completions", post(chat))
        .layer(DefaultBodyLimit::max(128 * 1024))
        .with_state(ApiState { token }))
}

async fn health() -> Json<serde_json::Value> {
    Json(json!({"status":"online","inference_ready":false}))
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
    Json(json!({"object":"list","data":[]})).into_response()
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
    let message = if request.stream {
        "No streaming inference engine connected"
    } else {
        "No inference engine connected"
    };
    error(
        StatusCode::SERVICE_UNAVAILABLE,
        message,
        "engine_unavailable",
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use axum::{body::Body, http::Request};
    use tower::ServiceExt;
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
