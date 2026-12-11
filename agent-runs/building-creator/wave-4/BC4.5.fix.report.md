# BC4.5 fix — Studio HUD integration (review D1, D1b, D3–D7)

Lane H · Studio HUD · wave 4. Worktree `D:/projects/Blockscape-creator`, branch
`codex/building-creator`, baseline `1750f08` plus the uncommitted Wave 4 tree. No commit, no tag,
no nested implementation agent, no shared-contract edit, and no touch of `D:/projects/Blockscape`.
`systems/building_editor/BuildingStudio.gd` belongs to BC4.1 and was not edited by this fix; its
published snapshot keys are consumed here.

Input: `agent-runs/building-creator/wave-4/BC4.studio-hud.review.md` §3 — **D1, D1b, D3, D4, D5,
D6, D7**. D2 is BC4.1's and was fixed there; D8–D10 are outside this lane's grant. Write grant:
`ui/building_creator/**` plus `tests/test_bc45_catalog.gd`; the explicit exception for
`BuildingCreatorHudHost` layout was used for D7 only.

---

## 1. Result

| Review defect | Reproduced before | Now |
|---|---|---|
| **D1** the feature catalog never reaches the HUD | `feature_catalog` published, HUD reads only `catalog`: Roofs/Openings/Finishes/Details/Site empty in real Studio | `_hud_catalog()` merges `catalog` with `feature_catalog` by tab and id; `catalog` rows win, feature rows fill gaps. Real Studio probe: structure 11, roofs 10, openings 13, finishes 11, details 10, site 11, templates 0. |
| **D1b** the armed tool loses its name and strip on a tab switch | `entry_for()` searched the active tab only; Block armed on Roofs read "No tool" and lost its hint | `CreatorCatalog.entry_with_tab()` + `_entry_for_armed_tool()` resolve the tool's owning tab when the session publishes `tool_owner`/`feature_catalog`; title and strip read that row. Probe: Gable armed, tab switched to Structure, label "Gable" and the roof hint survive. |
| **D3** swatch and paint-scope intents are refused | HUD sent `set_property finish/paint_scope`; the session had no `TAB_FINISHES` controls, so both returned false | The session now publishes `finish`/`paint_scope` controls (BC4.1); the HUD renders the session's live values, keeps the dedicated swatch/scope row as the only surface (the duplicate generic controls are hidden), and sends the same intents. The ring, caption and chip follow `feature_controls` on every refresh, so arming another finish tile cannot leave stale state; a press restyles the existing buttons, so focus stays. Probe: swatch click leaves `finish=stucco_coarse` in the session's controls; scope chip reaches `paint_scope`; arming `stucco_coarse` leaves ring and chip equal to the session. |
| **D4** tool state and hint are never published | no `tool_state`/`tool_hint`; Block read "Ready" with 19 blockers | The HUD reads `tool_state` and `tool_hint` when present. With no published state it derives a **Warning** from blocking issues instead of claiming "Ready". Probe: finish tool shows the published "Blocked: Point at a wall face on the active story." |
| **D5** BC4.1 context rows are never rendered | `feature_context`, `feature_controls`, `feature_issues`, `settings` read by no HUD file | `feature_context` rows render label/value/tone (long values wrap); a row with `action` gets a button that names its payload target and sends `feature_action`. `feature_controls` supply the strip's live values, including `finish` and `paint_scope`. `feature_issues` are merged with `issues`; the dedupe key includes the published `code`/`target`. |
| **D6** the side panel leaves the screen on a 20-story draft | one unbounded issue box; panel min-height 1415 px at 1600×900, Save buttons unreachable | The panel body is an outer `CreatorSideScroll` (`MOUSE_FILTER_STOP`, vertical auto, `follow_focus`); Save / Save & Place stay in a pinned footer. At 1280×720: height 788, min 182, content 1285, scroll 686; the probe scrolls to the footer. |
| **D7** HUD layout uses physical pixels under scaled canvas | 1280×720 drew at 0.8× (1024×576 used); 1920×1080 drew at 1.2× with panels off screen | `BuildingCreatorHud.logical_size(visible, canvas_scale)` divides the physical window by the canvas transform; the host passes it to `layout_for_size()`. Probe: scale 0.8 → logical 1600×900 at 1280×720; scale 1.2 → 1600×900 at 1920×1080. |

