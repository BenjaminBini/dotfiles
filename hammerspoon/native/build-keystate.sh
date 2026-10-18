#!/bin/sh
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
headers=/Applications/Hammerspoon.app/Contents/Frameworks/LuaSkin.framework/Headers
architecture=$(uname -m)
output="$script_dir/keystate_native.so"
temporary=$(mktemp "$script_dir/.keystate_native.XXXXXX")

cleanup() {
  [ -z "${temporary:-}" ] || rm -f "$temporary"
}
trap cleanup EXIT HUP INT TERM

xcrun clang \
  -arch "$architecture" \
  -O2 \
  -Wall \
  -Wextra \
  -Werror \
  -std=gnu11 \
  -fobjc-arc \
  -bundle \
  -undefined dynamic_lookup \
  -I"$headers" \
  -framework CoreGraphics \
  -o "$temporary" \
  "$script_dir/keystate.m"

# Hammerspoon keeps the loaded image mapped. Replace the path atomically so a
# rebuild never truncates the inode it loaded.
mv -f "$temporary" "$output"
temporary=
