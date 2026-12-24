# Wave 10 handoff (BM10.5)

**Gate: PASS** (2026-12-24), no blocking defect. Contract is v17 (CR-105). New defects found by the gate stand first in each table below and none is repaired. The one worth doing before the commit is a line in the "Show" list (lane H). The manager's suites ended with exit 0 on the tree and on the commit alone; the contract texts changed after them. Checks, numbers and what was not run: [BM10.5.report.md](BM10.5.report.md).

| Provider | File | Consumer |
|---|---|---|
| BM10.5 | [BM10.5.interface.md](BM10.5.interface.md): service `&"presentation"`: looks, views, pictures, bookmarks, events | all |
| BM10.2 | [BM10.2.interface.md](BM10.2.interface.md): growth, dust, wind values and how to change them back | all |
| BM10.3 | [BM10.3.interface.md](BM10.3.interface.md): cue table, gate, loops | `ui/settings/audio_hooks.gd` |

## Decisions
1. A look is only drawn. It never moves the clock, money or a save. Lamps, windows and headlights follow the clock, not the look.
2. A view remembers light, camera, focus and panels and puts them back on every way out.
3. One accepted event, one sound. `audio_hooks.gd` alone plays; a build sound replaces the general one of the same frame. Undo in the district keeps the general sound.
4. Motion, growth and dust are display only, and end at once with the next step, a cancel, a load or reduced motion.
5. Pictures go to `user://screenshots` and never replace one.

## For Wave 11
Rules to keep:
- A new thing that changes the light registers with `add_stage` / `add_haze`; a new camera owner calls `enter_host` and `leave_host`.
- Post after the change was accepted, once, with the material's id. Never play a build sound from a lane.
- Compare saves of a running district without the ids of residents and households: they are numbered on through a session, with and without previews (`isolation2.gd`).
- Silent probes: `BM10.5.evidence/probe/run.sh` (`--audio-driver Dummy`; the players and the bus still run). `quiet.sh` measures two checkouts in turn.
- Keep all rules of the earlier handoffs. One windowed probe at a time.

### All open items of Waves 0 to 10
Items that later reports show as done are left out. Severity: **major** = a player meets it and it spoils something; **minor**; **looks**; **known** = a limit accepted so far. "Unowned" needs the manager's word. I checked the rows of Wave 10; the older rows are as their reports state them, not tried again.

**BM11.1 (C) and decisions**

| Item | Wave | Severity | Path |
|---|---|---|---|
| In a night look the lot overlay keeps its daytime brightness while the panels show, so the lawn looks tan (`gate_readonly_150.jpg`). Pictures are clean | 10 | looks | `scenes/Main.gd` |
| Windows of buildings stay dark in evening and night looks | 10 | looks, needs a decision | building materials, `LightLooks.gd` |
| Hills at the edge of a highlands district without waterfront show their earth side | 0, 10 | looks | `WorldDressing.gd` |
| Boards and metal with "painted" in their id sound like a paint brush: a porch added or removed does. In `WORDS` the word `paint` comes first | 10 | minor, unowned (lane A) | `assets/audio/build-mode/build_audio.gd` |
| Loading 300 houses takes 12 to 14 s, 15 s with 600 plants | 5 to 10 | major | `core/SaveService.gd` providers |
| The player's own `autosave.res` (tested as a copy) is refused, "Lot parcel_1 needs a single enclosing community." The file is never overwritten. Worth recovering? | 0 | user decides | `core/SaveService.gd` |
| Whether gusts should show from high up: `gust_afar` 0.10, 0.0 is the old look | 4, 10 | user decides | `terrain_surface.gdshader` |
| Nobody has listened to any of the 53 cues and three loops: `BM10.3.evidence/audition.ogg` | 10 | user judges | `assets/audio/build-mode/` |
| Cars do not stop for people on crossings; headlights follow the clock in a night look | 7, 10 | user's own file, ask first | `RoadTraffic.gd` |
| `CONTROLS.md` and `skills/11` do not name F9, the keys of the view or that F12 now saves a picture for every player in `user://screenshots` (they say `user://shots/`, developer builds only) | 10 | minor | those files |
| Commits of very large communities take up to 3.6 s | 0 | known, unowned | planner lane |
| "Static variable" error at exit after a full suite | 1 | known, harmless | `PreviewPipeline.gd:244` |

**BM11.2 (B): buildings**

