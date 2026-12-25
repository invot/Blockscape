#!/usr/bin/env bash
# One probe on two checkouts in turn, three rounds, under the shared timing lock.
# bash turns.sh <scratch dir> <other checkout> <res://probe.gd> [args...]    TIMES=3 KEEP=name (user folder) NOW=tree
S="$1"; A="$2"; X="$3"; shift 3; P="$(dirname "$0")"; L=agent-runs/build-mode/wave-11/TIMING.lock
until mkdir "$L" 2>/dev/null; do sleep 1; done; echo BM11.1 > "$L/owner"; trap 'rm -f "$L/owner"; rmdir "$L"' EXIT
for r in $(seq "${TIMES:-3}"); do
	echo "== round $r before"; TREE="$A" NOTE="_a$r" bash "$P/run.sh" "$S" "$X" "$@" | grep -E "RESULT|FAIL|ERROR"
	echo "== round $r now"; TREE="${NOW:-.}" NOTE="_b$r" bash "$P/run.sh" "$S" "$X" "$@" | grep -E "RESULT|FAIL|ERROR"
done
