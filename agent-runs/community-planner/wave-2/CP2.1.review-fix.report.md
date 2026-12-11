# CP2.1 review-fix — draft ids, Esc cascade, HUD mount: report

- **Outcome:** PASS.
- **Tree:** `main`, shared checkout, **no git mutations** (no branch/commit/reset/checkout/stash).
- **Files touched (all inside the CP2.1 grant + the planner HUD):**
  - `systems/community/CommunityPlannerSession.gd`
  - `systems/community/CommunityPlannerTool.gd`
  - `systems/community/CommunityRoot.gd`
  - `systems/community/CommunityRegistry.gd`
  - `ui/community/community_planner_hud.gd` (planner HUD grant)
  - `tests/test_cp21_session.gd`
  - `tests/test_cp15_hud.gd` — **one test block**, lane H's file; see "Scope note" below.

## 1. Draft ids: `Ids`, one allocation, stable across reload/reopen

- `CommunityPlannerSession._new_draft_id()` is gone; a kept draft gets its id from
  `Ids.next(&"draft")` (contract §8: never build an id inline). Allocation happens only when the
  live plan has no id, so a draft re-kept after edits reuses its id instead of minting a new one.
- `_keep_draft()` assigns that id to the **live plan** as well, then duplicates. A reopened draft
  therefore carries its id in `plan.id`, and the next keep replaces the same registry row.
- `CommunityRegistry.load_state()` calls `Ids.observe(id)` for loaded plans and drafts, so the
  post-load counter cannot collide with an id restored from a save.
- `CommunityRegistry.add_draft()` refuses a null plan **and an empty id** (load drops empty-id rows,
  so accepting one would silently lose the draft).
- `load_state()` now dedupes draft rows by id (later row wins, exactly like a live re-keep) and drops
  empty-id rows.
- Bonus correctness: `cancel()`'s discard offer resets on the next edit/undo/redo, so an offer does
  not survive the work that made it stale.

Tests: `test_draft_id_is_allocated_once_and_survives_reload_and_reopen` (edit → leave mode → id
`draft_*`; `save_state` → second registry → same id; reopen → same id; edit + keep again → one row,
same id; `Ids.next(&"draft")` ≠ loaded id; empty-id add refused) and
`test_registry_dedupes_draft_rows_on_load` (duplicate `draft_dup` rows collapse to the later one;
malformed empty-id row is skipped; `load_state` returns `OK`).

## 2. Escape: planner cascade, no new public intent

Constraint honoured: **DESIGN §11 still has `request_close` only.** No `cancel` intent was added to
the public surface, the host, or the session; `request_planner_action`'s action list is unchanged
apart from internal fixes. No CR is needed.

Routing:

- `ui/community/community_planner_hud.gd::handle_shortcut()` keeps precedence: an open context menu
  or modal consumes Esc first. Otherwise it now **returns false** (does not consume, emits nothing),
  so a scoped panel can no longer close the whole planner on the first press.
- `systems/community/CommunityRoot.gd::handle_input()` handles `ui_cancel` for its own active tool
  **ahead of the `&"interaction"` stand-down** (same reason `P` is there) and calls `ToolService.cancel()`,
  which runs `CommunityPlannerSession.cancel()`.
- `CommunityPlannerTool.is_armed()` reports armed while the session is active, so lane I's
  `InteractionController._escape()` chooses `ToolService.cancel()` instead of `ToolService.deactivate()`
  when Esc reaches it first. No lane I file was edited.
- `CommunityPlannerSession.cancel()` is now the full cascade and terminates:
  gesture → step back (Review returns to the last authoring step) → discard offer (dirty Area only,
  once) → `request_close()` (keeps the modified plan as a draft). Before this, the Area rung fell
  through and returned `""` — the shell could not be closed from the cascade.
- `CommunityRoot._on_session_changed()` deactivates the tool when the session closes itself, so the
  cascade's close rung leaves no active tool with nothing to author.

**Real SceneTree regression:** `test_escape_runs_the_cascade_through_real_scene_tree_events` spawns
`Main.tscn`, opens the planner with `P`, loads a closed fixture plan, selects Streets, then feeds real
`InputEventKey` Esc events through `Viewport.push_input()` (so `_input`/GUI/`_unhandled_input` all see
them as the engine does): Streets → Access → Area, a dirty Area offers rather than closes, the next
Esc closes, `ToolService.get_active_tool() == null`, and the edited plan is in the registry as a draft.

## 3. HUD mounting on normal `Main`: confirmed resolved

The CP2.1 follow-up is in and working: `HUDRoot._ready()` mounts/reuses
`CommunityPlannerHudHost` under the shell (`CommunityPlannerHudHost.ensure(...)`), before the first
frame. `test_hud_root_mounts_and_docks_the_real_planner` spawns the normal `Main.tscn` and asserts the
host is registered under `&"community_planner_hud"` at boot, starts unbound/hidden, binds on `P`, and
docks with the 40 px inset. **No integrator scene-wiring prompt is needed** for the shared scene: no
`Main.tscn`/`project.godot` edit is required, and none was made.

## 4. Verification (real output)

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 431 scripts, 0 parse failures` |
| `bash scripts/test.sh cp21_session` | **0** | `228 assertions, 0 failures` |
| `bash scripts/test.sh cp15_hud` | **0** | `302 assertions, 0 failures` |
| `bash scripts/test.sh cp01_baseline` | **0** | `41 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | **0** | `759 assertions, 0 failures` |
| `bash scripts/test.sh interaction` | **0** | `323 assertions, 0 failures` |
| `bash scripts/test.sh` | **0** | `tests: 43651 assertions, 0 failures` |
| `godot --headless --path . --quit-after 30` | **0** | boots, no `SCRIPT ERROR` / parse errors |

## Scope note / lane H

`tests/test_cp15_hud.gd` (lane H's CP1.5 test) had one assertion that plain Esc makes the HUD emit
`request_close`. That is exactly the behaviour this review-fix removes, so the block now asserts
`hud.handle_shortcut(escape) == false` and that no HUD intent is sent; the modal/menu precedence path
is untouched. The HUD file itself (`ui/community/community_planner_hud.gd`) is in the planner/HUD
grant. Lane H should confirm the wording when it next owns CP1.5.

No lane I / `InteractionController` edit was needed, so no interaction grant was used. No git
mutation was performed; the tracked probe evidence PNGs from the follow-up remain modified in the
working tree.
