use crate::ffi::{
    koino_core_engine_complete, koino_core_engine_create, koino_core_engine_destroy,
    KoinoCoreEngine, KoinoCoreMessage, KoinoCoreRequest, KOINO_CORE_CANCELLED,
    KOINO_CORE_ENGINE_FAILED, KOINO_CORE_OK,
};
use crate::{
    router_with_engine, EngineError, EngineFuture, EngineRequest, EngineStream, EngineStreamFuture,
    InferenceEngine,
};
use futures_util::stream;
use std::ffi::{CStr, CString};
use std::net::SocketAddr;
use std::os::raw::{c_char, c_void};
use std::ptr;
use std::sync::{Arc, Mutex};
use std::thread::{self, JoinHandle};
use tokio::sync::{mpsc, oneshot};

struct RawRequest {
    _model: CString,
    _roles: Vec<CString>,
    _contents: Vec<CString>,
    _messages: Vec<KoinoCoreMessage>,
    request: KoinoCoreRequest,
}

impl RawRequest {
    fn new(request: EngineRequest) -> Result<Self, EngineError> {
        let model = CString::new(request.model)
            .map_err(|_| EngineError::Failed("Model contains a NUL byte".into()))?;
        let roles = request
            .messages
            .iter()
            .map(|message| CString::new(message.role))
            .collect::<Result<Vec<_>, _>>()
            .map_err(|_| EngineError::Failed("Message role contains a NUL byte".into()))?;
        let contents = request
            .messages
            .iter()
            .map(|message| CString::new(message.content.as_str()))
            .collect::<Result<Vec<_>, _>>()
            .map_err(|_| EngineError::Failed("Message contains a NUL byte".into()))?;
        let messages = roles
            .iter()
            .zip(contents.iter())
            .map(|(role, content)| KoinoCoreMessage {
                role: role.as_ptr(),
                content: content.as_ptr(),
            })
            .collect::<Vec<_>>();
        let raw_request = KoinoCoreRequest {
            model: model.as_ptr(),
            messages: messages.as_ptr(),
            message_count: messages.len(),
            temperature: request.temperature,
            max_tokens: request.max_tokens,
            seed: 42,
        };
        Ok(Self {
            _model: model,
            _roles: roles,
            _contents: contents,
            _messages: messages,
            request: raw_request,
        })
    }
}

#[derive(Clone)]
struct CallbackEngine {
    handle: *mut KoinoCoreEngine,
    model_id: String,
    generation_gate: Arc<Mutex<()>>,
}

unsafe impl Send for CallbackEngine {}
unsafe impl Sync for CallbackEngine {}

impl CallbackEngine {
    fn invoke_complete(&self, request: EngineRequest) -> Result<String, EngineError> {
        let _gate = self
            .generation_gate
            .lock()
            .map_err(|_| EngineError::Failed("Generation lock poisoned".into()))?;
        let raw = RawRequest::new(request)?;
        let mut output = Vec::new();
        let status = unsafe {
            koino_core_engine_complete(
                self.handle,
                &raw.request,
                Some(collect_emit),
                &mut output as *mut Vec<u8> as *mut c_void,
            )
        };
        match status {
            KOINO_CORE_OK => String::from_utf8(output)
                .map_err(|_| EngineError::Failed("Engine emitted invalid UTF-8".into())),
            KOINO_CORE_CANCELLED => Err(EngineError::Failed("Inference cancelled".into())),
            KOINO_CORE_ENGINE_FAILED => {
                Err(EngineError::Failed("Inference callback failed".into()))
            }
            _ => Err(EngineError::Unavailable),
        }
    }

    fn invoke_stream(
        &self,
        request: EngineRequest,
        sender: mpsc::UnboundedSender<Result<String, EngineError>>,
    ) {
        let error_sender = sender.clone();
        let result = (|| {
            let _gate = self
                .generation_gate
                .lock()
                .map_err(|_| EngineError::Failed("Generation lock poisoned".into()))?;
            let raw = RawRequest::new(request)?;
            let emitter = StreamEmitter { sender };
            let status = unsafe {
                koino_core_engine_complete(
                    self.handle,
                    &raw.request,
                    Some(stream_emit),
                    &emitter as *const StreamEmitter as *mut c_void,
                )
            };
            match status {
                KOINO_CORE_OK => Ok(()),
                KOINO_CORE_CANCELLED => Err(EngineError::Failed("Inference cancelled".into())),
                KOINO_CORE_ENGINE_FAILED => {
                    Err(EngineError::Failed("Inference callback failed".into()))
                }
                _ => Err(EngineError::Unavailable),
            }
        })();
        if let Err(error) = result {
            let _ = match &error {
                EngineError::Unavailable | EngineError::Failed(_) => {
                    // The sender is consumed by the emitter only after this scope; this branch
                    // keeps the terminal engine error visible to the HTTP stream.
                    error_sender.send(Err(error))
                }
            };
        }
    }
}

impl InferenceEngine for CallbackEngine {
    fn is_ready(&self) -> bool {
        unsafe { crate::ffi::koino_core_engine_is_ready(self.handle) }
    }

