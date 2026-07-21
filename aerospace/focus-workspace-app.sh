#!/bin/bash
# Cycle focus between apps in the current workspace, ordered like the SketchyBar strip
# (ascending window-id, one stop per app). Usage: focus-workspace-app.sh left|right
set -euo pipefail

case "${1:-}" in
    left|right) direction=$1 ;;
    *)
        printf 'usage: %s left|right\n' "$0" >&2
        exit 64
        ;;
esac

AEROSPACE_BIN=/opt/homebrew/bin/aerospace

# Run both independent aerospace queries concurrently; each is a separate IPC
# round-trip (~50-70ms), so overlapping them halves the wait before focusing.
# (The script ends in `exec`, which skips EXIT traps, so temp files are
# removed explicitly below rather than via trap.)
workspace_windows_file=$(mktemp)
focused_name_file=$(mktemp)

"$AEROSPACE_BIN" list-windows --workspace focused --format '%{window-id}%{tab}%{app-name}' \
    | sort -t $'\t' -k1,1n > "$workspace_windows_file" &
list_pid=$!
"$AEROSPACE_BIN" list-windows --focused --format '%{app-name}' > "$focused_name_file" 2>/dev/null &
focused_pid=$!

wait "$list_pid"
wait "$focused_pid" || true

app_ids=()
app_names=()
while IFS=$'\t' read -r id name; do
    [ -z "$id" ] && continue
    seen=0
    for existing in "${app_names[@]+"${app_names[@]}"}"; do
        [ "$existing" = "$name" ] && { seen=1; break; }
    done
    if [ "$seen" -eq 0 ]; then
        app_ids+=("$id")
        app_names+=("$name")
    fi
done < "$workspace_windows_file"

count=${#app_ids[@]}
focused_name=$(cat "$focused_name_file")
rm -f "$workspace_windows_file" "$focused_name_file"

[ "$count" -eq 0 ] && exit 0

index=-1
for i in "${!app_names[@]}"; do
    if [ "${app_names[$i]}" = "$focused_name" ]; then
        index=$i
        break
    fi
done
[ "$index" -eq -1 ] && index=0

if [ "$direction" = right ]; then
    next=$(( (index + 1) % count ))
else
    next=$(( (index - 1 + count) % count ))
fi

next_id=${app_ids[$next]}

# Update sketchybar's popup immediately; the real focus change below still
# fires aerospace_focus_change afterward as the authoritative resync.
sketchybar --trigger window_focus_predicted WINDOW_ID="$next_id" &

exec "$AEROSPACE_BIN" focus --window-id "$next_id"
