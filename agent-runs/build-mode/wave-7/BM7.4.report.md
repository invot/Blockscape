## BM7.4 - Second final gate after repair round 1: PASS

Revision: working tree of 2026-12-23, after the repairs of BM7.1, BM6.2b and BM6.3b. D1 to D6 are fixed; D7 stays the manager's decision. No product code was changed by this gate. The first gate's report follows below.

## Questions of the manager
| Question | Answer | Blocking |
|---|---|---|
| 4 faults in `exercise.gd` | The probe's own: it looked for the control in the wrong tab. Corrected; an opening behind the wraparound porch now really moves two bays, the porch's door follows. 0 faults at 100 % and 150 % | No |
| 1 fault in `cases.gd` | The probe's own: its click hit the porch in front of the wing. Clicked on a free wall, 0 faults | No |
| 3 platforms refused at the street-side lot line (patio at 2 and 5 %, stepped deck at 5 %) | The reason stands on the card and in the bar: "The lawn is higher than the floor of the patio, and levelling it would reach past the lot line. Raise the floor, make it smaller, or move it." Ways out that work: depth 2.0 m, or the house pulled 2 m back by the mouse (`lotline.gd`). "Raise the floor" does not: 0.3 m already blocks the door | No |
| A replaced building's cut stays in the ground | A player cannot get there: `Main` always turns on the rule that refuses a lot with a house, and the "Replace existing" switch is hidden. With the rule switched off by the probe: replaced and undone, the ground is equal in every point and the money to the cent; then bulldozed, the ground is as under a house without a deck. Without undo the cut stays (90 points, up to 0.41 m). Redo of such a replacement returns false, with and without decks | No |

"Ground is back" means equal to the bit with the ground under the same house without platforms. The house's own flat pad stays after bulldozing, as `DemolishBuildingCommand` says.

## Repeated and new checks
| Check | Result |
|---|---|
| `burial.gd` 0.02, 0.05, -0.03 | 33 of 36 floors 0 % covered, 3 refused as above |
| `exercise.gd 100 0.08`, `150 0.08`; `cases.gd 100 -0.03` | 0 faults; paid as quoted, undone to the cent, reloaded |
| `world.gd 5`, `5 side` (now on levelled ground) | 0 faults. 32 and 30 crossings, all by door or steps, no feet below the floor. Fence and path through the deck refused with a reason |
| `price.gd` | 427 of 427 prices equal to Wave 6. The Wave 6 city of 21 houses loads twice, unchanged, same balance, free to apply again |
| `links.gd 111 40`, `112 60`, `life.gd 100` | 0 faults |
| `swap.gd 100 -0.05`: porch and deck on a slope; Bulldoze button and click; Save, Templates, "Build here"; Relocate button and a click on another lot; each undone; saved, loaded, then bulldozed; platforms deleted in the builder | 0 faults; ground and money equal each time |
| `linkmove.gd 5 -0.02`, `0.04`: porch, deck and two locked doors with paths moved to another lot (by command) | Doors and platforms come along, 16,499 cents quoted and paid (0.04), all undone. At 0.04 the probe's front path was refused as too steep, so only the back door was linked there |
| `looks.gd`, `styles.gd` (2 styles) | Porch from front, side and below, rooftop deck, posts, cut edge looked at: fine except D8 |

## New defects
| | What, and how to see it | Severity | Owner |
|---|---|---|---|
| **D8** | Where a cut has a stone edge, the lawn behind it is a dark green, sharp-edged patch in the lighter lawn of the lot. It shows after Apply, not in the draft; also with the lot tint hidden. Small at 5 %, several metres wide at 8 % and more. Probable cause, not proven: `bank_lawn.gdshader` uses the meadow colour and leaves out the lawn painted on lots. `D8_bank_colour.jpg` | Medium, looks only | BM7.1 |
| D9 | A saved design with a porch opens on another lot with "The covered porch reaches 0.2 m past the lot line"; Center does not change that. Pulling the house back does. `BlockLotSite.for_lot` seems to place by the walls only | Medium | next B task |
| D10 | The lot tint (samples every 8 m) sinks into or floats over levelled ground, seen from close by. `g2_porch_side.jpg` | Low | lane Z, `ZoneOverlayMesh.gd` |

