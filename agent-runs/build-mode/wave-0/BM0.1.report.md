## BM0.1 — Baseline, contracts and integration: report

- **Result:** Wave 0 accepted. Nothing blocks Wave 1. Decisions and grants: [WAVE-HANDOFF.md](WAVE-HANDOFF.md).
- **Revision:** `020cae3` (`build-mode-wave-0-start`) plus BM0.5's five uncommitted files. I changed no source, test, content or setting.
- **Files created:** this report, `BM0.1.done`, `WAVE-HANDOFF.md`, `BM0.1.evidence/` (probes, 22 screenshots, result logs, [how to repeat](BM0.1.evidence/README.md)).
- **Files edited:** `docs/CONTRACT-REQUESTS.md` (CR-090 to CR-096).
- **Machine:** Godot 4.8-beta3 official (`scripts/godot.sh`, `4.8.beta3.official.c51ff06e8`), Ryzen 7 9700X, Radeon RX 9060 XT, 60 Hz screen, 1600×900, Forward+, MSAA 4×, no TAA, scale 1.0, default settings, debug build.

### Gates
| Command | Opening | Final |
|---|---|---|
| `bash scripts/check.sh` | 0 | 0 |
| `bash scripts/test.sh contract` | 0 (679 assertions) | 0 (700 assertions) |
| `bash scripts/test.sh` | 0 (66,562) | 0 (66,582, 0 failures) |
| `bash scripts/test.sh architecture` | 0 (949) | 0 (949) |
| `godot --path . -- --dev` | not run | started and ran 20 s until my timeout ended it (exit 124); no script error, only engine leak messages from the forced stop |

The opening runs used the real user folder, the final ones a scratch folder.

### Windowed check
Scripted, with synthetic input in the real game window. Nobody watched it live; I read the screenshots. Screenshots are in `BM0.1.evidence/screenshots/`.

| Step | Observed |
|---|---|
| Open a district | 44 lots, 6 buildings, $422,501.66, limited funds (`flow_1`) |
| Edit a template | Shelf opens Build. Esc cancels a drag, one drag is one step, undo and redo work, Save adds to My designs. Funds, buildings and district history unchanged (`flow_2`, `flow_3`) |
| Edit a standing house, cancel | Clicking it and opening Build edits it on its lot. Leaving without Apply changes nothing (`flow_4`) |
| Apply | One transaction, charged the quoted $60,610.00, leaving $361,891.66 (`flow_5`) |
| Undo, redo | House and every cent restored; redo charges once |
| Save, restart, load | Balance, buildings, parcels, shells and terrain match. District history starts empty, as designed. **The free draft is lost** (`flow_6`) |

**Build entry.** District: dock or map selection → `edit_shell` / `edit_live_lot` / `block_templates` → `BuildingRoot.open_builder`. Title: `TitleScreen.open_builder` → `LaunchOptions` → `Main._open_builder_session` → the same `open_builder`, standalone. One authoring stack. In the standalone one the main button is empty, yet **Enter still saves a design to disk**.

**Old saves (copies).** `save-1` and `save-15` load and save back unchanged, but both are empty districts. Two scenarios I built and saved also reload. **The player's own `autosave.res` is refused** (code 30, "Lot parcel_1 needs a single enclosing community."): 10 lots, 14 buildings, no community. The file is untouched. So no populated save from an older version has been shown to load.

**Focus loss (second window taking real focus).** Orbit, both pans and the builder's resize all stay held, confirming BM0.4. Its "view follows the bare mouse" did not happen in my run.

### Seven scenes (ms, p50 / p95)
| Scene | Close | District view | Input to visible | Builder orbit | Peak memory |
|---|---|---|---|---|---|
| 1 Detailed cottage | 2.81 / 7.89 | 2.98 / 3.16 | 12.0 / 17.2 | 2.98 / 3.54 | 1034 MB |
| 2 Suburban lot | 2.82 / 9.49 | 3.01 / 3.43 | 16.3 / 22.0 | 2.85 / 3.90 | 1042 MB |
| 3 Street of 20 | 3.70 / 10.53 | 3.48 / 4.43 | 7.0 / 12.9 | 2.98 / 3.51 | 1033 MB |
| 4 Landscaped | 8.41 / 11.31 | 4.08 / 11.21 | 7.7 / 13.1 | 6.09 / 9.51 | 1035 MB |
| 5 Apartment | 2.94 / 6.36 | 2.83 / 3.09 | **43.2 / 46.3** | 2.66 / 3.58 | 1009 MB |
| 6 District, 300 buildings | **6.76 / 69.79** | **58.59 / 115.53** | 9.0 / **54.0** | 3.54 / **47.31** | 1416 MB |
| 7 Complex property | 2.85 / 5.65 | 2.82 / 2.92 | 23.1 / 26.1 | 2.54 / 3.62 | 1021 MB |