`test_bc45_catalog.gd`: **250 assertions, 0 failures** (was 167; ten new tests, 83 new
assertions). `bash scripts/test.sh` is green end to end.

---

## 2. Files

Created:

- `ui/building_creator/dev/studio_probe.gd` (+ `.gd.uid`), `studio_probe.tscn` — real
  `Main.tscn` → Studio verification harness, kept as lane tooling.
- `agent-runs/building-creator/wave-4/BC4.5.fix.report.md`, `BC4.5.fix.done`.
- `agent-runs/building-creator/wave-4/BC4.5.fix.compact.png`, `BC4.5.fix.wide.png`.

Edited:

- `ui/building_creator/building_creator_hud.gd` (2053 lines) — catalog merge, owner-tab lookup,
  live controls, feature context/actions, issue merge, derived warning, side `ScrollContainer`,
  pinned footer, `logical_size()`, `CATALOG_HEIGHT` 340, accessors.
- `ui/building_creator/building_creator_hud_host.gd` — logical viewport from the canvas scale.
- `ui/building_creator/creator_catalog.gd` — `entry_with_tab()`.
- `ui/building_creator/creator_panel_controls.gd` (Wave 4 file, untracked at HEAD) — prefer
  `value` over `default`, refresh values without rebuilding (keeps focus), hide duplicate
  `finish`/`paint_scope` controls when the paint row is visible.
- `tests/test_bc45_catalog.gd` (Wave 4 file, untracked at HEAD) — seven tests.

`ui/building_creator/creator_preview.gd` was not edited by this fix; its fixtures still cover the
preview layouts. The only new `.uid` sidecar is the probe script's.

---

## 3. What changed and why

### D1 — merge the two catalogs

`_hud_catalog()` walks `CreatorCatalog.TAB_IDS`, takes the `catalog` rows first, then appends
`feature_catalog` rows whose id is new. The snapshot is not mutated. This keeps BC2.1's five
Structure rows plus BC4.1's Structure delta and fills the six feature tabs, and it degrades to the
old view when `feature_catalog` is absent. `CreatorCatalog.entry_with_tab()` is the one lookup
used by the title and strip.

### D1b — keep the tool's own row across tabs

`_entry_for_armed_tool()` crosses tabs only when the session declares ownership (`tool_owner` or
`feature_catalog`). A catalog-only BC1.4 fixture keeps its pinned "No tool" behaviour, so
`test_bc14_hud` still passes unchanged. When the tool is armed and the player switches tabs, the
title, hint and controls come from the owning tab, while the grid shows the visible tab.

### D3 — one surface for finish and scope

The HUD already sent the two property intents; the gap was producer-side. With BC4.1's
`TAB_FINISHES` controls, the strip now shows the session's `finish` (chosen ring) and
`paint_scope` (pressed chip). `CreatorPanelControls` filters the generic `finish`/`paint_scope`
controls out while the swatch/scope row is visible, so there is one labelled control per concept.
`_sync_control_values()` pushes new session values into existing widgets without a rebuild, so a
live refresh does not steal keyboard focus. The strip does not own the choice: `_sync_tool_panel()`
reads `finish` and `paint_scope` from `feature_controls` on every refresh, so arming another finish
tile updates the ring, caption and chip. A swatch or scope press restyles the existing buttons
instead of rebuilding the row, so the pressed button keeps focus. A follow-up audit found the old
path could leave the ring on the previous finish and lose focus after a press; three tests now pin
the fix.

### D4 — state and hint, with an honest fallback

`_tool_state()` prefers the published dictionary; a bare `invalid_reason`/`blocked_reason` still
maps to blocked. If neither exists and a tool is armed, it counts blocking issues and returns a
**Warning** row with the count ("N blocking issues in this draft; check the context panel"). It
never returns "Ready" while blockers exist. `tool_hint` overrides the row's hint just before
`CreatorPanelControls.apply()`.

### D5 — context rows and live controls

`feature_context` rows are rendered after `selection.rows`: short values in a two-column row, long
values in a wrapped label, each with the row's tone. A row that names an `action` gets a button
that emits `feature_action {op, payload}`; the host sends it through `submit()`. The button names
its target when the payload has one ("Remove opening: Opening 2"), so two detached openings never
read as one control. `_live_controls()` returns `feature_controls` only for the armed id, and
`_sync_tool_panel()` swaps them into the descriptor copy. `_issues()` merges `issues` and
`feature_issues` and keys the dedupe on severity, reason, and the published `code`/`target` when a
producer names them.

