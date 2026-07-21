#!/bin/bash
# Navigate the AltTab-backed app/window switcher.
# Usage: focus-app-window.sh up|down|left|right|warm
set -euo pipefail

script_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
navigation_source="$script_dir/window-switcher-navigation.swift"
tab_layout_source="$script_dir/window-switcher-tab-layout.swift"
panel_source="$script_dir/window-switcher-panel.swift"
panel_binary="${TMPDIR:-/tmp}/aerospace-window-switcher-panel-${UID}"
panel_log="${TMPDIR:-/tmp}/aerospace-window-switcher-panel-${UID}.log"
alttab_binary="/Applications/AltTab.app/Contents/MacOS/AltTab"

notify_missing_alttab() {
    printf 'window switcher: AltTab is required at %s\n' "$alttab_binary" >&2
    /usr/bin/osascript -e 'display notification "Install AltTab in /Applications to use directional app/window navigation." with title "Window Switcher"' >/dev/null 2>&1 || true
}

build_panel() {
    if [ ! -x "$panel_binary" ] || [ "$navigation_source" -nt "$panel_binary" ] || [ "$tab_layout_source" -nt "$panel_binary" ] || [ "$panel_source" -nt "$panel_binary" ]; then
        local build_binary="${panel_binary}.build.$$"
        swiftc -O "$navigation_source" "$tab_layout_source" "$panel_source" -o "$build_binary"
        mv -f "$build_binary" "$panel_binary"
    fi
}

if [ ! -x "$alttab_binary" ]; then
    notify_missing_alttab >>"$panel_log" 2>&1
    exit 69
fi

if [ "${1:-}" = warm ]; then
    build_panel >>"$panel_log" 2>&1
    exit 0
fi

case "${1:-}" in
    up|down|left|right) direction=$1 ;;
    *)
        printf 'usage: %s up|down|left|right|warm\n' "$0" >&2
        exit 64
        ;;
esac

build_panel >>"$panel_log" 2>&1
exec "$panel_binary" "$direction" >>"$panel_log" 2>&1