## Commands
`check.sh` 0 (739 scripts); `test.sh bm7_4_c`, `architecture`, `contract_requests` 0, 0, 0 (79, 1161, 314 assertions). No `SCRIPT ERROR` in the probe logs. The user's 15 files equal the backup copy.

## NOT RUN
- Full suite (the manager runs it) and timings. The drag figures in the handoff are BM7.1's.
- `recheck.gd`, `preview.gd`, `moved.gd` and eight of ten styles were not repeated after the repair.
- Painted posts from close by after the repair: seen in blue at middle distance only.
- Relocation of linked doors through the button; self-growing buildings with decks.

---

# First gate (before the repair)

## BM7.4 - Core and integration: final gate, FAIL

Revision: working tree on `build-mode-wave-7-start`, 2026-12-23, after BM7.1, BM7.2, BM7.3 and BM6.2b finished. Two defects block the wave (D1, D3). Everything else asked for passed or is listed below.

- **Files created:** `core/build_mode/bm7_4_c/AttachmentRules.gd`, `tests/test_bm7_4_c.gd` (+ `.uid`), `BM7.4.interface.md`, `WAVE-HANDOFF.md`, `BM7.4.evidence/`.
- **Files edited:** `data/BuildingCosts.gd` (`feature_cost()`), `docs/CONTRACT-REQUESTS.md` (CR-102, resolved), `skills/01-architecture-contracts.md` (v14). No file of a sibling was changed.

## Defects

| | What, and how to see it | Severity | Owner |
|---|---|---|---|
| **D1** | **The lawn covers porch and deck floors on the uphill side.** Lot whose street side is 2 % higher: a click-placed open porch has 16 % of its floor under grass, a raised deck 50 %, a patio 91 %. At 3 %: 50, 66, 91 %. At 5 %: 66, 83, 91 %. Only the rails show, at full price. Same on the back when the back is higher. The warning (`ground_above`) starts at about 5 % for porches and raised decks. "Raise the floor" cannot solve it: more than 0.25 m above the sill blocks the door. `burial.gd 100 <fall>`; `D1_*.jpg` | **Blocking** | BM7.1: `PlatformLayout.gd` (`_check`), `PlatformSite.gd`; levelling the ground under it needs `BuildingSitePrep`/`BuildingPlacer.gd` |
| **D3** | **People walk through the rail, and below the floor.** Porch 0.8 m above the ground with its steps at one side ("Side: One side"): 16 of 16 crossings of its edge went through the rail, none by the steps; feet were below the floor in all 1,468 looks. The garden walk also ends at the closed rail. With the steps in front of the door they do use them (16 of 16), still below the floor. `world.gd 5 side`; `D3_people_through_rail.jpg` | **Blocking** ("no one walks through a deck") | BM6.2b: `PathDoors.gd`, `WalkNet.gd`, `CrowdRenderer.gd`; BM7.1 gives the foot of the steps and the floor height |
| D2 | The mailbox and bushes of the automatic garden stand inside front porches and between the posts of an upper deck | Medium | lane Z: `systems/zoning/LotGardens.gd` (`_entrances`, `_clear`) |
| D4 | A fence and a path can be drawn straight through a deck and are charged; nothing is said. `D4_fence_path_through_deck.jpg` | Medium | lane I `FenceField.gd`, lane R `PathPlan` |
| D5 | A rooftop deck put down with one click fences in the roof hatch box | Low | BM7.1 `Platforms.gd` (`_on_roof`) |
| D6 | Painted posts show dark cross bands, like stacked boards (`people_porch_flat.jpg`) | Low | BM7.1 (UV) with BM7.2 |
| D7 | Moving a house never charges for its shell, so longer posts on the new ground are free (seen: 412 worth of posts, only grading paid). Follows the old rule "a move never charges base" | Decision | manager |

**Paths ending on a bank, boardwalk at the lake rim (item 7): later, not blocking.** Judged from BM7.2's pictures and probe: the path tool refuses the steeper part, nothing is lost or charged. Owner lane R.

## What was checked in the window
Own probes, `BM7.4.evidence/probe/` (`run.sh <scratch> <script> ...`); clicks, drags and keys unless marked "by command".

