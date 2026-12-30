#include <errno.h>
#include <limits.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <zlib.h>

enum { ODC_HEADER_BYTES = 76, COPY_BUFFER_BYTES = 32768 };

static bool read_exact(gzFile stream, unsigned char *buffer, size_t length) {
    size_t offset = 0;
    while (offset < length) {
        int amount = gzread(stream, buffer + offset, (unsigned)(length - offset));
        if (amount <= 0) {
            return false;
        }
        offset += (size_t)amount;
    }
    return true;
}

static bool write_exact(gzFile stream, const unsigned char *buffer, size_t length) {
    size_t offset = 0;
    while (offset < length) {
        unsigned chunk = (unsigned)((length - offset) > UINT_MAX ? UINT_MAX : length - offset);
        if (gzwrite(stream, buffer + offset, chunk) != (int)chunk) {
            return false;
        }
        offset += chunk;
    }
    return true;
}

static bool parse_octal(const unsigned char *text, size_t length, size_t *value) {
    size_t parsed = 0;
    for (size_t index = 0; index < length; ++index) {
        if (text[index] < '0' || text[index] > '7') {
            return false;
        }
        if (parsed > (SIZE_MAX >> 3U)) {
            return false;
        }
        parsed = (parsed << 3U) | (size_t)(text[index] - '0');
    }
    *value = parsed;
    return true;
}

static bool has_appledouble_component(const char *path) {
    const char *component = path;
    for (;;) {
        if (component[0] == '.' && component[1] == '_') {
            return true;
        }
        const char *separator = strchr(component, '/');
        if (separator == NULL) {
            return false;
        }
        component = separator + 1;
    }
}

static bool copy_data(gzFile input, gzFile output, size_t length, bool retain) {
    unsigned char buffer[COPY_BUFFER_BYTES];
    while (length > 0) {
        size_t chunk = length < sizeof(buffer) ? length : sizeof(buffer);
        if (!read_exact(input, buffer, chunk)) {
            return false;
        }
        if (retain && !write_exact(output, buffer, chunk)) {
            return false;
        }
        length -= chunk;
    }
    return true;
}

int main(int argc, char *argv[]) {
    if (argc != 3) {
        fputs("Usage: clean-package-payload <input-Payload> <output-Payload>\n", stderr);
        return 64;
    }
    gzFile input = gzopen(argv[1], "rb");
    gzFile output = gzopen(argv[2], "wb9");
    if (input == NULL || output == NULL) {
        fprintf(stderr, "Unable to open package payload: %s\n", strerror(errno));
        if (input != NULL) gzclose(input);
        if (output != NULL) gzclose(output);
        return 1;
    }

    int result = 1;
    unsigned char header[ODC_HEADER_BYTES];
    while (read_exact(input, header, sizeof(header))) {
        if (memcmp(header, "070707", 6) != 0) {
            fputs("Unsupported CPIO payload format.\n", stderr);
            goto finish;
        }
        size_t name_length = 0;
        size_t data_length = 0;
        if (!parse_octal(header + 59, 6, &name_length) || !parse_octal(header + 65, 11, &data_length) ||
            name_length == 0 || name_length > PATH_MAX) {
            fputs("Invalid CPIO payload header.\n", stderr);
            goto finish;
        }
        unsigned char *name = malloc(name_length);
        if (name == NULL || !read_exact(input, name, name_length)) {
            free(name);
            fputs("Truncated CPIO payload path.\n", stderr);
            goto finish;
        }
        if (name[name_length - 1] != '\0') {
            free(name);
            fputs("Invalid CPIO payload path.\n", stderr);
            goto finish;
        }
        bool trailer = strcmp((const char *)name, "TRAILER!!!") == 0;
        bool retain = !has_appledouble_component((const char *)name);
        if (retain && (!write_exact(output, header, sizeof(header)) || !write_exact(output, name, name_length))) {
            free(name);
            fputs("Could not write cleaned CPIO payload.\n", stderr);
            goto finish;
        }
        free(name);
        if (!copy_data(input, output, data_length, retain)) {
            fputs("Truncated CPIO payload data.\n", stderr);
            goto finish;
        }
        if (trailer) {
            result = 0;
            break;
        }
    }
    if (result != 0) {
        fputs("CPIO payload has no trailer.\n", stderr);
    }

finish:
    if (gzclose(input) != Z_OK || gzclose(output) != Z_OK) {
        result = 1;
    }
    return result;
}
