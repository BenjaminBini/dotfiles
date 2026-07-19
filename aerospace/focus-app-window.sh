#!/bin/bash
# Cycle focus among windows of the currently focused app (across all monitors).
# Usage: focus-app-window.sh next|prev|warm
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
panel_source="$script_dir/window-switcher-panel.swift"
panel_binary="${TMPDIR:-/tmp}/aerospace-window-switcher-panel-${UID}"
panel_log="${TMPDIR:-/tmp}/aerospace-window-switcher-panel-${UID}.log"

build_panel() {
    if [ ! -x "$panel_binary" ] || [ "$panel_source" -nt "$panel_binary" ]; then
        local build_binary="${panel_binary}.build.$$"
        swiftc -O "$panel_source" -o "$build_binary"
        mv -f "$build_binary" "$panel_binary"
    fi
}

if [ "${1:-}" = warm ]; then
    build_panel >>"$panel_log" 2>&1
    exit 0
fi

read -r cur app < <(aerospace list-windows --focused --format '%{window-id} %{app-bundle-id}')
ids=$(aerospace list-windows --monitor all --app-bundle-id "$app" --format '%{window-id}')
[ "${1:-next}" = prev ] && ids=$(printf '%s\n' "$ids" | tail -r)

target=$(printf '%s\n' "$ids" | awk -v cur="$cur" '
    NR==1 { first = $1 }
    found { print $1; done = 1; exit }
    $1 == cur { found = 1 }
    END { if (found && !done) print first }')

if [ -n "$target" ]; then
    aerospace focus --window-id "$target"

    build_panel >>"$panel_log" 2>&1
    input_file=$(mktemp "${TMPDIR:-/tmp}/aerospace-window-switcher-input.XXXXXX")
    trap 'rm -f "$input_file"' EXIT
    aerospace list-windows --monitor all --app-bundle-id "$app" --json >"$input_file"
    "$panel_binary" "$input_file" "$target" >>"$panel_log" 2>&1
fi
