#include <cups/cups.h>
#include <cups/raster.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

enum {
    CARD_WIDTH = 1016,
    CARD_HEIGHT = 648,
    NATIVE_WIDTH = 648,
    NATIVE_HEIGHT = 1016,
    NATIVE_PIXELS = NATIVE_WIDTH * NATIVE_HEIGHT,
    NATIVE_BYTES_PER_ROW = NATIVE_WIDTH / 8,
    NATIVE_BITMAP_BYTES = NATIVE_BYTES_PER_ROW * NATIVE_HEIGHT,
    COLOR_BITS_PER_PIXEL = 5,
    COLOR_PANEL_BYTES = (NATIVE_PIXELS * COLOR_BITS_PER_PIXEL) / 8,
};

static const unsigned char ESC = 0x1b;
static const unsigned char CR = 0x0d;

typedef enum {
    MODE_YMCKO,
    MODE_K,
} print_mode_t;

static bool write_all(const void *buffer, size_t length) {
    const unsigned char *cursor = buffer;
    while (length > 0) {
        ssize_t written = write(STDOUT_FILENO, cursor, length);
        if (written <= 0) {
            fprintf(stderr, "ERROR: Pebble output write failed: %s\n", strerror(errno));
            return false;
        }
        cursor += written;
        length -= (size_t)written;
    }
    return true;
}

static bool write_control(const char *command) {
    return write_all(&ESC, 1) && write_all(command, strlen(command)) && write_all(&CR, 1);
}

static bool write_panel(const char *color, unsigned levels, const unsigned char *data, size_t length) {
    char prefix[16];
    int prefix_length = snprintf(prefix, sizeof(prefix), "Db;%s;%u;", color, levels);
    if (prefix_length < 0 || (size_t)prefix_length >= sizeof(prefix)) {
        fputs("ERROR: Invalid panel command.\n", stderr);
        return false;
    }
    return write_all(&ESC, 1) && write_all(prefix, (size_t)prefix_length) &&
           write_all(data, length) && write_all(&CR, 1);
}

static bool emit_ymcko_job(const unsigned char *yellow, const unsigned char *magenta,
                           const unsigned char *cyan, const unsigned char *black,
                           const unsigned char *overlay) {
    return write_control("Pr;ymcko") && write_control("Pmi;F") && write_control("Ss") &&
           write_control("Sr") &&
           write_panel("y", 32, yellow, COLOR_PANEL_BYTES) &&
           write_panel("m", 32, magenta, COLOR_PANEL_BYTES) &&
           write_panel("c", 32, cyan, COLOR_PANEL_BYTES) &&
           write_panel("k", 2, black, NATIVE_BITMAP_BYTES) &&
           write_panel("o", 2, overlay, NATIVE_BITMAP_BYTES) && write_control("Se");
}

/* Requires a black (K) ribbon. */
static bool emit_k_job(const unsigned char *black) {
    return write_control("Pr;kb") && write_control("Pmi;F") && write_control("Ss") &&
           write_control("Sr") && write_panel("k", 2, black, NATIVE_BITMAP_BYTES) &&
           write_control("Se");
}

static void set_bit(unsigned char *data, size_t bit_offset, bool value) {
    unsigned char mask = (unsigned char)(0x80U >> (bit_offset % 8U));
    if (value) {
        data[bit_offset / 8U] |= mask;
    } else {
        data[bit_offset / 8U] &= (unsigned char)~mask;
    }
}

/*
 * The guide specifies a concatenated 5-bit stream but not bit endianness.
 * This implementation uses the conventional most-significant-bit-first order.
 * It is covered by the offline self-test and remains subject to one approved
 * physical calibration-card validation.
 */
static void set_5bit_sample(unsigned char *data, size_t pixel_index, unsigned value) {
    size_t first_bit = pixel_index * COLOR_BITS_PER_PIXEL;
    for (unsigned source_bit = 0; source_bit < COLOR_BITS_PER_PIXEL; ++source_bit) {
        bool bit = (value & (1U << (COLOR_BITS_PER_PIXEL - 1U - source_bit))) != 0;
        set_bit(data, first_bit + source_bit, bit);
    }
}

