#!/bin/sh
set -eu
list="$SRCROOT/Localization/Resources.xcfilelist"
count=0
while IFS= read -r resource; do
    path="$SRCROOT/${resource#*/}"
    if [ ! -s "$path" ]; then
        echo "error: Missing or empty localization $path" >&2
        exit 1
    fi
    count=$((count + 1))
done < "$list"
[ "$count" -eq 202 ] || { echo "error: Incomplete localization input list" >&2; exit 1; }
