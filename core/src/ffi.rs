use crate::request::{EngineMessage, EngineRequest};
use std::ffi::CStr;
use std::os::raw::{c_char, c_void};
use std::ptr;

pub const KOINO_CORE_OK: i32 = 0;
pub const KOINO_CORE_INVALID_ARGUMENT: i32 = 1;
pub const KOINO_CORE_INVALID_MODEL: i32 = 2;
pub const KOINO_CORE_INVALID_MESSAGES: i32 = 3;
pub const KOINO_CORE_INVALID_TEMPERATURE: i32 = 4;
pub const KOINO_CORE_INVALID_MAX_TOKENS: i32 = 5;
pub const KOINO_CORE_UNAVAILABLE: i32 = 6;
pub const KOINO_CORE_ENGINE_FAILED: i32 = 7;
pub const KOINO_CORE_CANCELLED: i32 = 8;

#[repr(C)]
pub struct KoinoCoreMessage {
    pub role: *const c_char,
    pub content: *const c_char,
}

#[repr(C)]
pub struct KoinoCoreRequest {
    pub model: *const c_char,
    pub messages: *const KoinoCoreMessage,
    pub message_count: usize,
    pub temperature: f32,
    pub max_tokens: u32,
    pub seed: u32,
}

pub type KoinoCoreIsReady = unsafe extern "C" fn(context: *mut c_void) -> bool;
pub type KoinoCoreEmit =
    unsafe extern "C" fn(context: *mut c_void, bytes: *const u8, length: usize) -> bool;
pub type KoinoCoreComplete = unsafe extern "C" fn(
    context: *mut c_void,
    request: *const KoinoCoreRequest,
    emit: KoinoCoreEmit,
    emit_context: *mut c_void,
) -> i32;

#[repr(C)]
#[derive(Clone, Copy)]
pub struct KoinoCoreCallbacks {
    pub context: *mut c_void,
    pub is_ready: Option<KoinoCoreIsReady>,
    pub complete: Option<KoinoCoreComplete>,
}

pub struct KoinoCoreEngine {
    callbacks: KoinoCoreCallbacks,
}

unsafe fn c_string(value: *const c_char) -> Result<String, i32> {
    if value.is_null() {
        return Err(KOINO_CORE_INVALID_ARGUMENT);
    }
    let value = unsafe { CStr::from_ptr(value) };
    value
        .to_str()
        .map(str::to_owned)
        .map_err(|_| KOINO_CORE_INVALID_ARGUMENT)
}

unsafe fn request_from_raw(request: *const KoinoCoreRequest) -> Result<EngineRequest, i32> {
    if request.is_null() {
        return Err(KOINO_CORE_INVALID_ARGUMENT);
    }
    let request = &*request;
    let model = c_string(request.model)?;
    if model.trim().is_empty() || model.len() > 512 {
        return Err(KOINO_CORE_INVALID_MODEL);
    }
    if request.messages.is_null() || !(1..=64).contains(&request.message_count) {
        return Err(KOINO_CORE_INVALID_MESSAGES);
    }
    if !request.temperature.is_finite() || !(0.0..=2.0).contains(&request.temperature) {
        return Err(KOINO_CORE_INVALID_TEMPERATURE);
    }
    if !(1..=2048).contains(&request.max_tokens) {
        return Err(KOINO_CORE_INVALID_MAX_TOKENS);
    }

    let messages = std::slice::from_raw_parts(request.messages, request.message_count)
        .iter()
        .map(|message| {
            let role = c_string(message.role)?;
            let role = match role.as_str() {
                "system" => "system",
                "user" => "user",
                "assistant" => "assistant",
                _ => return Err(KOINO_CORE_INVALID_MESSAGES),
            };
            let content = c_string(message.content)?;
            if content.is_empty() || content.len() > 64 * 1024 {
                return Err(KOINO_CORE_INVALID_MESSAGES);
            }
            Ok(EngineMessage { role, content })
        })
        .collect::<Result<Vec<_>, i32>>()?;
    if messages
        .iter()
        .map(|message| message.content.len())
        .sum::<usize>()
        > 64 * 1024
    {
        return Err(KOINO_CORE_INVALID_MESSAGES);
    }
    Ok(EngineRequest {
        model,
        messages,
        temperature: request.temperature,
        max_tokens: request.max_tokens,
    })
}

#[no_mangle]
pub extern "C" fn koino_core_engine_create(callbacks: KoinoCoreCallbacks) -> *mut KoinoCoreEngine {
    if callbacks.is_ready.is_none() || callbacks.complete.is_none() {
        return ptr::null_mut();
    }
    Box::into_raw(Box::new(KoinoCoreEngine { callbacks }))
}

#[no_mangle]
pub unsafe extern "C" fn koino_core_engine_destroy(engine: *mut KoinoCoreEngine) {
    if !engine.is_null() {
        drop(Box::from_raw(engine));
    }
}

#[no_mangle]
pub unsafe extern "C" fn koino_core_engine_is_ready(engine: *const KoinoCoreEngine) -> bool {
    let Some(engine) = engine.as_ref() else {
        return false;
    };
    let Some(is_ready) = engine.callbacks.is_ready else {
        return false;
    };
    is_ready(engine.callbacks.context)
}