static bool option_is_set(const char *options, const char *name, const char *value) {
    size_t name_length = strlen(name);
    size_t value_length = strlen(value);
    const char *cursor = options;
    while (cursor != NULL && *cursor != '\0') {
        while (*cursor == ' ') {
            ++cursor;
        }
        if (strncmp(cursor, name, name_length) == 0 && cursor[name_length] == '=' &&
            strncmp(cursor + name_length + 1U, value, value_length) == 0) {
            const char *end = cursor + name_length + 1U + value_length;
            if (*end == '\0' || *end == ' ') {
                return true;
            }
        }
        cursor = strchr(cursor, ' ');
        if (cursor != NULL) {
            ++cursor;
        }
    }
    return false;
}

static print_mode_t selected_mode(const char *options) {
    return option_is_set(options, "ColorModel", "K") ? MODE_K : MODE_YMCKO;
}

static unsigned panel_level_from_rgb(unsigned channel) {
    /* Dye panels are subtractive: Y absorbs blue, M absorbs green, C absorbs red. */
    return ((255U - channel) * 31U + 127U) / 255U;
}

static bool read_page(cups_raster_t *raster, const cups_page_header2_t *header,
                      print_mode_t mode) {
    if (header->cupsWidth != CARD_WIDTH || header->cupsHeight != CARD_HEIGHT ||
        header->HWResolution[0] != 300 || header->HWResolution[1] != 300) {
        fprintf(stderr, "ERROR: Expected CR80 %dx%d at 300 dpi; got %ux%u at %ux%u dpi.\n",
                CARD_WIDTH, CARD_HEIGHT, header->cupsWidth, header->cupsHeight,
                header->HWResolution[0], header->HWResolution[1]);
        return false;
    }
    if (header->cupsBitsPerColor != 8 || header->cupsColorOrder != CUPS_ORDER_CHUNKED ||
        header->cupsNumColors == 0 || header->cupsBytesPerLine < CARD_WIDTH * header->cupsNumColors) {
        fputs("ERROR: Expected an 8-bit chunky CUPS raster input.\n", stderr);
        return false;
    }

    unsigned char *row = malloc(header->cupsBytesPerLine);
    unsigned char *yellow = calloc(1, COLOR_PANEL_BYTES);
    unsigned char *magenta = calloc(1, COLOR_PANEL_BYTES);
    unsigned char *cyan = calloc(1, COLOR_PANEL_BYTES);
    unsigned char *black = calloc(1, NATIVE_BITMAP_BYTES);
    unsigned char *overlay = malloc(NATIVE_BITMAP_BYTES);
    bool success = false;
    size_t yellow_nonzero = 0;
    size_t magenta_nonzero = 0;
    size_t cyan_nonzero = 0;
    size_t black_nonzero = 0;

    if (header->cupsNumColors < 3) {
        fputs("ERROR: YMCKO requires RGB CUPS raster input.\n", stderr);
        goto finish;
    }
    if (row == NULL || yellow == NULL || magenta == NULL || cyan == NULL || black == NULL || overlay == NULL) {
        fputs("ERROR: Could not allocate raster buffers.\n", stderr);
        goto finish;
    }
    /* Overlay bit polarity is verified only by an approved physical test. */
    memset(overlay, 0xff, NATIVE_BITMAP_BYTES);

    for (unsigned y = 0; y < CARD_HEIGHT; ++y) {
        if (cupsRasterReadPixels(raster, row, header->cupsBytesPerLine) != header->cupsBytesPerLine) {
            fputs("ERROR: Truncated CUPS raster input.\n", stderr);
            goto finish;
        }
        for (unsigned x = 0; x < CARD_WIDTH; ++x) {
            const unsigned char *pixel = row + x * header->cupsNumColors;
            unsigned red = pixel[0];
            unsigned green = header->cupsNumColors >= 3 ? pixel[1] : red;
            unsigned blue = header->cupsNumColors >= 3 ? pixel[2] : red;
            unsigned native_x = y;
            unsigned native_y = CARD_WIDTH - 1U - x;
            size_t native_pixel = (size_t)native_y * NATIVE_WIDTH + native_x;

            if (mode == MODE_YMCKO) {
                unsigned yellow_level = panel_level_from_rgb(blue);
                unsigned magenta_level = panel_level_from_rgb(green);
                unsigned cyan_level = panel_level_from_rgb(red);
                set_5bit_sample(yellow, native_pixel, yellow_level);
                set_5bit_sample(magenta, native_pixel, magenta_level);
                set_5bit_sample(cyan, native_pixel, cyan_level);
                yellow_nonzero += yellow_level != 0;
                magenta_nonzero += magenta_level != 0;
                cyan_nonzero += cyan_level != 0;
            } else {
                unsigned luminance = (77U * red + 150U * green + 29U * blue) >> 8;
                if (luminance < 128U) {
                    set_bit(black, native_pixel, true);
                    ++black_nonzero;
                }
            }
        }
    }

    fprintf(stderr,
            "INFO: Native panel samples: Y=%zu M=%zu C=%zu K=%zu; mode=%s.\n",
            yellow_nonzero, magenta_nonzero, cyan_nonzero, black_nonzero,
            mode == MODE_YMCKO ? "YMCKO" : "K");
    success = mode == MODE_YMCKO ? emit_ymcko_job(yellow, magenta, cyan, black, overlay)
                                 : emit_k_job(black);

finish:
    free(row);
    free(yellow);
    free(magenta);
    free(cyan);
    free(black);
    free(overlay);
    return success;
}

