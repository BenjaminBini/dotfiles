#!/bin/bash
# Cycle focus between windows of the currently focused app in the current
# workspace, ordered like the SketchyBar strip (ascending window-id).
# Usage: focus-app-window.sh up|down
set -euo pipefail

case "${1:-}" in
    up|down) direction=$1 ;;
    *)
        printf 'usage: %s up|down\n' "$0" >&2
        exit 64
        ;;
esac

AEROSPACE_BIN=/opt/homebrew/bin/aerospace

# Run both independent aerospace queries concurrently; each is a separate IPC
# round-trip (~40-70ms), so overlapping them roughly halves the wait before
# the popup-update trigger and the real focus call below.
# (The script ends in `exec`, which skips EXIT traps, so temp files are
# removed explicitly below rather than via trap.)
workspace_windows_file=$(mktemp)
focused_window_file=$(mktemp)

"$AEROSPACE_BIN" list-windows --workspace focused --format '%{window-id}%{tab}%{app-name}' \
    | sort -t $'\t' -k1,1n > "$workspace_windows_file" &
list_pid=$!
"$AEROSPACE_BIN" list-windows --focused --format '%{window-id}%{tab}%{app-name}' > "$focused_window_file" 2>/dev/null &
focused_pid=$!

wait "$list_pid"
wait "$focused_pid" || true

focused_id_and_app=$(cat "$focused_window_file")
focused_id=${focused_id_and_app%%$'\t'*}
focused_app=${focused_id_and_app#*$'\t'}
rm -f "$focused_window_file"

# Collect all windows of the focused app, sorted by window-id
window_ids=()
while IFS=$'\t' read -r id name; do
    [ -z "$id" ] && continue
    # Only include windows from the focused app
    [ "$name" = "$focused_app" ] || continue
    window_ids+=("$id")
done < "$workspace_windows_file"
rm -f "$workspace_windows_file"

count=${#window_ids[@]}
[ "$count" -eq 0 ] && exit 0

index=-1
for i in "${!window_ids[@]}"; do
    if [ "${window_ids[$i]}" = "$focused_id" ]; then
        index=$i
        break
    fi
done
[ "$index" -eq -1 ] && index=0

# Calculate the next index with wrapping
if [ "$direction" = down ]; then
    next=$(( (index + 1) % count ))
else
    next=$(( (index - 1 + count) % count ))
fi

next_id=${window_ids[$next]}

# Update sketchybar's popup immediately; the real focus change below still
# fires aerospace_focus_change afterward as the authoritative resync.
sketchybar --trigger window_focus_predicted WINDOW_ID="$next_id" &

exec "$AEROSPACE_BIN" focus --window-id "$next_id"
