# Wave 8 handoff

- Wave 8 content, auto discovery, community lookup, CR-206, tests, architecture/contract done. See WAVE-GATE for gaps.
- Next: if full suite passes commit/tag/push/verify Wave 8. Then Wave 9 (RB9.1-RB9.5): final release/regression, close as many open items as fit (save isolation, hints/menu, audited solutions, 3D car meshes, per-lane car-following, worker-thread trials), run all checks, commit/tag wave 9, then merge codex/road-building into local main in D:/projects/Blockscape keeping personal/build-mode edits, rerun full/architecture/contract/windowed, commit and push main.

## Update at turn limit
- Wave 8 content, auto discovery, community lookup, CR-206, reports/gate written. Focused tests pass: rb8_1_c 10/0, scenarios 314/0, playability_fixes 132/0, architecture 1117/0, contract 730/0. check.sh 753 scripts 0 parse.
- First Wave 8 full suite failed only on two catalog-count/lot-distance assertions; fixed (test_scenarios + test_playability_fixes updated for 7 tuned/10 catalog, two_schools_one_hill school B moved closer to road).
- Second full suite was still running in `build/w8-full2.log` / `build/w8-full2.exit` when the turn ended. Check it; if exit 0, update WAVE-GATE, commit Wave 8 (tag road-building-wave-8-end at start tag Wave 7 end 6a6b594c064bac70559e17865bd15ed45f186f84), push and verify.
- Wave 8 still NOT done: windowed board, dedicated save isolation, audited two-solution balances, retry/continue UI, dedicated menu/hints. All Wave 8 files are uncommitted.
- Then Wave 9 and merge to local main remain.
