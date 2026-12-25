## RB3.1 — Integration: protect geometry identity and history · PASS

- Preflight: base `000e2444b11d582c36b3dd3a7d1ec7ab9857509b` = Wave 2 end, clean tree; Godot 4.8.beta3.official.c51ff06e8 via `scripts/godot.sh`; parse 711 scripts; full suite 93,300 assertions exit 0. Tagged `road-building-wave-3-start`; published `WAVE-HANDOFF.md` with grants/order. Highest available effort throughout; no reduced-effort exceptions.
- Created `tests/test_rb3_1_c.gd` (+ UID), `tests/acceptance/road_building/rb3/{board.gd,board.gd.uid,board.tscn}`, `RB3.1.evidence/` screenshots and window log; edited shared contract files only for the approved additive v14/CR-201 and `core/ToolService.gd::road_plan_tool_intent`.
- Integrated sibling files: R (`RoadCurve.gd`, `RoadSegment.gd`, `RoadDraft.gd`, `RoadNetwork.gd`, `RoadTool.gd`, `test_rb3_2_r.gd`), I (`RoadPlanInput.gd`, `InteractionController.gd`, `ToolOptionsBar.gd`, `test_rb3_3_i.gd`), H (`road_plan_hud.gd`, `road_map_guide.gd`, `test_rb3_4_h.gd`). No frozen signature changed. No write outside lane grants; no branch checkout in the main checkout.

### What was built / integrated

- **Persistence identity.** Legacy sampled curves and version-1 authored curves both round-trip through `SaveGame` + `RoadService.save_state()/load_state()` (ResourceSaver/ResourceLoader path). Authored rows keep version, knots, corners, tangents, derived control points and length; legacy rows keep version 0, the old save key set, exact sampled points and derived anchors. A pre-Wave-3 row without curve keys loads as legacy with its points intact. Split authored curves keep authored-only knots/anchors on both pieces; derived samples are not promoted into anchors.
- **History/grip replay.** A grip move stages one draft step; draft undo/redo restores/replays the exact geometry; a subsequent drag cancelled midway leaves the accepted control points, knots, step count and quote untouched; Apply commits as one district command with exact undo/redo. Draft re-entry after staging or after a split starts clean and leaves the live graph untouched; state undo/redo around a split restores the exact graph and IDs.
- **Input trace.** Production `InteractionController` + real `RoadTool` on the plan camera record pointer coordinates, ground/world target, snapped position, target id and winning source for node, adopted grid, and persistent Free hits; the published snap record matches the trace.
- **Combined windowed exercise.** `tests/acceptance/road_building/rb3/board.tscn` runs Main at 1440×900 with a paused angled camera over a procedural shoreline bank (`coast = 46 + 7*sin(x*0.05)`), the traffic overlay suspended/restored and one pre-existing east–west street. It enters the top-down map, drags the bend grip of a straight shoreline preview with grid off, appends an S as a second authored curve, snaps the next end to the existing street node, turns grid on for a side road from the shoreline junction, moves the original bend via the anchor API, undoes and redoes it, captures close/far silhouettes, applies once, saves, undoes to baseline, redoes, reloads and checks authored curves, one charge, camera/overlay/pause restoration and no live preview writes.

### Commands and results (Git Bash, APPDATA under build/app-rb3-*)

| Command | Exit | Assertions | Result |
|---|---:|---:|---|
| `bash scripts/check.sh` | 0 | — | 719 scripts, 0 parse failures |
| `bash scripts/test.sh rb3_1_c` | 0 | 127 | 0 failures |
| `bash scripts/test.sh rb3_2_r` | 0 | 204 | 0 failures |
| `bash scripts/test.sh rb3_3_i` | 0 | 64 | 0 failures |
| `bash scripts/test.sh rb3_4_h` | 0 | 129 | 0 failures |
| `bash scripts/test.sh rb2_1_c` | 0 | 50 | 0 failures |
| `bash scripts/test.sh rb2_2_i` | 0 | 220 | 0 failures |
| `bash scripts/test.sh rb2_4_r` | 0 | 52 | 0 failures |
| `bash scripts/test.sh rb2_5_h` | 0 | 210 | 0 failures |
| `bash scripts/test.sh interaction` | 0 | 334 | 0 failures |
| `bash scripts/test.sh hud_binding` | 0 | 706 | 0 failures |
| `bash scripts/test.sh save` | 0 | 170 | 0 failures |
| `bash scripts/test.sh architecture` | 0 | 1099 | 0 failures |
| `bash scripts/test.sh contract` | 0 | 715 | 0 failures (404 + 311) |
| Windowed `rb3/board.tscn -- --dev` | 0 | — | `RB3 window failures []` |
| `bash scripts/test.sh` (full suite) | 0 | 93,838 | 0 failures, combined gate |

### Evidence, contracts, follow-ups and risks

- `RB3.1.evidence/`: `01-angled-shore.png` (paused angled shoreline before Roads), `02-first-run-map.png` (top-down map + first-run guide + snap/controls), `03-shoreline-bend.png`, `04-side-road-grid.png`, `05-bend-moved.png` (5 streets planned, `Snap: Grid`, S + side road + moved bend), `06-silhouette-close.png`, `07-silhouette-far.png`, `08-applied.png` (clean applied roads with overlay off for readability; overlay restoration verified in checks), `09-reloaded.png`, and `windowed.txt`.
- Windowed fixture adjustment: the existing street was moved to z = −18 and the side-road grid end to (10, 6) after visual review showed the 8 m-wide road end caps touching; re-ran the board, exit 0, `RB3 window failures []`, and re-checked `07`/`08` clean silhouettes.
- Fixed in the combined tree: `_handle_left_button` indentation restored the tool-less click-selection branch (`interaction` 334/0); HUD guide text colour uses an existing token (`TEXT_500`); no other sibling defect found.
- Contracts: `skills/01-architecture-contracts.md` v14 §15 Wave 3 addendum; `docs/CONTRACT-REQUESTS.md` CR-201 resolved. No frozen signatures changed.
- Risks/limits: real pointer feel (wheel zoom, right-drag pan, hover) remains a human check; the windowed board drives real production tool/controller APIs with exact world hits rather than OS mouse events; baseline shutdown allocation warnings remain from the existing engine/autoload teardown.
