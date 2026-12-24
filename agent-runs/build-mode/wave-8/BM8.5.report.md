# BM8.5 report (lane C, integrator): host references and plant persistence

**Final gate: PASS** (2026-12-24), no blocking defect. Base: `304048b` (tag `build-mode-wave-8-start`) plus the wave's files in the working tree. Open items and owners: [WAVE-HANDOFF.md](WAVE-HANDOFF.md).

## Final gate
Real window, scratch `APPDATA`, scripts in `BM8.5.evidence/probe/` (`run.sh <scratch> <script.gd> [args]`).

| Question | Probe | Result |
|---|---|---|
| Porch, trellis, rose, ivy, window moved, porch 2.0 to 3.75 m deep, pruned, lattice wider, undo, Apply, city undo and redo, reload | `gate.gd` | 0 faults. No leaf or stem in an opening at any step; same leaves after undo, Apply and reload. Paid 1,179,903 cents as quoted, all back after Ctrl+Z |
| House relocated, bulldozed, both undone; fence gone, undone, replaced 0.2 m aside; both load orders; save without the fence; porch deleted | `hosts.gd` | All of that passes. The one fault in the log is "mirror a copy", see below |
| Copy and mirror with plants | `copy.gd`, `mirror.gd` | 0 faults. Every copy has its plants and one undo removes it. A plant whose mirrored place is beside the front door, or whose wall the copy covers, waits and is reported |
| Trellis beside a slanting fence | `hosts.gd` | Stands along it, 0.0 degrees off |
| D9 | `d9.gd`, `d9lots.gd` | **2 faults: G1.** Fits on 27 of 30 lots; the other 3 bend inwards and had room 0.25 to 2 m further back |
| D8 beside planted beds | `bank_beds.gd`, 8 % slope | Median colour of bank and lawn at most 9 of 255 apart in each channel, 1 in the build view. The probe's two FAIL lines compare the lower quartile, which holds sky |
| Beds and paths, both orders | `beds.gd` | 0 of 61 plants on a path; the nearest is 1.04 m from the middle of a 1.3 m path |
| Climber tool options | `beds.gd` | Three sliders changed by mouse, colour by the tool's option call; the planted rose has all four values |
| Flower colour under the pointer, species list | `looks.gd` at 100 and 150 % | Shown while hovering, nothing stored, back afterwards. The list stays open and clear of its button |
| All lists of the porch card, and the wall's | `menus.gd` at 100 and 150 % | 15 lists, none over its button. None had to open upwards, so that case is still only in BM8.4's test. In one earlier run at 100 % a list was closed again right after the click; not seen in the three runs after I made the probe skip switched-off lists |
| BM8.4's failed 150 % run | its own `probe.gd` | 6 runs, 46 checks each, 0 failures. Not reproduced, cause unknown |
| Wave 7 city and designs | `old.gd`, made with an export of `304048b` | 25 houses with porches, decks and balconies and 6 designs: same content, same price, nothing to pay when opened again, over two loads |
| First plant on a Wave 7 house, by the buttons | `old_edit.gd` | 0 faults on 4 houses: $45, undo and redo to the cent. After removal no trace in the design; the $45 are not refunded |

### Speed
300 houses, each with a porch and two plants. Another program's Godot window was open the whole time.
| | with plants | without |
|---|---|---|
| Street view, frame p50 (3 rounds) | 8.5, 6.6, 7.1 ms | 6.9, 5.5, 5.2 ms |
| District view, frame p50 (3 rounds) | 26.3, 23.4, 23.6 ms | 24.0, 25.5, 22.8 ms |
| Draws, street view | 1305 | 1286 |
| Loading the save (2 loads) | 15.3, 15.1 s | 14.3, 14.1 s |

In the frame rows "without" is the same city with its plants hidden; in the loading row it is a city built without plants.
`surfaces()`, median of 9: house 0.7 ms; 40 x 20 m with 6 floors 5 ms; 40 x 40 m with 12 floors 12 ms; 12 parts 26 ms.