    fn model_ids(&self) -> Vec<String> {
        if self.is_ready() {
            vec![self.model_id.clone()]
        } else {
            Vec::new()
        }
    }

    fn stream(&self, request: EngineRequest) -> EngineStreamFuture {
        let engine = self.clone();
        Box::pin(async move {
            let (sender, receiver) = mpsc::unbounded_channel();
            tokio::task::spawn_blocking(move || engine.invoke_stream(request, sender));
            let output = stream::unfold(receiver, |mut receiver| async move {
                receiver.recv().await.map(|item| (item, receiver))
            });
            let stream: EngineStream = Box::pin(output);
            Ok(stream)
        })
    }

    fn complete(&self, request: EngineRequest) -> EngineFuture {
        let engine = self.clone();
        Box::pin(async move {
            tokio::task::spawn_blocking(move || engine.invoke_complete(request))
                .await
                .map_err(|error| EngineError::Failed(format!("Inference worker failed: {error}")))?
        })
    }
}

struct StreamEmitter {
    sender: mpsc::UnboundedSender<Result<String, EngineError>>,
}

unsafe extern "C" fn collect_emit(context: *mut c_void, bytes: *const u8, length: usize) -> bool {
    if context.is_null() || (bytes.is_null() && length != 0) {
        return false;
    }
    let output = unsafe { &mut *(context as *mut Vec<u8>) };
    let bytes = unsafe { std::slice::from_raw_parts(bytes, length) };
    output.extend_from_slice(bytes);
    true
}

unsafe extern "C" fn stream_emit(context: *mut c_void, bytes: *const u8, length: usize) -> bool {
    if context.is_null() || (bytes.is_null() && length != 0) {
        return false;
    }
    let emitter = unsafe { &*(context as *const StreamEmitter) };
    let bytes = unsafe { std::slice::from_raw_parts(bytes, length) };
    let fragment = match String::from_utf8(bytes.to_vec()) {
        Ok(fragment) => fragment,
        Err(_) => {
            let _ = emitter.sender.send(Err(EngineError::Failed(
                "Engine emitted invalid UTF-8".into(),
            )));
            return false;
        }
    };
    emitter.sender.send(Ok(fragment)).is_ok()
}

pub struct KoinoCoreServer {
    shutdown: Option<oneshot::Sender<()>>,
    thread: Option<JoinHandle<()>>,
    running: Arc<std::sync::atomic::AtomicBool>,
    engine: *mut KoinoCoreEngine,
    port: u16,
}

fn c_string(value: *const c_char) -> Option<String> {
    if value.is_null() {
        return None;
    }
    unsafe { CStr::from_ptr(value).to_str().ok().map(str::to_owned) }
}

#[no_mangle]
pub extern "C" fn koino_core_server_start(
    callbacks: crate::ffi::KoinoCoreCallbacks,
    bind_address: *const c_char,
    api_token: *const c_char,
    model_id: *const c_char,
) -> *mut KoinoCoreServer {
    let Some(bind_address) = c_string(bind_address) else {
        return ptr::null_mut();
    };
    let Some(api_token) = c_string(api_token) else {
        return ptr::null_mut();
    };
    let Some(model_id) = c_string(model_id) else {
        return ptr::null_mut();
    };
    if api_token.len() < 32 || model_id.trim().is_empty() {
        return ptr::null_mut();
    }
    let Ok(address) = bind_address.parse::<SocketAddr>() else {
        return ptr::null_mut();
    };
    let Ok(listener) = std::net::TcpListener::bind(address) else {
        return ptr::null_mut();
    };
    let Ok(port) = listener.local_addr().map(|address| address.port()) else {
        return ptr::null_mut();
    };
    if listener.set_nonblocking(true).is_err() {
        return ptr::null_mut();
    }
    let engine = koino_core_engine_create(callbacks);
    if engine.is_null() {
        return ptr::null_mut();
    }
    let callback_engine = Arc::new(CallbackEngine {
        handle: engine,
        model_id,
        generation_gate: Arc::new(Mutex::new(())),
    });
    let running = Arc::new(std::sync::atomic::AtomicBool::new(false));
    let running_for_thread = Arc::clone(&running);
    let (shutdown_sender, shutdown_receiver) = oneshot::channel();
    let thread = thread::Builder::new()
        .name("koino-core-http".into())
        .spawn(move || {
            let Ok(runtime) = tokio::runtime::Builder::new_multi_thread()
                .enable_all()
                .build()
            else {
                return;
            };
            runtime.block_on(async move {
                let Ok(listener) = tokio::net::TcpListener::from_std(listener) else {
                    return;
                };
                let Ok(app) = router_with_engine(api_token, callback_engine) else {
                    return;
                };
                running_for_thread.store(true, std::sync::atomic::Ordering::Release);
                let _ = axum::serve(listener, app)
                    .with_graceful_shutdown(async {
                        let _ = shutdown_receiver.await;
                    })
                    .await;
                running_for_thread.store(false, std::sync::atomic::Ordering::Release);
            });
        });
    let Ok(thread) = thread else {
        unsafe { koino_core_engine_destroy(engine) };
        return ptr::null_mut();
    };
    Box::into_raw(Box::new(KoinoCoreServer {
        shutdown: Some(shutdown_sender),
        thread: Some(thread),
        running,
        engine,
        port,
    }))
}

