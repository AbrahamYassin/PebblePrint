CC := /usr/bin/clang
CFLAGS := -std=c17 -Wall -Wextra -Werror -O2 -arch arm64 -mmacosx-version-min=14.0
BUILD_DIR := build
CLI := $(BUILD_DIR)/pebble-cli
PROBE := $(BUILD_DIR)/pebble-usb-probe
FILTER := $(BUILD_DIR)/rastertopebble
PACKAGE_CLEANER := $(BUILD_DIR)/clean-package-payload

.PHONY: all test clean

all: $(CLI) $(PROBE) $(FILTER) $(PACKAGE_CLEANER)

$(CLI): tools/pebble-cli/pebble-cli.c | $(BUILD_DIR)
	$(CC) $(CFLAGS) $< -o $@

$(PROBE): tools/pebble-usb-probe/pebble-usb-probe.c | $(BUILD_DIR)
	$(CC) $(CFLAGS) $< -framework IOKit -framework CoreFoundation -o $@

$(FILTER): tools/rastertopebble/rastertopebble.c | $(BUILD_DIR)
	$(CC) $(CFLAGS) $< -lcups -o $@

$(PACKAGE_CLEANER): tools/clean-package-payload/clean-package-payload.c | $(BUILD_DIR)
	$(CC) $(CFLAGS) $< -lz -o $@

$(BUILD_DIR):
	mkdir -p $@

test: $(CLI) $(FILTER)
	$(CLI) protocol-demo $(BUILD_DIR)/pebble-demo.bin
	$(CLI) simulate $(BUILD_DIR)/pebble-demo.bin
	$(FILTER) --self-test

clean:
	rm -rf $(BUILD_DIR)
