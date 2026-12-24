# BM9.4 progress
## Done (own part)
- [x] interface, revision 3; role `planter` added on the manager's request and BM9.1 told directly
- [x] `core/build_mode/bm9_4_c/DetailRules.gd`, `FinishShelf.gd`
- [x] G2 in `core/build_mode/bm8_5_c/ClimberRules.gd`: rows get `gen` 2 and read 80/80; `gen` 1 or no `gen` reads 60/60 (`OLDER`)
- [x] `data/BuildingCosts.gd` one line (granted)
- [x] `tests/test_bm9_4_c.gd`: 1,107 assertions green. Also green: check.sh, architecture (1,212), bm8_ (2,400), bm2_1 (225). No SCRIPT ERROR
## Open: final gate, after BM9.1 to BM9.3 are done (the manager resumes me). NO `.done` before
- [ ] read sibling reports; check BM9.1 stores `detail_rules` / `details` / `detail_cents` and no `decoration` or `deco:` rows
- [ ] extend the test with the real BlockSession: shuffle twice, resize, undo, copy a part, Apply cost, reload, missing item, old plan unchanged
- [ ] CR-104 in docs/CONTRACT-REQUESTS.md and v16 line in skills/01 (granted, at the gate only, additive)
- [ ] windowed check with scripted input: furnished cottage, detach planter, duplicate chair, repaint siding, shuffle, resize, reload
- [ ] measure: 300 furnished against plain houses (draws, p50, p95); load time
- [ ] look at a new climber at 80/80 in the window and at an old one at 60/60
- [ ] full suite, WAVE-HANDOFF.md, report, .done
## Notes
- Scratch: <scratchpad>/bm9-4/, one APPDATA folder for each run
- User's own files untouched (list at the end of the wave 8 handoff)
## FINAL GATE (started 2026-12-24)
- [x] CR-104, v16, interface section 10, `CR104.ready`. check, contract, bm9_4_c green after it
- Until MANAGER-SUITES.done: no edits to product code or tests, no timings. Full suite is the manager's.

## Final gate, results so far
- check.sh, contract, bm9_4_c after CR-104/v16: exit 0.
- Item 2 (G1), d9lots.gd: PASS, 30 of 30 lots with 2.4 m and 3.6 m porch.
- Item 6, probe/w8.gd: PASS (25 houses, 6 designs, same price, 31 shells and 25 plants hash the same).
- BM9.1's personal.gd: 0 faults.
- Item 4, probe/people.gd: FAIL, D1 (BM9.1): items at the front stand past the lot line and on the
  sidewalk, up to 0.8 m where the game itself puts the house, up to 1.0 m where Build allows it.
- Item 4 paths, probe/paths.gd: FAIL, D2 (BM9.1): items stay standing on a garden path drawn afterwards.
- Item 4 slopes: plain houses 0.00 m; with a porch up to 0.14 m above the lawn on 12 % (D3, minor).
- Item 1, probe/round.gd 100: 0 faults, by the HUD's buttons.
- Item 5, probe/styles.gd: 10 styles x 3 densities: nothing inside anything, looks good, not overfull. D5: garden roses grow
  into tables, racks and pots (6 places on 4 of 30 buildings).
- Climbers and details, probe/climb.gd: no leaf inside a detail; ivy loses leaves when details are switched on
  (7,772 to 7,034 to 5,968 of 43 plants; single ones 364 to 80, one 32 to 3) = D4.
- Item 7, probe/speed.gd (alone, median of 3, p50 ms with/without details): street 4.56/4.61, middle 5.02/5.10,
  district 12.98/13.01; with climbers too 4.90/4.79, 5.47/5.26, 14.01/14.24. Load 13.0 s, bare 12.9 s, with climbers 14.8 s. PASS.
- Item 3, probe/sections.gd: PASS at 100 and 150. probe/byhand.gd: a bench past the lot line is accepted (D1).
- Gate closed: FAIL (D1, D2). WAVE-HANDOFF.md, report and .done written.

## Gate, round 2 (after BM9.1's repair)
- started; no product edits or timings until a new MANAGER-SUITES.done
- D1 (probe/real.gd, drawn vertices, 30 lots, control run): fixed. 412 items as built, 275 pushed: none on the sidewalk or past the
  lot; only flat plates up to 5 cm. Pictures of lots 11, 28, 29 clean. My old people.gd measures the design without its place: retired.
- D5: 10 of 412 items still touch rose leaves by up to 0.36 m (ROOM for roses 0.38 is smaller than the drawn bush). Minor.
  Also a chair without its table when the table does not fit. Minor.
- D2 (probe/pathway.gd) and moving a house with an own bench (probe/leave.gd, 100 and 150): PASS, notices seen and readable.
- D3 (hill.gd, slope.gd), D4 (climb.gd), Wave 8 save, saves from before the repair, Finish picker, thumbnails, sections, round: PASS.
- New, minor: D6, script error in OwnDetails.outlines() for a missing item.
- Speed alone on the machine: PASS. CR-104 and v16 extended by lot_gardens. **Round 2 done: PASS.**
