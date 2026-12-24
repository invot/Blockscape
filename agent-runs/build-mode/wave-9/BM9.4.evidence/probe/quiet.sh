#!/usr/bin/env bash
# speed.gd without another Godot beside it; an overlapped run is repeated. bash quiet.sh <scratch> <out.txt>
S="$1"; F="$2"; P="$(dirname "$0")"; : > "$F"; n(){ tasklist | grep -ci godot; }
for v in details both; do for try in 1 2 3; do
	q=0; while [ $q -lt 6 ]; do [ $(n) -eq 0 ] && q=$((q+1)) || q=0; sleep 5; done
	bash -c "LIMIT=580 NOTE=_q$v bash $P/run.sh $S speed.gd 3 $v" > "$S/one.txt" 2>&1 & J=$!
	o=0; while kill -0 $J 2>/dev/null; do [ $(n) -gt 2 ] && o=$((o+1)); sleep 3; done
	echo "== $v try $try, samples with another Godot: $o" >> "$F"; cat "$S/one.txt" >> "$F"; [ $o -eq 0 ] && break
done; done
