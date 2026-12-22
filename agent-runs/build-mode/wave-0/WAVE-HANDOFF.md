# Wave 0 handoff (BM0.1, for Wave 1 and later)

Start from `020cae3` plus BM0.5's five edited files (`scenes/Main.gd`, `scenes/world/WorldDressing.gd`, `scenes/world/outer_ground.gdshader`, two tests). Contract entries CR-090 to CR-096 are in `docs/CONTRACT-REQUESTS.md`, all additive, none implemented. Evidence and reproduction: [BM0.1.report.md](BM0.1.report.md).

**Nothing blocks Wave 1.** One item needs the user later: "Old saves" in section 4.

## 1. Wave 1 decisions

### Drafts (CR-091)
| Question | Decision |
|---|---|
| Owner | BM1.1 owns storage and lifetime (`core/build_mode/bm1_1_c/`, service `&"build_drafts"`). BM1.2 owns the payload: plan, mode, selected part id, design/instance/lot ids |
| Where | Resources in `user://drafts/<district_uid>/<kind>_<subject>.res`, written to a temporary file then renamed. Never inside the district save |
| District identity | New `GameState.district_uid`: random hex, not from `Ids`. Old saves without it get a hash of their authored sections, so the same file always gives the same id. `district_name` is not an identity |
| Title shortcut | Same store, scope `library`, no district |
| Subject | `instance:<id>`, `lot:<id>` or `design:<id>` |
| Written | after each committed step (debounced), and on close, focus loss, mode change and window close |
| Deleted | only after a successful Apply or Build, or an explicit discard. Closing Build keeps it |
| Stale | Compare a digest of the base blueprint and transform. Not `revision`: undo advances it. If the subject is gone or differs, offer the draft as a new free design. Never apply it automatically |
| Digest | Must ignore dictionary key order. BM0.1's first save/load comparison failed only because of key order |

### History
- Builder (120 steps) and district (100) stay separate and in memory. Neither is saved.
- Undo and redo repeat while held. `Ctrl+D` and `Ctrl+S` ignore key repeat.
- `BlockSession.set_paint` changes the plan with no undo step: give it one.
- Undo restores the selection by part id.

### Gesture and binding table
`skills/11` §2 and §8 already require the README defaults, so the builder's reversed right/middle drag is a defect, not a choice. No `project.godot` action changes.

| Input | District | Builder |
|---|---|---|
| Middle drag | orbit | orbit (today pans) |
| Right drag | pan | pan (today orbits); update the hint line, which says "Right-drag turns the view" |
| Right click under the threshold | cancel tool, as today | as today |
| Wheel | zoom | zoom |
| `F` / `Home` | frame selection / frame working area (`Home` is new) | same |
| `Q` `E` | 45° steps | as today |
| `Shift` | releases snapping only during a drag | same |
| `Esc` | held gesture, then tool, then popover, then mode | held gesture, then selection, then close |

### Focus loss and modals (CR-092)
- Trigger: application focus-out, window `focus_exited`, or a modal opening. Backstop: a motion event whose `button_mask` lacks the held button.
- Effect: roll the held gesture back to its start, clear every held flag, commit nothing.
- Only while a button is held. Click-move-click tools (roads, lot polygons) keep their points.
- Call order: BM1.3 owns controller and camera; the builder clears itself (BM1.2).

### Who fixes what
| Finding | Task |
|---|---|
| BM0.4 1 (district), 2, 3, 6 | BM1.3 |
| BM0.4 1 (builder), 4, 5 | BM1.2 |
| BM0.4 7 (Esc order), 9 (minimap), hint line, district undo repeat | BM1.4 |
| BM0.4 8 (planner `Del` falls through to demolish) | BM1.3 |
| BM0.2 R1, R3 and the destructive half of R2 (CR-090), R11 | BM1.2 |
| New: Enter in the title's Block Builder saves a design to disk although no Build button is shown | BM1.2 |
| New: draft lost on restart | BM1.1 + BM1.2 |
| `CONTROLS.md` and `skills/11` wording | BM1.1, after the wave |

### Extra Wave 1 paths (one writer each)
| Task | Added path | Limit |
|---|---|---|
| BM1.1 | `scenes/LaunchOptions.gd`, `scenes/TitleScreen.gd`, `scenes/Main.gd` | draft and Build entry only; keep BM0.5's edits |
| BM1.3 | `systems/community/CommunityRoot.gd` | `Del` handling only |
| BM1.4 | `ui/minimap/mini_map_view.gd`, `ui/settings/game_settings.gd` | focus loss; bindings text |