#[no_mangle]
pub unsafe extern "C" fn koino_core_server_is_running(server: *const KoinoCoreServer) -> bool {
    server
        .as_ref()
        .map(|server| server.running.load(std::sync::atomic::Ordering::Acquire))
        .unwrap_or(false)
}

#[no_mangle]
pub unsafe extern "C" fn koino_core_server_port(server: *const KoinoCoreServer) -> u16 {
    server
        .as_ref()
        .map(|server| server.port)
        .unwrap_or_default()
}

#[no_mangle]
pub unsafe extern "C" fn koino_core_server_stop(server: *mut KoinoCoreServer) {
    if server.is_null() {
        return;
    }
    let mut server = Box::from_raw(server);
    if let Some(shutdown) = server.shutdown.take() {
        let _ = shutdown.send(());
    }
    if let Some(thread) = server.thread.take() {
        let _ = thread.join();
    }
    koino_core_engine_destroy(server.engine);
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::CString;
    use std::io::{Read, Write};
    use std::time::Duration;

    #[test]
    fn rejects_invalid_server_configuration_without_starting_thread() {
        let callbacks = crate::ffi::KoinoCoreCallbacks {
            context: ptr::null_mut(),
            is_ready: None,
            complete: None,
        };
        let address = CString::new("127.0.0.1:0").unwrap();
        let token = CString::new("short").unwrap();
        let model = CString::new("local").unwrap();
        assert!(koino_core_server_start(
            callbacks,
            address.as_ptr(),
            token.as_ptr(),
            model.as_ptr()
        )
        .is_null());
    }

    #[test]
    fn rejects_invalid_bind_address() {
        let callbacks = crate::ffi::KoinoCoreCallbacks {
            context: ptr::null_mut(),
            is_ready: None,
            complete: None,
        };
        let address = CString::new("not-an-address").unwrap();
        let token = CString::new("12345678901234567890123456789012").unwrap();
        let model = CString::new("local").unwrap();
        assert!(koino_core_server_start(
            callbacks,
            address.as_ptr(),
            token.as_ptr(),
            model.as_ptr()
        )
        .is_null());
    }

    unsafe extern "C" fn ready(_: *mut c_void) -> bool {
        true
    }

    unsafe extern "C" fn complete(
        _: *mut c_void,
        _: *const KoinoCoreRequest,
        emit: crate::ffi::KoinoCoreEmit,
        emit_context: *mut c_void,
    ) -> i32 {
        let output = b"server callback output";
        assert!(emit(emit_context, output.as_ptr(), output.len()));
        KOINO_CORE_OK
    }

    fn http_request(port: u16, request: &[u8]) -> String {
        let mut connection = std::net::TcpStream::connect(("127.0.0.1", port)).unwrap();
        connection.write_all(request).unwrap();
        let mut response = String::new();
        connection.read_to_string(&mut response).unwrap();
        response
    }

    #[test]
    fn starts_serves_health_and_stops_cleanly() {
        let callbacks = crate::ffi::KoinoCoreCallbacks {
            context: ptr::null_mut(),
            is_ready: Some(ready),
            complete: Some(complete),
        };
        let address = CString::new("127.0.0.1:0").unwrap();
        let token = CString::new("12345678901234567890123456789012").unwrap();
        let model = CString::new("local").unwrap();
        let direct_engine = koino_core_engine_create(callbacks);
        assert!(!direct_engine.is_null());
        unsafe { koino_core_engine_destroy(direct_engine) };
        let server =
            koino_core_server_start(callbacks, address.as_ptr(), token.as_ptr(), model.as_ptr());
        assert!(!server.is_null());
        let port = unsafe { koino_core_server_port(server) };
        assert!(port > 0);
        for _ in 0..100 {
            if unsafe { koino_core_server_is_running(server) } {
                break;
            }
            thread::sleep(Duration::from_millis(5));
        }
        assert!(unsafe { koino_core_server_is_running(server) });
        let response = http_request(
            port,
            b"GET /health HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n",
        );
        assert!(response.contains("\"inference_ready\":true"));
        let models = http_request(
            port,
            b"GET /v1/models HTTP/1.1\r\nHost: localhost\r\nAuthorization: Bearer 12345678901234567890123456789012\r\nConnection: close\r\n\r\n",
        );
        assert!(models.contains("\"id\":\"local\""));
        let body =
            br#"{"model":"local","messages":[{"role":"user","content":"hello"}],"stream":true}"#;
        let chat_request = format!(
            "POST /v1/chat/completions HTTP/1.1\r\nHost: localhost\r\nAuthorization: Bearer 12345678901234567890123456789012\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{}",
            body.len(),
            String::from_utf8(body.to_vec()).unwrap()
        );
        let chat = http_request(port, chat_request.as_bytes());
        assert!(chat.contains("server callback output"));
        assert!(chat.contains("[DONE]"));
        unsafe { koino_core_server_stop(server) };
    }
}
