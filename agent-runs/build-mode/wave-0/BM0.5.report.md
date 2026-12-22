## BM0.5 — Second-entrance crash, crash hunt, map edge: report

### Crashes and freezes
**1. Second entrance (lead a): FIXED, cause proven.**
- Trigger: about 4% of ordinary layouts, whatever the terrain. Two entrances: 21 of 508 layouts with live-session settings. One entrance (different lot size): 15 of 396. Each added or dragged entrance makes a new layout, so it is a new roll each time.
- Cause: `TerrainDrape._edge_points()`. A lot outline with two corners equal or one float apart made it call itself on both sides, 2^24 points for one edge.
- Proof: with the old function one such preview took 65,421 ms and 1,145 MB; with the guard, 346 ms and 99 MB. The same layout, clicked in the real game on Highlands with the old function, hung on the second entrance until the 15 s watchdog killed it; now it takes about 0.8 s (`proof.log`).
- Fix: the guard the earlier session wrote, committed in 020cae3. It believed the crash was something else because its sweeps tested only input triangles; the bad edges appear after subdivision.
- Test: `test_cp_terrain_drape.gd::test_a_second_entrance_does_not_explode_the_overlay` (new). It builds a two-entrance layout confirmed to contain 6 such edges.
- Not proven: that the user's own crash was this one. No Blockscape crash dump was found. Windows logged `blockscape.exe` for runaway memory on 20 Dec, which fits.

**2. Freeze while dragging in Access (lead b): most likely the same bug.** Every drag step re-drapes a new layout. The original input was overwritten, so this is inferred. On the fixed code, 360 second entrances clicked in the live session, most followed by a drag: no stall.

**3. "Object freed while emitting a signal" (lead c): already fixed** in 87e35f9 (`planner_step_panel.gd::_rebuild` uses `queue_free`). I read the other `.free()` calls in `ui/`, plus those in `BuildingStudio._clear_model`/`_refresh_preview`; none frees a control from its own signal. Not seen again. No new test.

**4. `OverlayService.set_overlay` "error" (lead d): not an error.** It is the `PERF world heatmap` warning: 21-26 ms against a 16 ms budget when an overlay is first shown.

### Map edge
Viewed in windowed runs: Meadow, Highlands, Prairie from start, low, default, high, rotated and corner cameras; Meadow also with the clock at 22:00. Sky, clouds, mountains and haze were fine. There was a hard dark edge at the fence, now fixed:
- The outer ground was wound face down, so it was lit from below. Winding corrected, `cull_disabled` removed.
- It ignored the biome. It now takes the terrain's own grass colours (`WorldDressing.match_grass`).
- Test: `test_area_map_edge.gd::test_the_land_past_the_fence_faces_up_and_shares_the_district_grass`.
- There is no day/night cycle: at 22:00 the sky is the same, only car lamps change.
- Not viewed: the water border.

### Fuzz (90 s cap each, no crash, stall or script error)
| Runs | Seeds |
|---|---|
| planner input | 101-106; 321 windowed |
| all tools, terrain, zoning, roads, overlays, save/load, undo | 201-206 |
| street/lot generator with commits | 311-313 |
| building placement on a committed community | 401-403 |
| final code | 501 (planner), 502 (all tools) |

Seeds 301-302 were clean but never armed the building tool, so they do not count for placement.

### Files
- Edited: `scenes/Main.gd`, `scenes/world/WorldDressing.gd`, `scenes/world/outer_ground.gdshader`, `tests/test_area_map_edge.gd`, `tests/test_cp_terrain_drape.gd`.
- `systems/terrain/`: nothing changed.
- Created: this report, `BM0.5.done`, `BM0.5.evidence/` (screenshots, logs, probe tools).

### Gates
| Command | Exit |
|---|---|
| `bash scripts/check.sh` | 0 |
| `bash scripts/test.sh` | 0 (66,562 assertions, 0 failures) |
| `bash scripts/test.sh architecture` | 0 (949 assertions) |

### Notes, not fixed
- Tab can log "Next focus node path is invalid" after the Access panel rebuilds (seed 106). Harmless: a control that left the focus chain keeps its old `focus_next`.
- `Convex decomposing failed!` is logged often by `LotTiler`; it has a fallback and layouts complete.
- Slow, not hung: committing a large community took up to 3.6 s in the generator fuzz.
- Contract requests: none.
