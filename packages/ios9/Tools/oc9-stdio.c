// Portable line transport for exercising the embedded engine on another CPU.
// First line: task. Each subsequent operation needs one JSON reply on stdin.
#include "OC9Runtime.h"
#include <stdio.h>
#include <string.h>
#include <stdlib.h>

static char *line(void) {
    size_t size = 0;
    char *buf = NULL;
    if (getline(&buf, &size, stdin) < 0) { free(buf); return NULL; }
    return buf;
}

static char *call(void *user, const char *action, const char *json) {
    (void)user;
    if (strcmp(action, "cancelled") == 0) return strdup("{\"data\":false}");
    printf("{\"operation\":\"%s\",\"value\":%s}\n", action, json);
    fflush(stdout);
    return line();
}

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    FILE *f = fopen(argv[1], "rb");
    if (!f) return 3;
    fseek(f, 0, SEEK_END);
    long size = ftell(f);
    if (size <= 0 || size > 8388608) return 3;
    rewind(f);
    char *source = malloc((size_t)size + 1);
    if (!source || fread(source, 1, (size_t)size, f) != (size_t)size) return 3;
    source[size] = '\0';
    fclose(f);
    char *task = line();
    if (!task) return 2;
    OC9Bridge bridge = {NULL, call, NULL};
    char *out = OC9Run(source, (size_t)size, task, &bridge);
    printf("{\"operation\":\"complete\",\"value\":%s}\n", out ? out : "null");
    free(source);
    free(task);
    int status = out ? 0 : 1;
    free(out);
    return status;
}
