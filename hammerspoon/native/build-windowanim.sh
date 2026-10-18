#!/bin/sh
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
headers=/Applications/Hammerspoon.app/Contents/Frameworks/LuaSkin.framework/Headers
architecture=$(uname -m)
output="$script_dir/windowanim_native.so"
temporary=$(mktemp "$script_dir/.windowanim_native.XXXXXX")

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
  -fblocks \
  -bundle \
  -undefined dynamic_lookup \
  -I"$headers" \
  -framework ApplicationServices \
  -framework AppKit \
  -framework Foundation \
  -framework QuartzCore \
  -o "$temporary" \
  "$script_dir/windowanim.m"

# Native modules pin their mapped image across hs.reload(). Replace the path
# atomically so a rebuild never truncates the inode loaded by Hammerspoon.
mv -f "$temporary" "$output"
temporary=