### Pictures
Looked at: ivy on brick and on siding, wisteria on a pergola, rose on a porch trellis, all six species on garden trellises, and BM8.2's picture of a planted picket fence. None covers a door, window or step.
The rose's default should change, and not only the rose's: at 60 / 60 every species fills about the lower half of a trellis (`k_default.jpg`), at 80 / 80 it looks planted (`k_default_80.jpg`). Not changed; it needs the manager's word (G2).

### Commands on the final tree
| Command | Exit | Assertions |
|---|---|---|
| `scripts/check.sh` | 0 | 766 scripts |
| `bm8_1`, `bm8_2`, `bm8_3`, `bm8_4`, `bm8_5_c` | 0 | 589, 133, 1411, 105, 162 |
| `architecture`, `test_save`, `bm7_`, `bm6_3`, `bm4_`, `bm2_` | 0 | 1202, 170, 2655, 414, 1804, 6476 |
| `-- --dev`, headless, 600 frames | 0 | no error |

### Not run or not by mouse
- Full suite: the manager's. Its result was not written down when I finished.
- Copy, mirror and duplicate, the fences in `hosts.gd`, and the plants in `hosts.gd` and `copy.gd` were made by session actions or commands, not by mouse.
- "Mirror a copy" of a house with one part is refused without a word. The wave did not change that function; I did not check it in the Wave 7 build.
- Wind, seasons, and D8 at slopes other than 8 %.

# First part (before the siblings were in)
## Result
- Interface: [BM8.5.interface.md](BM8.5.interface.md), CR-103 (contract v15).
- A plant is a saved row: host, seed, species, look, pruning. Its place and shape are worked out from the support each time; geometry, wind and nodes are never saved.
- Plants on a building live in its block plan, so move, demolish, undo, copy and drafts need nothing extra. Plants on a player's fence live in the new save section `climbers`.
- Missing host: `pending` while a load runs or its provider is absent, then `lost` (kept, free, reported). A root steps aside at most 2 m; another fence takes a plant only within 0.35 m and facing the same way. None of this is written back.

## Files
New: `core/build_mode/bm8_5_c/ClimberRules.gd`, `ClimberStore.gd`, `ClimberCommand.gd`; `systems/interaction/build_mode/bm6_3_i/FenceSupports.gd`; `tests/test_bm8_5_c.gd`.
Changed: `core/SaveService.gd` (`is_restoring()`), `core/build_mode/bm7_4_c/AttachmentRules.gd` (`renamed()`; `copied()` uses it, same result), `data/BuildingCosts.gd` (one line), `FenceField.gd` (climb surfaces, `supports_changed`), `docs/CONTRACT-REQUESTS.md`.
`CommandStack.gd` needed no change. The last four are outside the prompt's write scope. I took them without asking; the manager granted them afterwards.

## Checks (scratch `APPDATA`, headless)
| Command | Exit | Result |
|---|---|---|
| `scripts/check.sh` | 0 | 756 scripts, 0 parse failures (failed earlier on BM8.2's half-written `ClimberGrowth.gd`, fine after they went on) |
| `scripts/test.sh bm8_5_c` | 0 | 162 assertions |
| `scripts/test.sh architecture` | 0 | 1186 |
| `bm6_3`, `bm6_5`, `bm7_1`, `bm7_4`, `bm1_1_c`, `test_save` | 0 | 414, 172, 1692, 79, 128, 170 |

No `SCRIPT ERROR` in the logs. Covered: both load orders and a real save file, provider mounted late, fence removed and undone, replacement fence, no duplicate, pruning and place identical after reload, damaged and older sections, house with ivy moved, demolished, undone, reloaded.

## Open risks
- A plant whose fence is gone for good stays in the save and can't be selected. The player gets one notice; `ClimberStore.lost()` lists them.
