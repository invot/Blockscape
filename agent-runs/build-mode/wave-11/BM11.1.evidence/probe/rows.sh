#!/usr/bin/env bash
# Rows of the gate in turn: rows.sh <scratch> <tree> "<probe> <args>" ...; prints misses and results only.
# A probe without a path is BM11.1's; 6:name and 7:name are BM11.6's and BM11.7's.
S="$1"; T="$2"; shift 2; H="$(dirname "$0")"; W=res://agent-runs/build-mode/wave-11
for row in "$@"; do
	set -- $row; p="$1"; shift
	case "$p" in 6:*) p="$W/BM11.6.evidence/probe/${p#6:}";; 7:*) p="$W/BM11.7.evidence/probe/${p#7:}";; esac
	out="$(TREE="$T" NOTE=_gate bash "$H/run.sh" "$S" "$p" "$@" 2>&1)"
	echo "== $row | pass $(grep -c "CHECK pass" <<<"$out") fail $(grep -c "CHECK FAIL" <<<"$out") | $(tail -1 <<<"$out")$(grep -q "RESULT finished" <<<"$out" || echo " NOT FINISHED")"
	grep -E "CHECK FAIL|SCRIPT ERROR|SHADER ERROR|Parse Error|^RESULT|differs" -A1 <<<"$out" | grep -v "RESULT finished\|^--\|CHECK pass\|INFO shot" | cut -c1-260
done
