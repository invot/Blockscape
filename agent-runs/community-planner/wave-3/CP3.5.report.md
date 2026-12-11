# CP3.5 — Planner panels wired to the live session (lane H): report

- **Outcome:** PASS for this lane. Headless gates for the touched surface are green, and the
  windowed six-step check ran on the real `Main` with the real session and a fixture plan.
- **Tree:** `main`, shared checkout. **No git mutation** (no branch, commit, tag, stash, checkout,
  reset). Writes are only inside the CP3.5 grant plus the generated `.uid` sidecars and the
  wave-3 evidence directory.
- **Read for history:** CP2.1 report, CP2.1 follow-up report and CP2.1 review-fix report. The
  follow-up's mount/inset/drawer wiring and the review-fix's Esc cascade are unchanged.

## Files

Created (grant):

| File | What it is |
|---|---|
| `ui/community/planner_step_panel.gd` | `PlannerStepPanel`: the step-specific strip (Area snap, Access modes + suggestions, Lots brush, Gaps width/kind, Zones categories + parameters, Review quote/counts). Built once per (step, control set) and only re-valued otherwise. |
| `ui/community/planner_selection_card.gd` | `PlannerSelectionCard`: `snapshot.selection` as title, rows and context-action buttons. |
| `tests/test_cp35_hud_panels.gd` | 161 assertions: every step, exact intents, flyout tile, 60-update burst, text-field guard, keyboard, module-option fallback. |
| `ui/community/dev/cp35_probe.gd` + `_body.gd` | Windowed evidence probe: real `Main`, `P` opens the planner, fixture plan, six steps + Review, 7 PNGs, chrome-overlap checks. |

Edited (grant):

| File | Change |
|---|---|
| `ui/community/community_planner_hud.gd` | Step panel mounted under the header; step-owned rows visible only on their step; Advanced disclosure for Streets/Lots; issues grouped Blocking/Advisory; selection card; `set_param` now carries `key` (the session reads `key`, not `id`); text-field guard; deferred re-dock; counters. |
| `ui/community/community_planner_hud_host.gd` | A refused step-owned `set_param` is retried through the session's existing `set_option` (the module path). |
| `ui/community/planner_param_row.gd` | `show_feet` renders `15.2 m (50 ft)`; `get_value_text()`. |
| `ui/flyout/flyout_content.gd` | Community tab only: the **Plan community** tile (`tool:community_planner`, icon `ti-vector-bezier-2`, description "Draw an area; streets and lots fill in") through `_tool_tile`. |

## What the HUD now does

- **Area:** the session hint plus a Grid snap select bound to `GridManager` (district state, not a
  planner intent).
- **Access:** Road / Bike / Walk cards, the suggestion count and **Accept all**.
- **Streets:** the four pattern cards with thumbnails, the four sliders (block length, lot width,
  lot depth, curviness), Vary and the header seed readout, and an **Advanced** disclosure holding
  the three profiles, perimeter street, grid angle and greenway.
- **Lots:** brush width, lot width, lot depth, default garage; the three setbacks under Advanced.
- **Gaps & Alleys:** gap width, gap kind, and the `rear_alleys` toggle labelled **All blocks alleys**.
- **Zones:** Residential / Commercial / Park / Civic cards and that category's parameters; lot
  sizes and setbacks show metric with feet in parentheses.
- **Review:** issues grouped under Blocking and Advisory (Fix buttons keep `fix_issue`), the quote
  breakdown with its total, and the counts.
- **Selection card:** title, rows and the published context actions (`context_action {action, key}`).
- **Live:** `apply_snapshot` diffs every panel; a quote-only burst rebuilds nothing. `set_param`
  now sends `{id, key, value}` so the real session accepts it (it required `key`).
- **Keyboard:** a focused `LineEdit`/`TextEdit` swallows Enter, Ctrl+Z and Ctrl+Shift+Z; plain Esc
  still leaves the HUD for the session cascade, and an open modal/context menu consumes it first.

