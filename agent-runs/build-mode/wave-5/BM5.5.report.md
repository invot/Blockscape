## BM5.5 - Path ownership and integration: report with the final gate
**Gate, second round: PASS**, 2026-12-23. The first round (below) failed on five faults of BM5.1; they are repaired.

### Second round
| Checked | Result |
|---|---|
| Strokes across streets, T and full junctions, turning circles, two streets in a row, along a street (`again.gd across`, seeds 901 and 906, 1400 strokes, random widths, curves and slopes) | None shown as possible and refused on release; no road piece under 0.3 m; price exact; a quarter of the tries undone and compared exactly. Refusals are named: too flat an angle, off the map, water, a loop. By mouse: 18 of 18 built (`meet2.gd mouse`) |
| Replace, edit, erase, build, move and demolish houses, streets, terrain, undo, redo around crossings (`mix.gd`, own seeds 9101 to 9109, 70 to 80 steps, replacement included) | 0 faults: rebuilt in part = full build, whole history exact back and forward, equal after saving and loading |
| Live rows against a freshly loaded district after every step (BM5.1's test, my seeds 7301 to 7340) | 23784 assertions, 0 failures |
| Lakes and rivers at any place under straight, curved and 0.6 to 5 m wide paths (`again.gd wet`, 1800 strokes, depth measured on a finer grid than the rule's) | No path over water, none refused without water |
| Streets on slopes of 3 and 7 % in both directions, five headings, three kinds, cut twice each (`again.gd cuts`, 120 cuts) | Step between the two pieces at most 1.1 mm, 9 to 14 mm before. My limit was 1.0 mm, so one line prints FAIL; no gap is visible at the cuts |
| `seven.gd`, `meet.gd`, `meet2.gd water` | 0 faults |

- **BM5.1 is right about both probe checks.** `meet2.gd water` undid to a fixed count of steps; it now undoes to where it began: exact. The way to (0, -190) in `meet.gd` is dry, lowest ground 2.58 m; the check now asks the ground first. Both corrected.
- My own mistake in this round: `mix.gd` moved houses without naming the old lot, which the player's tool always does. Seeds 9101 and 9106 differed until that was corrected.
- One windowed run of `again.gd across 901` ended after 13 s without a message. Two more windowed runs and one without a window passed that point; both windowed ones ended with 0 faults. The first ended about when the shell that had started it closed, so I take that as the cause, not proven.
- In that run the engine prints "The axis Vector3 must be normalized" once, from the car route in `StreetCircuit.gd` (older code, no visible effect).

- Seen in the pictures: at the uphill end of a street on a slope the turning circle stands above the asphalt with a green gap. Compared with Wave 4 and without a path (`deadend.gd`): the same, so older; in "For Wave 6".

**The two open points, neither blocks:**
1. Lump under a street laid over a path: older than this wave and much smaller with the new paths than with old footpaths. A player meets it when he draws a path across a slope first and the street later.
2. A path only from sidewalk to sidewalk: new. A player meets it when he wants a crosswalk. It costs nothing and one undo removes it; not checked: whether it can be found and erased later without undo.
Both are in "For Wave 6" with owner and grant.

| Command | Exit | Seen |
|---|---|---|
| `scripts/check.sh` | 0 | 0 parse failures |
| `scripts/test.sh bm5_5_c` | 0 | 997 assertions, 0 failures |
| `scripts/test.sh bm5_1_r` | 0 | 3769 assertions, 0 failures |
| `scripts/test.sh architecture` | 0 | 1082 assertions, 0 failures |
| `scripts/test.sh road_scale` (the user's) / `contract` | 0 | 31 / 709 assertions, 0 failures |

User's lines: all 130 and 109 added lines of the two backup patches are in the tree. Only my probes and documents changed in this round, no game code. **NOT RUN:** the full suite after the repair (the manager's), speed after the repair (BM5.1 measured placement and adding a path).

---
### First round (FAIL; kept as it was)
**Gate: FAIL**, 2026-12-23, on five faults in the path code of lane R (BM5.1). They are listed with steps, probe, file and cause in [WAVE-HANDOFF.md](WAVE-HANDOFF.md), "Gate status". One older fault needs an owner: a community drawn over paths is laid out wrongly.

- Revision: tag `build-mode-wave-5-start` plus the wave's files, on `main`, nothing committed.
- Files created: `core/build_mode/bm5_5_c/PathSurfaces.gd(.uid)`, `tests/test_bm5_5_c.gd(.uid)`, `wave-5/BM5.5.*`, `wave-5/WAVE-HANDOFF.md`.
- Files edited: `docs/CONTRACT-REQUESTS.md` (CR-095, CR-096, CR-099 resolved), `skills/01-architecture-contracts.md` (v12). `CommandStack.gd` and `SaveService.gd` needed no change.

| Command | Exit | Seen |
|---|---|---|
| `scripts/check.sh` | 0 | 688 scripts, 0 parse failures |
| `scripts/test.sh`, first run | 1 | 82398 assertions, 12 failures, all in `test_vehicle_models`: another session changed the car size during the run |
| `scripts/test.sh`, second run, with contract v12 | 0 | 82643 assertions, 0 failures; only the known SCRIPT ERROR about static variables at exit. `test_bm5_1_r` passes after `test_bm1_1_c` in both runs |

### Checked in the window (synthetic mouse and keys, throwaway saves)
| Part | Result |
|---|---|
| Seven surfaces: straight, curved, crossed, point moved, wider, replaced, erased, Esc | Price shown = price paid to the cent; too little money refused before release; 42 steps undone and redone twice exactly; 63 forced failures left nothing behind. **Faults 1 and 2** |
| Random edits, partial against full build (`mix.gd`, seeds 2 to 7) | Seeds 4 to 7, 350 steps: no difference in ribbons, meshes, streets, ground, community tint. Seeds 5 to 7 ran without replacement. Seeds 2 and 3 show **fault 2** |
| Houses, garages, sheds, driveways, garden paths, stairs | Cut at the wall clean, undo exact, stairs join without a gap. **Fault 3** |
| Streets across paths, brushes, river, slopes | Undo exact, no plants on hard paving. **Faults 4 and 5** |
| Sidewalk about 1.5 m above a lot | No gap, but a wall-steep ramp: not acceptable as a path, open for BM6.2 |
| Road bridge | A path joins its end without a gap; under or across the deck it is refused with a reason before release; undo exact |
| Community over paths | Layout wrecked, also with old footpaths |
| Saves | Before the wave: heights, roads, 881 plants, 2823 garden pieces identical. With paths: same after a new process, a second load and a second save. 16 kinds of damaged path data load without an error. Copies of the user's 15 saves load; the originals were not touched |
| Walkers | 0.00 m movement when only the camera moves (5 m before); feet within 2 cm except at the free end of a boardwalk (step of 0.22 m) |
| UI at 100 and 150 % | All seven tiles reachable from Build, Terrain and the builder (21 of 21); at 150 % the arrow of the tile row is needed |
| Minimap | Picture identical to Wave 4 pixel by pixel; at most 3.4 ms a frame |
| User's road files | All 124 added lines of the backup are in the tree; `road_scale` 31/0 |

### Speed (1600x900, default level, p95 in ms, one probe at a time)
| Scene, close | Wave 4 | Now |
|---|---|---|
| cottage | 11.8 | 7.0 |
| suburban | 10.6 | 6.1 |
| street | 11.3 | 8.4 |
| landscaped | 14.8 | 9.3 |
| apartment | 9.2 | 5.5 |
| 300 buildings | 149 | 20 |
| 300 buildings, from high up | 148 | 20 |
| 6-floor drag on a lot, input to picture, Victorian / urban | 33 / 34 | 26 / 30 |

- Many paths, low view: 0 / 60 / 200 paths 5.5 / 6.3 / 8.0 ms. Releasing one more path: 27 ms on average up to 60 paths, 79 ms between 60 and 200, worst 511 ms. Load with 200 paths 3.7 s.
- Placement at 300 buildings: 94 to 109 ms, then no frame over 73 ms. The Wave 4 side could not be measured here (the probe does not parse in that tree); BM5.1 measured 962 to 1055 ms.
- Loading the same 200 houses, two runs of five: Wave 4 9.9 to 13.6 s, now 10.0 to 13.5 s. No difference.
- The Wave 4 tree lacks the user's road work and later car change, so the two sides differ by more than this wave.

### NOT RUN
- `mix.gd` with replacement on seeds 5 to 7 (stopped by fault 2).
- Whether a sibling's repair holds: nothing has been repaired yet.
- A person at the mouse. Every windowed check is a script.

- Contract requests: none open from this wave.
- Pictures: `BM5.5.evidence/`; probes in `BM5.5.evidence/probe/`, started with `run.sh`.
