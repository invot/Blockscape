# BC2.1 — Building Creator: drag, resize and build exterior stories (lane B)

**Verdict: PASS.** The Studio tile and the edit-shell entry now open one real session: a draft,
its history, the structure tool, the projected `BuildingBlueprint`, the running estimate and the
BC1.4 creator HUD bound to it. Every headless gate exits 0 on this checkout, and the windowed
acceptance (real `Main`, real Studio, save → Save & Place → three placements → undo) passes 43/43
in two window sizes.

## 1. What shipped

- **One entry, two sources.** `BuildingRoot.edit_shell(instance)` still calls
  `open_studio(instance.blueprint)` for a placed shell and `open_studio(null)` from the Studio
  tile. `null` now starts a blank one-story draft; a blueprint seeds the draft from its authoring
  data or, for a pre-BC2.1 shell, from its floors as editable blocks (`ExteriorAssembly.snapshot_from_blueprint`).
  `BuildingRoot.gd` needed no edit: the routing was already correct.
- **Session.** `BuildingStudio.StudioSession` (inner `RefCounted`) owns the detached
  `ExteriorDraft` (BC1.2), `ExteriorDraftHistory`, `StudioStructureTool` (BC1.3), the projected
  blueprint, the issue list and the estimate. `BuildingStudio` drives it and publishes the frozen
  HUD seam. Tests drive the same object the HUD binds, so the suite is the real path minus the camera.
- **Blocks.** The default tool is Block. Left drag draws a rectangle on the active story plane;
  `StudioSelection` gives move-by-centre and four edge/corner resize handles; a drag is one
  `begin_gesture` → one intent → `end_gesture`, so one undo entry. Degenerate drags are refused,
  cancel records nothing. The preview mesh exists only during the gesture.
- **Standalone runs.** Wall, half wall and fence draw as free runs, favouring orthographic and 45°
  directions within 10°, with guides during the drag. Full walls that lie on the compiled envelope
  become `FloorData` walls; coincident walls are attributed to the envelope but never double the
  wall count.
- **Authoring data, not massing, for open runs.** Half walls and fences are stored as typed
  `components` in `BuildingBlueprint.authoring` and rendered in the Story mesh, but they never
  close an exterior and never enter `FloorData`. A closed-envelope story with a fence therefore
  still saves.
- **Stories.** Story rows with elevation, add floor (new empty story, default 3.0 m), duplicate
  above, remove, and a 20-story cap that refuses the 21st. Selection, isolation and cutaway follow
  the active story; other stories dim.
- **Lots.** Seven presets in `ExteriorAssembly` (feet labels, metric geometry, default
  `lot_60x100`). The grid and camera framing follow the preset.
- **Persistence.** `BuildingBlueprint.SAVE_VERSION` is 2. Version 1 files still load (no
  `authoring` key → empty). Authoring is validated on `validate()`, on `from_dict()` and after
  JSON. Story, block and component ids survive save → load; a rebuild carries openings onto walls
  that did not move (`ExteriorAssembly.carry_openings`).
- **Handoff.** Save to Library writes the versioned `.tres` and keeps the Studio open; Save &
  Place emits `place_requested`, closes the Studio and the existing `PlaceBuildingTool` takes the
  saved shell. Close restores the clock speed and the district HUD.
- **Incomplete shells.** A story with no closed envelope stays in the model, is listed as a
  blocking `incomplete_story` issue with a readable reason, and `save_to_library` /
  `save_and_place` refuse with that reason in a toast instead of a silent failure.
- **Chrome.** When the creator HUD host binds the session, the Studio hides its title, hint, cost
  readout and its own Save/Save & Place/Close buttons so the BC1.4 shell is the single chrome. The
  Studio keeps one docked settings card (left, below the top bar) for the controls the HUD has no
  surface for yet (see §5). With no host, the card and its buttons are the complete fallback.

## 2. Files

**Created (write grant):**

