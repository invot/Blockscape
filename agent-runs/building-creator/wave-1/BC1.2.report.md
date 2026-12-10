# BC1.2 — Draft state and undo/redo: report

Lane: B · draft history · wave 1
Task: `docs/building-creator/prompts/BC1.2.prompt.txt`
Status: **PASS** (headless gates). Draft visual check is NOT RUN; see "Visual check".

## Files created (all inside the write grant)

| File | What it owns |
|---|---|
| `systems/building_editor/ExteriorDraft.gd` | session-local document: title, 1–20 stories, per-story blocks and standalone components, reserved feature buckets, selection/tab/tool, typed `capture()`/`restore()` |
| `systems/building_editor/ExteriorDraftHistory.gd` | gesture transactions, undo/redo (max 100), redo truncation, cached dirty baseline, the DESIGN.md HUD snapshot and intent entry point |
| `tests/test_bc12_draft.gd` | lane-B gates: 27 test methods, 358 assertions |
| `systems/building_editor/ExteriorDraft.gd.uid`, `systems/building_editor/ExteriorDraftHistory.gd.uid`, `tests/test_bc12_draft.gd.uid` | engine-generated UID sidecars for the three new scripts (grant includes them) |

Files edited: **none**. No file outside the grant was written. No git operation changed the checkout.

## Commands run (repo root; headless gates re-measured after the BC1.2.fix pass)

The suite total moves with every sibling lane, so it is a timestamp, not a constant.

| Command | Result | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 257 scripts, 0 parse failures` · `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh bc12_draft` | `test_bc12_draft.gd 358 assertions, 0 failures` · `tests: 358 assertions, 0 failures` · `test.sh: OK` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 478 assertions, 0 failures` · `test.sh: OK` | 0 |
| `bash scripts/test.sh` | `tests: 29549 assertions, 0 failures` · `test.sh: OK` (40 files; includes `test_architecture.gd` 478, `test_bc11_shape.gd` 242, `test_bc12_draft.gd` 358, `test_bc13_camera.gd` 258, `test_bc14_hud.gd` 353, `test_bc15_policy.gd` 194) | 0 |
| windowed boot smoke (task run, below) | 30 frames, 1600×900, recorded in 00:00:11 | 0 |

The task-time numbers (312 assertions, suite 29,362) were true when measured and are stale now:
the fix pass added six tests. The first full-suite run of the fix pass had one failure in a
sibling lane (`test_bc13_camera.gd: test_an_auto_detected_modal_ends_a_live_stroke`); the
immediate re-run on the settled tree was green. No sibling failure remains.

## Acceptance checks

| Acceptance | Test that proves it |
|---|---|
| one drag records once | `test_one_drag_records_once` — 6 intent steps inside one gesture give `entries_before + 1`; undo restores the first rect, redo the last; nested gesture refused |
| canceled work records zero | `test_canceled_gesture_records_zero` — valid edit inside the gesture, `cancel_gesture()`, document and baseline restored, 0 entries, no redo branch |
| invalid work records zero | `test_invalid_intents_change_nothing` — 13 malformed actions/payloads, 0 entries, 0 document changes, not dirty |
| undo then edit clears redo | `test_undo_then_edit_truncates_redo` — redo count 1 after undo, 0 after the next edit |
| title save resets dirty, keeps undo | `test_title_save_resets_dirty_and_keeps_undo` — `mark_saved()` clears dirty, keeps the entry and undo; undo past the saved state is dirty again; redo compares clean |
| story and object IDs survive | `test_story_ids_survive_reordering`, `test_duplicate_story_above_and_below`, `test_undo_redo_keeps_object_ids`, `test_undo_restores_a_removed_story_with_its_objects` |
| 20/21 story boundary | `test_twenty_story_limit_and_last_story` — 20 allowed, `add_story` and `duplicate_story` refused at 20, the intent refused with 0 entries, removals down to 1, last removal refused, ids never reused |
| snapshots protect value data and Resources | `test_snapshot_is_value_data_only` (recursive `is Object` walk finds no Resource/Node), `test_restore_refuses_corrupt_snapshots`, `test_deep_copy_components_and_history_snapshots` |
| restore cannot mint a used id | `test_restore_advances_id_counters` — after `Ids.reset()` and restore, new story and block ids never collide with restored ones |
| reserved buckets survive restore | `test_restore_normalizes_reserved_buckets` — an older snapshot without bucket keys gets the reserved shape back |
| DESIGN.md `undo`/`redo` intents | `test_undo_and_redo_are_hud_intents` — `request_editor_action(&"undo")` / `(&"redo")` drive the history |

