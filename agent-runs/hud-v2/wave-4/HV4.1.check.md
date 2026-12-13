# CR-076 reviewer check (HV4.1 addendum)

2026-12-13. Read-only verification on `main` (no edits to product code, no branch, no worktree).
Read: the CR-076 entry in `docs/CONTRACT-REQUESTS.md`, the addendum in
`agent-runs/hud-v2/wave-4/HV4.1.report.md`, and commit `2068f9f`. This is a fresh judgement, not
the author's.

## The path, traced

| Step | Code | What happens |
|---|---|---|
| 1. The Build catalog row | `ui/flyout/flyout_content.gd:809-816` calls `_tile(id, title, icon, {}, "Place X", place_building_action_id(type_id))`; `_tile():612-627` omits the schema when the dictionary is empty and keeps the action | The row carries `tool:place_building:<type>`, no `schema` key |
| 2. The press | `ui/chrome/flyout_drawer.gd:1045-1051` gives a non-empty `schema` priority, else emits `action_requested` | No sheet, one action |
| 3. The HUD | `ui/HUDRoot.gd:1228-1231` forwards a `tool:`-prefixed action to `EventBus.action_requested` and closes the drawer; `_forward_game_action():1261-1278` only intercepts save/load/quit | The action reaches the bus; the catalog closes |
| 4. The building lane | `systems/building_editor/BuildingRoot.gd:75-84` matches the prefix, loads `BlueprintLibrary.load_blueprint(<id>)`, falls back to `StockBlueprints.default_blueprint()`, and calls `activate_place_tool()` | `PlaceBuildingTool` (`TOOL_ID = &"place_building"`) is armed with the row's design |
| 5. The blueprint lookup | `systems/building_editor/BlueprintLibrary.gd:80-89` tries the user path, then the stock paths, then `StockBlueprints.find(id)` | Player designs and the stock pair both resolve; an unknown id returns null |

So yes: **a Build item in the catalog now arms its placement tool.**

## Test quality

`tests/test_hv21_catalog.gd:317` `test_a_build_item_arms_the_placement_tool`:

- Real `HUDRoot` from `res://ui/HUDRoot.tscn` (`_make_hud():299-310`) and a real `BuildingRoot.new()`
  added under a `Node3D`. The drawer is the HUD's own `get_flyout()`.
- It presses `building:stock_terrace` through `FlyoutDrawer._on_tile_pressed`, the handler the tile's
  button calls.
- It asserts the action is exactly `tool:place_building:stock_terrace`; no config sheet; no modal;
  `ToolService.get_active_tool()` is the placement tool with `blueprint.id == stock_terrace`; the
  tool strip shows `place_building`; the drawer is closed.
- A second press (`building:house`) proves the fallback: the tool is armed with
  `StockBlueprints.default_blueprint()`.

Limits, stated plainly: the test proves arming, not that a later click places a building on a lot
(the windowed walkthrough's step 4 click is not repeated here). It calls the drawer's press handler
directly rather than synthesising a mouse click on the tile. Both are acceptable for CR-076, whose
subject is the arming path.

## Blast radius

- `_building_items` has one caller, `build_tree():753`, so only Build > Buildings changes.
- The new `BuildingRoot` branch matches only `tool:place_building:`; the other `tool:` actions
  (roads, terrain brush, lot tools) keep their existing handlers.
- No frozen signature changed. `ui/` still imports no `systems/`: the prefix constant is duplicated
  on purpose (`flyout_content.gd:778`, `BuildingRoot.gd:28`).
- One behaviour change to note: a Buildings tile no longer opens the `ConfigSchemas.buildings`
  sheet. `HUDRoot._on_config_applied():1313-1322` handles only the display and audio sheets, so that
  sheet's Apply reached nothing; no working function is lost. This is CR-076's requested behaviour.
- The fix does not touch another mode: Terrain, Settings and Community trees never call
  `_building_items` and never emit this prefix.

## Tests I ran

| Command | Result |
|---|---|
| `bash scripts/test.sh hv21_catalog` | exit 0, **282 assertions, 0 failures** |
| `bash scripts/test.sh hv41_release` | exit 0, **1,166 assertions, 0 failures** |
| `bash scripts/test.sh contract_requests` | exit 0, **239 assertions, 0 failures** (with the new reviewer line in place) |

## Claims I did not verify

- The addendum's "before the fix: 7 failures" is not reproduced. Reverting product code was out of
  bounds for this check. The assertions would fail by construction with the old code: the old row
  carried a schema, so `_on_tile_pressed` would open the sheet, `sent` would stay empty and no tool
  would arm.
- No windowed run after the fix. The arming path is covered by the test; the placement click is not.
- In a district with no blueprints, the fallback types (house, duplex, apartment, shop) each arm the
  default design. That is the documented fallback, not a defect of this fix.

## Verdict

**PASS** (the `OK` verdict in the generated prompt's terms). The catalog path arms `PlaceBuildingTool` with the row's design, the test uses the real
drawer and a real `BuildingRoot` and would fail without the change, the change is confined to the
Build path, and the three suites pass (282 / 1,166 / 239, all exit 0).
