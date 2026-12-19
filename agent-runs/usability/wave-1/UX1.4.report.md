## UX1.4 — Messages in player words: report

- Files created:
  - `tests/test_ux14_messages.gd` (+ `.uid`) — 15 tests, 231 assertions, all passing (fix run added two tests).
  - `agent-runs/usability/wave-1/UX1.4.lot_over_road.png`
  - `agent-runs/usability/wave-1/UX1.4.building_too_big.png`
  - `agent-runs/usability/wave-1/UX1.4.road_cannot_join.png`
  - `agent-runs/usability/wave-1/UX1.4.prop_off_lot.png`
  - `agent-runs/usability/wave-1/UX1.4.not_enough_money.png`
  - `agent-runs/usability/wave-1/UX1.4.report.md`
  - `agent-runs/usability/wave-1/UX1.4.done`
  - `agent-runs/usability/wave-1/UX1.4.fix.done`
  - The two fix-run 1280×720 screenshots (`UX1.4.fixed_industrial_lots_1280x720.png`, `UX1.4.fixed_relocate_focus_1280x720.png`) were deleted at wave close: they showed the pre-fix no-card state. The windowed evidence for the fixed notices is `UX1.4.check.md` §2 (reviewer re-run, `WINDOWED CHECKS=37 FAILURES=0`, exit 0, both cards visible on screen).
- Files edited (all inside the write grant):
  - `systems/roads/RoadCommand.gd`, `systems/roads/RoadTool.gd`
  - `systems/zoning/ZoneCommand.gd`, `systems/zoning/ParcelTool.gd`, `systems/zoning/CommunityTool.gd`, `systems/zoning/CommunityCommand.gd`
  - `systems/terrain/TerrainTool.gd`
  - `systems/building_editor/PlaceBuildingCommand.gd`, `systems/building_editor/RelocateBuildingCommand.gd`, `systems/building_editor/BuildingStudio.gd` (toast strings/messages only), `systems/building_editor/StudioLotContext.gd` (toast strings/messages only), `systems/building_editor/ApplyLotEditCommand.gd` (toast strings/messages only)
  - `systems/interaction/props/PlacePropCommand.gd`, `systems/interaction/props/RemovePropCommand.gd`, `systems/interaction/props/PropTool.gd`
  - `systems/scenarios/ScenarioService.gd` (toast strings only, plus the required catalog `push_warning`)
  - Fix run (UX1.4.fix.prompt) edited only: `systems/scenarios/ScenarioService.gd` (industrial-lots toast text), `systems/building_editor/RelocateBuildingCommand.gd` (gone-building notice `focus`), `tests/test_ux14_messages.gd` (two new tests; `.uid` unchanged)
  - Existing tests, assertions/spies only: `tests/test_zoning.gd`, `tests/test_road_math.gd`, `tests/test_interaction.gd`, `tests/test_bc44_boundaries.gd`, `tests/test_cp43_lot_access.gd`, `tests/test_bc51_transactions.gd`, `tests/test_bc61_workflows.gd`, `tests/test_bc64_creator_integration.gd`, `tests/test_building_math.gd`
- Tests added: `tests/test_ux14_messages.gd` (15 tests, 231 assertions) — out-of-money wording/rounding on road, lot and prop; road 30° join and preview reason; short road; lot over a road; too-small lot; building too big for its lot; too-small community; prop off the map; already-gone prop; missing catalog scenario warns only. Every notice assertion checks exact text, severity, sentence ending, banned words, no digits-in-brackets code, no underscore id, and a non-zero `Vector3` focus where the failure has a place. Fix run added: `test_an_industrial_lot_in_a_residential_scenario_names_what_to_remove` (real `quiet_residential_haven` start with an industrial parcel: exact new toast text, severity 1, player words) and `test_a_building_that_is_already_gone_is_refused_with_its_last_place` (relocate on an instance not in the registry: exact notice text, severity 1, focus equal to `instance.transform.origin`, registry unchanged).
- Commands run and real results:

| Command | Real result | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 542 scripts, 0 parse failures` — `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh ux14_messages` | `test_ux14_messages.gd 200 assertions, 0 failures` — `test.sh: OK` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 899 assertions, 0 failures` — `test.sh: OK` | 0 |
| **Fix run** `bash scripts/check.sh` | `check: 542 scripts, 0 parse failures` — `check.sh: OK (project parse)` | 0 |
| **Fix run** `bash scripts/test.sh ux14_messages` | `test_ux14_messages.gd 231 assertions, 0 failures` — `test.sh: OK` (15 test functions) | 0 |
| **Fix run** `bash scripts/test.sh architecture` | `test_architecture.gd 899 assertions, 0 failures` — `test.sh: OK` | 0 |
| **Fix run** `bash scripts/test.sh scenarios` | `test_scenarios.gd 288 assertions, 0 failures` — `test.sh: OK` | 0 |
| **Fix run** `bash scripts/test.sh building_math` | `test_building_math.gd 426 assertions, 0 failures` — `test.sh: OK` | 0 |
| **Fix run** `bash scripts/test.sh bc61_workflows` | `test_bc61_workflows.gd 308 assertions, 0 failures` — `test.sh: OK` | 0 |
| **Fix run** `bash scripts/test.sh cp43_lot_access` | `test_cp43_lot_access.gd 102 assertions, 0 failures` — `test.sh: OK` | 0 |
| `bash scripts/test.sh building_math` | `test_building_math.gd 426 assertions, 0 failures` | 0 |
| `bash scripts/test.sh zoning` | `test_zoning.gd 312 assertions, 0 failures` | 0 |
| `bash scripts/test.sh road_math` | `test_road_math.gd 423` + `test_road_math_rings.gd 47` = 470 assertions, 0 failures | 0 |
| `bash scripts/test.sh interaction` | `test_interaction.gd 326 assertions, 0 failures` | 0 |
| `bash scripts/test.sh cp43_lot_access` | `test_cp43_lot_access.gd 102 assertions, 0 failures` | 0 |
| `bash scripts/test.sh bc44_boundaries` | `test_bc44_boundaries.gd 387 assertions, 0 failures` | 0 |
| `bash scripts/test.sh bc51_transactions` | `test_bc51_transactions.gd 333 assertions, 0 failures` | 0 |
| `bash scripts/test.sh bc21_studio` | `test_bc21_studio.gd 409 assertions, 0 failures` | 0 |
| `bash scripts/test.sh bc61_workflows` | `test_bc61_workflows.gd 308 assertions, 0 failures` | 0 |
| `bash scripts/test.sh bc63_hud_workflows` | `test_bc63_hud_workflows.gd 303 assertions, 0 failures` | 0 |
| `bash scripts/test.sh bc64_creator_integration` | `test_bc64_creator_integration.gd 326 assertions, 0 failures` | 0 |
| `bash scripts/test.sh` (full suite, retry) | Reached and passed 63 test files through `test_cp54_hud_polish.gd`, all `0 failures` (including `test_architecture.gd 899/0` and `test_building_math.gd 426/0`). Then `test_cp55_invariants.gd` fuzz ran at about 12–14 s per boundary (`cp55 fuzz: 50/300 boundaries, 677163 ms`) and did not finish in practical time; I stopped it. No full-suite exit code. This matches UX1.5's recorded slowness for the same test (`25/300 boundaries, 319398 ms`). Every remaining file after `cp55_invariants` was not reached by the full run; the changed suites among them were rerun individually above and passed. | not finished (stopped) |
| First full-suite attempt (before fixes) | Timed out at 295 s in `test_cp55_invariants.gd`; `test_architecture.gd` had 4 failures from my interim `push_warning("Class._private(): …")` strings and `test_building_math.gd` had 1 failure because its spy only watched `EventBus.toast`. Fixed both; the retry above shows both passing. | timed out |