Extra gates: `test_initial_story_and_hud_snapshot` (initial story, default 2.8 m, every DESIGN.md snapshot field, reserved buckets), `test_selection_is_session_state` (tab/tool/story/object intents record nothing and never dirty), `test_tool_switch_cancels_pending_gesture` (DESIGN.md "cancel any active gesture before switching tools"), `test_unbind_clears_a_pending_gesture`, `test_story_height_clamp_and_wall_follow` (2–8 m clamp; a full wall follows its story, half wall and fence keep their heights).

No test compiles a footprint, opens a `.tres`, touches `CommandStack`, `BuildingBlueprint` or a scene. Every fixture is built in the test from value data.

## Fix pass (BC1.2.fix, 2026-12-09)

Six review findings were fixed in place. Every code fix has a regression test that fails on the
pre-fix code; the cap finding adds the missing test for behaviour that already worked. Temporarily
reverting the code fixes makes exactly those tests fail and `scripts/test.sh bc12_draft` exit 1;
the restored tree passes. Full detail in `agent-runs/building-creator/wave-1/BC1.2.fix.report.md`.

| Finding | Fix | Regression test |
|---|---|---|
| A duplicated story shared the ids inside its feature buckets | `duplicate_story()` deep-copies the buckets and re-mints every id field with the same prefix; a restore observes the restored feature ids so the counters cannot reuse them | `test_duplicate_story_remints_feature_ids` |
| `unbind()` cleared dirty without emitting `dirty_changed` | `unbind()` uses `_set_dirty(false)`, so the reset is announced | `test_unbind_emits_dirty_changed` |
| `cancel_gesture()` returned the restore result, not "a gesture was open" | returns true when a gesture was open; a refused restore warns and re-syncs dirty | `test_cancel_gesture_reports_an_open_gesture` |
| The 256-object caps had no test | block and component caps asserted directly, through an intent and through snapshot validation | `test_object_caps_refuse_the_257th` |
| `restore()` stored an untrimmed title | `restore()` stores `snapshot.title.strip_edges()` | `test_restore_trims_the_title` |
| A direct `add_story()` with an unknown anchor appended silently | returns `&""` for a non-empty unknown anchor, the same as the intent | `test_add_story_refuses_an_unknown_anchor` |

Not changed here, owned by BC2.1: direct draft edits should go through a gesture or the history
(one full capture per direct edit), and `selection` should gain `label`/`rows` once
`ExteriorAssembly` can describe an object.

## Measured cost (one temporary headless probe, now deleted)

Fixture: the legal maximum, 20 stories × 256 blocks = 5,120 blocks; 60 intent steps inside one gesture; RX 9060 XT machine, Godot 4.8-beta3.

| Measure | Result |
|---|---|
| one drag step (`apply_intent` inside a gesture, no capture) | **3 µs** |
| `end_gesture()` (one capture + fingerprint + entry) | **15.5 ms** |
| `get_editor_snapshot()` | **3.7 ms** |

The audit that preceded this pass measured 83.7 ms per drag step on the same fixture. The drag loop now captures once at the start and once at the end of the gesture, not per step. `15.5 ms` at the absolute maximum is one dropped frame when the pointer is released; a typical draft is far smaller. These are single-run numbers, not a budget guarantee.

## Interface handoffs

### `ExteriorDraft` (document model, lane B)

