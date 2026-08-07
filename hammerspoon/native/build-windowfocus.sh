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
  -framework ApplicationServices \
  -framework CoreGraphics \
  -o "$script_dir/windowfocus_native.so" \
  "$script_dir/windowfocus.m"