- Visual check: windowed — `WINDOWED CHECKS=35 FAILURES=0`, exit 0, 1600×900 Vulkan Forward+ through `scripts/godot.sh`, real `scenes/Main.tscn`. Five rewritten failures were provoked through their real tool/command paths and each notice card showed its exact text plus the **Show me** button (the card reported `has_focus_point() == true`): lot over a road, building too big for its lot, road that cannot join at 30°, prop off the map, out of money on a road. Screenshots: `UX1.4.lot_over_road.png`, `UX1.4.building_too_big.png`, `UX1.4.road_cannot_join.png`, `UX1.4.prop_off_lot.png`, `UX1.4.not_enough_money.png`. A temporary driver under `agent-runs/usability/wave-1/` was deleted after the run (the `.gdignore` folder is ignored by Godot; the driver was loaded dynamically because `-s` scripts compile before autoloads register). I did not click **Show me**; focus presence is asserted headlessly and via the card button. **Note:** this 1600×900 run happened before UX1.3's uncommitted `ui/chrome/toast_stack.gd` change (mtime 18:23) landed; see the fix-run visual check below.
- **Fix-run visual check (1280×720, windowed) — historical FAIL, resolved by the UX1.3 wrapped-card fix; see `UX1.4.check.md` §2 for the passing re-run:** run with `scripts/godot.sh` in a real window (`DisplayServer=Windows`, `window=(1280,720)`, `root=(1280,720)`, Vulkan Forward+ AMD RX 9060 XT), isolated `APPDATA`/`LOCALAPPDATA`, real `scenes/Main.tscn` + real HUD, `--no-title --scenario=quiet_residential_haven` (ScenarioRoot starts the residential-only scenario). The driver added an industrial parcel to the live `ParcelManager` and called `ScenarioService._check_constraints(active_def)`: the toast signal fired with the new text `This scenario doesn't allow industrial lots. Remove the industrial lots to meet the scenario rules.` (severity 1). It then committed `RelocateBuildingCommand` on a `BuildingInstance` not in the live `BuildingRegistry`: the command refused and `notice_posted` fired with `That building is no longer there. Pick another building.`, severity 1, focus `(20, 0, 20)`. **However, no card appeared on screen for either notice** (`ToastStack.get_toast_count()` stayed 0), so the two required screenshots could not show the cards. Result: `WINDOWED CHECKS=19 FAILURES=2`, exit 1. Screenshots saved and viewed: `UX1.4.fixed_industrial_lots_1280x720.png` and `UX1.4.fixed_relocate_focus_1280x720.png` show the live 1280×720 HUD and district (the second includes the added industrial lot) but no notice card. Root cause (outside UX1.4's write grant, `ui/**` is forbidden): UX1.3's uncommitted `ui/chrome/toast_stack.gd:fit()` caps content height and evicts the oldest non-sticky card synchronously inside `push_notice()` right after `_column.add_child(card)`, before the container lays the card out. For an autowrapped `ToastCard` label, `Label.get_minimum_size()` is evaluated at width 0/1 (height ~1527 px for the 99-char industrial message; the 56-char gone-building message wraps too), which exceeds `max_content` (690 logical px in this run), so the just-added card is evicted; short one-line messages (`Short notice.`) survive (count 1). Confirmed with an isolated headless probe on a fresh `HUDRoot` at 1280×720: long message count 0, gone-building message count 0, short message count 1. Exact check for the integrator: in `ToastStack.push_notice`, lay out the card before the height cap evicts it (for example defer the first `fit()` until after the card has its width, or compute the card's minimum height at the target label width before comparing with `max_content`), then re-run this windowed check; `tests/test_ux13_notices.gd` has no wrapped-message case and should gain one. Temporary bootstrap/body/probe scripts were deleted after the run; the two stale screenshots were deleted at wave close (the windowed evidence is `UX1.4.check.md` §2: `WINDOWED CHECKS=37 FAILURES=0`, exit 0, both cards visible on screen).
- Contract requests: none. No frozen signature changed. Additive static helpers are listed under Interface handoffs.
- Known gaps: the round-1 full-suite gap is closed by the round-2 check (`UX1.4.check.md` §1: `bash scripts/test.sh` exit 0, 114 test files, 55,914 assertions, 0 failures); old messages in files outside the grant remain (listed at the end).

## Inventory: before → after

### Shared "not enough money" wording
All money refusals use one sentence, whole § (cents dropped, never shown), severity 1, with the failure's location as `focus` where one exists:
`Not enough money: this costs §X and you have §Y.`

Used by `RoadCommand.gd`, `ZoneCommand.gd`, `PlacePropCommand.gd`, `PlaceBuildingCommand.gd` (`not_enough_money_text`), `RelocateBuildingCommand.gd`, `StudioLotContext.gd`, `ApplyLotEditCommand.gd`.

### `systems/roads/RoadCommand.gd`
| Before | After | Channel / focus |
|---|---|---|
| `EventBus.toast.emit(1, plan.reason or "Road placement refused.")` | `RoadTool.player_reason(plan.reason)` (mapped; fallback "A road can't be placed here. Pick another start or end point.") | `notice_posted`, severity 1, focus `end_position` or `start_position` |
| `EventBus.toast.emit(2, "Not enough funds: %s needed." % format_cents(charge))` | `"Not enough money: this costs §X and you have §Y."` (whole §) | `notice_posted`, severity 1, focus plan |
| `EventBus.toast.emit(2, "Road placement failed.")` | `push_warning("RoadCommand.execute(): apply_plan refused the plan.")` + "The road changed while this road was being placed. Try again." | `notice_posted`, severity 1, focus plan |

### `systems/roads/RoadTool.gd` — toasts, preview reasons and `player_reason`
| Before | After | Channel / focus |
|---|---|---|
| `toast(0, "Roads: %s" % mode)` | "Road shape set to %s." | `_notify` / `notice_posted`, severity 0 |
| `toast(0, "Roads: %s degree steps" % angle)` | "Road angle set to %s." | `notice_posted`, severity 0 |
| `toast(0, "Roads: %s" % label)` | "Road type set to %s." | `notice_posted`, severity 0 |
| `toast(1, "Pick the loose end of a street to move it.")` | "Click the loose end of a street to move it." | `notice_posted`, severity 1, focus hit point |
| `toast(1, "Disconnect driveways before moving their road.")` | "This road has driveways. Disconnect them before moving the road." | `notice_posted`, severity 1, focus hit point |
| `toast(1, "Move end works on straight roads. Redraw this curve to change its bend.")` | "You can only move the end of a straight road. Redraw this curve to change its bend." | `notice_posted`, severity 1, focus hit point |
| preview reason "Choose a road up to 16.8 m." | "This road is too wide to replace a street. Choose a road up to 16.8 m wide." | preview `get_cost_preview().reason` |
| preview reason "Disconnect driveways before changing their road." | "This road has driveways. Disconnect them before changing the road type." | preview reason |
| preview reason "Already this road type." | "This road already has that type. Pick another road type." | preview reason |
| preview reason "Roads changed. Pick an end again." | "The road changed. Pick an end point again." | preview reason |
| preview reason "Point at a road to change its type." | unchanged (already plain) | preview reason |
| `toast(2, "Road network is not ready.")` in `_arm` | `push_warning("RoadTool: no road network is available.")` + "That tool isn't available in this game." | `notice_posted`, severity 1, focus hit position if `Vector3` |
| `_reason = "Road network is not ready."` in `_refresh` | `_reason = ""`; one developer `push_warning("RoadTool: no road network is available.")`; commit uses "Click a start point first." with no focus | preview reason cleared; notice on commit |
| raw `plan.reason` / "Road placement refused." | `player_reason(raw, "This road can't be placed here. Pick another start or end point.")` | preview reason and commit notice |
| `toast(1, _reason or "Click a start point first.")` | same text mapped; fallback "Click a start point first." | `notice_posted`, severity 1, focus `_end` when armed |
| `toast(2, "No profile library.")` | `push_warning("RoadTool: no profile library is available.")` + "That tool isn't available in this game." | `notice_posted`, severity 1 |
| `toast(2, "Could not save the profile (error %d).")` | `push_warning("RoadTool: save failed with error %d." % error)` + "Couldn't save the road type. Check that the disk has space, then try again." | `notice_posted`, severity 2 |
| `toast(0, "Profile saved to %s." % RoadProfileLibrary.USER_DIR)` | "Road type saved. Pick it from the road type list to use it again." (no path) | `notice_posted`, severity 0 |

`RoadTool.player_reason` mapping (shared with `RoadCommand`):
| Raw network reason prefix | Player message |
|---|---|
| `Angle too acute` | "Roads must join at 45° or wider. Move the end point." |
| `Road too short` | "Roads need to be at least 2 m long. Drag farther." |
| `Outside the district` | "Roads must stay inside the district. Move the end point inside the map." |
| `Too close to an existing junction` | "This is too close to a junction. Leave at least 2 m before the next corner." |
| `Elevation mismatch` | "The road ends at a different height from the street. Route it to level ground or another point." |
| `A road cannot loop back` | "A road can't end where it started. Pick another end point." |
| `Road too wide` | "This road is too wide for a street. Choose a road up to 16.8 m wide." |
| `Road profile has no width` | "Pick a road type with lanes or a sidewalk." |
| `No road profile` | "Pick a road type first." |
| `The road changed` | "The road changed while this road was being placed. Try again." |
| unknown | raw text (all current `RoadNetwork` plan reasons are covered above) |

### `systems/zoning/ZoneCommand.gd`
| Before | After | Channel / focus |
|---|---|---|
| (silent refusal) duplicate/overlap in batch | "This spot already has a lot or overlaps one. Try the next open space." | `notice_posted`, severity 1, focus parcel centroid |
| (silent refusal) `register_batch_deferred` fails | "Some lots in this row can't be placed. Try a shorter row or a smaller lot." | `notice_posted`, severity 1, focus first parcel |
| `toast(1, "Not enough funds. Try a shorter row.")` | shared "Not enough money: this costs §X and you have §Y." | `notice_posted`, severity 1, focus first parcel |
| `toast(1, "That lot already exists.")` | "This lot is already on the map. Try a clear spot." | `notice_posted`, severity 1, focus snapshot centroid |
| `toast(2, "Cannot place this lot.")` | "Lots can't overlap a road or another lot. Try a clear spot." | `notice_posted`, severity 1, focus placed parcel |
| `toast(1, "Not enough funds for this lot.")` | shared "Not enough money: this costs §X and you have §Y." | `notice_posted`, severity 1, focus snapshot |

### `systems/zoning/ParcelTool.gd`
| Before | After | Channel / focus |
|---|---|---|
| `toast(1, "A lot needs at least three corners.")` | "A lot needs at least three corners. Add another corner." | `notice_posted`, severity 1, focus vertex centroid |
| stamp obstacle "Move inside the map" | "This spot is outside the map. Move the lot inside the district." | preview reason |
| stamp obstacle "Move inside a community" | "Lots must be inside a community. Move the lot into one, or draw a community first." | preview reason |
| stamp obstacle "Lot occupied · try the next space" | "This spot already has a lot. Try the next open space." | preview reason |
| stamp obstacle "Move clear of the street" | "Lots can't overlap a street. Move the lot off the road." | preview reason |
| stamp obstacle "Increase the lot size" | "This lot is too small. Increase the lot size or drag a larger area." | preview reason |
| `toast(1, _stamp_error or "Try a shorter row or a smaller lot.")` | `_stamp_error` or "This row can't be placed here. Try a shorter row or a smaller lot." | `notice_posted`, severity 1, focus first stamp or cursor |
| `toast(2, "Parcel registry is not ready.")` | `push_warning("ParcelTool: no parcel manager is available.")` + "That tool isn't available in this game." | `notice_posted`, severity 1, focus raw polygon |
| `toast(1, "Lots go inside a zoned community. Zone one in Community mode first.")` | "Lots must be inside a community. Draw one in Community mode first." | `notice_posted`, severity 1, focus raw polygon |
| `toast(1, "No free land there.")` | "No free land there. Lots can't overlap a road or another lot. Try a clear spot." | `notice_posted`, severity 1, focus raw polygon |
| `toast(1, "Lot too small.")` (3 paths) | "This lot is too small. Drag a larger area." | `notice_posted`, severity 1, focus raw polygon |
| `toast(0, "No lots there.")` | "There are no lots there. Drag over a lot to remove it." | `notice_posted`, severity 1, focus shape |
| `toast(0, "No road edge here.")` | "No road edge here. Point at the curb of a road." | `notice_posted`, severity 1, focus cursor |
| `toast(1, _edit_reason())` / `"Redraw this lot."` fallback | mapped `_edit_plan` reason, or "This lot edit isn't allowed. Try another edit.", or "Select a lot outline to edit." when no plan | `notice_posted`, severity 1, focus edit polygon/before centroid |
| `toast(1, "Part of %s. Edit it in the planner")` | "This lot belongs to %s. Edit it in the community planner." (community action request kept) | `notice_posted`, severity 1, focus parcel centroid |

`ParcelTool.player_lot_reason` mapping:
| Raw lot-policy reason prefix | Player message |
|---|---|
| `The footprint is not a valid outline`, `No building outline`, `Shell ` | "This design's outline is broken. Fix it in the Studio, then try again." |
| `The lot outline is not a valid closed shape` | "This lot outline is not a valid closed shape. Redraw it without crossing lines." |
| `The lot would be smaller than`, `The lot would be too small` | "This lot is too small. Drag a larger shape or merge lots." |
| `The lot changed since` | "The lot changed while you were editing it. Start the edit again." |
| `The target lot is no longer available`, `The target lot has no outline` | "This lot is no longer there. Pick a lot again." |
| `Outside the district` | "Part of this lot is outside the district. Move it inside the map." |
| `Lots go inside a zoned community` | "This lot would be outside a community. Move it inside a community." |
| `This parcel does not allow a`, `The building use does not match` | "This lot's zone doesn't allow this building. Pick a lot in another zone." |
| `The building is above the height limit`, ends `height limit.` | "This building is taller than the lot allows. Lower it or pick another lot." |
| `Too close to a road`, `Overlaps a road` | "This lot would overlap a road. Move it back from the street." |
| `Overlaps a neighboring lot` | "This lot would overlap a neighboring lot. Move it away from the other lot." |
| `Overlaps an existing building`, `Overlaps a building` | "This lot would overlap a building. Move the lot or remove the building first." |
| `The building is outside the redrawn lot`, `The building is outside the target lot` | "A building would be outside the new lot. Redraw the lot to include it, or move the building first." |
| `No road frontage`, `No road access` | "This lot would be too far from a road. Redraw it closer to the street." |
| `The lot outline cannot be changed` | "This lot outline can't be changed. Try another edit." |
| `The site outline is not a valid closed shape` | "The yard outline is not a valid closed shape. Redraw it without crossing lines." |
| `Site work leaves the lot`, `The building crosses the` | "Part of the building or yard would be outside the lot. Adjust the lot outline or move the building first." |
| unknown | raw text |

### `systems/zoning/CommunityTool.gd` and `systems/zoning/CommunityCommand.gd`
| Before | After | Channel / focus |
|---|---|---|
| Tool `toast(1, "Drag out an area at least %d m on a side.")` | "Drag out a square at least %d m on each side." | tool `notice_posted`, severity 1, focus drag point |
| Tool `toast(2, "Parcel registry is not ready.")` | `push_warning("CommunityTool.zone(): no parcel manager is available.")` + "That tool isn't available in this game." | tool `notice_posted`, severity 1, focus polygon centroid when non-zero |
| Tool `toast(0, "No community there.")` | "There's no community there. Click inside a community to remove it." | tool `notice_posted`, severity 0, focus point |
| Command `toast(2, "Parcel registry is not ready.")` | `push_warning("CommunityCommand.execute(): no parcel manager is available.")` | developer warning only, no notice |
| Command `toast(1, "Community too small (25 m² minimum).")` | "A community needs to be at least 25 m². Drag out a larger area." | command `notice_posted`, severity 1, focus polygon centroid |
| Command `toast(0, "No community there.")` | "There's no community there. Click inside a community to remove it." | command `notice_posted`, severity 0 |
| Command `toast(1, "Remove the lots in %s first.")` | "This community still has lots. Remove them first, then try again." or "The community %s still has lots. Remove them first, then try again." when named | command `notice_posted`, severity 1, focus polygon centroid when non-zero |

### `systems/terrain/TerrainTool.gd`
| Before | After | Channel / focus |
|---|---|---|
| `toast(1, "Point at the ground to sculpt terrain.")` | "Click the ground to sculpt terrain." | toast kept (info hint) |
| `toast(2, "Terrain is not ready yet.")` | `push_warning("TerrainTool.begin_stroke(): no terrain canvas is available.")` + "That tool isn't available in this game." | `notice_posted`, severity 1, focus stroke point |

### `systems/scenarios/ScenarioService.gd`
| Before | After | Channel / focus |
|---|---|---|
| `toast(2, "Scenario '%s' is not in the catalog." % scenario_id)` | `push_warning("ScenarioService.start_scenario(): scenario '%s' is not in the catalog." % scenario_id)` | developer warning only, no toast/notice (Main already tells the player) |
| `toast(0, "Objective complete: %s" % label)` | "Objective complete: %s." | toast kept |
| `toast(0, "Scenario complete: %s" % _active.name)` | "Scenario complete: %s." | toast kept |
| `toast(1, "This scenario is residential: no industrial lots.")` | "This scenario doesn't allow industrial lots. Remove the industrial lots to meet the scenario rules." | toast kept (fix run: object to remove is explicit) |

### `systems/interaction/props/`
| File / Before | After | Channel / focus |
|---|---|---|
| `PlacePropCommand`: `toast(2, "That prop is not in the catalogue.")` | "That prop isn't available. Pick a different prop." | `notice_posted`, severity 1, focus record position |
| `PlacePropCommand`: `toast(1, "Not enough funds for a %s: need %s.")` | shared "Not enough money: this costs §X and you have §Y." (whole §); `insufficient_funds` still emitted | `notice_posted`, severity 1, focus record position |
| `PlacePropCommand`: add_prop fails after refund (was silent) | "That prop couldn't be placed here. Pick another spot." (refund kept) | `notice_posted`, severity 1, focus record position |
| `RemovePropCommand`: `toast(1, "That prop is already gone.")` | "That prop is already gone. Pick another prop." | `notice_posted`, severity 1, focus record position |
| `PropTool`: invalid preview fallback "Cannot place that prop here." | fallback "That prop can't go there. Pick another spot." or preview reason | `notice_posted`, severity 1, focus preview position |
| `PropTool`: `toast(2, "Prop storage is not ready.")` in `commit` | `push_warning("PropTool.commit(): no prop storage is available.")` + "That tool isn't available in this game." | `notice_posted`, severity 1, focus preview position |
| `PropTool` preview: "That is in the water." | "Props can't go in the water. Place it on dry land." | preview reason / commit notice |
| `PropTool` preview: "Something is already there." (building) | "A building is already there. Pick an empty spot." | preview reason / commit notice |
| `PropTool` preview: "That is on the road." | "Props can't go on the road. Place it beside the street." | preview reason / commit notice |
| `PropTool` preview: "Prop storage is not ready." | developer warning once (`"PropTool: no prop storage is available."`) + "Props aren't available in this game." | preview reason |
| `PropTool` preview: "Something is already there." (another prop) | "Another prop is already there. Pick an empty spot." | preview reason / commit notice |
| `PropTool` preview: "This lot is full (%d props)." | "This lot is full. Remove a prop or place it somewhere else." | preview reason / commit notice |
| `PropTool` preview: "This lot has enough %ss." | "This lot can't take another %s. Remove one or pick another spot." | preview reason / commit notice |
| `PropTool` preview: "The district has enough loose props (%d)." | "The district has enough loose props: %d is the limit. Remove one or place it inside a lot." | preview reason / commit notice |
| `PropTool` preview: "Outside the district." | "That spot is outside the district. Move the prop inside the map." | preview reason / commit notice |

### `systems/building_editor/PlaceBuildingCommand.gd` and `RelocateBuildingCommand.gd`
| Before | After | Channel / focus |
|---|---|---|
| Place invalid shell `toast(2, "That shell is not valid and cannot be placed.")` | "This design can't be placed. Fix its walls in the Studio, then try again." | `notice_posted`, severity 1, focus instance origin |
| Place `toast(1, "Not enough funds for %s: need %s.")` | shared "Not enough money: this costs §X and you have §Y." | `notice_posted`, severity 1, focus instance origin |
| Place `toast(1, "That lot could not take the building.")` | "This lot can't take this building. Pick another lot or change the design." | `notice_posted`, severity 1, focus instance origin |
| Place registry add fails (was silent after refund) | "This building couldn't be placed here. Try again." (refund kept) | `notice_posted`, severity 2, focus instance origin |
| Place gate warnings: "This placement has warnings to acknowledge." | "This placement has warnings. Review them, then confirm the placement." | `notice_posted`, severity 1, focus instance origin |
| Place live gate refusal (severity 2) "The lot does not allow this placement." | mapped reason, fallback "This lot can't take this building. Pick another lot or change the design." | `notice_posted`, severity 1, focus instance origin |
| Relocate gone `toast(1, "That building is already gone.")` | "That building is no longer there. Pick another building." | `notice_posted`, severity 1, focus instance origin |
| Relocate invalid `toast(2, "That shell is not valid and cannot be moved.")` | "This design can't be moved. Fix its walls in the Studio, then try again." | `notice_posted`, severity 1, focus instance origin |
| Relocate `toast(1, "Not enough funds to relocate %s: need %s.")` | shared "Not enough money: this costs §X and you have §Y." | `notice_posted`, severity 1, focus target origin |
| Relocate `toast(1, "That spot cannot take the building.")` | "This spot can't hold the building. Pick another spot." | `notice_posted`, severity 1, focus target origin |
| Relocate gate warnings "This move has warnings to acknowledge." | "This move has warnings. Review them, then confirm the move." | `notice_posted`, severity 1, focus target origin |
| Relocate live gate refusal (severity 2) "The lot does not allow this move." | mapped reason, fallback "This lot can't take the building. Pick another lot or change the design." | `notice_posted`, severity 1, focus target origin |
| Both `_gate_reason` raw reason/fallback | `PlaceBuildingCommand.player_reason(raw, fallback)` | shown in above notices |

`PlaceBuildingCommand.player_reason` mapping (shared with `RelocateBuildingCommand`, `StudioLotContext`, `ApplyLotEditCommand`):
| Raw reason prefix / rule | Player message |
|---|---|
| `The footprint is not a valid outline`, `No building outline`, `Shell ` | "This design's outline is broken. Fix it in the Studio, then try again." |
| `Close the outer walls` | "Close the outer walls first, then try again." |
| `No blueprint selected` | "Pick a design first." |
| `Outside the district` | "This spot is outside the district. Move it inside the map." |
| `The target lot is no longer available`, `The target lot has no outline` | "This lot is no longer there. Pick a lot again." |
| `The lot changed since`, `The lot changed.` | "This lot changed. Pick the lot again and retry." |
| `The lot or building changed` (with Review) | "The lot or building changed. Check the new price, then apply again." |
| `The road changed since`, `The road profile changed`, `The road changed.`, `curb plan was prepared` | "The road changed. Check the new price, then apply again." |
| `Site too steep to build on` | "The ground is too steep here. Pick a flatter spot or level the terrain." |
| `Overlaps an existing building` | "This overlaps another building. Move it, or remove the other building first." |
| `Too close to an existing building` | "This is too close to another building. Move it farther away." |
| `Too close to a road`, `Overlaps a road` | "This building is too close to a road. Move it back from the street." |
| `Overlaps a neighboring lot` | "This overlaps a neighboring lot. Move it back onto your lot." |
| `Buildings go inside a zoned community` | "Buildings must be inside a community. Draw one in Community mode first." |
| `This parcel does not allow a`, `The building use does not match` | "This lot's zone doesn't allow this building. Pick a lot in another zone." |
| `The building is outside the redrawn lot`, `The building is outside the target lot` | "Part of this building is outside the lot. Move it onto the lot, or merge lots." |
| `The building crosses the` | "This building crosses the setback line. Move it back from the lot edge." |
| `Site work leaves the lot` | "The yard or driveway goes past the lot edge. Shrink it or move it inside the lot." |
| `The site outline is not a valid closed shape` | "The outline of the yard is not a valid closed shape. Redraw it without crossing lines." |
| `The driveway outline is not a valid closed shape` | "The driveway outline is not a valid closed shape. Redraw it without crossing lines." |
| `The lot outline is not a valid closed shape` | "This lot outline is not a valid closed shape. Redraw it without crossing lines." |
| `The building is above the height limit`, ends `height limit.` | "This building is taller than the lot allows. Lower it or pick another lot." |
| `No road access`, `No road frontage` | "This lot has no road nearby. Pick a lot closer to a road." |
| `The driveway cannot reach both`, `The driveway does not connect`, `The driveway does not reach` | "The driveway doesn't reach the building and the road. Connect it, then try again." |
| `The lot would be too small`, `The lot would be smaller than` | "This lot is too small for that building. Pick a smaller design or merge lots." |
| `The garage does not face` | "The garage doesn't face the street. Turn the building or pick another design." |
| `The hardscape does not fit` | "The yard or driveway doesn't fit inside the lot. Shrink it or make the lot bigger." |
| `The driveway plan is` | "The driveway couldn't be built here. Try another spot or redraw the lot." |
| `The lot outline cannot be changed` | "This lot outline can't be changed. Try another edit." |
| `No road network is available` | "There are no roads yet. Build a road first." |
| `This road has no curb to cut` | "This road has no curb here. Pick a street with a sidewalk." |
| `This road has no sidewalk on that side` | "This side of the road has no sidewalk. Pick the other side." |
| `The driveway approach is parallel` | "The driveway must leave the road at an angle. Turn it toward the lot." |
| `The curb cut is too close to a junction` | "The driveway is too close to a junction. Move it away from the corner." |
| `The curb cut no longer fits`, `The curb cut interval`, `The curb plan interval` | "The road changed and the driveway no longer fits. Redraw the driveway." |
| `The driveway is narrower than` | "The driveway is too narrow. Make it wider." |
| `The driveway is wider than` | "The driveway is too wide. Make it narrower." |
| `The driveway approach is too oblique` | "The driveway is at too sharp an angle. Turn it toward the lot." |
| `The driveway must leave the road`, `The driveway approach has no direction`, `The road direction is not available` | "The driveway couldn't be placed. Redraw it from the road to the lot." |
| `The curb cut overlaps another driveway` | "This driveway overlaps another driveway. Move it along the curb." |
| `A curb plan with this id`, `A curb plan with this` | "A driveway already uses this spot. Try another spot." |
| `Could not allocate a curb plan`, `The curb plan is not a valid plan` | "The driveway couldn't be created. Redraw it and try again." |
| `The road for this driveway no longer exists` | "This road is gone. Pick another street for the driveway." |
| `The curb could not be cut` | "The curb couldn't be cut. Pick another spot along the road." |
| `No street data`, `No usable curb`, `The street snapshot has no curb`, `The connection point is on the road side`, `No driveway end reaches`, `The curb is out of reach`, `The curb apron is not usable`, `The nearest curb`, `The driveway end`, `The apron ` | "The driveway doesn't reach the road cleanly. Redraw it from the building to the street." |
| `The path needs`, `The path could not`, `The path folds` | "The driveway path can't be drawn that way. Redraw it from the building to the street." |
| `Not enough funds` | "This costs more than you have. Pick a cheaper option or add funds." (callers use the shared money sentence whenever cost and balance are known) |
| unknown / empty | caller fallback, else raw |

### `systems/building_editor/StudioLotContext.gd`
All `_notify` calls post `notice_posted` with focus = parcel centroid or instance origin when present.
| Before | After |
|---|---|
| `toast(1, "Apply a shell to this lot before moving it.")` | "Place a building on this lot before moving the lot." |
| `toast(1, "The lot outline is not a valid closed shape.")` | "This lot outline is not a valid closed shape. Redraw it without crossing lines." |
| `toast(1, "The quote changed. Review it and apply again.")` | "The price changed. Check the new price, then apply again." |
| `toast(1, quote.reason or "This lot edit cannot be applied.")` | `player_reason(quote.reason)`, fallback "This lot change can't be applied. Change the design or the lot, then try again." |
| `toast(1, "The lot changed. Review the new quote, then apply again.")` | "The lot changed. Check the new price, then apply again." |
| `toast(1, "Nothing changed.")` | "Nothing changed. Edit the building or the lot first." |
| `toast(2, quote.reason or "That lot edit is not possible.")` | mapped, severity 1, fallback "This lot change can't be done. Change the design or the lot, then try again." |
| `toast(1, quote.reason or "This lot edit has warnings to acknowledge.")` | mapped, severity 1, fallback "This lot change has warnings. Review them, then apply again." |
| `toast(1, "The lot or building changed. Review the quote and apply again.")` | "The lot or building changed. Check the new price, then apply again." |
| `toast(1, "Not enough funds: need %s.")` | shared "Not enough money: this costs §X and you have §Y." (whole §) |
| quote reason `"Draw a closed exterior first."` | unchanged (already plain) |
| `_merged_issues`: quote/session issue `reason` fields | mapped through `PlaceBuildingCommand.player_reason(raw, raw)` before HUD shows them |

### `systems/building_editor/ApplyLotEditCommand.gd`
`_toast` now posts `notice_posted` with focus = target footprint centroid, target origin or parcel centroid when available; every reason string is mapped through `PlaceBuildingCommand.player_reason` with a friendly fallback.
| Before | After |
|---|---|
| `toast(2, "The building registry is not available.")` | `push_warning("ApplyLotEditCommand: no building manager is available.")` + severity 1 "That tool isn't available in this game." |
| `toast(2, "The lot outline could not be restored. Nothing was undone.")` | "The lot outline couldn't be restored, so nothing was undone. Try undoing again." |
| `toast(2, "The driveway could not be removed. Nothing was undone.")` | "The driveway couldn't be removed, so nothing was undone. Try undoing again." |
| `toast(2, "That building id is already in use.")` | severity 1 "That building already exists. Try placing it again." |
| `toast(1, "The road changed since this curb plan was prepared. Review the quote and apply again.")` | "The road changed. Check the new price, then apply again." |
| `toast(1, "The lot or building changed. Review the quote and apply again.")` | "The lot or building changed. Check the new price, then apply again." |
| `toast(2, _reason_of(fresh, "That lot edit is not possible."))` | severity 1 mapped, fallback "This lot change can't be done. Change the design or the lot, then try again." |
| `toast(1, _reason_of(fresh, "This lot edit has warnings to acknowledge."))` | mapped, fallback "This lot change has warnings. Review them, then apply again." |
| `toast(1, "The quote changed. Review it and apply again.")` | "The price changed. Check the new price, then apply again." |
| `toast(1, "Nothing changed.")` | "Nothing changed. Edit the building or the lot first." |
| `toast(1, "Not enough funds: need %s.")` | shared "Not enough money: this costs §X and you have §Y." (whole §) |
| `_apply_redo`: same site-stale and funds messages | same mapped text; redo funds path now also posts the shared sentence |
| `toast(1, "The city changed since this edit. Review the quote and apply again.")` | "The city changed. Check the new price, then apply again." |
| `toast(2, "The terrain could not be graded.")` | "The terrain couldn't be graded. Try a flatter spot." |
| `toast(2, "The buildings in the way could not be cleared.")` | "The buildings in the way couldn't be cleared. Remove them first, then try again." |
| `toast(2, "The lot could not take the building.")` | "The lot couldn't take the building. Pick another lot or change the design." |
| `toast(2, "The driveway could not be reversed; the charge stays.")` | "The driveway couldn't be reversed, so the charge stays. Reload your save if this keeps happening." |
| `toast(2, "No blueprint selected.")` (2 paths) | severity 1 "No design was picked. Pick a design, then try again." |
| `toast(2, "The new building has no id.")` | `push_warning("ApplyLotEditCommand: the new building has no id.")` + severity 2 "The new building couldn't be created. Try again." |
| `toast(1, "That building is no longer there.")` (2 paths) | "That building is no longer there. Pick another building." |
| `toast(2, "Unknown lot action.")` | severity 1 "That change isn't available. Pick another action." |
| `_site_refusal`: raw site reason / "The driveway could not be built." | `player_reason(raw)`, fallback "The driveway couldn't be built. Check the lot and try again." |
| `_building_failure`: "The building could not be changed." / "moved." / "placed." | "The building couldn't be changed. Try again." / "The building couldn't be moved. Try again." / "The building couldn't be placed. Try again." |
| `_boundary_failure`: raw boundary reason / "The lot outline could not be changed." | `player_reason(raw)`, fallback "The lot outline couldn't be changed. Try another edit." |
| `_reason_of`: raw quote reason | `PlaceBuildingCommand.player_reason(raw, fallback)` |

### `systems/building_editor/BuildingStudio.gd` (toast strings only; all still `EventBus.toast.emit` because the Studio has no world location)
| Before | After |
|---|---|
| resolve template fail: raw reason or "That template could not be opened." | `_friendly_reason(...)`, fallback "That design couldn't be opened. Pick another design from the list." |
| `"That design is no longer in the library."` | "That design is no longer saved. Pick another design from the list." |
| select variant: raw reason or "That variant cannot be shown." | `_friendly_reason(...)`, fallback "That version of the design can't be shown. Pick another version." |
| select colourway: raw reason or "That colorway cannot be shown." | `_friendly_reason(...)`, fallback "That colour choice can't be shown. Pick another colour." |
| layout change: raw reason or "That opening layout cannot be used." | `_friendly_reason(...)`, fallback "That window and door layout can't be used here. Pick another layout." |
| layout resolve: raw reason or "That opening layout cannot be shown." | `_friendly_reason(...)`, fallback "That window and door layout can't be shown. Pick another layout." |
| layout save: raw reason or "The layout was not saved." | `_friendly_reason(...)`, fallback "The window and door layout wasn't saved. Check that the disk has space, then try again." |
| duplicate variant: raw reason or "That variant cannot be duplicated." | `_friendly_reason(...)`, fallback "That version can't be copied. Save your own design first, then try again." |
| `"Saved %s and its template to the library."` | "Saved %s and its template. Find them in your designs." |
| `"Saved %s to the library."` | "Saved %s. Find it in your designs." |
| `"Could not duplicate %s (error %d)."` | `push_warning("BuildingStudio.duplicate_blueprint(): save failed with error %d." % error)` + "Couldn't save a copy of %s. Check that the disk has space, then try again." |
| variant choice save: raw reason or "The variant choice was not saved." | `_friendly_reason(...)`, fallback "Your version choice wasn't saved. Check that the disk has space, then try again." |
| template save: raw reason or "The template was not saved." | `_friendly_reason(...)`, fallback "The design wasn't saved. Check that the disk has space, then try again." |
| do/undo history refusal: raw `history.get_last_refusal()` | `_history_refusal_text`: legacy lossy/empty → "This design's walls can't be edited yet. Its real shape stays visible."; otherwise raw |
| `save_to_library`: "Saved %s to the library." | "Saved %s. Find it in your designs." |
| `_commit_save` blocked: "Cannot %s: %s" | `_save_refusal_text`: no stories → "The design has no stories yet. Draw its walls on a story, then save it again."; prop issue → "A placed prop is broken. Remove it, then save the design again."; story issue → "One story is damaged. Remove it or redraw its walls, then save again."; invalid blueprint → "The design still has a problem. Fix its walls, then try again."; fallback → "This design can't be saved yet. Fix the highlighted issues, then try again." |
| `_commit_save` save error: "Could not save %s (error %d)." | `push_warning("BuildingStudio: save failed with error %d." % error)` + "Couldn't save %s. Check that the disk has space, then try again." |
| `_reason_or_default` fallback: "the draft is not valid yet" | "Fix the highlighted issues, then try again." |
| `"Select one opening to remove."` | "Pick one window or door to remove." |
| `"That lot cannot be edited right now."` | "This lot can't be edited right now. Pick another lot." |
| `"Saved to your library. Start a Sandbox or Scenario to place it."` | "Saved to your designs. Start a Sandbox or Scenario to place it." |
| `_on_lot_applied`: "Lot edit applied. Undo restores the building and the lot." | unchanged (already plain) |
| geometry-lock toast: raw reason | `_editor_lock_text`: legacy lossy/empty → "This design's walls can't be edited yet. Its real shape stays visible." |

`_friendly_reason` raw-prefix mapping: `This design ships with the game` → "This design ships with the game. Save a copy to change it."; `This shell has no authored stories` / `A template needs authored stories` → "This shell has no rooms yet. Draw its walls, then save it again."; `This shell cannot become a template` → "This shell can't be saved as a design. Fix its walls, then try again."; `The design has no id yet` → "Save the design once before adding it to your designs."; `The library could not find` → "The design couldn't be saved. Try again."; `The saved template is not valid` → "This design's saved data is damaged. Save it again."; anything else/empty → caller fallback.

## Check fixes (UX1.4.check.md §4)
- **ISSUE-1 — ambiguous industrial-lot message:** `systems/scenarios/ScenarioService.gd:686` now emits `This scenario doesn't allow industrial lots. Remove the industrial lots to meet the scenario rules.` on the same `EventBus.toast.emit(1, ...)` channel. Rule, check order, severity and all other ScenarioService strings are unchanged. Covered by `test_an_industrial_lot_in_a_residential_scenario_names_what_to_remove` in `tests/test_ux14_messages.gd` (real `quiet_residential_haven` start with a fake `&"parcels"` service holding one industrial parcel; asserts exact toast text, severity 1 and `_check_player_words`).
- **ISSUE-2 — relocate-gone notice without focus:** `systems/building_editor/RelocateBuildingCommand.gd:81-86` now posts `"focus": instance.transform.origin` with the unchanged text, severity 1 and early `return false`; no branch or check moved. Covered by `test_a_building_that_is_already_gone_is_refused_with_its_last_place` in `tests/test_ux14_messages.gd` (valid `BuildingInstance` not in the registry, `CommandStack.commit` refuses, `_assert_notice` checks text/severity/player words/non-zero focus, focus equals the instance origin, registry count unchanged).
- **ISSUE-3 — wrong test count in the report:** this report now states the real count from `grep -c '^func test_' tests/test_ux14_messages.gd` = **15** and the real gate result `test_ux14_messages.gd 231 assertions, 0 failures`; `Files created` and `Tests added` were corrected.

## Interface handoffs (exact names and signatures)
- `static PlaceBuildingCommand.player_reason(text: String, fallback: String = "") -> String` (`systems/building_editor/PlaceBuildingCommand.gd`) — shared lot-policy/quote/curb/site reason mapper. Used by `RelocateBuildingCommand._gate_reason`, `StudioLotContext`, `ApplyLotEditCommand`.
- `static PlaceBuildingCommand.money_text(cents: int) -> String` — whole-§ formatter (cents dropped, never cents), matching HudFormat whole-§ style.
- `static PlaceBuildingCommand.not_enough_money_text(cost_cents: int, have_cents: int) -> String` — the one shared `"Not enough money: this costs §X and you have §Y."` sentence. Used by Relocate, StudioLotContext, ApplyLotEditCommand.
- `static RoadTool.player_reason(reason_text: String, fallback: String = "A road can't be placed here. Pick another start or end point.") -> String` — shared with `RoadCommand.execute()`.
- `static ParcelTool.player_lot_reason(reason_text: String, fallback: String = "This lot edit isn't allowed. Try another edit.") -> String` — lot-policy reason mapper for `ParcelTool` edit and geometry refusals.
- `EventBus.notice_posted` payloads carry the existing PLAN §3 keys only: `text: String`, `severity: int` (1 for player-fixable, 2 for real failures), `focus: Vector3` where the failure has a location (the existing `ToastCard` then offers **Show me**). No signal, key, or frozen signature changed.
- New private helpers (not public handoffs): `RoadTool._notify`, `RoadTool._warned_no_network`; `ZoneCommand._post_parcel_notice`, `_parcel_focus`, `_whole_money`, `_not_enough_money_text`; `ParcelTool._notify`, `_focus_at`, `_focus_of`; `CommunityTool._focus_at`, `_polygon_focus`; `CommunityCommand._focus`; `PropTool._warned_missing_field`; `PlaceBuildingCommand._post_notice`; `RelocateBuildingCommand._post_move_notice`; `StudioLotContext._notify`, `_focus_point`; `ApplyLotEditCommand._toast` (now notice), `_focus_point`; `BuildingStudio.StudioSession._friendly_reason`, `_history_refusal_text`, `_save_refusal_text`, outer `_editor_lock_text`.

## PLAN.md §1 findings
- Closed: **F11 outside utilities** for every granted file — player-facing toasts and reason strings in the grant state cause and next step in plain words; missing services are developer `push_warning`s with at most the generic "That tool isn't available in this game."; the catalog message in `ScenarioService` is a `push_warning` only; one shared whole-§ money sentence; located failures post `notice_posted` with `focus` and appropriate severity.
- Not in this grant (F11 remnants outside utilities): see Remaining work.
- F11 utilities half is closed by UX1.5; no other findings were in this prompt's scope.
- Fix run: F11 stays closed for the three changed items; the only fix-run blocker is the outside-grant UX1.3 `ToastStack.fit()` regression that drops wrapped notice cards (F9 area, `ui/**` is outside this task's write grant).

## Proposed contract requests
None. (Fix run: no contract request needed; no PLAN §3 name, signature, key or value set changed.) No frozen signature or PLAN §3 key changed; all helpers are additive public static functions inside granted files (handoffs above) and need no contract exception.

## Remaining work / known gaps
- Full-suite exit code is not available: `test_cp55_invariants.gd` fuzz is impractically slow in this environment (50/300 boundaries in 677 s; UX1.5 recorded the same); all 63 files before it passed with 0 failures and all changed suites were rerun individually with exit 0. Integrator should rerun `bash scripts/test.sh` after the wave settles (and investigate cp55 fuzz runtime separately).
- Files outside the write grant still contain old messages and must not be changed by this task: `systems/zoning/ParcelBoundaryEdit.gd` (`EventBus.toast.emit(1, … "Cannot redraw this lot.")`), `systems/community/**` (`CommunityCommitCommand.REFUSAL_FUNDS`, `CommunityReviseCommand.REFUSAL_FUNDS`, planner messages), `systems/building_editor/BuildingPlacer.gd` ("Not enough funds.", "No blueprint selected."), `PlaceBuildingTool.gd` ("Not enough funds for this building."), `LiveLotQuote.gd` ("The driveway plan is not ready."), `BuildingRoot.gd` ("The district has no lot manager yet."), `StudioFeatureTools.gd` raw refusal strings (one `EventBus.toast.emit` there), `systems/roads/SplitSegmentCommand.gd`, `RemoveRoadCommand.gd`, `RoadBatchPlanner.gd`, `TerrainCommand.gd`, `systems/zoning/RezoneCommand.gd` ("Not enough funds to rezone this lot.").
- `BuildingStudio` is limited to toast strings in this grant; its HUD strip (`tool_state()` / `tool_hint()`) can still surface raw `ExteriorAssembly` blocking/lock reasons and `StudioFeatureTools` refusals, and the "Save to Library" button label lives in the same file but is UI text outside the message scope. Follow-up should map those.
- `RoadTool.player_reason` and `ParcelTool.player_lot_reason` return the raw text for unknown future reasons (all current dependency reasons are mapped in the tables above); new reason strings added later must get a mapping.
- On the out-of-money path where only a raw quote reason says "Not enough funds" (no cost/balance available inside `player_reason`), the mapped text is "This costs more than you have. Pick a cheaper option or add funds." instead of the shared sentence; every caller that has cost and balance (`RoadCommand`, `ZoneCommand`, `PlacePropCommand`, `PlaceBuildingCommand`, `RelocateBuildingCommand`, `StudioLotContext`, `ApplyLotEditCommand`) uses the shared sentence.
- Windowed check verified the five required failures and the Show me button presence; it did not click Show me or run a full manual play-through. That run predates UX1.3's 18:23 change to `ui/chrome/toast_stack.gd`.
- **Blocker for the integrator (outside this fix's grant):** UX1.3's uncommitted `ui/chrome/toast_stack.gd` `fit()` cap evicts every autowrapped `ToastCard` synchronously in `push_notice()` before layout (`Label.get_minimum_size()` at width 0/1 is ~1527 px, > `max_content`), so both required fix-run 1280×720 screenshots show the live HUD with no card. The code fixes for ISSUE-1/ISSUE-2 are correct and covered headlessly (231/0), but the fix-run windowed check is blocked and `UX1.4.fix.done`/`UX1.4.done` record `FAIL` per the completion protocol. Exact check: see the fix-run Visual check bullet above; reproduce headlessly with `HUDRoot` + `layout_for_size(Vector2(1280,720))` + `stack.push_notice({"text": "That building is no longer there. Pick another building.", "severity": 1, "focus": Vector3(20,0,20)})` -> `get_toast_count()` is 0 while a short one-line notice stays 1.