| Path | Purpose |
|---|---|
| `systems/building_editor/ExteriorAssembly.gd` (+`.uid`) | Lots, draft↔blueprint projection, authoring encode/decode, opening carry-over, Story/legacy mesh builders, issue ordering |
| `systems/building_editor/StudioSelection.gd` (+`.uid`) | Pick priority, handle points, hit tests, proportional resize, selection description |
| `systems/building_editor/StudioStructureTool.gd` (+`.uid`) | Tool ids, snap steps, drag state machine, 0/45/90 lock, guides, one-intent commit |
| `tests/test_bc21_studio.gd` (+`.uid`) | 12 test methods, 207 assertions |

**Edited:**

| Path | Change |
|---|---|
| `systems/building_editor/BuildingStudio.gd` | Rewritten around `StudioSession`; view routing via `StudioViewInput`; per-story model; HUD bind/unbind; lot/story/snap/thickness/roof/facade/cutaway/isolate card; clock and HUD restore; `_gui_input` orbit path kept for BC1.3 |
| `systems/building_editor/BuildingStudio.tscn` | Added `View` input surface, `PreviewRoot`, unique `StudioViewport`; settings card docked top-left |
| `data/BuildingBlueprint.gd` | `SAVE_VERSION 2`, `AUTHORING_VERSION 1`, `MAX_AUTHORING_STORIES`, `authoring` dictionary, `has_authoring()`, validation, `to_dict`/`from_dict` |

Not edited, deliberately: `systems/building_editor/BuildingRoot.gd`, `ExteriorDraft.gd`,
`ExteriorDraftHistory.gd`, `data/FloorData.gd`, `data/WallSegment.gd`, `project.godot`, `core/`,
`ui/**`, `docs/CONTRACT-REQUESTS.md`. No git operations were run.

## 3. Interfaces (frozen seams, as implemented)

```gdscript
# systems/building_editor/ExteriorAssembly.gd
static func assemble(draft: Dictionary, selection: Dictionary = {}) -> Dictionary
#   keys: blueprint, authoring, stories, issues, blocking, can_save, estimated_cents,
#         lot_id, selection

# systems/building_editor/BuildingStudio.StudioSession
func get_editor_snapshot() -> Dictionary
func request_editor_action(action: StringName, payload: Dictionary) -> bool
signal editor_state_changed
# snapshot keys published to the HUD: session_mode, tab_id, tool_id, story_id, stories,
# selection, catalog, issues, estimated_cents, can_undo, can_redo, dirty, apply_quote, can_apply
```

`Estimated_cents` is integer cents everywhere (`EconomyManager.format_cents` for display only).
The HUD registers as `&"building_creator_hud"` and binds this session; no UI file changed.

## 4. Commands and real results

| Command | Observed |
|---|---|
| `bash scripts/check.sh` | `check: 261 scripts, 0 parse failures` — exit 0 |
| `bash scripts/test.sh bc21_studio` | `test_bc21_studio.gd 207 assertions, 0 failures` — exit 0 |
| `bash scripts/test.sh` | `tests: 29835 assertions, 0 failures` — exit 0 (incl. `test_building_math.gd 388`, `test_bc11_shape` 244, `test_bc12_draft` 358, `test_bc13_camera` 268, `test_bc14_hud` 371, `test_bc15_policy` 237) |
| `bash scripts/test.sh architecture` | `test_architecture.gd 484 assertions, 0 failures` — exit 0 |
| `bash tests/acceptance/studio_placement_acceptance.sh` | `43 checks, 0 failures` — exit 0 (windowed, 1600 × 900) |
| `scripts/godot.sh --path . --resolution 1366x768 res://tests/acceptance/studio_placement_acceptance.tscn` | `43 checks, 0 failures` — exit 0 (laptop layout) |

Test methods in `test_bc21_studio.gd`: blank start and the default Block tool; two blocks plus a
wall close one story (48 m², one component, four walls, wall attributed and not doubled); a block
moves and resizes through the handles with one undo entry each and undo restores the size; a
cancelled and a degenerate drag record nothing; fence and half wall are kept as authoring data,
never close the story, keep it visible and blocking until a block closes it; duplication reaches
20 and refuses 21, add floor is empty, remove works; save → reopen preserves story, block, fence
and half-wall ids and a reopened shell is clean; stock and legacy blueprints open at their exact
price, legacy openings survive one rebuild; authoring survives `to_dict`, JSON and a v1 file
without the key; seven lot presets with metric geometry, snapped points, axis lock, 45° lock and
guides; selection description rows; opening and closing the real scene pauses and restores the
clock and the district HUD and the model shows one story.