#[no_mangle]
pub unsafe extern "C" fn koino_core_validate_request(request: *const KoinoCoreRequest) -> i32 {
    request_from_raw(request)
        .map(|_| KOINO_CORE_OK)
        .unwrap_or_else(|error| error)
}

#[no_mangle]
pub unsafe extern "C" fn koino_core_engine_complete(
    engine: *mut KoinoCoreEngine,
    request: *const KoinoCoreRequest,
    emit: Option<KoinoCoreEmit>,
    emit_context: *mut c_void,
) -> i32 {
    let Some(engine) = engine.as_ref() else {
        return KOINO_CORE_INVALID_ARGUMENT;
    };
    if let Err(error) = request_from_raw(request) {
        return error;
    }
    let Some(is_ready) = engine.callbacks.is_ready else {
        return KOINO_CORE_UNAVAILABLE;
    };
    if !is_ready(engine.callbacks.context) {
        return KOINO_CORE_UNAVAILABLE;
    }
    let Some(complete) = engine.callbacks.complete else {
        return KOINO_CORE_UNAVAILABLE;
    };
    let Some(emit) = emit else {
        return KOINO_CORE_INVALID_ARGUMENT;
    };
    let result = complete(engine.callbacks.context, request, emit, emit_context);
    match result {
        KOINO_CORE_OK => KOINO_CORE_OK,
        KOINO_CORE_CANCELLED => KOINO_CORE_CANCELLED,
        _ => KOINO_CORE_ENGINE_FAILED,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::CString;
    use std::sync::atomic::{AtomicBool, Ordering};

    struct RawRequest {
        _model: CString,
        _roles: Vec<CString>,
        _contents: Vec<CString>,
        _messages: Vec<KoinoCoreMessage>,
        request: KoinoCoreRequest,
    }

    impl RawRequest {
        fn new() -> Self {
            let model = CString::new("local").unwrap();
            let roles = vec![CString::new("user").unwrap()];
            let contents = vec![CString::new("hello").unwrap()];
            let messages = vec![KoinoCoreMessage {
                role: roles[0].as_ptr(),
                content: contents[0].as_ptr(),
            }];
            let request = KoinoCoreRequest {
                model: model.as_ptr(),
                messages: messages.as_ptr(),
                message_count: messages.len(),
                temperature: 0.7,
                max_tokens: 128,
                seed: 42,
            };
            Self {
                _model: model,
                _roles: roles,
                _contents: contents,
                _messages: messages,
                request,
            }
        }
    }

    unsafe extern "C" fn ready(_: *mut c_void) -> bool {
        true
    }

    unsafe extern "C" fn complete(
        _: *mut c_void,
        request: *const KoinoCoreRequest,
        emit: KoinoCoreEmit,
        emit_context: *mut c_void,
    ) -> i32 {
        assert_eq!(request_from_raw(request).unwrap().model, "local");
        let fragment = b"ffi output";
        assert!(emit(emit_context, fragment.as_ptr(), fragment.len()));
        KOINO_CORE_OK
    }

    unsafe extern "C" fn collect(context: *mut c_void, bytes: *const u8, length: usize) -> bool {
        let output = &mut *(context as *mut Vec<u8>);
        output.extend_from_slice(std::slice::from_raw_parts(bytes, length));
        true
    }

    #[test]
    fn validates_request_from_c_layout() {
        let request = RawRequest::new();
        assert_eq!(
            unsafe { koino_core_validate_request(&request.request) },
            KOINO_CORE_OK
        );
    }

    #[test]
    fn rejects_invalid_request_without_calling_engine() {
        let mut request = RawRequest::new();
        request.request.temperature = 3.0;
        assert_eq!(
            unsafe { koino_core_validate_request(&request.request) },
            KOINO_CORE_INVALID_TEMPERATURE
        );
    }

    #[test]
    fn invokes_real_callback_and_forwards_fragments() {
        let callbacks = KoinoCoreCallbacks {
            context: ptr::null_mut(),
            is_ready: Some(ready),
            complete: Some(complete),
        };
        let engine = koino_core_engine_create(callbacks);
        assert!(!engine.is_null());
        assert!(unsafe { koino_core_engine_is_ready(engine) });
        let request = RawRequest::new();
        let mut output = Vec::new();
        let status = unsafe {
            koino_core_engine_complete(
                engine,
                &request.request,
                Some(collect),
                &mut output as *mut Vec<u8> as *mut c_void,
            )
        };
        assert_eq!(status, KOINO_CORE_OK);
        assert_eq!(output, b"ffi output");
        unsafe { koino_core_engine_destroy(engine) };
    }

    #[test]
    fn reports_unavailable_engine() {
        static READY: AtomicBool = AtomicBool::new(false);
        unsafe extern "C" fn dynamic_ready(_: *mut c_void) -> bool {
            READY.load(Ordering::Relaxed)
        }
        let callbacks = KoinoCoreCallbacks {
            context: ptr::null_mut(),
            is_ready: Some(dynamic_ready),
            complete: Some(complete),
        };
        let engine = koino_core_engine_create(callbacks);
        let request = RawRequest::new();
        let status = unsafe {
            koino_core_engine_complete(engine, &request.request, Some(collect), ptr::null_mut())
        };
        assert_eq!(status, KOINO_CORE_UNAVAILABLE);
        unsafe { koino_core_engine_destroy(engine) };
    }
}
