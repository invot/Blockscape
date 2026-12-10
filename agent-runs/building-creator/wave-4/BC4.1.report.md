# BC4.1 — Wire every exterior tool into Studio

Lane B · wave 4 · branch `codex/building-creator` · baseline `1750f08`
Worktree: `D:/projects/Blockscape-creator` (the original checkout was not modified)
No commit, no tag, no push.

## 1. What shipped

Every Wave 3 exterior tool now dispatches through the real Studio session and its
existing history:

- **Six feature tabs in one session.** `StudioFeatureTools.catalog()` publishes
  Structure (the massing tools), Roofs, Openings, Finishes, Exterior Details and
  Site rows; `tab_for_tool()` maps a tool id to its tab. Selecting a tool also
  selects its tab, and neither the story nor the selection changes. Templates
  stays a visible tab with an empty live catalog, exactly as BC6.1 expects.
- **One dispatch surface.** `StudioSession` exposes `tool_owner()`,
  `begin_gesture/update_gesture/end_gesture/cancel_gesture`, `is_gesture_active`,
  `gesture_preview`, `gesture_guides` and `hover_preview/hover_guides`. The view
  no longer reaches into `session.tool` to decide who owns the pointer.
- **Preview, then validate, then write.** Each gesture builds a candidate value,
  validates it through the owning W3 module (`FacadeModule.preview_opening`,
  `FacadeModule.preview_paint`, `RoofPiecePlanner.plan`, `ExteriorDetails.evaluate`,
  `SitePlan.preview`, `MassingPlan.*`), and writes only on release. An invalid
  anchor, outline or opening is a refusal with a reason and no mutation.
- **One undo entry per edit.** A feature bucket has no public writer yet, so a
  write is `ExteriorDraft.capture()` → build a fresh candidate `Snapshot` → mutate
  its value → `history.begin_gesture()` → `draft.restore(candidate)` →
  `history.end_gesture()`. That is the CR-054 path: the existing capture/restore
  history, no second stack. `MassingHistory` stays unused by the dispatcher.
- **Massing edits as single intents.** Curves, split-level pads, access, stack
  link, detach and story height all go through one plan envelope: the plan returns
  the draft intents plus the plan value, both applied inside one gesture.
  `set_story_height` propagates through a linked stack and reverses in one undo.
- **Context and recovery.** `context_rows()` publishes the stack summary, the pad
  count, a detached-opening count with a `recover_anchors` action, roof issues with
  the planner's alternatives as a `set_roof_profile` action, and site issues.
- **CR-053 settings shape** published on every snapshot (`settings`), so BC4.5 can
  build the inspector without another contract.

`BuildingStudio.tscn`, `StudioStructureTool.gd` and `StudioSelection.gd` are
unchanged: the dispatch sits behind the signals and methods that already existed,
so no scene node was needed and the legacy shell protections are untouched
(`can_edit_geometry()` still gates every press, and the feature guard reuses
`geometry_lock_reason()`).

## 2. Files

| path | state | size |
| --- | --- | --- |
| `systems/building_editor/StudioFeatureTools.gd` | new | 1711 lines |
| `systems/building_editor/StudioFeatureTools.gd.uid` | new (engine sidecar) | — |
| `systems/building_editor/BuildingStudio.gd` | modified | +267 / −28 |
| `tests/test_bc41_tools.gd` | new | 384 lines, 6 tests |
| `tests/test_bc41_tools.gd.uid` | new (engine sidecar) | — |
| `agent-runs/building-creator/wave-4/BC4.1.report.md` | new | this file |
| `agent-runs/building-creator/wave-4/BC4.1.done` | new | single line |

No other file was written. `ExteriorDraft.gd`, `ExteriorDraftHistory.gd` and every
W3 module keep their existing ownership.

## 3. Gates (run from the repo root)

