## BM5.1 - Editable path network and geometry (lane R): report

- Revision: `a0b3866` plus the wave's uncommitted files. Interface: `BM5.1.interface.md`.
- Files created: `systems/roads/build_mode/bm5_1_r/` (14 scripts), `tests/test_bm5_1_r.gd`, `wave-5/BM5.1.evidence/`.
- Files edited: `data/RoadProfile.gd`, `data/RoadSegment.gd`, `systems/roads/` `RoadClearance.gd`, `RoadCommand.gd`, `RoadIntersectionBuilder.gd`, `RoadNetwork.gd`, `RoadRoot.gd`; by grant `systems/zoning/CommunityOverlay.gd` (terrain re-cut), `systems/zoning/LotGardens.gd` (entrances), `systems/mobility/SidewalkGraph.gd` (heights).

### What works
- One drag, or clicks, draws a straight or curved path in seven surfaces with adjustable points and a width per point. Replace keeps every point, erase takes one piece, each is one undo step.
- Crossings cut both paths; the higher rank covers. Paths ramp to the sidewalk, stop at walls and are cut below buildings placed later. A path on a lot is private and gives no frontage.
- Old paths keep look, price and save keys. An unknown surface or a missing profile still loads.
- `RoadCommand`: both suspected faults were real and are fixed. A redo without money is refused; a late failure gives its ids back.
- Gardens leave a door alone that a private path reaches within 1.5 m.

### Repair round 1 (gate faults 1 to 5)
| # | Cause and fix | Test in `tests/test_bm5_1_r.gd` |
|---|---|---|
| 1 | An end on a sidewalk was tied to the middle of the street the line crosses anyway. It now starts where it was drawn and the crossing joins it to the street. A plan that would cut one road twice in one place is refused while drawing, with the reason. A street over two paths close together no longer fails on release either | `test_a_street_is_crossed_between_its_sidewalks` |
| 2, 3 | One cause: rows were renewed where an event said so. Now each piece remembers prints of all it depends on (joins, streets and their heights, buildings, stronger rows) and is worked out again when one differs. No old row of a replaced path can be read. Moved buildings are noticed by the registry's counter, in the same commit | `test_a_weaker_surface_takes_its_crossings_along`, `test_a_house_that_moves_away_closes_its_hole` |
| 2, 3 | Proof: random draw, replace, edit, erase, street, house, terrain, undo and redo; after every step the rows equal those of a freshly loaded district, every 10 steps the street meshes equal a full rebuild | `test_random_edits_leave_what_a_reload_would_give`, 2 seeds in the suite. It ran 80 more seeds (61-100, 200-239) of 70 steps, 0 failures, before the last change (the worker wait in `PathMeshes.gd`). `BM51_SEEDS="1 30"` searches wider |
| 4 | Water is checked every 0.5 m over the full width. Buildings and lots were already checked as areas, bridges over the whole line. A line whose ends were moved is checked again | `test_no_path_runs_through_water` |
| 5 | Both pieces of a cut street are lifted to one height at the cut: 9-14 mm -> 0.000 m. `RoadMeshBuilder.gd` and `RoadRoot.gd` needed no change for it | `test_two_pieces_of_a_street_end_at_one_height` |

- With each fix taken out alone, its test failed (5 of 5). The random search also found two further differences from a full rebuild (a street that missed a ground change under its shortened mesh, a cut that missed one beside the street); both fixed.
- Adding a path among 200 (`many.gd`): worst 541 -> 127 ms, mean 75 -> 70 ms. The edit waited for a worker that was still building a path which had just gone.
- Gate probes, own window each, no `SAFE`: `mix.gd` 2 80, 3 46, 3 80, 4 80, 5 90, 6 90, 7 90: 0 faults, nothing refused late. `seven.gd`, `meet.gd`, `meet2.gd` mouse (18 of 18 built), slanted, steps, joints, driveway, garden, bridge: 0 faults.
- **Two gate checks still print FAIL, and I hold them to be the probe's:** `meet2.gd water` undoes to a fixed count of 2, which held only while dirt went through the lake; the same steps undone to their start agree (`probe/repair.gd`). `meet.gd` "no path into water" draws to (0, -190), which is dry land at 0.00 m in the meadow.
- Looked at in the window: `repair_*.jpg` (path across a street, cut on a slope, deck replaced by gravel, house there and gone). Water: refused in all seven surfaces, read from the probe's log.

### Commands
Each run used a throwaway `APPDATA`, except one (see Deviation). The first six rows are from the repaired files.