## Commands and real results

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 450 scripts, 0 parse failures` |
| `bash scripts/test.sh cp35_hud_panels` | **0** | `test_cp35_hud_panels.gd 161 assertions, 0 failures` |
| `bash scripts/test.sh cp15_hud` | **0** | `302 assertions, 0 failures` |
| `bash scripts/test.sh hud_binding` | **0** | `625 assertions, 0 failures` |
| `bash scripts/test.sh cp01_baseline` | **0** | `41 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | **0** | `787 assertions, 0 failures` |
| `bash scripts/test.sh cp21_session` (first run) | **1** | 2 failures in `test_inactive_session_consumes_no_pointer_events` |
| `bash scripts/test.sh` (first run) | **1** | 27 failures: cp22 16, cp32 7, cp33 1, cp21 2, cp01 1 (the cp01 one was my probe's `KEY_P` literal; fixed) |
| `bash scripts/test.sh` (retry) | **1** | `tests: 44471 assertions, 3 failures`, all `test_cp31_area_edit.gd` |
| `"$(bash scripts/godot.sh)" --path . -s res://ui/community/dev/cp35_probe.gd` | **0** | `steps=6 captures=7 failures=0`, `CP35 PROBE OK` |

**Parallel-wave record.** The first full run was red on other lanes' in-flight files
(`test_cp22_preview`, `test_cp32_street_edit`, `test_cp33_lot_edit`) and on CP3.1's new
`AreaEditModule` taking over the active module in `test_cp21_session`. The retry is green for all
of those; the only remaining failures are CP3.1's own `test_cp31_area_edit.gd` (3 assertions),
which is another task's file and not touched here. No CP3.5 file failed a gate in any run.

## Windowed evidence (viewed)

`agent-runs/community-planner/wave-3/evidence/cp35_{area,access,streets,lots,gaps_alleys,zones,review}_1280x720.png`

- `P` through the real tree opened the planner (`p_opened=true bound=true`); the fixture 40 x 40 m
  plan loaded through the live session (`fixture_closed=true loaded=true`).
- All six steps plus Review were walked by pressing the real rail chips; each capture shows the
  step's own controls (Streets: four sliders with feet, four cards, Vary, seed, Advanced; Lots:
  brush/width/depth/garage + Advanced; Gaps: width/kind/All blocks alleys; Zones: four category
  cards and three parameter sliders with feet; Review: grouped issues, quote lines, counts).
- Layout check on every step: `rail=true bar=true minimap=true`; the bottom dock ends at 680 and
  the district bar starts at 680.
- **Bug found and fixed by this check:** the bottom panel's minimum height is only known after its
  children sort, so the dock hung past the screen edge and over the district bar (content ended at
  780 at 720p). `layout_for_size` now docks from the height the panel actually took and re-runs
  once on the next idle frame (`_queue_dock`).
- **Observed, not fixed (outside this grant):** lane I's `ToolOptionsBar` for the planner tool is
  drawn in the district CanvasLayer, under the planner's translucent glass, so its option row
  ghosts faintly through the bottom panel. It does not cover the bar or minimap.

## Interface handoffs (exact names for later prompts)

```gdscript
# ui/community/planner_step_panel.gd
class_name PlannerStepPanel extends VBoxContainer
signal intent(action: StringName, payload: Dictionary)
func setup(step: StringName, snapshot: Dictionary) -> void
func get_step() -> StringName
func get_build_count() -> int
func get_hint_text() -> String
func get_row(id: StringName) -> PlannerParamRow
func get_row_ids() -> Array[StringName]
func get_card(card_id: StringName) -> Button          # mode_road|mode_bike|mode_walk, residential|commercial|park|civic
func get_suggestion_count_text() -> String
func get_accept_button() -> Button
func get_review_summary_text() -> String
func get_quote_line_count() -> int
func get_visible_rows() -> int
const ACCESS_MODES ; const ZONE_CATEGORIES ; const ZONE_DEFAULT_PARAMS

# ui/community/planner_selection_card.gd
class_name PlannerSelectionCard extends GlassPanel
signal intent(action: StringName, payload: Dictionary)
func setup(selection: Dictionary) -> void
func get_key() -> StringName
func get_title_text() -> String
func get_row_count() -> int
func get_action_button(action: StringName) -> Button
func get_action_count() -> int
func layout_for_size(viewport: Vector2, content_top: float) -> void

# ui/community/community_planner_hud.gd (additions)
func get_step_panel() -> PlannerStepPanel
func get_advanced_button() -> Button
func is_advanced_open() -> bool
func set_advanced_open(value: bool) -> void
func get_visible_param_ids() -> Array[StringName]
func get_selection_card() -> PlannerSelectionCard
func get_seed_text() -> String
func get_full_build_count() -> int
func get_param_rebuild_count() -> int
func get_step_panel_build_count() -> int
const STEP_PRIMARY_IDS ; const STEP_ADVANCED_IDS ; const STEP_OPTION_IDS
const FEET_IDS ; const PARAM_LABEL_OVERRIDES

# ui/community/planner_param_row.gd (additions)
func get_value_text() -> String      # spec key "show_feet": true appends " (50 ft)"
```

