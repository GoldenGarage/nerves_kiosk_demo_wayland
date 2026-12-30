# SPDX-FileCopyrightText: None
# SPDX-License-Identifier: CC0-1.0

# Builds the browser workarounds in c_src for a device. Mix runs this through
# elixir_make, and Nerves sets CC, CFLAGS and LDFLAGS for the target.
#
# Mix links _build/*/lib/kiosk_demo/priv to priv, which all targets share, so each
# target needs its own directory.

ifeq ($(MIX_TARGET),)
$(error MIX_TARGET isn't set. Run this with mix compile)
endif

OUT = priv/native/$(MIX_TARGET)
LIBRARIES = $(OUT)/wpe_dmabuf_fix.so $(OUT)/wpe_process_cache_fix.so

all: $(LIBRARIES)

$(OUT)/%.so: c_src/%.c Makefile
	mkdir -p $(OUT)
	$(CC) $(CFLAGS) -std=gnu11 -Wall -Wextra -Werror -fPIC -fvisibility=hidden -shared $(LDFLAGS) -o $@ $< -ldl

clean:
	rm -rf $(OUT)

.PHONY: all clean