## 5. Visual evidence

Windowed, real `Main` and the real Studio entry, captured by the existing acceptance driver:

- `shots/bc21/desktop_studio.png` (1600 × 900): shell rendered, top bar with `Studio`, `Block`,
  `ESTIMATED $104,138`, undo/redo/close; catalog tabs and five structure tools; right context
  panel with selection, issues and `Story 1 · 3.20 m` / `Story 2 · 3.00 m`; the Studio settings
  card at top-left, one 32 px row per setting (lot, story navigation, storey height,
  add/duplicate/delete, snap, thickness, roof, facade, cutaway, isolate), no overlap.
- `shots/bc21/desktop_places.png`, `shots/bc21/desktop_undo.png`: three placed shells and the undo.
- `shots/bc21/laptop_studio.png` (1366 × 768): the same card, roof, facade, cutaway and isolate
  included; the card content measures 301 px in a 330 px card, so nothing scrolls.

- `shots/bc21/pointer_studio.png` (1600 × 900), written by
  `bash tests/acceptance/studio_pointer_acceptance.sh` (41 checks, exit 0). It injects real
  `Input.parse_input_event()` mouse events, so every stroke goes through `View.gui_input` →
  `StudioViewInput` → story-plane hit → `StudioSelection.pick` → `StudioStructureTool`, the path a
  player uses. Two drags draw two 6 × 4 m blocks that close on x = 6, a wall drag draws a standalone
  wall at x = −6, a centre drag moves block 1 by (0, +1), an east-edge drag resizes it to x = 8,
  then a fence and a half wall are drawn. The shot shows the standalone wall, both blocks, the fence
  and the half wall, the `Half wall` tool state and the $46,492 estimate. The driver also asserts the
  router captured the tool on every press and that the two blocks compile to a closed story.

Not verified in the window: middle-drag orbit, right-drag pan, the wheel zoom and the F/T/O view
keys were not driven, and tool selection in this run goes through the session intent rather than a
click on a catalog tile. The pointer run frames the camera with `frame_rect()` before its shot; the
geometry comes from the mouse only.

## 6. Proposed contract request (recorded here; the integrator writes the file)

**CR proposal — HUD settings surface for Studio structure controls.**

- Concrete callers: the BC1.4 context panel (`ui/building_creator/building_creator_hud.gd`) has
  CONTEXT, ISSUES, STORIES and the action buttons, but no surface for issue labels, or for snap,
  wall thickness, roof, facade, cutaway, isolate or story operations. BC2.1 therefore keeps a
  Studio-side card; BC4.5 wants those controls in the HUD.
- Proposed signature (snapshot only, no new signal): a `settings` array on the HUD snapshot —
  `{id: StringName, label: String, value: Variant, options: Array, control: StringName}` — and the
  existing intent `set_property` with payload `{property: StringName, value: Variant}`.
- Fallback (shipped): the Studio's docked card, hidden whenever a host binds.
- Blocker: none for BC2.1. Without it, two chrome owners stay, and BC4.5 must not duplicate the card.

## 7. Known gaps / remaining work

- Fences and half walls are preview + authoring only: they create no `FloorData` wall because the
  shell builder has no such pieces yet. Their data round-trips and they are priced (see below).
- No opening/door/window authoring in the Studio yet (BC3); openings on reopened shells are carried
  through rebuilds and can be selected only as part of their wall.
- The HUD does not yet render the settings card (§6); the Studio card is the only surface for
  snap, thickness, roof, facade, cutaway, isolate and the story operations.
- `StudioCamera.gd`, `ui/**` and other lane files show as modified in the shared checkout from
  earlier lanes; BC2.1 did not touch them.
- Money stays integer cents; the estimate is `calculate_base_cost()`, which now adds the open runs
  (standalone walls off the envelope, half walls, fences) at `WALL_PER_M2` and the facade
  multiplier, rounded to 100 per group. `ExteriorAssembly.assemble()` publishes one line per priced
  group (`open_walls`, `half_walls`, `fences`) and the lines sum to `total_cents`.