Intent payloads the panels send (all through `request_planner_action`):

| Control | Action | Payload |
|---|---|---|
| generic row | `set_param` | `{id, key, value}` (both spellings; the session reads `key`) |
| pattern card | `select_pattern` | `{pattern}` |
| Vary | `vary_seed` | `{}` |
| Access mode card | `set_param` | `{id: &"access_mode", key: &"access_mode", value: &"road"|&"bike"|&"walk"}` |
| Accept all | `set_param` | `{id: &"accept_suggestions", key: &"accept_suggestions", value: true}` |
| Lots brush | `set_param` | `{id: &"brush_width_m", key: &"brush_width_m", value: float}` |
| Gap width / kind | `set_param` | `{id: &"gap_width_m"|&"gap_kind", key: same, value}` |
| Zone category | `set_param` | `{id: &"zone_category", key: &"zone_category", value: category}` |
| Zone parameter | `set_param` | `{id: &"zone_<category>_<param>", key: same, value}` |
| Selection card | `context_action` | `{action, key}` |
| Issue Fix | `fix_issue` | `{code, target_key}` |

`CommunityPlannerHudHost.submit()` retries a refused `set_param` whose id is in
`CommunityPlannerHud.STEP_OPTION_IDS` (or starts with `zone_`) through the session's existing
`set_option(id, value)`, which forwards to the active `PlanEditModule`.

## Proposed contract requests (skills/01 §11)

### CR-A — `set_param` should route a step-owned key to the active module
- Requested by: lane H (CP3.5)
- Why: `access_mode`, `accept_suggestions`, `brush_width_m`, `gap_width_m`, `gap_kind`,
  `zone_category` and `zone_*` are module options, not `PlanParams` keys; the frozen intent refuses
  them, so the HUD has to duck-type `set_option`.
- Proposed signature: no new public name — `CommunityPlannerSession._set_param()` falls back to
  `_active_module.set_option(key, value)` for an unknown key, and the snapshot publishes the active
  module's `get_option_specs()` (ToolOption-shaped) as `step_options`.
- Fallback used meanwhile: host retries through `session.set_option()` for the documented ids.
- Blocks: nothing (the fallback works); the ids above are not frozen until this lands.

### CR-B — publish the data the panels currently fall back on
- Requested by: lane H (CP3.5)
- Why: the HUD invents safe defaults for data the session does not publish yet: Access suggestion
  count (`access_suggestions`), zone categories/parameters (`zone_categories`, `zone_params`), and
  the gap defaults.
- Proposed signature: additive snapshot keys `access_suggestions: Array`, `zone_categories: Array`,
  `zone_params: {category: [ToolOption-shaped spec]}`, `step_options: Array`.
- Fallback used meanwhile: built-in category list and per-category specs in
  `PlannerStepPanel.ZONE_DEFAULT_PARAMS`; suggestions read `access_suggestions` then `suggestions`,
  else 0.
- Blocks: nothing; the fallbacks are honest and testable.

## Remaining work / prioritized follow-ups

1. **P1 (lane H, HUDRoot):** suppress or raise lane I's `ToolOptionsBar` while a planner session is
   bound. It currently ghosts through the planner glass; the planner's own panels duplicate its
   options. HUDRoot is outside this prompt's grant, so it was not edited.
2. **P1 (lane P):** resolve CR-A so the step-owned ids reach the modules without the host fallback,
   and freeze the ids CP3.1/CP3.4 actually use.
3. **P2 (lane P):** publish CR-B's snapshot keys so the Access count, zone categories and gap
   defaults come from the session instead of the HUD's fallbacks.
4. **P2 (integrator):** `test_cp31_area_edit.gd` has 3 failures in the current full suite (CP3.1's
   own file); the rest of the suite is green.
5. **P2 (integrator, windowed):** the probe opens with `P` and walks the steps, but it does not
   inject pointer gestures. The integrated check should draw an area, accept a suggested entry and
   drag a lot line with the real modules, then Esc through the cascade.
6. **P3:** the quote burst is proved with a fake session; the real session's `planner_state_changed`
   path is the same `apply_snapshot`, so the diffing holds, but a long real preview run is worth a
   profile once CP3.2/CP3.3 settle.