- Scene 7 undo 49.4 / 55.5, redo 49.2 / 55.8 (60 each, plan restored exactly).
- **Against the plan's targets:** scenes 1–5 and 7 hold 60 FPS. Scene 6 does not: about 17 FPS from above, while its GPU time is only 9 ms, so the CPU is the limit. Ordinary previews are under 50 ms; scene 6's p95 and scene 7's undo and redo p95 are over.
- Scenes 1 and 2 have no deck, porch or paths, and scene 4 no paths: those features do not exist yet.
- Visual: all scenes drew complete. In low builder views a garden tree can hide the house.

### Building changes in a large district
| | Measured |
|---|---|
| Commit, up to 32 distinct designs | about 75 ms |
| Commit at 40 / 64 buildings, all distinct | 448 / 682 ms |
| Whole-district re-bake at 300 buildings | 3.4 s |
| Opening Build on a house at 300 buildings | 3.5 s |

Cause: each change re-bakes every building, and the cache holds 32 designs (`runtime_bake_cache.gd:20`). Commit time jumps just past 32, as that predicts.

### BM0.3's vegetation timings, retaken
| Fixture | Eye level | District view | Full replant |
|---|---|---|---|
| bare | 1.54 / 1.63 | 2.14 / 2.17 | — |
| meadow 80×80 | 2.49 / 3.23 | 2.14 / 2.17 | 233 ms |
| woodland 80×80 | 4.12 / 4.64 | 2.16 / 2.19 | 237 ms |
| woodland 384×384 | 14.54 / 14.71 (50 M triangles) | 4.87 / 4.94 | 414 ms over 11 frames |

- Inside `Main` about 220 ms of each replant is the protection mask, in one frame, with only the border road present. With 36 streets and 64 buildings the mask takes 2.06 s.
- BM0.3's own headless probe, rerun quietly, agrees with its report: replant 14.8 / 7.8 / 178 ms, mask with 20 paths 391 ms (was 406), live brush 1.4 / 3.0 ms.

### Inventory
| Item | Today |
|---|---|
| Draft lifetime | `BuildingRoot._draft`, memory only; survives closing Build, not a restart |
| Editor history | 120 steps in `BlockSession`, separate from the 100-step district `CommandStack`; neither saved |
| Attachment ids | Section ids (max + 1, reused after deletion); faces keyed `"dir:level:bay"`; decor by list position |
| Terrain queries | `get_height_at` (bilinear); drawn triangles differ by up to 22 mm; cover edits change no revision |
| Environmental masks | One binary `TerrainProtection` mask for brush and planting |
| Service ownership | Full table in BM0.3 §8 and BM0.4; new keys in CR-091 and CR-096 |

### Sibling reports
All four are PASS with exit codes. Checked by me:
| Task | Check |
|---|---|
| BM0.2 | Reran its district probe: an untouched Apply strips `authoring`, free, no message. Confirmed. Draft loss confirmed in the window |
| BM0.3 | Timings above |
| BM0.4 | Held flags confirmed with real focus loss. Not repeated: a modal opening mid-drag, and a stale pan eating a release |
| BM0.5 | Its new tests pass in the full suite. The fence edge is clean with the road border. I also viewed the Waterfront border it had not: **a hard black trench runs down the side edge** (`edge_water_corner.jpg`). Its crash proof I read, not reran |

### Unresolved dependencies
| Dependency | Owner | First affected |
|---|---|---|
| CR-090 no overwriting of authored shells | BM1.2 | BM1.2 |
| CR-091 draft store, district id | BM1.1 | BM1.2 |
| CR-092 gesture cancel | BM1.3, BM1.2 | BM1.3 |
| CR-093 stable part keys | BM2.1 | BM2.2 |
| CR-094 detached buildings | BM3.1 | BM3.4 |
| Whole-district re-bake | BM3.1 | BM3.1 |
| Mask cost, garden files | BM4.1 | BM4.1 |
| CR-096 ribbons, CR-095 heights | BM5.1, BM5.2 | BM5.1 |

- **Contract requests:** CR-090 to CR-096, accepted, additive or behaviour only. `skills/01` not edited; its version update belongs to the integration step.
- **Known gaps:** no test for untouched Apply, import fidelity, focus loss in the district or builder, mask time, re-bake time or walker height on paths (BM0.2 §6, BM0.3 §10). Real Alt-Tab by a person, other resolutions and an exported release build: NOT RUN.
