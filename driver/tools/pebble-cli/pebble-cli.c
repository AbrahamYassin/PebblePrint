#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum {
    PEBBLE_NATIVE_WIDTH = 648,
    PEBBLE_NATIVE_HEIGHT = 1016,
    PEBBLE_BYTES_PER_ROW = 81,
    PEBBLE_BITMAP_BYTES = PEBBLE_BYTES_PER_ROW * PEBBLE_NATIVE_HEIGHT,
    PEBBLE_PADDING_BYTES = 64,
};

static const unsigned char ESC = 0x1b;
static const unsigned char CR = 0x0d;

static void usage(const char *program) {
    fprintf(stderr,
            "Usage:\n"
            "  %s protocol-demo <output.bin>\n"
            "  %s simulate <input.bin>\n"
            "\n"
            "Both commands are offline only: they never open USB or print a card.\n",
            program, program);
}

static int write_control(FILE *stream, const char *command) {
    return fputc(ESC, stream) == EOF || fputs(command, stream) == EOF || fputc(CR, stream) == EOF;
}

static int write_demo(const char *path) {
    unsigned char blank[PEBBLE_BYTES_PER_ROW] = {0};
    FILE *stream = fopen(path, "wb");
    if (stream == NULL) {
        fprintf(stderr, "pebble-cli: cannot open %s: %s\n", path, strerror(errno));
        return 1;
    }

    int failed = 0;
    failed |= write_control(stream, "Pr;k");
    failed |= write_control(stream, "Pmi;F;s");
    failed |= write_control(stream, "Pc;k;=;10");
    failed |= write_control(stream, "Ss");
    failed |= write_control(stream, "Sr");
    failed |= fputc(ESC, stream) == EOF || fputs("Db;k;2;", stream) == EOF;
    for (int row = 0; row < PEBBLE_NATIVE_HEIGHT && !failed; ++row) {
        failed |= fwrite(blank, 1, sizeof(blank), stream) != sizeof(blank);
    }
    failed |= fputc(CR, stream) == EOF;
    failed |= write_control(stream, "Se");
    for (int byte = 0; byte < PEBBLE_PADDING_BYTES && !failed; ++byte) {
        failed |= fputc(0, stream) == EOF;
    }
    failed |= fclose(stream) != 0;

    if (failed) {
        fprintf(stderr, "pebble-cli: failed writing %s\n", path);
        return 1;
    }
    printf("[OFFLINE] Wrote a %d-byte native K-panel demo to %s\n",
           PEBBLE_BITMAP_BYTES, path);
    puts("[OFFLINE] No USB device was opened; no card was printed.");
    return 0;
}

static unsigned char *read_file(const char *path, size_t *length) {
    FILE *stream = fopen(path, "rb");
    if (stream == NULL) {
        fprintf(stderr, "pebble-cli: cannot open %s: %s\n", path, strerror(errno));
        return NULL;
    }
    if (fseek(stream, 0, SEEK_END) != 0) {
        fclose(stream);
        return NULL;
    }
    long size = ftell(stream);
    if (size < 0 || fseek(stream, 0, SEEK_SET) != 0) {
        fclose(stream);
        return NULL;
    }
    unsigned char *buffer = malloc((size_t)size);
    if (buffer == NULL || fread(buffer, 1, (size_t)size, stream) != (size_t)size) {
        free(buffer);
        fclose(stream);
        return NULL;
    }
    fclose(stream);
    *length = (size_t)size;
    return buffer;
}

static int simulate(const char *path) {
    static const unsigned char bitmap_prefix[] = {0x1b, 'D', 'b', ';', 'k', ';', '2', ';'};
    static const unsigned char suffix[] = {0x0d, 0x1b, 'S', 'e', 0x0d};
    size_t length = 0;
    unsigned char *data = read_file(path, &length);
    if (data == NULL) {
        fprintf(stderr, "pebble-cli: could not read %s\n", path);
        return 1;
    }

    unsigned char *prefix = NULL;
    for (size_t offset = 0; offset + sizeof(bitmap_prefix) <= length; ++offset) {
        if (memcmp(data + offset, bitmap_prefix, sizeof(bitmap_prefix)) == 0) {
            prefix = data + offset;
            break;
        }
    }
    if (prefix == NULL) {
        fputs("pebble-cli: stream has no Db;k;2 bitmap command\n", stderr);
        free(data);
        return 1;
    }

    size_t bitmap_start = (size_t)(prefix - data) + sizeof(bitmap_prefix);
    size_t suffix_start = bitmap_start + PEBBLE_BITMAP_BYTES;
    if (suffix_start + sizeof(suffix) + PEBBLE_PADDING_BYTES != length ||
        memcmp(data + suffix_start, suffix, sizeof(suffix)) != 0) {
        fputs("pebble-cli: malformed native monochrome job\n", stderr);
        free(data);
        return 1;
    }
    for (size_t offset = suffix_start + sizeof(suffix); offset < length; ++offset) {
        if (data[offset] != 0) {
            fputs("pebble-cli: non-zero trailing padding\n", stderr);
            free(data);
            return 1;
        }
    }
    free(data);
    printf("[SIMULATOR] Valid K-panel bitmap: %d bytes (%dx%d)\n",
           PEBBLE_BITMAP_BYTES, PEBBLE_NATIVE_WIDTH, PEBBLE_NATIVE_HEIGHT);
    printf("[SIMULATOR] Valid trailing padding: %d bytes\n", PEBBLE_PADDING_BYTES);
    puts("[SIMULATOR] No USB device was opened; no card was printed.");
    return 0;
}

int main(int argc, char **argv) {
    if (argc != 3) {
        usage(argv[0]);
        return 64;
    }
    if (strcmp(argv[1], "protocol-demo") == 0) {
        return write_demo(argv[2]);
    }
    if (strcmp(argv[1], "simulate") == 0) {
        return simulate(argv[2]);
    }
    usage(argv[0]);
    return 64;
}