- IDs: `StringName` from `core/ids.gd` (`story_*`, `block_*`, `comp_*`). Never rebuilt from geometry; deep-copied through snapshots; `restore()` bumps the global counters past every restored id with `Ids.observe()`.
- Stories: `get_story_ids() -> Array[StringName]`, `get_story(story_id) -> Dictionary`, `get_stories() -> Array[Dictionary]`, `get_story_count()`, `get_story_index()`, `get_active_story_id()`, `get_story_elevation(story_id)`, `get_height_total()`, `add_story(above) -> StringName` (`&""` for an unknown non-empty anchor), `duplicate_story(story_id, above) -> StringName` (fresh ids for the story and every object, including ids inside the feature buckets), `remove_story(story_id) -> bool`, `move_story(story_id, index) -> bool`, `set_story_height(story_id, height) -> bool`.
- Each row of the `stories` array in `get_editor_snapshot()` keys the story id as `story_id` (not `id`). `selection` is identity only: `{kind, id, story_id}`; it has no `label` or `rows` until BC2.1 publishes referenced object data.
- Blocks: `add_block(story_id, rect: Rect2) -> StringName`, `set_block_rect(story_id, block_id, rect) -> bool`, `remove_block(...)`, `get_blocks(story_id) -> Array[Dictionary]`, `get_block(...)`.
- Standalone components: `add_component(story_id, kind, a, b) -> StringName` with `kind` in `&"wall"`, `&"half_wall"`, `&"fence"`; `set_component_endpoints(...)`, `remove_component(...)`, `get_components(...)`, `get_component(...)`. Height stays in 0.2–8.0 m, thickness in 0.02–1.0 m.
- Reserved buckets (DESIGN.md): per story `roofs`, `openings`, `finishes`, `details`; draft `site`. `get_story_features(story_id)`, `get_draft_features()`. Empty in this wave; `restore()` keeps existing buckets and adds any missing reserved one.
- Session state: `get_selection()`, `select_object(kind, id, story_id = &"")`, `clear_selection()`, `select_story()`, `get_tab_id()/select_tab()`, `get_tool_id()/select_tool()`, `get_session_mode()/set_session_mode()`. Never captured, never undone, never dirty.
- Boundary: `capture() -> ExteriorDraft.Snapshot`, `restore(snapshot) -> bool`. `Snapshot` is a typed class with `title: String`, `stories: Array[Dictionary]`, `features: Dictionary`; contents are value types only. It carries one sealed fingerprint for cheap equality. `restore()` validates the whole snapshot and refuses it whole, deep-copies in, observes ids and normalises buckets. `Snapshot.copy()`, `Snapshot.matches(other)`, `Snapshot.fingerprint()`.
- `get_editor_snapshot() -> Dictionary` returns the DESIGN.md fields `session_mode`, `tab_id`, `tool_id`, `story_id`, `stories`, `selection`, `catalog`, `issues`, `estimated_cents`, `apply_quote`, `can_apply`, plus additive `title`, `story_count`. It deliberately has **no** `can_undo`, `can_redo` or `dirty`: a draft cannot know history. The history view adds them.
- Signals: `document_changed()`, `selection_changed(selection: Dictionary)`, `session_state_changed()`.

### `ExteriorDraftHistory` (session editor model, lane B)

- `apply_intent(action: StringName, payload: Dictionary = {}) -> bool` and the DESIGN.md alias `request_editor_action(action, payload) -> bool`. False is a clean refusal with no change and no entry. `undo`/`redo` are accepted there and drive the history.
- `begin_gesture(label) -> bool`, `end_gesture() -> bool` (true when one entry was recorded), `cancel_gesture() -> bool`, `is_gesture_open()`, `get_gesture_label()`. Undo/redo and `mark_saved()` are refused while a gesture is open.
- `undo()/redo()/can_undo()/can_redo()/get_undo_count()/get_redo_count()`, `mark_saved() -> bool`, `is_dirty() -> bool` (cached; no capture), `get_editor_snapshot()`.
- `bind(draft)`, `unbind()` (drops a live gesture and the stacks), `get_draft()`.
- Signals: `editor_state_changed()`, `history_changed(can_undo, can_redo)`, `dirty_changed(dirty)`, `gesture_changed(is_open)`. BC2.1 can forward `editor_state_changed` as the session signal DESIGN.md names.
- Intent table (all payloads are Dictionaries of value types):

