#ifndef KOINO_CORE_H
#define KOINO_CORE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct KoinoCoreEngine KoinoCoreEngine;

typedef struct {
    const char *role;
    const char *content;
} KoinoCoreMessage;

typedef struct {
    const char *model;
    const KoinoCoreMessage *messages;
    size_t message_count;
    float temperature;
    uint32_t max_tokens;
    uint32_t seed;
} KoinoCoreRequest;

typedef bool (*KoinoCoreIsReadyFn)(void *context);
typedef bool (*KoinoCoreEmitFn)(void *context, const uint8_t *bytes, size_t length);
typedef int32_t (*KoinoCoreCompleteFn)(
    void *context,
    const KoinoCoreRequest *request,
    KoinoCoreEmitFn emit,
    void *emit_context
);

typedef struct {
    void *context;
    KoinoCoreIsReadyFn is_ready;
    KoinoCoreCompleteFn complete;
} KoinoCoreCallbacks;

enum {
    KOINO_CORE_OK = 0,
    KOINO_CORE_INVALID_ARGUMENT = 1,
    KOINO_CORE_INVALID_MODEL = 2,
    KOINO_CORE_INVALID_MESSAGES = 3,
    KOINO_CORE_INVALID_TEMPERATURE = 4,
    KOINO_CORE_INVALID_MAX_TOKENS = 5,
    KOINO_CORE_UNAVAILABLE = 6,
    KOINO_CORE_ENGINE_FAILED = 7,
    KOINO_CORE_CANCELLED = 8
};

KoinoCoreEngine *koino_core_engine_create(KoinoCoreCallbacks callbacks);
void koino_core_engine_destroy(KoinoCoreEngine *engine);
bool koino_core_engine_is_ready(const KoinoCoreEngine *engine);
int32_t koino_core_validate_request(const KoinoCoreRequest *request);
int32_t koino_core_engine_complete(
    KoinoCoreEngine *engine,
    const KoinoCoreRequest *request,
    KoinoCoreEmitFn emit,
    void *emit_context
);

typedef struct KoinoCoreServer KoinoCoreServer;

KoinoCoreServer *koino_core_server_start(
    KoinoCoreCallbacks callbacks,
    const char *bind_address,
    const char *api_token,
    const char *model_id
);
bool koino_core_server_is_running(const KoinoCoreServer *server);
uint16_t koino_core_server_port(const KoinoCoreServer *server);
void koino_core_server_stop(KoinoCoreServer *server);

#ifdef __cplusplus
}
#endif

#endif
