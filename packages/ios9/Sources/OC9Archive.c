#include "OC9Archive.h"
#include <dirent.h>
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include <zlib.h>

typedef struct {
    char name[256];
    uint32_t offset, size, crc, mode;
} OC9Entry;

static void put16(FILE *f, uint32_t n) {
    fputc(n & 255, f);
    fputc(n >> 8 & 255, f);
}

static void put32(FILE *f, uint32_t n) {
    put16(f, n);
    put16(f, n >> 16);
}

static void header(FILE *f, const OC9Entry *entry, int central) {
    put32(f, central ? 0x02014b50 : 0x04034b50);
    if (central) put16(f, 0x0314);
    put16(f, 20);
    put16(f, 0x800);
    put16(f, 0);
    put16(f, 0);
    put16(f, 0x5821);
    put32(f, entry->crc);
    put32(f, entry->size);
    put32(f, entry->size);
    put16(f, (uint32_t)strlen(entry->name));
    put16(f, 0);
    if (central) {
        put16(f, 0);
        put16(f, 0);
        put16(f, 0);
        put32(f, entry->mode << 16);
        put32(f, entry->offset);
    }
    fputs(entry->name, f);
}

static int append(FILE *out, const char *path, OC9Entry *entry) {
    struct stat st;
    if (lstat(path, &st) || !S_ISREG(st.st_mode) || st.st_size > 32*1024*1024) return -1;
    FILE *in = fopen(path, "rb");
    if (!in) return -1;
    entry->mode = (uint32_t)st.st_mode;
    entry->offset = (uint32_t)ftell(out);
    header(out, entry, 0);
    unsigned char buf[16384];
    uLong crc = crc32(0, NULL, 0);
    size_t n;
    while ((n = fread(buf, 1, sizeof(buf), in)) > 0) {
        if (fwrite(buf, 1, n, out) != n) break;
        entry->size += (uint32_t)n;
        crc = crc32(crc, buf, (uInt)n);
    }
    int failed = ferror(in) || ferror(out) || entry->size != st.st_size;
    fclose(in);
    long end = ftell(out);
    if (failed || end < 0 || end > 64*1024*1024 || fseek(out, entry->offset, SEEK_SET)) return -1;
    entry->crc = (uint32_t)crc;
    header(out, entry, 0);
    return fseek(out, end, SEEK_SET);
}

int OC9Archive(const char *app, const char *destination) {
    DIR *dir = opendir(app);
    if (!dir) return -1;
    FILE *out = fopen(destination, "wb");
    if (!out) { closedir(dir); return -1; }
    OC9Entry entries[128] = {0};
    unsigned count = 0;
    int success = 0;
    struct dirent *item;
    while ((item = readdir(dir))) {
        if (item->d_name[0] == '.') continue;
        if (count == 128) goto done;
        OC9Entry *entry = &entries[count];
        char path[2048];
        if (snprintf(path, sizeof(path), "%s/%s", app, item->d_name) >= (int)sizeof(path)) goto done;
        if (snprintf(entry->name, sizeof(entry->name), "Payload/Studio.app/%s", item->d_name) >= (int)sizeof(entry->name)) goto done;
        if (append(out, path, entry)) goto done;
        ++count;
    }
    long begin = ftell(out);
    for (unsigned i = 0; i < count; ++i) header(out, &entries[i], 1);
    long end = ftell(out);
    put32(out, 0x06054b50);
    put32(out, 0);
    put16(out, count);
    put16(out, count);
    put32(out, (uint32_t)(end-begin));
    put32(out, (uint32_t)begin);
    put16(out, 0);
    success = count >= 2 && !ferror(out);
done:
    closedir(dir);
    if (fclose(out)) success = 0;
    return success ? 0 : -1;
}
