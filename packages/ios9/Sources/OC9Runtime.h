#ifndef OC9_RUNTIME_H
#define OC9_RUNTIME_H

#include <stdbool.h>
#include <stddef.h>

// request/reply values are JSON. The caller owns the returned string.
// The bridge returns malloc'd {"data":...} or {"error":"..."}.
typedef char *(*OC9Call)(void *user, const char *action, const char *input);
typedef bool (*OC9Stop)(void *user);
typedef struct {
    void *user;
    OC9Call call;
    OC9Stop stop;
} OC9Bridge;

char *OC9Run(const void *bytecode, size_t size, const char *request, OC9Bridge *bridge);

#endif