| Item | Wave | Severity | Path |
|---|---|---|---|
| No dust in the builder's stage: three lines, see `BM10.2.interface.md` | 10 | minor | `BlockBuilder.gd` |
| In the stand-alone builder the handle that raises a new house lies under the top bar until the player zooms out. Not compared with Wave 9 | 10 | minor | `BlockBuilder.gd` (first framing) |
| Each opening and closing of the builder leaves one object behind (no node), the same in Wave 9 | 9 | known, harmless | `BuildingRoot.gd` |
| In a Wave 9 save with two ivies a house, 10 of 60 houses cost 45 more on the next Apply; the same as at the Wave 9 gate | 9 | known | |
| Held drags miss 60 FPS: porch 20 ms p50 / 26 p95 (30 on slopes, up to 50), storey and 6-floor house 18 to 19. The whole mesh is rebuilt | 2 to 10 | major | `BlockMeshBuilder.gd`, `PlatformLayout.gd` |
| A step in the district costs about 108 ms once | 10 | minor | `BlockBuilder.gd` |
| `surfaces()` costs 26 ms for a building of 12 parts on every preview of a planted building | 8 | minor | `GrowthSurfaces.gd`, `WallMarks.gd` |
| After the first load details fill in over 5 to 9 s for 300 houses, nearest first | 9 | minor | `DetailField.gd` |
| While a house is dragged the readout still says "Fits this lot."; the reason comes on release | 9 | minor | `BlockBuilder.gd` |
| The relocation ghost and the pictures of designs show no details or plants | 9 | minor | `BuildingGhost.gd`, `BlockSession.gd` |
| A chair can stand without its table where the table no longer fits | 9 | looks | `bm9_1_b/DetailLayout.gd` |
| Shops at the lot line keep almost no furniture outside | 9, 10 | looks | `bm9_1_b/DetailLayout.gd` |
| Buildings placed in the same edit are not seen as neighbours when ground is levelled | 7 | minor | `PlatformGrade.gd`, `BuildingProperty.gd` |
| Self-growing buildings do not fit platforms to the ground; Studio copies leave out cornices and columns | 7 | minor | `BuildingRoot.gd` |
| Automatic windows close only for the building being edited, not for a neighbour built later; a door can sit up to 0.2 m off the path's middle | 6 | minor | `bm6_1_b/` |
| "Mirror a copy" of a house with one part is refused without a word | 8 | minor | `BlockSession.gd` |
| `BuildingStudio`: paler grass, live-lot mode not wired | 4 | minor | `BuildingStudio.gd` |
| A closed courtyard's floor counts in slab and price; garages have no garage door; no price on the card while a detached building is drawn | 3 | minor | `BlockPlan.gd`, `bm3_1_b/` |
| A group that holds a building cannot be copied as a group; a pair of wings on both sides far behind a house is refused with a reason | 3 | known | |
| Imported shells: gaps listed in `BM2.2.report.md` | 2 | known | |

**BM11.3 (T): ground and plants**

| Item | Wave | Severity | Path |
|---|---|---|---|
| Leaves are a little brighter than the lawn at night: `leaf.gdshader` and `climber.gdshader` carry 9 and 6 % of their own light (`gate_photo_night_100.jpg`) | 10 | looks | those shaders |
| District view with 300 gardens 18 to 23 ms, with 300 fences 21 to 30 ms: fences add 1,600 draws | 8 | major | `FenceField.gd` (lane I), `LandscapePlants.gd` |
| One frame of 40 to 55 ms after a brush stroke there; a touched tile is planted anew as a whole | 8, 10 | minor | `LandscapePlants.gd` |
| Woodland at eye level draws up to 50 M triangles; a lupine near by has 482 (200 wished) | 0, 8 | minor | `assets/build-mode/vegetation/` |
| A tree on an empty lot may reach over the neighbour's wall; a garden tree may change kind after Apply | 4 | minor | `LotGardens.gd` |
| A garden tree can hide the house in low builder views | 0 | looks | `LotGardens.gd` |
| Rocks, sagebrush and climbers do not grow in; a removed path or fence raises no dust | 10 | known | |
| Seasons exist in the plant materials but nothing calls them | 8 | known | `ClimberView.gd` |

**BM11.4 (Z): lots, paths and streets** (roads and fences have no task of their own in Wave 11)