| Check | Result |
|---|---|
| `exercise.gd`: wraparound porch, deck with stairs, upper balcony on an 8 % slope; one finish each; house pulled 10.0 to 12.5 m; all undone and redone; Apply 5,598,166 cents as quoted; city undo and redo to the cent; saved, loaded | Pass, but D1 shows. Its own door step failed because the probe missed the controls; replaced by `opening.gd` |
| `opening.gd`: door behind a deck changed to a window, a garden door set two bays on (there is no "move" control) | Pass: the deck's steps follow; undo, redo, Apply, reload |
| `cases.gd`: 5.4 m past the lot line, nothing under it, hanging over a door | Refused with a reason; building, balance and undo count unchanged |
| House deleted under a balcony | Balcony reported lost, priced 0, back with one Ctrl+Z |
| Inside corner, deck of its own on the lawn | Pass |
| Moved to another lot (by command): 8,162 cents quoted and paid, undone to the cent; copy stands on a third slope | Pass (see D7) |
| `world.gd`: path to the porch, automatic, widened and locked door, fence and gate beside a deck, everything undone and redone | Pass; whole world equal |
| `styles.gd`: 15 presets on 10 styles near eye level on flat ground, district near and far | Looks right (`styles_1.jpg`, `styles_2.jpg`); D2, D5. The rooftop deck is refused on the five pitched styles, as meant |
| Wave 6 probes: `links.gd 111 40`, `112 60`, `life.gd 100`, `recheck.gd 113 60`, `preview.gd 1200`, `moved.gd 21` | 0 faults |

**Prices:** 400 made-up designs and 27 stock buildings cost the same as in `build-mode-wave-6-end` and compile to the same plan. A Wave 6 city of 21 houses loads twice with the same balance and plans; applying each again costs 0.

## Speed (medians, nothing else measured at the time)

| | Wave 6 | now |
|---|---|---|
| 300 houses, district view, p50 / p95 | 12.0 / 14.7 ms | 11.9 / 14.8 ms |
| 300 houses close; suburban close; street close, p50 | 4.5; 3.9; 3.8 | 4.6; 3.5; 3.7 |
| Resize drag suburban, input to picture, p50 / p95 | 16.2 / 18.0 | 16.5 / 18.3 |

- **300 houses with 598 porches and decks** (two runs, own build without them in brackets): district p50 14.0 to 15.0 (11.5 to 12.2), p95 17.4 to 21.7 (14.4 to 16.3) ms; close p50 3.9 to 4.2 after a first pass of 13 ms; full rebake 4.1 s (2.7 s); load 12.1 s (11.9 s); peak memory 2.3 GB (1.8 GB).
- **Drags, input to picture, p50 / p95:** porch depth 22 / 26 ms, house with a wraparound porch 18.6 / 21.4, 6-floor house without one 18.7 / 22.3, 2 floors 10 / 12. So the porch drag is about as slow as a tall house. Limit: building the whole mesh (10.3 ms, 4.8 without the porch) and solving the porch (3.9 ms). Not blocking; BM11.2.
- **Crowd tick after an edit:** p50 13.2, p95 24.7 ms (before 12.7 / 15.6). Otherwise faster than before.

## Commands
| Command | Exit |
|---|---|
| Full suite, 173 of 173 files, 104,808 assertions, 0 failures (before the contract text was written; no code changed since) | 0 |
| `scripts/check.sh` | 0, 733 scripts |
| `test.sh bm7_4_c`, `architecture`, `contract_requests` | 0, 0, 0 (79, 1149 and 314 assertions), after the last edit |

No `SCRIPT ERROR` in the suite. One in a probe: `set_attachment` with a text for the on/off value `brackets` (`Platforms.gd` line 297); the interface never sends that.

**User's files:** all 15 equal the backup copy, every added line of the patch is in the tree. `docs/road-building/` not touched. Every run used a scratch `APPDATA`.

## NOT RUN
- UI scale 150 % by this gate (BM7.3 did it). Copy as template and relocation through their buttons (done by command).
- A house with porch *and* linked doors moved to another lot; `moved.gd` covers linked doors without a porch.
- Moving an opening behind the wraparound porch itself (done behind a deck).
- The bank and the lake rim were not repeated in the window.
- Self-growing buildings with decks.