| Action | Payload |
|---|---|
| `undo`, `redo` | `{}` (routed to the history) |
| `select_tab` | `{tab_id: StringName}` (one of seven tab ids) |
| `select_tool` | `{tool_id: StringName}` (any non-empty id; catalog owns the list) |
| `select_story` | `{story_id: StringName}` |
| `select_object` | `{kind: &"story"/&"block"/&"component", id: StringName, story_id?: StringName}` |
| `set_property` | `{property: &"title", value: String}` or `{property: &"story_height", value: float, story_id?}` or `{property: &"block_rect", value: Rect2, story_id?, object_id}` or `{property: &"component_endpoints", value: {a: Vector2, b: Vector2}, story_id?, object_id}` |
| `add_story` | `{above?: StringName}` (unknown non-empty anchor refuses) |
| `duplicate_story` | `{story_id?: StringName, above?: bool}` (default above = true) |
| `remove_story` | `{story_id?: StringName}` |
| `move_story` | `{story_id?: StringName, index: int}` (missing/negative index refuses) |
| `add_block` | `{story_id?: StringName, rect: Rect2}` |
| `remove_block` | `{story_id?: StringName, object_id: StringName}` |
| `add_component` | `{story_id?: StringName, kind: StringName, a: Vector2, b: Vector2}` |
| `remove_component` | `{story_id?: StringName, object_id: StringName}` |

- Omitted `story_id` means the active story. A tab or tool switch cancels an open gesture first (DESIGN.md), then applies. Undo/redo during a gesture is ignored.
- Later-wave intents (`save_template`, `save_and_place`, `apply_lot`, `request_close`, `acknowledge_advisories`, `open_template`, `select_variant`, `select_colorway`, `duplicate_variant`, `set_opening_layout`) are not handled here; they return false so the host can own them.

### Seams other tasks can rely on

- **BC1.4 (HUD):** call `ExteriorDraftHistory.get_editor_snapshot()` and `request_editor_action()`; listen to `editor_state_changed`. The host's `bind_session()` duck-typing check is satisfied. Recommended: rebuild on `editor_state_changed`, not on every pointer motion, because the snapshot is O(document) (3.7 ms at the legal maximum).
- **BC1.3 (camera/gesture):** `begin_gesture` on pointer-down, intents during motion, `end_gesture` on release, `cancel_gesture` on Escape. One drag = one entry.
- **BC2.1 (Studio integration):** the session owns one `ExteriorDraft` and one `ExteriorDraftHistory`; `ExteriorDraft` is the document, the history is its editor. `capture()/restore()` is the only state boundary. Do not copy block/component dictionaries into Resources by reference: read them through the getters.
- **BC1.1:** independent, as required. This task never calls `ExteriorShapeKernel` and never computes loops.
- **BC1.5:** reads only the snapshot; no policy, no issues.

## Visual check

- **Windowed boot smoke: PASS (final tree).** Command: `"$(bash scripts/godot.sh)" --path . --write-movie shots/bc12/frame.png --quit-after 30`. Output: `Movie Maker mode enabled, recording movie in 1600×900 @ 60 FPS`, `30 frames ... recorded in 00:00:11`, exit 0. The district, terrain and current HUD render in the recorded frames with the new scripts registered in the class cache. The run printed `4 ObjectDB instances were leaked at exit` and `2 resources still in use at exit`; both come from the existing scene at shutdown, not from this lane (the draft holds only RefCounted value data, and the scoped suite frees what it creates).
- **Draft visual: NOT RUN.** Reason: BC1.2 produces a headless data model with no scene, node or HUD binding yet. There is nothing to see until BC2.1 wires the draft into Studio. Exact check for the integrator, at the wave gate: open the game, press **Build → Build Shell** (`edit_shell`), confirm the stock shell opens and the camera orbits, then (once BC2.1 lands) drag one block once and press Ctrl+Z once. Expected: one drag = one undo step; Escape during the drag restores the start. `shots/` is gitignored, so the capture does not enter the wave commit.

