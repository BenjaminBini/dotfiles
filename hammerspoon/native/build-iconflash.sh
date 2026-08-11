#!/bin/sh
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
headers=/Applications/Hammerspoon.app/Contents/Frameworks/LuaSkin.framework/Headers
architecture=$(uname -m)

xcrun clang \
  -arch "$architecture" \
  -O2 \
  -Wall \
  -Wextra \
  -Werror \
  -bundle \
  -undefined dynamic_lookup \
  -I"$headers" \
  -framework Cocoa \
  -framework QuartzCore \
  -o "$script_dir/iconflash_native.so" \
  "$script_dir/iconflash.m"