| Item | Wave | Severity | Path |
|---|---|---|---|
| The turning circle at the uphill end of a street on a slope of 3 % or more stands above the asphalt, with a gap | 5 | major, unowned | `RoadIntersectionBuilder.gd` |
| A deck added over a standing fence or path is not refused; a high balcony's posts do not stop a fence | 7 | minor | `FencePlatforms.gd`, `PathPlan.gd` |
| Paths stop on a bank above water; a boardwalk dips into a lake's raised rim | 7 | minor | `PathRibbons.gd`, `PathPlan.gd` |
| A sidewalk raised after the path was laid gets a steep ramp; only drawing refuses | 6 | minor | `PathRibbons.gd` |
| A fence across a lot's automatic entrance path stays closed: that path is decoration | 6 | minor, needs a decision | `LotGardens.gd`, `FenceField.gd` |
| An erased section of a fence stays open until the whole fence is gone | 6 | known | `LotGardens.gd` |
| A footpath from before Wave 5 gets several ids when crossed, so its gates and doors count apart | 6 | minor | `RoadCommand.gd` |
| Releasing a path among 300 houses: 34 ms, then a frame of 56 to 69; the first path once 119 to 159; brick 350 ms per 100 m on a worker | 5, 6 | minor | `PathRibbons`, `RoadRefresh`, `assets/build-mode/paths/` |
| A plant whose fence is gone for good stays in the save and cannot be picked; one notice only | 8 | minor | `ClimberStore.gd` |
| Dirt and gravel meet a raised sidewalk with a full 0.24 m side; a line where two concrete paths cross; a bend tighter than the half width folds | 5 | looks | `PathRelief.gd`, `assets/build-mode/paths/` |

**BM11.5 (V): people**

| Item | Wave | Severity | Path |
|---|---|---|---|
| From high up the nearest walkers are not drawn (60 m on the ground against 92 m through the air) | 5 | minor, needs a decision | `skills/06`, `test_sim_tier_b` |
| Crowd tick after an edit in 300 houses: p95 24 to 29 ms | 7 | minor | `CrowdRenderer.gd` |
| People whose only door is behind a railed porch with no way down walk through the rail | 7 | minor | `PathPorches.gd` |
| At high game speed people turn round on the way | 7 | known | `CrowdProjection.gd` |

**Lane H, no task in Wave 11** (the manager assigns)

| Item | Wave | Severity | Path |
|---|---|---|---|
| **"Show" for a link is missing in the builder.** The list is made before the builder drives the view and is not made again, because its signature leaves out `can_show`. Made anew, the button is there and frames the door. Adding `can_show` to the signature should do | 10 | minor | `ui/build_mode/bm6_4_h/link_list.gd` `show_rows()` |
| F12 while a handle is held takes the picture and drops the drag; F9 asks to finish it first | 10 | minor | `ui/build_mode/bm10_4_h/photo_mode.gd` |
| The View panel can keep an empty strip below its rows after a message (`gate_view_builder_150.jpg`); the district's View button borrows another icon | 10 | looks | `photo_mode.gd`, `ui/HUDRoot.gd` |
| At 150 % in 1280x720 the plant drawer shows two tiles | 8 | minor | `ui/flyout/` |
| At 150 % the drag readout can lie over the status panel | 4 | minor | `ui/build_mode/bm3_3_h/` |
| "Your design is kept as a draft" can pile up when several paths are chosen | 5 | minor | `ui/build_mode/bm5_4_h/path_choices.gd` |
| The notice about details on a path stays after the path is gone; "item not available" twice in one row | 9 | looks | `ui/chrome/` (the user edits `toast_card.gd`), `ui/build_mode/bm9_3_h/` |
| No gate tags on fence strokes; repeated items in "This building" have no left or right | 6, 9 | looks | `FenceTool.gd`, `ui/build_mode/bm9_3_h/` |
| Tab can log "Next focus node path is invalid" after the Access panel rebuilds | 0 | known | `ui/community/` |

**The user's own files, not part of the wave:** `data/RoadProfile.gd`, `systems/roads/RoadMeshBuilder.gd`, `RoadRoot.gd`, `RoadTraffic.gd`, `VehicleModels.gd`, `road_surface.gdshader`, `vehicle_contact.gdshader(.uid)`, `tests/test_road_scale.gd(.uid)`, `tests/acceptance/street_scale.gd(.uid)`, `tests/test_vehicle_models.gd`, `tests/test_ux13_notices.gd`, `ui/chrome/toast_card.gd`, `docs/road-building/`. Leave them out of the wave's commit.