## Contract requests

**None.** No frozen signature was changed, no shared file was edited, no new `data/` Resource or `ServiceLocator` key was introduced, and no autoload changed. The nine new intent actions are additive to the DESIGN.md HUD intent list (the prompt requires story add/duplicate/remove and object edits; DESIGN.md's "Core HUD intents" list only names the navigation and commit actions). They need no contract version bump; BC1.4 only needs the table above. The proposed `&"building_creator_hud"` key remains BC1.4's request, not this task's.

## Lane discipline

`git status --porcelain` (read-only) shows my only untracked files are the three granted paths and the two `.uid` sidecars. Also present, and not mine: `systems/building_editor/StudioCamera.gd` (modified by BC1.3), `systems/building_editor/ExteriorShapeKernel.gd`, `systems/building_editor/StudioViewInput.gd`, `systems/zoning/BuildingLotPolicy.gd`, `tests/test_bc11_shape.gd`, `tests/test_bc13_camera.gd`, `tests/test_bc14_hud.gd`, `tests/test_bc15_policy.gd`, `ui/building_creator/**`, and the user's in-progress `ui/chrome/**`, `ui/theme/tokens.gd`, `ui/vitals/**`, `ui/minimap/**`, `ui/flyout/flyout_content.gd`, `tests/test_hud_chrome.gd`. I did not edit or revert any of them.

## Known gaps and remaining work

1. **No persistence.** `capture()/restore()` is in-memory only; there is no `save_state()/load_state()` and no `.tres` path. The prompt defers blueprint serialisation; BC4.3/BC5.1 own saves. A loaded draft must rebuild through the same intent/capture boundary.
2. **No geometry or policy.** Blocks are plan rectangles and components are straight runs; no union, loop, courtyard or warning evaluation. BC1.1 compiles shapes; BC1.5 evaluates fit.
3. **Height domain mismatch to watch at BC2.1.** The creator draft allows 2.0–8.0 m per story (DESIGN.md: default 2.8, up to 8). `data/FloorData.gd` allows 2.6–6.0 m. The projection into `BuildingBlueprint` must clamp or map deliberately and must not revive a legacy invalid height through this draft. This is the one real integration risk.
4. **Reserved buckets are empty.** Roofs, openings, finishes, details and site hold arrays only; BC3.x fills them. Linked/detached stories, split levels and multi-story edits are not modelled yet.
5. **One selection, no multi-select.** Selection is `{kind, id, story_id}`. Undo/redo restores the document only; a stale selection is cleared, never restored.
6. **Story labels are derived** (`Story N` from order) and not editable; the draft has one title.
7. **`catalog` is always `[]`** and `estimated_cents` is always `0` in this wave; the HUD must render placeholders.
8. **`mark_saved()` waits for pointer release** (refused while a gesture is open). The host should call it after `end_gesture()`.
9. **Not wired into any scene or service.** No `BuildingRoot`, `BuildingStudio`, `ToolService` or HUD uses it yet; BC2.1 does the integration. No windowed draft evidence is possible before that.
10. **Snapshot history is memory-heavy at the maximum.** Each of up to 100 entries stores a before and after deep copy. A full 5,120-block draft is a pathological case; if BC2.1 needs it, share one snapshot between an entry's `after` and the next entry's `before`, or keep a delta log.
11. **`end_gesture()` costs 15.5 ms at the legal maximum** (one capture plus fingerprint). That is one frame at pointer release on the measured machine; typical drafts are far smaller. A delta log would remove it.
12. **`get_editor_snapshot()` is O(document)** (3.7 ms at the maximum). The HUD should rebuild on commit or on `editor_state_changed` at pointer release, not on every motion. A revision counter on the draft is the obvious next step if it becomes hot.
13. **Undo depth 100 is enforced but not separately tested at depth.** The truncation test covers the redo branch and normal-depth undo/redo.