| Command | Exit | Seen |
|---|---|---|
| `scripts/check.sh` | 0 | 688 scripts, 0 parse failures |
| `scripts/test.sh bm5_1_r` | 0 | 3769 assertions, 0 failures |
| `scripts/test.sh bm5_2_t` / `bm5_5_c` | 0 | 214 / 997 assertions, 0 failures |
| `scripts/test.sh architecture` | 0 | 1082 assertions, 0 failures |
| `scripts/test.sh road_scale` (the user's test) | 0 | 31 assertions, 0 failures |
| `mobility`, `bc52`, `cp23`, `bm4_1_t`, `sandbox`, `zone`, `landscape`, `bridge`, `community`, `road_math`, `road_traffic`, `road_asphalt` | 0 each | 0 failures |
| `scripts/test.sh` (full suite), **before the repair** | 0 | 82341 assertions, 0 failures; one `SCRIPT ERROR`, the known static-variable message at exit. Second of two runs; the first had 82289 assertions, 0 failures. BM5.2 changed `CrowdRenderer.gd` after or during this run |
| before the repair, the same tree without the user's road edits: `bm5_1_r`, `road_math`, `road_traffic`, `architecture` | 0 each | 1376, 1043, 26, 1082 assertions; run before the last change, a faster lookup in `StreetHeights.gd` |

### Windowed evidence (scripted, real window, `BM5.1.evidence/`)
- `probe/tool.gd`: mouse and key events through the window: draw, cross, move a point, widen, Delete, replace, erase, undo all, redo, Esc. All checks pass.
- `probe/looks.gd`: seven surfaces on lawn and on a bumpy 12 % slope, one path across all seven, door to sidewalk, save, reload, erase. The graph is equal after the reload, sampled ground differs by 0.0000 m, and after erasing everything the bare ground is back (0.00000 m).
- `probe/stairs.gd`: a path to a victorian and a craftsman porch.
- `probe/stall.gd`, 300 buildings, 4 placements, two runs with the HUD:

| | Before | Now |
|---|---|---|
| Longest frame after a placement | 962-1055 ms | 55-78 ms (after the repair 56-68 ms) |
| Third frame (`CommunityOverlay`) | 930-1055 ms | 58-63 ms |
| One full road rebuild (load, first build) | 890-910 ms | 1172-1188 ms |

  The overlay equalled a full re-cut after the 4 placements and after 2 undos, and had only points the old code makes too.

- Asking a street's height (for lane T's crowd): 10.24 -> 2.67 us with BM5.2's `query.gd`, same answers. The crowd tick itself: not measured by me.

### Interface example
`ServiceLocator.get_service(&"path_surfaces").get_ribbons(Rect2(-10, -10, 20, 20))` gives one row per visible stretch; the keys are in `BM5.1.interface.md`, section 1. The tool starts with `EventBus.action_requested.emit(&"path_pick:brick", null)`.

### The user's road work
Every line the user added is still there, compared line by line with a copy taken before my first edit. `RoadMeshBuilder.gd`, `RoadTraffic.gd`, `VehicleModels.gd`, both shaders and both tests equal that copy. My hooks are in `RoadProfile.gd` and `RoadRoot.gd`; taking the user's lines out of those two merged without conflict.

### For BM5.5
- Edges drawn: dirt soft and clean (clean only drops the loose stones; the ground is lane T's), gravel and stepping soft, flagstone soft and clean, brick border and clean, concrete clean and border, boardwalk clean and border. I pass `edge` through to PathKit; I looked at the default edge of each surface only.
- No new contract request. CR-096 is provided as published, with the extra keys `meets` and `print`.

### Deviation
One `check.sh` run at 09:31 used the player's real `APPDATA`. It wrote two log files of 107 bytes in `app_userdata/Blockscape/logs`. No save or settings file changed. Godot keeps a limited number of logs, so the oldest may have been dropped.

### NOT RUN
- Full suite and the copy without the user's edits after the repair: left to the gate. The repair changed none of the files the user edits.
- Frame rate with many paths: not measured by me.
- Non-default edges: not looked at in a window.
- Tool at 150 % UI scale after the last price fix: left to BM5.4's probe.

### Open risks
- The full suite must be repeated at the wave gate: siblings were still editing.
- A full road rebuild is about 0.28 s slower. It pays for the ground prints that let later edits skip unchanged streets.
- A path has no steps. Where the sidewalk stands high above a levelled lot it becomes a very steep ramp (`stairs_victorian.jpg`, about 1.5 m over a short front garden).
- Where two concrete paths cross, a thin joint line shows along the older one from close up (`look_joint.jpg`).
- Private paths are not joined to the walking network (BM6.2).
- A street laid later over a path on a slope keeps a lump of about 0.2 m there (`meet2.gd slanted`, `slant_1`). Older than this repair: `SiteGrading.existing_roads()` (lane T) holds the ground below every path as if it were a road.
- A path drawn only from one sidewalk to the other costs nothing and shows nothing, because asphalt covers every path. It makes a place to cross.
