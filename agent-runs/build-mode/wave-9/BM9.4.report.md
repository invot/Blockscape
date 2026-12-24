# BM9.4 report

**Status:** own part done. **Final gate of Wave 9, round 2: PASS** (with minor defects open). Defects, owners and grants: [WAVE-HANDOFF.md](WAVE-HANDOFF.md).

## Gate, round 2 (after BM9.1's repair), in the real window
**Which measurement is right:** BM9.1's objection holds. My `people.gd` and `paths.gd` work the design out without its place in the city, so they measure something nobody sees. They are retired. `real.gd` is new and uses nothing of BM9.1's: it reads the vertices drawn in the city against lot polygon, sidewalk, path outline and drawn bushes. As a control, the same items shifted 3 m to the street are reported.
A design worked out without its place affects nothing I found: price and lot checks use only the player's rows, the builder and the city give the place, ghost and pictures of designs draw no details. A design edited without a lot is on open land on purpose.

| Item | Result | Probe |
|---|---|---|
| D1 | PASS. 30 lots, 412 items as built, 275 with the houses pushed to the street: none standing on the sidewalk or past the lot; flat plates up to 5 cm. Lots 11, 28 and 29 looked at: clear | `real.gd` |
| D2, by mouse | PASS. Path along a café's front and one to its wall: tables, chairs, pots and lamps step aside, exact again on undo, redo and bulldozing; the player's table and locked pot stay. The path to the wall also moved the door to its end (Wave 6), and the locked pot, which belongs beside the door, went 2.65 m with it; `pathway.gd` counts that as its one fault. Notice seen: "2 of your details now stand on the path. Move them, or lay the path round." | `pathway.gd` |
| Moving a house with an own bench | PASS at 100 % and 150 %. Dragged in the builder: "Blocked: The bench reaches 1.4 m past the lot line.", Apply changes nothing. Relocated 3 m: refused with the same sentence; 0.5 m: moves | `leave.gd`, `byhand.gd` |
| D3 | PASS at 8 % and 12 %, with and without porch: middle of the feet within 0.01 m of the lawn, also after loading | `hill.gd`, BM9.1 `slope.gd` |
| D4 | PASS: 7,772 leaf clusters at 0, 50 and 100 % | `climb.gd` |
| D5 | minor: about 10 of 412 items still touch rose leaves | `real.gd` |
| Wave 8 save | PASS: same content and price, 31 of 31 shells and leaves the same | `w8.gd` |
| Wave 9 saves and a design from before the repair | PASS: rows, rules, price and balance unchanged. In the save with two ivies per house, 10 of 60 houses would cost 45 more on the next Apply: a second plant is counted now, probably one that a generated item then kept from growing. A save made after the repair costs nothing to reopen, so only saves of the unrepaired working tree are affected | `old9.gd` |
| Finish picker | PASS at 100 % and 150 %: sample, favourite, palette, matching with preview, one Ctrl+Z | BM9.3 `probe.gd` |
| Pictures of designs | Templates and My designs show the house, without details | `thumbs.gd` |
| Regression | `round.gd`, `sections.gd` at 100 % and 150 %, `personal.gd`: 0 faults. `round.gd` shows the script error D6 | |

**Speed: PASS.** 300 houses, about 10,000 details; p50 ms, median of 3, details shown / hidden, no other Godot running:

| View | Details | Details and two ivies each |
|---|---|---|
| street | 4.64 / 4.47 | 5.03 / 4.83 |
| middle | 4.66 / 4.70 | 5.43 / 5.38 |
| district | 10.41 / 10.56 | 11.98 / 12.04 |

Load, median of 3: 12.4 s, with climbers 13.3 s. After the first load details take about 6 s more to appear, 9 s with climbers; later loads show them at once. Runs beside someone else's Godot were thrown away (`quiet.sh`). Loading without details was not measured again.