static int self_test(void) {
    static const unsigned char expected[] = {0xf8, 0x3e, 0x0f, 0x83, 0xe0};
    unsigned char packed[sizeof(expected)] = {0};
    for (size_t pixel = 0; pixel < 8; ++pixel) {
        set_5bit_sample(packed, pixel, pixel % 2 == 0 ? 31U : 0U);
    }
    if (memcmp(packed, expected, sizeof(expected)) != 0 || COLOR_PANEL_BYTES != 411480 ||
        NATIVE_BITMAP_BYTES != 82296) {
        fputs("rastertopebble: self-test failed\n", stderr);
        return 1;
    }
    puts("rastertopebble: self-test passed (CR80 geometry and MSB-first 5-bit packing)");
    return 0;
}

int main(int argc, char *argv[]) {
    if (argc == 2 && strcmp(argv[1], "--self-test") == 0) {
        return self_test();
    }
    if (argc != 6 && argc != 7) {
        fputs("ERROR: Usage: rastertopebble job-id user title copies options [raster-file]\n", stderr);
        return 1;
    }
    int input = STDIN_FILENO;
    if (argc == 7 && strcmp(argv[6], "-") != 0) {
        input = open(argv[6], O_RDONLY);
        if (input < 0) {
            fprintf(stderr, "ERROR: Could not open %s: %s\n", argv[6], strerror(errno));
            return 1;
        }
    }

    signal(SIGPIPE, SIG_IGN);
    cups_raster_t *raster = cupsRasterOpen(input, CUPS_RASTER_READ);
    if (raster == NULL) {
        fputs("ERROR: Could not open CUPS raster stream.\n", stderr);
        if (input != STDIN_FILENO) {
            close(input);
        }
        return 1;
    }
    print_mode_t mode = selected_mode(argv[5]);
    cups_page_header2_t header;
    unsigned pages = 0;
    bool success = true;
    while (cupsRasterReadHeader2(raster, &header)) {
        ++pages;
        fprintf(stderr, "INFO: Converting page %u to Pebble %s.\n", pages,
                mode == MODE_YMCKO ? "YMCKO" : "monochrome K");
        if (!read_page(raster, &header, mode)) {
            success = false;
            break;
        }
    }
    cupsRasterClose(raster);
    if (input != STDIN_FILENO) {
        close(input);
    }
    if (!success || pages == 0) {
        if (pages == 0) {
            fputs("ERROR: No CUPS raster page received.\n", stderr);
        }
        return 1;
    }
    return 0;
}
