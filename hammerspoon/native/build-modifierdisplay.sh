#!/bin/sh
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
headers=/Applications/Hammerspoon.app/Contents/Frameworks/LuaSkin.framework/Headers
architecture=$(uname -m)
output="$script_dir/modifierdisplay_native.so"
temporary=$(mktemp "$script_dir/.modifierdisplay_native.XXXXXX")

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
  -fobjc-arc \
  -bundle \
  -undefined dynamic_lookup \
  -I"$headers" \
  -framework Cocoa \
  -framework QuartzCore \
  -o "$temporary" \
  "$script_dir/modifierdisplay.m"

# Replace the path without modifying an image already mapped by Hammerspoon.
mv -f "$temporary" "$output"
temporary=