| Command (after the contract edits) | Exit |
|---|---|
| `check.sh`, `test.sh contract`, `test.sh bm9_` | 0, no script errors |

**NOT RUN in round 2:** full suite and commit-only export (the manager's); 10 styles x 3 densities again; G1's 30 lots again.

## Own part
| File | What |
|---|---|
| `core/build_mode/bm9_4_c/DetailRules.gd` | slots, states, generation draws, copies, mirror, price (CR-104) |
| `core/build_mode/bm9_4_c/FinishShelf.gd` | recent, favourites, palettes in `user://build_shelf.cfg`, never in a save |
| `core/build_mode/bm8_5_c/ClimberRules.gd` | G2: new plants 80 % / 80 %, saved ones as before |
| `data/BuildingCosts.gd` | adds `DetailRules.price_of()` (granted) |
| `docs/CONTRACT-REQUESTS.md`, `skills/01-architecture-contracts.md` | CR-104, v16 (granted) |
| `tests/test_bm9_4_c.gd` | tests |

`core/SaveService.gd` and `core/ids.gd` needed no change.

## Gate, round 1 (before the repair), in the real window
| Item | Result | Probe |
|---|---|---|
| 1 Acceptance | PASS at 100 % and 150 %, 0 faults: details switched on, slider, lock, detach, remove, buy, copy, Apply, Save by the HUD's buttons; two shuffles by key; the quote equals the charge (14,000 cents); undo and redo exact; saved design built twice, changing one leaves the other and the original; unknown item kept at its price; library in reverse order gives the same details; contract's keys only | `round.gd` |
| 1 Resize, reload | PASS, 0 faults | BM9.1 `personal.gd` |
| 2 G1 | PASS, 30 of 30 lots with 2.4 m and with 3.6 m porch | wave 8 `d9lots.gd` |
| 3 Sections | PASS at 100 % and 150 %: mirrored, copied and cut parts keep the player's items, one undo each; moving the house takes them along. The known gaps do not block | `sections.gd` |
| 4 People | **FAIL**, D1 and D2; slopes D3 (all repaired since) | `people.gd`, `paths.gd`, `byhand.gd`, BM9.1 `slope.gd` |
| 5 Styles | PASS: 10 styles x 3 densities, no item in another, not overfull, colours go together; no leaf in a detail. D4, D5 | `styles.gd`, `climb.gd` |
| 6 Wave 8 save | PASS: 25 houses, 6 designs, same content and price over two loads, 31 shells and 25 plants hash the same | `w8.gd` |
| 7 Speed | PASS, see below | `speed.gd` |

300 houses, about 10,000 details; p50 ms, median of 3, details shown / hidden:

| View | Details | Details and two ivies each |
|---|---|---|
| street | 4.56 / 4.61 | 4.90 / 4.79 |
| middle | 5.02 / 5.10 | 5.47 / 5.26 |
| district | 12.98 / 13.01 | 14.01 / 14.24 |

Load, median of 3: 13.0 s with details, 12.9 s without, 14.8 s with climbers too. A first run of the last two overlapped and was thrown away.

| Command | Exit |
|---|---|
| `check.sh`, `test.sh contract`, `bm9_4_c` (after v16) | 0 |
| `test.sh architecture`, `bm8_`, `bm2_1` (before the siblings finished) | 0 |

## Notes
- `people.gd` pushes a standing building by setting its place after the quote allowed it, not by dragging it. `byhand.gd` places by mouse.
- That walkers go through the furniture follows from the band they are drawn in; I did not watch one do it.
- `styles.gd` and `climb.gd` write climbers into the plan; wisteria and roses stay bare on plain walls with or without details.
- `round.gd` selects some items by session action before pressing the button.

## NOT RUN in round 1
Full suite (the manager's); thumbnails; BM9.3's Finish picker (sample, palette, matching) again in the window: its own run at 100 % and 150 % reports 43 passes. The commit-only export.
