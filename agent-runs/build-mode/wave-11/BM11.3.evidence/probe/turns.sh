#!/usr/bin/env bash
# bash turns.sh <scratch> <tree before> <tree now> <probe.gd> [args]: both in turn, each round under the shared timing lock. TIMES=3
S="$1"; A="$2"; B="$3"; shift 3; P="$(dirname "$0")"; L=/d/projects/Blockscape/agent-runs/build-mode/wave-11/TIMING.lock
trap '[ "$(cat "$L/owner" 2>/dev/null)" = BM11.3 ] && rm -f "$L/owner" && rmdir "$L"' EXIT
n(){ tasklist | grep -ci godot; }
for r in $(seq "${TIMES:-3}"); do
	until mkdir "$L" 2>/dev/null; do sleep 0.5; done; echo BM11.3 > "$L/owner"
	for i in $(seq 12); do [ "$(n)" -eq 0 ] && break; sleep 5; done
	for t in "$A" "$B"; do
		echo "== round $r $(basename "$t") (other Godot at the start: $(n))"; NOTE="_$r" bash "$P/run.sh" "$t" "$S" "$@" | grep -E "RESULT|FAIL|ERROR"
		echo "== other Godot at the end: $(n)"
	done
	rm -f "$L/owner"; rmdir "$L"; sleep 20
done
