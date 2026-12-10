## BC4.5 — Catalog tabs, swatches and inspector controls: report

**Lane H. Checkout `D:/projects/Blockscape-creator`, branch `codex/building-creator`, HEAD
`1750f08`.** No git mutation. No file outside the lane grant was edited; the only new sidecars are
the two `.uid` files Godot writes for the two new scripts.

The lane renders every prior feature descriptor through the HUD seam with snapshot fixtures, so no
part of it needs BC4.1's working dispatch. Feature tabs keep the session's `tool_id` (the HUD never
sends `select_tool` on a tab switch), the chosen swatch and paint scope survive tab switches, and
every control is a named `set_property` intent.

### 1. Files

Created:
- `ui/building_creator/creator_panel_controls.gd` (+ `.uid`) — the strip under the tabs: tool hint,
  explicit state line, "Finish:" swatches, paint scopes, advanced controls.
- `tests/test_bc45_catalog.gd` (+ `.uid`) — 167 assertions.
- `agent-runs/building-creator/wave-4/BC4.5.report.md`, `BC4.5.done`.
- `agent-runs/building-creator/wave-4/BC4.5.compact.png`, `BC4.5.wide.png` — windowed evidence.

Edited (all in `ui/building_creator/`):
- `building_creator_hud.gd` — family filter row, tool strip, per-selection actions, blocked-anchor
  note, linked-story note, catalog collapse, units in context rows, accessors.
- `creator_catalog.gd` — keeps descriptor extras (`family`, `controls`, `swatches`, `swatch`, …),
  plus `entry_for()`, `families()`, `filter_family()` and `format_quantity()`.
- `creator_preview.gd` — fixtures for all seven tabs, a blocked opening selection, and `--layout=`,
  `--tab=`, `--collapse`, `--shot=`, `--diag` dev switches for the windowed smoke.

### 2. Commands and observed results

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh res://ui/building_creator/building_creator_hud.gd` | `1 script, 0 parse failures` | 0 |
| `bash scripts/test.sh bc45_catalog` | `test_bc45_catalog.gd 167 assertions, 0 failures` | 0 |
| `bash scripts/test.sh bc14_hud` | `test_bc14_hud.gd 376 assertions, 0 failures` (BC1.4 gate unchanged) | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 573 assertions, 0 failures` | 0 |
| `bash scripts/check.sh` (combined tree, final) | `check: 316 scripts, 0 parse failures` · `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh` (combined tree, final) | `tests: 33 934 assertions, 2 failures`, both `test_building_math.gd::test_hip_and_mansard_build_without_downward_faces` — BC4.2's winding pass, not this lane. Every `test_bc*` file passed, including this one. | 1 |

Earlier combined runs showed three parse failures in another lane's template files
(`variant_resolver.gd`, `template_library.gd`, `BlueprintLibrary.gd` dependent). Those cleared when
that lane finished its write. The remaining two failures are in `test_building_math` after BC4.2's
`MeshSurfaceSet` flip and are on BC4.2's CR-055 re-run list, not this lane's files.

### 3. Interface handoffs (read-only snapshot keys)

The HUD reads, and tolerates the absence of:

- `catalog` rows: `id`, `label`, `icon`, `available`, `hint`, plus `family`, `controls`, `swatch`,
  `swatches`. `controls` is the existing idea from `MassingCatalog`/`FacadeCatalog`/`SiteCatalog`:
  `{id, label, kind: slider|stepper|toggle|select, unit, min, max, step, default, options}`.
- `tool_state` = `{status: ready|ok|warning|blocked, reason}`, or a bare `invalid_reason` /
  `blocked_reason`. Rendered as words: "Ready", "Warning: …", "Blocked: …"; colour is secondary.
- `tool_hint` (optional) overrides the active row's hint.
- `selection` additions: numeric `rows[].value` with `rows[].unit` (strings still pass through),
  `actions: [{id, label, hint, tone, enabled}]`, `anchor_blocked`, `anchor_reason`.
- `stories[].linked` drives the note "Linked story — one edit moves the linked stories together."

It emits existing intents only, plus one addition:

- `set_property` — `{property: &"finish", value: swatch_id}` from a swatch;
  `{property: &"paint_scope", value: &"face"|&"perimeter"|&"story"}` from a scope chip; and every
  control id (`height`, `skirt`, `bracket`, …) with its typed value.
- `selection_action` — `{action_id, target_kind, target_id, story_id}` from a per-selection button.
  A session that does not handle it refuses cleanly, and the host shows "That action is not
  available right now."

Existing intents used unchanged: `select_tab`, `select_tool`, `select_story`, `undo`, `redo`,
`frame_view`, `top_view`, `oblique_view`, `delete_selection`, `save_template`, `save_and_place`,
`apply_lot`, `acknowledge_advisories`, `request_close`.

### 4. Behaviour the tests pin

- All seven tabs render their fixture rows (4/4/3/5/3/3/2) and never fall back to the empty state.
- Family chips: `All items` plus the tab's families; `Rails` filters Details to one tile; `All
  items` restores; the `FAMILY` label is part of the chip row.
- A tab switch sends exactly one `select_tab` and never `select_tool`, so the session's tool
  context is preserved; the chosen finish and paint scope survive site→finishes round trips.
- A swatch sends `set_property finish`, a scope sends `set_property paint_scope`, a stepper sends
  its control id and value, a toggle sends a bool, a select sends the option text.
- Context rows format numbers with units ("1.20 m", "0.90 m"); a blocked anchor names its reason
  and offers `Reattach anchor` / `Remove opening`, each sending `selection_action` with the target.
- Tool state is explicit text ("Blocked: The active story has no wall face…") and the reason is
  not truncated; "Ready" appears for a valid tool.
- Collapse hides the strip and the tile grid, keeps the host bound, the active tab and the chosen
  swatch, sends no intent, and expands again.
- A tile accepts focus and Enter (`ui_accept`) arms it; tabs, swatches, scopes, actions and the
  collapse control are all `FOCUS_ALL`.
- 1280 x 720 and 1920 x 1080: three panels stay on screen, the catalog and side panel never
  overlap, the catalog stays ≤ 300 px, tile columns stay 3–8, and the tab hint fits.
- A click on the catalog chrome sends no intent; no HUD click ever sends `frame_view`, `top_view`,
  `oblique_view`, `apply_lot`, `save_and_place` or `save_template`.

### 5. Windowed evidence

Both frames were captured from the running preview after 40 frames (`--shot=`, not Movie Maker:
Movie Maker records the project's 1600 x 900 base canvas, not the requested layout).

- `BC4.5.compact.png` — 1280 x 720 canvas, Finishes tab. One compact strip: "Stucco — Fine render ·
  1.20 m pattern" + "Ready" on one line; "Finish: Stucco" with five swatches and the chosen one
  ringed; "Paint scope" with Wall face / Shell perimeter / Whole story; one full row of five tiles
  (Stucco selected). Context panel shows Width 1.20 m, Height 1.50 m, Sill 0.90 m, the red blocked
  anchor reason, Delete / Reattach / Remove actions, two "Warning:" lines and the linked-story note.
- `BC4.5.wide.png` — 1920 x 1080 canvas, Exterior Details tab. The full blocked line "Blocked: The
  active story has no wall face to host this detail." is readable; the controls row shows Height
  3.0 m (unit suffix), Foundation skirt, Bracket = wood; Porch/Rail/Awning tiles are visible.
- Checked: labels are legible at both sizes, the catalog does not cover the panel centre or the
  side panel, the selected swatch and tool read as selected, and the status is words first.

### 6. Proposed contract exception (not filed — the integrator is the sole writer)

```markdown
### CR-XXX — Per-selection actions have no named intent, and paint uses two unfrozen property ids
- Requested by: lane H (BC4.5)
- Status: open (proposed; for the integrator to file)
- Why: BC4.5 must expose per-selection actions (reattach/remove a blocked anchor) and scoped
  paint, but the frozen intent table has no action-intent and set_property has no `finish` /
  `paint_scope` keys. Adding UI-only buttons that cannot reach an owner would be dead chrome.
