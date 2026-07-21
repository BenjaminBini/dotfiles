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
done < <("$AEROSPACE_BIN" list-windows --workspace focused --format '%{window-id}%{tab}%{app-name}' | sort -t $'\t' -k1,1n)

count=${#app_ids[@]}
[ "$count" -eq 0 ] && exit 0

focused_name=$("$AEROSPACE_BIN" list-windows --focused --format '%{app-name}' 2>/dev/null || true)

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

exec "$AEROSPACE_BIN" focus --window-id "${app_ids[$next]}"
