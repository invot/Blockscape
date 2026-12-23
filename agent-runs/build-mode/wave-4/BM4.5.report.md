## BM4.5 — Shared wind and environmental settings: report
Base: tag `build-mode-wave-4-start` (eba0a55) plus in-flight sibling files.

- **Created:** `core/build_mode/bm4_5_c/EnvironmentService.gd`, `core/build_mode/bm4_5_c/wind.gdshaderinc`, `tests/test_bm4_5_c.gd`, `BM4.5.interface.md`, `WAVE-HANDOFF.md`, `BM4.5.evidence/`
- **Edited:** `core/ServiceLocator.gd` (creates the service), `tests/test_p61_fuzz.gd` (granted: cuts before the trailing line break), `docs/CONTRACT-REQUESTS.md` (CR-098). `GameState.gd` needed no change.
- **What it does:** one gust pattern by world position, 7 m/s, seamless across tiles, independent of the game clock; three quality levels; reduced motion eases to 12 %. Both choices are in `settings.cfg`, not in saves.
- **Contract requests:** CR-098, accepted; version bump to v11 at the gate.

### Commands
| Command | Result |
|---|---|
| `scripts/check.sh` (04:02) | 0; 662 scripts |
| `scripts/test.sh bm4_5_c` | 0; 94 assertions |
| `scripts/test.sh architecture`, `p61_fuzz`, `contract_requests` (01:25) | 0 each |
| `scripts/test.sh` (01:25 to 01:27) | **1; 227 failures of 76016.** The log shows parse errors in BM4.1's half-written ground-cover files and a missing function in `BlockMeshBuilder`, so this run says nothing about the final tree |
| `scripts/test.sh bm3_1_b`, `bm3_2_i` (04:03, after the tree parsed again) | 0 each; both had failed in that run |

### Seen in a window (own probe: 10,000 blades, not the game)
The shader compiles; blades bend from fixed roots, and the gust bands move between two pictures 1.3 s apart (`gust_a.png`, `gust_b_1s_later.png`). `reduced_motion.png` shows an even lean without the gust. Updating 40 materials costs 0.01 ms per frame.

### Siblings (read in their code, 04:05)
No mismatch, no message needed. A's three shaders use `wind_vertex` and bind their materials, T and B use `wind_sheen` with the same 6 %, T reads the quality row, H calls only the setters. I took over A's weight format (metres, half floats). Still on `TIME` until A rebinds `nature_mesh.gd`: the old `foliage.gdshader`.

## Final gate (2026-12-23): FAIL
Two items block it: grass on turning circles (BM4.1) and one test line of BM4.4 that my new default broke. Files, steps and owners: `WAVE-HANDOFF.md`, "Gate status".

**Changed at the gate:** `RoadService.get_network()` (it did return a freed object; new test failed before, passes now), default plant detail medium, CR-098 resolved, contract v11.

### Commands
| Command | Result |
|---|---|
| `scripts/test.sh`, all siblings finished, before the default and contract edits | 0; 77807 assertions |
| `scripts/test.sh`, after them | **1; 2 failures of 77804**: BM4.4's default, and my misplaced CR-098 entry |
| `contract_requests`, `architecture`, `bm4_5_c`, `scripts/check.sh`, after repairing the entry | 0 each |
| `scripts/test.sh bm4_4_h` | **1; 1 failure**, open |
| `SCRIPT ERROR` search | only the known "Static variable" line at exit |

### Speed (1600x900, quiet machine, old tree measured the same hour; p50/p95 ms; all in `BM4.5.evidence/speed.txt`)
| View | Old | High | Medium |
|---|---|---|---|
| Cottage close | 2.8/3.2 | 5.0/10.4 | 4.4/9.7 |
| Suburban close | 2.8/3.2 | 5.0/10.4 | 4.6/10.3 |
| Street close | 3.5/9.2 | 4.9/12.0 | 4.5/11.5 |
| Landscaped close | 8.3/11.6 | 8.9/14.2 | 7.0/12.2 |
| Apartment close | 2.9/3.8 | 4.6/8.7 | 4.4/7.4 |
| Eye level: bare / woodland | 1.5 / 14.7 | 2.4 / 6.5 | 2.0 / 6.2 |
| 300 buildings, close (last two of three rounds, p95) | 71 | 80 | 72 |
| 300 buildings, district (same rounds, p95) | 120 | 124 | 123 |
| Drag, 6 floors, input to visible (worst p95) | 22 | 28 | 27 |

- Scenes that held 60 FPS still do at every level (p95 under 16.7). Single frames reach 27 ms at high and 19 ms at medium.
- The 300-building district missed 60 FPS in Wave 0 already. High makes it clearly slower, so medium is the default. Medium is still about 2 % slower in p95 and up to 10 % in the mean, so "no slower" is met only roughly.
- Those long frames come from the minimap, not from plants (handoff).
- The slow first woodland reading repeats: 13.6 ms p95 while the plants grow in, then 6.5. The fast pan takes 6.7 ms at high and 3.7 to 5.0 at medium, against 1.9. About 4 ms of the high figure is GPU time; I infer that the rest is planting new squares.

### Tried in the window
| Check | Result |
|---|---|
| House with garage and shed: build, one-sided extension without and with garage, move, copy, demolish; undo and redo twice each; meadow, highlands, prairie, slope | City and plants exact each time. Up to 2 of 130,000 tufts stand 5 to 7 cm inside a wall face, not visible |
| One-sided extension by pointer, three redos; Esc; close without Apply | Same position each time; nothing left behind |
| Paint six covers, lake, river, raise, erase, with undo, redo, save and load; meadow, highlands, prairie, river border | Ground, paint and plants exact |
| Save with painted cover written by the old tree | Opens unchanged, key for key; 2917 of 2917 plants in place |
| Copies of the user's saves | `save-1` to `save-15` load but hold no buildings or lots. `autosave.res` is refused as invalid data, as was known before the wave |
| Paused: cottage orbit, four modes, builder, free stage | Wind goes on; money, clock, buildings, lots and ground identical |
| Gust across the district, paused | All 306 lawn points follow `gust_at`, but faintly |
| Popping at eye level, 2 cm steps, medium, still air | None found. The largest jumps I looked at were the camera passing trunks and road lines |
| Shimmer on the cottage orbit | 0.63 of 255 with ground cover, 0.46 without |
| Lots, planner, overlay switch, Esc, load | Stripes follow the tool |
| Garden trees | None over walls or walks. The extensions moved 0 of 222 trees, moving a house to another lot 7. A player would hardly mind |
| Plant detail and Reduce motion, 100 % and 150 % | Work and survive a restart; sculpt strength and planting density are separate |
| Dusk | Simulated only (`dusk_simulated.jpg`) |

### Corrected during the gate
My probes first reported errors that were theirs: heights compared with the wrong surface, a revision counter, plants out of range that are not drawn, and a drop-down closed by a synthetic click. My road check also missed the turning circles, because it knew only the straight street; the pictures showed them.

### NOT RUN
- Popping at high; the resize that relocated other trees in BM4.1's report.
- Any real city of the user: none of the saves contains one that opens.
- `test_p61_fuzz` on a file with Windows line endings.
- A full suite after the last repair; both runs allowed per session are used.
