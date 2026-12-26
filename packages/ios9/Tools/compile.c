// Produce bytecode only from our pinned SDK bundle. Never accept device projects here.
#include "quickjs.h"
#include <stdio.h>
#include <stdlib.h>

int main(int argc, char **argv) {
    if (argc != 3) return 2;
    FILE *f = fopen(argv[1], "rb");
    if (!f) return 3;
    fseek(f, 0, SEEK_END);
    long size = ftell(f);
    if (size <= 0 || size > 8388608) return 3;
    rewind(f);
    char *source = calloc(1, (size_t)size + 1);
    if (!source || fread(source, 1, (size_t)size, f) != (size_t)size) return 3;
    fclose(f);
    JSRuntime *rt = JS_NewRuntime();
    JS_SetMaxStackSize(rt, 2048 * 1024);
    JSContext *ctx = JS_NewContext(rt);
    JSValue script = JS_Eval(ctx, source, (size_t)size, "opencode.js",
                             JS_EVAL_TYPE_GLOBAL | JS_EVAL_FLAG_COMPILE_ONLY);
    if (JS_IsException(script)) {
        JSValue exc = JS_GetException(ctx);
        fprintf(stderr, "Cannot precompile: %s\n", JS_ToCString(ctx, exc));
        return 4;
    }
    size_t bytes = 0;
    uint8_t *compiled = JS_WriteObject(ctx, &bytes, script, JS_WRITE_OBJ_BYTECODE |
                                     JS_WRITE_OBJ_STRIP_SOURCE | JS_WRITE_OBJ_STRIP_DEBUG);
    if (!compiled) return 4;
    f = fopen(argv[2], "wb");
    if (!f || fwrite(compiled, 1, bytes, f) != bytes || fclose(f)) return 5;
    printf("Packed %zu bytes of OpenCode bytecode\n", bytes);
    js_free(ctx, compiled);
    JS_FreeValue(ctx, script);
    JS_FreeContext(ctx);
    JS_FreeRuntime(rt);
    free(source);
    return 0;
}