### D6 — bound the panel, pin the actions

`_build_side_panel()` puts the whole column (context, issues, stories, quote) inside
`CreatorSideScroll`; the Save / Acknowledge / Save & Place block is a sibling footer on the panel.
The scroll has `MOUSE_FILTER_STOP`, vertical auto and `follow_focus`, so a focused story row stays
visible. The panel's minimum height is now the footer plus 80 px of scroll, not its content. Tests
pin 20 stories + 50 issues inside the designed height and verify the scroll range is positive.

### D7 — lay out in canvas units

The project stretches a 1600×900 canvas. `logical_size()` divides the physical window size by
`get_final_transform().get_scale()`; the host calls it on every resize. The HUD then positions
panels in the design space the canvas maps to the whole window. 1280×720 and 1920×1080 both yield
a 1600×900 logical viewport, so the same dock layout fills either window.

`CATALOG_HEIGHT` moved 300 → 340 so the finish strip plus a full tile row still fit above the
bottom edge at 720p with two panel rows.

---

## 4. Commands, exit codes, observed output

All runs from `D:/projects/Blockscape-creator` on the integrated Wave 4 tree.

| Command | Exit | Observed |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 317 scripts, 0 parse failures` · `check.sh: OK (project parse)` |
| `bash scripts/test.sh bc45_catalog` | **0** | `test_bc45_catalog.gd 250 assertions, 0 failures` · `test.sh: OK` |
| `bash scripts/test.sh` | **0** | `tests: 34 497 assertions, 0 failures` · `test.sh: OK`; the file lines include `test_bc45_catalog 250/0`, `test_bc14_hud 376/0`, `test_bc21_studio 388/0`, `test_bc41_tools 328/0`, `test_architecture 576/0`, `test_building_math 403/0` |
| `"$(bash scripts/godot.sh)" --path . res://ui/building_creator/dev/studio_probe.tscn --quit-after 3000` | **0** | `PROBE done failures=0`; see §5 |

The earlier full-suite failure (two `test_building_math` hip/mansard assertions, BC4.2's CR-055
winding pass) cleared when BC4.2 finished; this run is green with no remaining failures.

Each full-suite pass also refreshes the class cache, so the run above is the gate for the whole
tree, not only this lane.

---

## 5. Windowed evidence — real Main → Studio

The probe is a `Node` scene with the project's autoloads. It loads `res://scenes/Main.tscn`,
opens Studio through the ordinary Build action
(`EventBus.action_requested.emit(&"edit_shell", null)`), adds 19 floors (20 stories), walks all
seven tabs, arms `gable` on Roofs, then switches to Structure and reads the title/hint, then arms
`stucco_fine` on Finishes and clicks a different swatch and a scope chip. It resizes the window to
1280×720 and 1920×1080 and captures the viewport texture. The harness deletes nothing in the
project; `shots/` is not used.

Observed output (exit 0):

```
PROBE studio_open session=true
PROBE stories=20 issues=41
PROBE tabs structure=11 roofs=10 openings=13 finishes=11 details=10 site=11 templates=0
PROBE PASS tool label survives the tab switch: Gable
PROBE PASS tool hint survives the tab switch: Gable — Drag a roof footprint on the active story.
PROBE compact scale=(0.8, 0.8) last=(1600.0, 900.0)
PROBE side height=788.0 min=182.0 content=1285.0 scroll=686.0
PROBE PASS the side panel stays inside its designed height
PROBE PASS the 20-story context column scrolls
PROBE PASS the HUD lays out the 1600 x 900 canvas at 1280 x 720
PROBE shot=…BC4.5.fix.compact.png size=(1280, 720) error=0
PROBE swatches=11 chosen=stucco_fine state=Blocked: Point at a wall face on the active story.
PROBE PASS the Finishes tab renders swatch buttons
PROBE finish_after=stucco_coarse controls={ "finish": "stucco_coarse", "paint_scope": "face" }
PROBE PASS the swatch reached the session's finish control
PROBE PASS the scope chip reached the session's paint_scope control
PROBE wide scale=(1.2, 1.2) last=(1600.0, 899.9999)
PROBE PASS the HUD lays out the 1600 x 900 canvas at 1920 x 1080
PROBE shot=…BC4.5.fix.wide.png size=(1920, 1080) error=0
PROBE finish_tile chosen=stucco_coarse scope=perimeter controls={ "finish": "stucco_coarse", "paint_scope": "perimeter" }
PROBE PASS the ring follows an armed finish tile
PROBE PASS the scope chip follows the session after a finish tile
PROBE done failures=0
```

