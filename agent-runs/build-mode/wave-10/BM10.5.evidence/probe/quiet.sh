#!/usr/bin/env bash
# Wave 9's 300-house measurement on two checkouts in turn, silently, nothing else of Godot running.
# bash quiet.sh <scratch dir> <out.txt> <wave 9 checkout> <wave 10 checkout> [rounds]
S="$1"; F="$2"; A="$3"; B="$4"; : > "$F"; G="$(bash scripts/godot.sh)" || exit 1; n(){ tasklist | grep -ci godot; }
for r in $(seq "${5:-2}"); do for v in details both; do for t in "$A" "$B"; do for try in 1 2 3; do
	q=0; while [ $q -lt 4 ]; do [ $(n) -eq 0 ] && q=$((q+1)) || q=0; sleep 4; done
	D="$S/ad-q"; rm -rf "$D"; mkdir -p "$D"
	APPDATA="$(cygpath -w "$D")" BM_OUT="$(cygpath -m "$S")" timeout 580 "$G" --path "$t" --resolution 1600x900 --position 40,40 --audio-driver Dummy -s res://agent-runs/build-mode/wave-0/BM0.1.evidence/probe/boot.gd -- res://agent-runs/build-mode/wave-9/BM9.4.evidence/probe/speed.gd 3 $v > "$S/one.log" 2>&1 & J=$!
	o=0; while kill -0 $J 2>/dev/null; do [ $(n) -gt 2 ] && o=$((o+1)); sleep 3; done
	echo "== round $r $(basename "$t") $v try $try, samples with another Godot: $o" >> "$F"
	grep -aE "^(RESULT|CHECK)|SCRIPT ERROR" "$S/one.log" >> "$F"; [ $o -eq 0 ] && break
done; done; done; done; echo FINISHED >> "$F"