- Proposed signature: no frozen change. One additive intent
  `selection_action` with `{action_id: StringName, target_kind: StringName, target_id: StringName,
  story_id: StringName}`; and `set_property` gains the property ids `finish` (a finish/swatch id)
  and `paint_scope` (`face` | `perimeter` | `story`).
- Fallback used meanwhile: the HUD sends the intents; a session that does not answer returns false,
  the host keeps its binding and shows "That action is not available right now." No other UI file
  changes.
- Blocks: live per-selection actions and scoped paint; fixtures cover this lane.
- Blast radius: the Studio dispatcher (`BuildingStudio.gd`, BC4.1/BC5.1) and the fee/undo path
  (BC5.1); no frozen name moves and no other lane's call site changes.
```

Also needed from producers, all additive and already shaped by BC3:
- BC4.1 must publish the finishes rows with `swatch`/`family`, the Details/Site/Structure rows with
  `controls`, and `stories[].linked` (today `StudioSession.story_rows()` hardcodes `linked: false`).
- BC4.1/BC5.1 must publish `selection.actions` / `anchor_blocked` / `anchor_reason` for a live
  anchor, and answer `selection_action`.

### 7. Known gaps

- Live values are fixture-bound by design. With today's `StudioSession.catalog()`, only Structure has
  rows; Roofs/Openings/Finishes/Details/Site/Templates stay empty until BC4.1 merges the BC3
  catalogs, so the live tabs show their honest empty state.
- The family filter only appears for a tab whose rows carry `family`. Structure rows from BC2.1 do
  not, and the HUD then hides the filter rather than inventing groups.
- The top bar's view/undo/redo glyphs still resolve to the circle fallback: `ti-focus-centered`,
  `ti-layout-grid`, `ti-cube`, `ti-arrow-back-up` and `ti-arrow-forward-up` are not in
  `assets/icons/tabler/`. Pre-existing BC1.4 chrome; not this lane's grant.
- `selection_action`, `finish` and `paint_scope` have no live consumer yet (§6).
- The combined suite is not green at this checkout: 2 failures in `test_building_math`
  (`no hip triangle faces down`, `no mansard triangle faces down`) after BC4.2's CR-055 winding
  flip. They are BC4.2's to reconcile with its re-run list. This lane's own suites, the project
  parse gate and the architecture gate pass.
