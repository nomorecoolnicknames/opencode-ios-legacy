#include "OC9Runtime.h"
#include "quickjs.h"
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int interrupted(JSContext *ctx, void *opaque) {
    (void)ctx;
    OC9Bridge *bridge = opaque;
    return bridge->stop && bridge->stop(bridge->user);
}

static JSValue device(JSContext *ctx, JSValueConst self, int argc, JSValueConst *args) {
    (void)self;
    OC9Bridge *bridge = JS_GetContextOpaque(ctx);
    if (argc != 2 || !JS_IsString(args[0]) || !JS_IsString(args[1]))
        return JS_ThrowTypeError(ctx, "Device call needs an operation and JSON");
    const char *action = JS_ToCString(ctx, args[0]);
    const char *input = JS_ToCString(ctx, args[1]);
    char *result = action && input ? bridge->call(bridge->user, action, input) : NULL;
    JS_FreeCString(ctx, input);
    JS_FreeCString(ctx, action);
    if (!result) return JS_ThrowInternalError(ctx, "Device operation failed");
    JSValue reply = JS_NewString(ctx, result);
    free(result);
    return reply;
}

static char *json(JSContext *ctx, JSValueConst value) {
    JSValue encoded = JS_JSONStringify(ctx, value, JS_UNDEFINED, JS_UNDEFINED);
    const char *str = JS_IsString(encoded) ? JS_ToCString(ctx, encoded) : NULL;
    char *copy = str ? strdup(str) : NULL;
    JS_FreeCString(ctx, str);
    JS_FreeValue(ctx, encoded);
    return copy;
}

static char *errorString(JSContext *ctx, JSValue error) {
    JSValue object = JS_NewObject(ctx);
    JS_SetPropertyStr(ctx, object, "error", JS_ToString(ctx, error));
    char *result = json(ctx, object);
    JS_FreeValue(ctx, error);
    JS_FreeValue(ctx, object);
    return result;
}

static char *run(JSContext *ctx, const void *bytecode, size_t size, const char *request, OC9Bridge *bridge) {
    JSRuntime *rt = JS_GetRuntime(ctx);
    JSValue global = JS_GetGlobalObject(ctx);
    JS_SetPropertyStr(ctx, global, "__device", JS_NewCFunction(ctx, device, "__device", 2));
    JSValue program = JS_ReadObject(ctx, bytecode, size, JS_READ_OBJ_BYTECODE);
    if (!JS_IsException(program)) program = JS_EvalFunction(ctx, program);
    JSValue input = JS_UNDEFINED, start = JS_UNDEFINED, tick = JS_UNDEFINED, result = JS_UNDEFINED;
    char *output = NULL;
    if (JS_IsException(program)) goto failure;
    input = JS_ParseJSON(ctx, request, strlen(request), "task");
    if (JS_IsException(input)) goto failure;
    start = JS_GetPropertyStr(ctx, global, "__start");
    tick = JS_GetPropertyStr(ctx, global, "__tick");
    result = JS_Call(ctx, start, JS_UNDEFINED, 1, &input);
    if (JS_IsException(result)) goto failure;
    while (JS_PromiseState(ctx, result) == JS_PROMISE_PENDING) {
        if (interrupted(ctx, bridge)) goto done;
        JSContext *pending = NULL;
        int progress = JS_ExecutePendingJob(rt, &pending);
        if (progress < 0) goto failure;
        if (progress) continue;
        int32_t wait = -1;
        JSValue timeout = JS_Call(ctx, tick, JS_UNDEFINED, 0, NULL);
        int rc = JS_ToInt32(ctx, &wait, timeout);
        JS_FreeValue(ctx, timeout);
        if (rc < 0) goto failure;
        if (wait < 0) {
            output = strdup("{\"error\":\"OpenCode stopped without a response\"}");
            goto done;
        }
        if (wait) usleep((unsigned)(wait > 20 ? 20 : wait) * 1000u);
    }
    if (JS_PromiseState(ctx, result) == JS_PROMISE_FULFILLED) {
        JSValue response = JS_PromiseResult(ctx, result);
        output = json(ctx, response);
        JS_FreeValue(ctx, response);
    } else {
        output = errorString(ctx, JS_PromiseResult(ctx, result));
    }
    goto done;
failure:
    output = errorString(ctx, JS_GetException(ctx));
done:
    JS_FreeValue(ctx, result);
    JS_FreeValue(ctx, tick);
    JS_FreeValue(ctx, start);
    JS_FreeValue(ctx, input);
    JS_FreeValue(ctx, program);
    JS_FreeValue(ctx, global);
    return output;
}

char *OC9Run(const void *bytecode, size_t size, const char *request, OC9Bridge *bridge) {
    JSRuntime *rt = JS_NewRuntime();
    if (!rt) return NULL;
    JS_SetMemoryLimit(rt, 80u * 1024u * 1024u);
    JS_SetMaxStackSize(rt, 1800u * 1024u);
    JS_SetInterruptHandler(rt, interrupted, bridge);
    JSContext *ctx = JS_NewContext(rt);
    char *out = NULL;
    if (ctx) {
        JS_SetContextOpaque(ctx, bridge);
        out = run(ctx, bytecode, size, request, bridge);
        JS_FreeContext(ctx);
    }
    JS_FreeRuntime(rt);
    return out;
}
