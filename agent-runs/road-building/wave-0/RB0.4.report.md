## RB0.4 — Mobility report

- Revision cae99c19f2152836b1b00a293e9f11604f80d8bd, contracts v12. Highest available effort. Bionic local-first request returned tool markup, then a narrower request returned a partial scaffold. Reused its speed and delay calculations. No explicit max/ultra control exposed for local inference.
- Created tests/acceptance/road_building/rb0_mobility/turn.gd, tests/test_rb0_4_v.gd, their .uid sidecars, RB0.4.interface.md, RB0.4.evidence/traffic.md and this report. No production edits or contract requests.
- Added four discovered tests for left-turn load, private path exclusion, rebuild retention and the shared Mill district. Git Bash from the road worktree, scratch APPDATA under build/v-app, Godot 4.8.beta3.official.c51ff06e8 via scripts/godot.sh.
- Ran `bash scripts/test.sh rb0_4_v` twice, both exit 0 with 63 assertions and 0 failures. Ran `bash scripts/test.sh mobility` twice, both exit 0 with 327 assertions and 0 failures. The existing advisory for 264 segments and 20 trips measured 31,532 µs then 19,133 µs against 16,000 µs. No production performance changes in this baseline.
- Visual check via C's [junction](RB0.1.evidence/junction.jpg) and [parking](RB0.1.evidence/parking.jpg) windowed captures. Twelve visible cars on the initial roads without a mobility root. Independent model replay on the same district registered zero trips. [Measurements, rebuild details and isolation](RB0.4.evidence/traffic.md) distinguish aggregate delay from decorative traffic.
- Baseline limitations include identical green at zero and light demand, no spillback and loss of unreachable trips on rebuild. Repeated measurements agree. No regression observed in the focused runs.

Integrated checks passed. See [combined gate](WAVE-GATE.md).