`BlockBuilder.gd` has one writer, BM1.2, including its pointer, keys and camera. BM1.3 publishes its interface first.

## 2. Findings for later waves

| Finding | Owner | Added path |
|---|---|---|
| BM0.2 R2 (openings lost on import), R4 (Studio and blocks disagree) | BM2.2 | `systems/building_editor/BuildingStudio.gd` |
| BM0.2 R5, R6, R8, R9 (override anchors, reshuffled details, reused ids, unknown keys; CR-093) | BM2.1 decides, BM2.2 implements | none |
| BM0.2 R7 (cell tools destroy parts) | BM2.2 | none |
| New: inspector says "Roof Flat" for a gabled block design (`BuildingInstance.gd:92`, `roof_type_label`) | BM2.2 | none |
| Apply strips an imported building's `authoring` | BM1.2 stops it (CR-090); BM2.2 tests it; BM3.1 keeps it through live edits | none |
| BM0.2 R10 (detached garage; CR-094) | BM3.1, BM3.4, BM3.5 | BM3.1: `BuildingRegistry.gd`, `DemolishBuildingCommand.gd`, `RelocateBuildingCommand.gd` |
| **New: every building change re-bakes the whole district** (section 3) | BM3.1; BM11.2 retests | BM3.1: `features/runtime/` |
| `TerrainProtection.build_mask` cost (section 3); whole-lot mask keeps built lots bare | BM4.1; BM11.3 retests | none |
| `LotGardens.gd`, `GardenKit.gd` (no prompt covers them) | BM4.1, then BM5.1 (entrance paths), then BM8.2 | `systems/zoning/LotGardens.gd`, `scenes/world/GardenKit.gd` |
| Existing foliage shader missing from BM4.2 | BM4.2 | `assets/models/quaternius/nature/` |
| Drawn height, path ribbons (CR-095, CR-096) | BM5.2, BM5.1 | none |
| `CrowdRenderer.gd` (no prompt): walkers ignore path height | BM5.2 | `systems/sim/tier_b/CrowdRenderer.gd` |
| `SidewalkGraph.gd` computes a third height | BM5.1; BM11.5 owns it in Wave 11 | `systems/mobility/SidewalkGraph.gd`, heights only |
| Sky, clouds, world dressing for views and photos | BM10.5 | `scenes/world/WorldDressing.gd`, `sky_clouds.gdshader`, `scenes/Main.gd` |
| New: with the Waterfront border the side edges show a hard black trench (`screenshots/edge_water_corner.jpg`) | BM10.5 | same grant |
| Larger crowds of plants: woodland at eye level draws 50 M triangles | BM4.1, BM11.3 | none |

**Rule for `scenes/`:** any other file there belongs to that wave's C task. `GardenKit.gd` goes with whoever holds `LotGardens.gd`. A path listed here is granted for that wave only.

Unowned, low priority: commits of very large communities up to 3.6 s (BM0.5); a `focus_next` log line after the Access panel rebuilds; a garden tree can hide the house in low builder views.

## 3. Two costs to plan for
- **District bake.** `BuildingRegistry` rebuilds every building on each change, and `RuntimeBakeCache` keeps 32 designs. Up to 32 distinct designs a commit takes about 75 ms. Past that everything is re-baked: 448 ms at 40 buildings, 682 ms at 64, 3.4 s at 300. Opening Build on a standing house pays it too (3.5 s at 300). Wanted: re-bake only the changed building.
- **Protection mask.** 0.23 s in an empty district with just the border road, 2.1 s with 36 streets and 64 buildings. It runs in one frame after any road or building change and on every brush press. Wanted: update only the changed rectangle.

## 4. Old saves
The player's own `autosave.res` (tested as a copy) is refused: code 30, "Lot parcel_1 needs a single enclosing community." It has 10 lots, 14 buildings and no community, which the CR-088 rule forbids. The game leaves the file unchanged. Whether it came from real play or a test run is not known.
**Decision (reversible):** keep refusing and never overwrite it. BM2.1 decides whether to offer a repair. **For the user:** is that district worth recovering?

## 5. For every later gate
- Run gates with `APPDATA` pointed at a scratch folder. The suite otherwise rewrites the player's real `autosave.res` while it runs.
- Do not trust frame times read from the window: this PC locks presentation to 60 Hz after a few hundred frames in every vsync mode. `BM0.1.evidence/probe` draws without presenting.
- Fixtures still to build: decks and porches (Wave 7) and physical paths (Wave 5) for scenes 1, 2 and 4.