Frames viewed after the final run:

- `BC4.5.fix.compact.png` (1280×720) — the HUD fills the window. Gable stays armed and named while
  the Structure tab is visible; the strip shows its Pitch 30° / Overhang 0.4 m controls; two full
  tile rows show under the strip. The 20-story context panel scrolls with the pinned Save to
  Library / Save & Place footer.
- `BC4.5.fix.wide.png` (1920×1080) — Finishes tab, 11 swatches with the chosen Coarse stucco
  ringed, "Blocked: Point at a wall face on the active story." in full, Shell perimeter pressed,
  the full first tile row visible, panel and footer on screen.

Not exercised: a physical OS mouse/wheel (the probe presses controls and scrolls through the same
Control APIs), gamepad/touch, and a second window scale between the two sizes. The real scene
path and the real session are used; only the input is synthetic.

---

## 6. Tests added

Ten functions in `tests/test_bc45_catalog.gd` (fixtures unaffected):

| Test | Pins |
|---|---|
| `test_feature_catalog_fills_gaps_and_merges_with_the_old_catalog` | id-level merge, catalog wins, Structure delta appended, no snapshot mutation |
| `test_armed_tool_keeps_its_title_and_strip_on_another_tab` | cross-tab title/hint/controls after a tab switch; catalog-only sessions keep the pinned readout |
| `test_feature_controls_publish_the_session_values` | live `value` reaches sliders/steppers/toggles/selects without a rebuild; focus is kept |
| `test_feature_context_rows_offer_their_feature_action` | rendered label/value/tone and a `feature_action` intent with payload |
| `test_tool_state_warns_when_blockers_exist_without_a_published_state` | derived warning, never a false "Ready"; published state wins |
| `test_side_panel_bounds_twenty_stories_and_many_issues` | 20 stories + many issues stay inside the panel height; scroll range positive; footer pinned |
| `test_logical_layout_divides_the_canvas_scale` | 0.8/1.0/1.2 scales map the physical window to the 1600×900 design space |
| `test_feature_action_buttons_name_their_targets` | two detached openings get two different labels, not two "Remove opening" buttons |
| `test_the_finish_ring_and_scope_follow_the_session_controls` | live `finish`/`paint_scope` seed and update the ring, caption and chip when a finish tile changes |
| `test_a_swatch_press_keeps_its_widget_and_focus` | a press restyles the existing buttons; the pressed swatch is not rebuilt and keeps focus |

The older 11 tests still pass unchanged, including the BC1.4 gate (`test_bc14_hud`, 376/0) and the
project parse/architecture gates.

---

## 7. Contract requests

None. The fix uses BC4.1's published keys and the existing `set_property`, `selection_action` and
`feature_action` intents; no frozen name changed and no new intent was added.

---

## 8. Known gaps and remaining work

- No remaining suite failures at this checkout: `bash scripts/test.sh` is 34 497/0. The known
  BC4.2 math failures cleared before this run.
- A follow-up audit found a reachable finish-tile state mismatch and focus loss after a swatch
  press. Both are fixed and pinned by the last three tests in §6.
- The Templates tab is legitimately empty (0 rows) in this session because no blueprint has been
  saved yet; the empty state is correct and is not a defect.
- The 20-story draft shows 41 blocking issues and `can_save()` is false; the pinned Save buttons
  are present but a save stays refused until the draft has a closed exterior. That is draft
  validity (BC4.1/BC5), not HUD wiring.
- D2 (blocked-anchor selection) is BC4.1's and is covered by its fix report; this lane only renders
  the rows if a session publishes them. D8/D9 (legacy chrome, district camera) are also BC4.1's.
- The probe uses synthetic `Control` presses and `InputEvent`s, not a physical mouse or gamepad.
- `creator_preview.tscn` was not re-captured; the evidence is the real Main entry, which is the
  acceptance path.
