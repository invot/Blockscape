#!/usr/bin/env bash
# run.sh <timeout> <name> <script> args...
S="C:/Users/invot/AppData/Local/Temp/claude/s/256871147027/scratchpad"
cd /d/projects/Blockscape || exit 1
G="$(bash scripts/godot.sh)"; T=$1; N=$2; B=$3; shift 3
export APPDATA="$S/ad_$N"; mkdir -p "$APPDATA"
timeout "$T" "$G" ${MODE:---headless} --path . -s "$S/p/boot.gd" -- "$S/p/$B" "$@" > "$S/p/$N.log" 2>&1
echo "== $N exit $?"
grep -E "SCRIPT ERROR|^HANG|PENDING|SLOW|RUNAWAY|RESULT|freed or|Program crashed|^ERROR" "$S/p/$N.log" | grep -vE "static string|RID alloc|PagedAllocator|still in use|Convex decomp" | cut -c1-260 | sort | uniq -c | sort -rn | head -14
