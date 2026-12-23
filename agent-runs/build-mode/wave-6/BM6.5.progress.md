# BM6.5 progress
- [x] interface published, section 0 settles the differences between BM6.1, BM6.2, BM6.3
- [x] LinkRules.gd, LinkedEdit.gd, tests/test_bm6_5_c.gd (135 assertions pass; fixtures, no real providers yet)
- [x] CommandStack refuses commits from its own listeners
- [x] WAVE-HANDOFF.md
- [x] CR-100, CR-101 in docs/CONTRACT-REQUESTS.md under Open; at the gate move to Resolved and bump skills/01 to v13 (keys building_links, fence_links, fences)
- [x] report as a draft
- [x] own part finished. One of two full suites used (7 failures, all in siblings' unfinished files)
- [ ] at the gate check first: BM6.2 followed section 0 of BM6.5.interface.md (get_path_ends / get_path_crossings with `change` on path_surfaces, property_part, get_link_change, LinkedEdit.wrap at PathTool, RoadTool, RoadRoot)
- [ ] final gate (when resumed): real path + door + fence test in test_bm6_5_c.gd, window probe, gates, `.done`
## Final gate (resumed 15:19)
- reports read; full suite 1 running -> scratch bm6-5/f1.log; tree hashes at start: scratch bm6-5/tree-start.sha
- probes go to BM6.5.evidence/probe/ (gate.gd base on wave-5 mix.gd). Order: life by mouse, random edits, saves, neighbours, looks, UI, listeners, speed, contract, handoff, verdict

15:30 gate: life by mouse 20 steps 0 faults; rules 0 faults; random seeds 61-64 0 real faults; suite 1 exit 0, 168 of 168 files. Listeners of the stack: none commits. Next saves, neighbours, looks, UI, speed.
15:45 neighbours: line fence, corner, street over path+fence, high sidewalk, slope, street ends, community: sound. Damaged rows fixed in LinkRules. D1 relocate keeps an auto door. Next looks.
15:49 UI: Build lit with real clicks, Ctrl+Z 60/60; eraser skips in fast drags; ten styles seen. Next life at 150 %, seeds 71-73, speed.
16:11 DEFECT high: FenceField._find_cuts() rechecks every fence after every command: 1.2 to 2.1 s with 223 fences, 300 houses (probe crowded.gd 300 why). Verdict will be FAIL with a repair round; finishing the other checks first (builder.gd, speed repeat, suite 2, documents).
16:25 Gate finished: FAIL, repair round 1. Report, handoff, contract v13 written; suite 2 green.
16:59 Gate round 2 started: tree hashes tree-r2.sha; order ui, relocate variants, links seeds, life, partial check, previews, then timings after MANAGER-SUITES.done.
17:04 round 2: links 91-93 run, recheck.gd (partial fence check) 102-104 0 faults, preview.gd 385 meshes 0 faults, no growth over 1200 moves. Next ui, relocate, eraser.
17:10 round 2: life 100 % 0 faults, ui ok (eraser full at 1 move), fast.gd, moved.gd 1 ok; damaged fence rows: only a line array with text in it breaks load_state (low). Next: more seeds, then wait for MANAGER-SUITES.done.
17:19 round 2: crowded 3 runs quiet: only the FIRST path of a session 119-159 ms, then 56-69; the same in Wave 5 (first.gd new/old 159,119 / 122,121). Not a regression. Now drag p95 new/old alternating; then documents.
17:30 Gate round 2 finished: PASS. Report, handoff, .done written.