| command | result | exit |
| --- | --- | --- |
| `bash scripts/check.sh` | `check: 316 scripts, 0 parse failures` — OK | 0 |
| `bash scripts/test.sh bc41_tools` | `test_bc41_tools.gd 188 assertions, 0 failures` — OK | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 573 assertions, 0 failures` — OK | 0 |
| `bash scripts/test.sh` | `33872 assertions, 2 failures` — FAILED | 1 |

The two failures are outside this lane and outside this grant:

```
FAIL test_building_math.gd: test_hip_and_mansard_build_without_downward_faces :: no hip triangle faces down: got 4, want 0
FAIL test_building_math.gd: test_hip_and_mansard_build_without_downward_faces :: no mansard triangle faces down: got 14, want 0
```

Attribution: the same file passes `403 assertions, 0 failures` on a read-only
export of the accepted baseline (`git archive 1750f08 | tar -x -C /tmp/bc41_base`,
then `bash scripts/test.sh building_math`), and it still passes 403/0 with this
lane's `BuildingStudio.gd` and `StudioFeatureTools.gd` copied onto that export. The current tree sends an *authored*
blueprint through `ExteriorAssembly.append_authoring_roof` instead of
`RoofGenerator.append_roof` in the parallel BC4.2 edit to
`systems/building_editor/BuildingShellBuilder.gd`. That file and
`ExteriorAssembly.gd` are not in this lane's grant, so this lane did not touch
them. **Integrator: re-run `bash scripts/test.sh` after BC4.2 lands.**

Earlier full runs during this session also failed on `test_p61_migration.gd`
(1 assertion) and on parse errors in `ui/building_creator/creator_preview.gd`,
`building_creator_hud.gd` and `tests/test_bc45_catalog.gd` while the BC4.4 and
BC4.5 lanes were mid-write; all of those cleared without a change from this lane.
The last run above is the stable one.

## 4. Visual evidence

- **Windowed boot**: `"$(bash scripts/godot.sh)" --path . --quit-after 240` opened
  the real project on Vulkan 1.4 (Forward+, AMD RX 9060 XT), printed no script or
  scene error, and exited 0.
- **Windowed suite** (same engine, no `--headless`): `-s res://tests/run_tests.gd
  -- studio` ran the real `BuildingStudio.tscn` lifecycle — `388 assertions,
  0 failures`, exit 0; `-- bc41_tools` ran this lane's suite — `188 assertions,
  0 failures`, exit 0.
- No screenshot was taken and I did not visually inspect the Studio UI. The tool
  switching is verified through the session the HUD binds, not by eye. BC4.5 owns
  the visible tab, swatch and inspector rendering.

## 5. Interfaces handed to BC4.2 / BC4.5 / BC6.1

`BuildingStudio.StudioSession`, additive to BC2.1:

```gdscript
func tool_owner() -> StringName                 # &"feature" | &"structure"
func select_tool(tool_id: StringName) -> bool   # either catalog, also selects its tab
func has_feature(tool_id) ...                   # via StudioFeatureTools.owns(tool_id)
func begin_gesture(point: Vector2, pick: Dictionary) -> bool
func update_gesture(point: Vector2) -> bool
func end_gesture(point: Variant = null) -> bool
func cancel_gesture() -> bool
func is_gesture_active() -> bool
func gesture_preview() -> Dictionary
func gesture_guides() -> Array[Dictionary]
func hover_preview(point: Vector2) -> Dictionary
func hover_guides() -> Array[Dictionary]
func feature_context_rows() -> Array[Dictionary]
func feature_catalog() -> Dictionary
func get_settings() -> Dictionary
```

`get_editor_snapshot()` keeps every BC2.1 key and adds:

| key | value |
| --- | --- |
| `feature_catalog` | `{tab: [row, …]}` for the six feature tabs and `templates` → `[]` |
| `feature_context` | `[{label, value, tone, action?, payload?}, …]` |
| `feature_controls` | `{control_id: value}` for the active tool |
| `feature_issues` | blocking/advisory rows from massing, facade, roof and site |
| `settings` | the CR-053 shape (below) |
| `massing` | `{stacks, levels, platforms, access, quantities, massing_cents}` |
| `tool_owner` | `&"feature"` or `&"structure"` |

`stories[*]` keeps its BC2.1 keys and adds `stack_id`, `stack_size`; `linked` is
now the real stack answer instead of a constant `false`.

**CR-053 settings shape** (`snapshot["settings"]`):

```
roof, roof_type, facade, wall_thickness, lot_id, use_tag, snap_step, level_step,
units ("m"), money_unit ("cents"), tabs [7], facades [{id,label}],
roof_profiles [{id,label}], lots [{id,label}], snap_steps [3],
controls {control_id: value}, feature_catalog {tab: [row]}
```

`request_editor_action` accepts two new actions and extends one:

- `{"action": &"select_tab", "tab_id": …}` — validated against `ExteriorDraft.TAB_IDS`.
- `{"action": &"feature_action", "op": <OP_*>, …}` — one named edit, one undo entry.
  `OP_ACTIONS = [link_stack, detach_story, set_story_height, set_level_offset,
  remove_platform, recover_anchors, set_roof_profile, remove_roof, remove_site_item]`.
- `{"action": &"set_property", "property": <control_id>, "value": …}` — routed to the
  active tool's control when the tool publishes that id, and kept out of the draft.

**BC4.2 input.** `value()` now publishes one feature dictionary for the assembly:
story buckets stay authoritative, and `features.details` (every story's rows) plus
`features.massing` (`MassingPlan.to_feature(plan())`) are rebuilt on each call. The
assembly signature is unchanged. `features.massing` is also what makes the plan
survive save and reopen, because the draft already stores `features` at draft level.

**BC6.1.** `catalog()[&"templates"]` is present and empty, `settings.tabs` includes
`templates`, and the BC2.1 save, save-and-place and discard paths are untouched;
`test_bc21_studio.gd` passes 388/0.

## 6. Contract requests (skills/01 §11)

CR-054 was consumed as directed: atomic feature edits use the existing
capture/restore history path. No new exception is required for this task.

One proposal is repeated from BC3.2 §6.1 because it is the only reason this lane
copies a whole draft per edit:

- **Proposal**: `func set_story_feature(story_id: StringName, bucket: StringName, rows: Array[Dictionary]) -> bool`
  and `func set_draft_feature(bucket: StringName, value: Variant) -> bool` on `ExteriorDraft`.
- **Callers**: `StudioFeatureTools._write()`, `_apply_massing()`, `_store_plan()`.
- **Proposed signature**: mutates one bucket inside the draft's own change signal,
  returns false for an unknown bucket or story.
- **Fallback (in use)**: `capture()` → mutate a fresh `Snapshot` → `restore()` inside
  one gesture. Correct today; costs one whole-draft deep copy per edit.
- **Blocker**: `ExteriorDraft.gd` is outside every Wave 4 write grant.

Documentation gap: `agent-runs/building-creator/wave-3/CREATOR-INTEGRATION.report.md`
does not exist in this checkout and `docs/CONTRACT-REQUESTS.md` ends at CR-049, so
CR-051/CR-053/CR-054 were implemented from the names in DESIGN.md and the serial
handoff (`get_editor_snapshot`, `request_editor_action`, `editor_state_changed`,
the settings shape, capture/restore). This lane did not edit `docs/`.

## 7. Remaining work

- `scripts/test.sh` is red on the BC4.2 authoring-roof path (see §3). Re-run after
  that lane lands; nothing in this lane needs to change.
- BC4.5 renders the tabs, swatches and controls from `feature_catalog`,
  `feature_controls`, `settings` and `feature_context`. The data is published; the
  widgets are not built here.
- BC4.2 resolves feature meshes and the quote. This lane publishes the values and
  the massing cents, not the meshes.
- The anchor recovery pass is implemented (`recover_anchors`) and exercised on its
  refusal path in this suite; a detached-opening fixture belongs with the facade
  suite because `FacadeModule.reattach_openings` owns the outcome rows.
- Split-level access placement needs a pad edge under the pointer; the HUD has no
  pad list yet (BC4.5), so `set_level_offset`/`remove_platform` are reachable only
  through `feature_action` for now.

## 8. Acceptance

| requirement | evidence |
| --- | --- |
| Switch across all six tabs in one session | `test_six_feature_tabs_switch_without_losing_story_or_selection` — every tab, story id and selection id checked |
| One model change from each | `test_one_model_change_from_each_tab_records_one_undo_entry` — curve, roof, opening, paint, detail, site item, each one undo entry |
| Reject an invalid anchor or opening cleanly | `test_an_invalid_anchor_and_an_oversized_opening_are_refused_cleanly` — no mutation, no undo entry, reason kept |
| Reverse a floor-stack edit once | `test_a_floor_stack_edit_reverses_in_one_undo` — link, propagate, undo restores every height, link undoes, pad adds and undoes |
| Surface alternatives in context | `test_a_refused_roof_profile_offers_alternatives_in_context` — planner refusal, `roof_context_row`, anchor-recovery refusal |
| Templates visible until BC6.1 | same tab test: tab selects, `[]` rows, BC2.1 catalog still 5 structure rows and 0 roofs rows |
| Tool-to-mesh smoke | windowed boot plus the windowed BC2.1 lifecycle suite (real scene, real assembly path) |
