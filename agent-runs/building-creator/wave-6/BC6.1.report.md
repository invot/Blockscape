## BC6.1 — Connect district editing and templates to Studio: report

- Lane: B (Building Creator Wave 6)
- Baseline: `d2200a8`, tag `creator-wave-6-start`
- Status: **PASS**
- Writes: only the BC6.1 grant (`systems/building_editor/BuildingRoot.gd`, `BuildingStudio.gd`,
  `BuildingStudio.tscn`, `PlaceBuildingTool.gd`, `BlueprintLibrary.gd`, `StudioLotContext.gd`,
  `tests/test_bc61_workflows.gd`, generated `.uid` sidecars, `agent-runs/building-creator/wave-6/**`).
  `BuildingStudio.tscn` was not changed. No Git writes. Sibling changes intact.
- Temporary probe: `dev/bc61_live_probe.gd` and `.tscn` were created for the windowed check and
  deleted after the run. The screenshots are in `agent-runs/building-creator/wave-6/`. The remaining
  `dev/bc6_growth_*` files belong to BC6.2 and were not touched.

### 1. Files created

| File | What it is |
|---|---|
| `systems/building_editor/StudioLotContext.gd` | Live-lot transaction and snapshot: empty lot = new construction, occupied lot or placed building = revision; staged quote and `ApplyLotEditCommand`; move and boundary preview; advisory acknowledgement with revision stamp; no city write before Apply. |
| `systems/building_editor/StudioLotContext.gd.uid` | Godot 4.8 sidecar. |
| `tests/test_bc61_workflows.gd` | 10 tests, 227 assertions, local producer-neutral fixtures. |
| `tests/test_bc61_workflows.gd.uid` | Godot 4.8 sidecar. |

### 2. Files edited

| File | Change |
|---|---|
| `systems/building_editor/BuildingRoot.gd` | `edit_live_lot` route; `open_live_lot`; `get_studio`; `get_display_root`; `make_place_tool`; `activate_place_tool`; `relocate`; district input block while the Studio is open; off-lot `edit_live_lot` falls back to the isolated Studio. |
| `systems/building_editor/BuildingStudio.gd` | `StudioSession` template endpoints (`open_template`, `open_library_blueprint`, `select_variant`, `select_colorway`, `set_opening_layout`, `duplicate_variant`, `save_template`, `duplicate_blueprint`, `save_and_place`, `template_snapshot`); live mode presentation; RTS camera save/frame/restore; Esc only during the live gesture; `_adopt_blueprint` selects the `templates` tab after `end_gesture()`; `_on_document_changed` skips `_reproject()` when the source shell is not `legacy_exact` and the geometry signature is unchanged. |
| `systems/building_editor/PlaceBuildingTool.gd` | W5 `LiveLotQuote` quote and `ApplyLotEditCommand` commit; optional `site_plan`, `lot_id`, accepted advisories, `from_parcel_id`; `acknowledge_advisories() -> bool`; `accepted_revision` stamp. |
| `systems/building_editor/BlueprintLibrary.gd` | Scans `res://assets/blueprints` then `res://assets/blueprints/creator`; dedupes by id; legacy stock first; template record helpers for the Studio session. |

### 3. Tests added

`tests/test_bc61_workflows.gd` — 10 tests, 227 assertions, all passing:

- `test_creator_assets_are_discoverable_without_duplicating_stock`
- `test_templates_open_variants_layouts_save_and_place_exactly`
- `test_building_root_routes_studio_tile_parcel_and_building`
- `test_live_empty_lot_freezes_the_city_and_applies_once`
- `test_live_revision_and_boundary_are_one_global_undo`
- `test_live_stale_quote_requires_review_then_applies`
- `test_live_advisory_ack_clears_only_the_current_quote`
- `test_live_move_preview_and_cancel_leave_the_city_untouched`
- `test_live_presentation_frames_and_restores_camera_clock_and_view`
- `test_place_tool_quotes_commits_and_relocates_through_w5`

The suite covers release scenarios 1 and 3, the unchanged gold/undo stack while drafting, quote
equals debit, one global undo restoring the building and the parcel components, explicit stale-quote
review, cancel restoration, and exact variant choice on placement. It also covers the creator asset
folder scan, stock catalog retention, empty and occupied lots, ghost geometry, district stability
before Apply, move and lot-line preview, running totals and structured issues, and advisory
overrides. The creator asset scan is asserted without duplicating the three shipped resources.

### 4. Commands run (final tree)

```text
bash scripts/check.sh              -> exit 0, "check: 352 scripts, 0 parse failures", "check.sh: OK (project parse)"
bash scripts/test.sh bc61_workflows -> exit 0, "tests: 227 assertions, 0 failures"
bash scripts/test.sh               -> exit 0, "tests: 37460 assertions, 0 failures"
bash scripts/test.sh architecture  -> exit 0, "tests: 623 assertions, 0 failures"
```

Every run used a unique isolated `APPDATA` (`ISO=$(mktemp -d); export APPDATA=$(cygpath -w "$ISO")`)
and the pinned engine from `scripts/godot.sh`. The full suite was run after the final
`_adopt_blueprint` tab-select and `_on_document_changed` guard edits. No failures.

### 5. Windowed check — RUN

```text
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 -s res://tests/run_tests.gd -- bc61_workflows
-> exit 0, "tests: 227 assertions, 0 failures"
```

The windowed lane suite passes. A temporary `dev/bc61_live_probe.gd` / `.tscn` also ran with the
real `scenes/Main.tscn`, the real district services and the real creator HUD; it reported PASS 25
checks. The probe source was deleted after the run. The screenshots are in
`agent-runs/building-creator/wave-6/`:

- `BC6.1.live-lot.png` — live lot, empty lot, draft ghost, lot outline, live-lot HUD; the HUD shows
  the warning and the disabled Save & Place.
- `BC6.1.live-lot.occupied.png` — occupied lot, original shell, draft ghost, "Current charge $0"
  and "No charge: a same-price swap keeps the construction value."
- `BC6.1.after-apply.png` — district HUD restored; toast "Lot edit applied. Undo restores the
  building and the lot." The applied shell is behind the Terraform sheet at this camera framing.

The Templates panel was not captured. The template session is asserted headless, and the BC6.3
probe has the Templates surface screenshots. The exact windowed check for the integrator is the
windowed lane suite above. The live-lot screenshots were taken before the final `_adopt_blueprint`
and `_on_document_changed` edits; the live-lot UI code was not changed by those edits. The windowed
lane suite was run after them and passes.

### 6. Interface handoffs

| File | Public interface |
|---|---|
| `BuildingRoot.gd` | `open_live_lot(target: Object) -> StudioLotContext`; `get_studio() -> Control`; `get_display_root() -> Node3D`; `make_place_tool(blueprint: BuildingBlueprint = null) -> PlaceBuildingTool`; `activate_place_tool(blueprint: BuildingBlueprint = null) -> bool`; `relocate(instance: BuildingInstance) -> bool`; `is_district_input_blocked() -> bool`. |
| `BuildingStudio.gd` | `StudioSession.open_template(p_template_id: StringName, p_variant_id: StringName = &"", p_colorway_id: StringName = &"") -> bool`; `open_library_blueprint(p_blueprint_id: StringName) -> bool`; `select_variant(p_variant_id: StringName, p_colorway_id: StringName = &"") -> bool`; `select_colorway(p_colorway_id: StringName) -> bool`; `set_opening_layout(p_layout: StringName) -> bool`; `duplicate_variant(p_new_name: String = "") -> bool`; `save_template() -> bool`; `duplicate_blueprint(p_new_name: String = "") -> bool`; `save_and_place() -> bool`; `template_snapshot() -> Dictionary`; `get_editor_snapshot() -> Dictionary`; `request_editor_action(action: StringName, payload: Dictionary = {}) -> bool`; `BuildingStudio.open_live_lot(target: Object, registry: BuildingRegistry) -> StudioLotContext`; `get_lot_context() -> StudioLotContext`; `get_live_quote() -> Dictionary`; `request_close() -> void`. |
| `StudioLotContext.gd` | `StudioLotContext.open(p_registry: BuildingRegistry, p_parcels: Object, p_terrain: Node, target: Object, p_road_service: Node = null) -> StudioLotContext`; `apply_lot(payload: Dictionary = {}) -> bool`; `acknowledge_advisories(payload: Dictionary = {}) -> bool`; `restore_revision() -> bool`; `set_site_plan(value: Variant) -> bool`; `set_boundary(value: Variant) -> bool`; `move_building(payload: Dictionary) -> bool`; `is_open() -> bool`; `is_applied() -> bool`; `get_kind() -> StringName`; `is_moving() -> bool`; `get_parcel_polygon() -> PackedVector2Array`; `get_target_transform() -> Transform3D`; `can_apply() -> bool`. |
| `PlaceBuildingTool.gd` | `activate() -> void`; `deactivate() -> void`; `begin_relocate(instance: BuildingInstance) -> bool`; `is_relocating() -> bool`; `handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool`; `get_option_specs() -> Array[ToolOption]`; `set_option(id: StringName, value: Variant) -> void`; `get_cost_preview() -> Dictionary`; `commit() -> bool`; `cancel() -> void`; `is_armed() -> bool`; `acknowledge_advisories() -> bool`. |
| `BlueprintLibrary.gd` | `list_stock() -> Array[BuildingBlueprint]`; `list_user() -> Array[BuildingBlueprint]`; `list_all() -> Array[BuildingBlueprint]`; `load_blueprint(id: StringName) -> BuildingBlueprint`; `save_user(blueprint: BuildingBlueprint) -> Error`; `is_stock_only(id: StringName) -> bool`; `shadows_stock(id: StringName) -> bool`; `delete_user(id: StringName) -> Error`; `export_json(blueprint: BuildingBlueprint) -> String`; `import_json(text: String) -> BuildingBlueprint`; `user_path(id: StringName) -> String`; `list_templates() -> Array[Dictionary]`; `template_row(template_id: StringName) -> Dictionary`; `capture_template(blueprint: BuildingBlueprint, template_name: String = "") -> Dictionary`; `resolve_template(template_id: StringName, variant_id: StringName = &"", colorway_id: StringName = &"") -> Dictionary`; `resolve_variant(blueprint: BuildingBlueprint, variant_id: StringName = &"", colorway_id: StringName = &"") -> Dictionary`; `duplicate_template_variant(template_id: StringName, variant_id: StringName, new_name: String = "") -> Dictionary`; `set_template_opening_layout(template_id: StringName, variant_id: StringName, layout: StringName) -> Dictionary`; `add_template_variant(...) -> Dictionary`; `add_template_colorway(...) -> Dictionary`; `set_template_custom_openings(...) -> Dictionary`; `template_colorway_slots(...) -> Dictionary`. |

External seams used: `TemplateSchema` (`read`, `capture`, `validate`, `variants`, `colorways`, `find_variant`, `find_colorway`, `set_layout`, `LAYOUTS`), `TemplateLibrary` (`capture`, `save`, `save_copy`, `list_templates`, `row_for`, `summary`, `select`, `add_variant`, `duplicate_variant`, `set_opening_layout`, `set_custom_openings`, `add_colorway`, `resolve`, `resolve_blueprint`), `VariantResolver.resolve_record`, `LiveLotQuote.compute`, `ApplyLotEditCommand.prepare`, `ParcelBoundaryEdit`, `BuildingRegistry`, `ParcelManager`, `RoadService`, `TerrainService`, `EconomyManager`, `EventBus`.

### 7. Audit findings handled

- RTS camera state is saved, framed on the lot and restored on close.
- Esc is consumed only during the live gesture; the district HUD's Esc handling is not stolen.
- Off-lot `edit_live_lot` falls back to the isolated Studio.
- Plain library rows open through `open_library_blueprint`, not as broken template rows.
- `save_and_place` reloads the stored blueprint, so the handoff carries the exact template record.
- The placement acknowledgement stamp is recorded and checked.
- `duplicate_variant` adopts the stored record before `select_variant`.
- `_adopt_blueprint` selects the `templates` tab after `end_gesture()`, so the tab intent is a session intent and not an undo entry.
- `_on_document_changed` skips `_reproject()` when the source shell is not `legacy_exact` and the geometry signature is unchanged, so a guard-refused legacy shell is not replaced by the draft's bounding box.

Remaining audit findings: none known. The template panel visual check is not captured; the template session is asserted headless.

### 8. Contract requests (skills/01 §11 format)

These are proposed for the integrator to record in `docs/CONTRACT-REQUESTS.md`. The integrator is the sole writer of that file. The proposed ids are CR-059 and CR-060; the integrator can assign the next free ids.

```text
### CR-059 — Live-lot stale quote needs a named review intent
- Requested by: lane B (BC6.1)
- Status: open
- Why: The live block sends `apply_lot` with `confirm_quote_change: true` on the first Apply after a refusal, but `StudioLotContext.apply_lot()` reads only `quote_revision`, `stale`, `is_noop`, `ok`, `can_apply` and `affordable`. The stale quote review is an acceptance item and the HUD has no dedicated review surface.
- Proposed signature: `StudioSession.request_editor_action(&"review_quote", {}) -> bool`; `StudioLotContext.review_quote() -> Dictionary`; `BuildingStudio.request_editor_action(&"review_quote", {}) -> bool`. The HUD should send `review_quote` on the stale path instead of `apply_lot` with `confirm_quote_change`.
- Fallback used meanwhile: The live block sends `apply_lot` with `confirm_quote_change: true`; `StudioLotContext.apply_lot()` refuses the first stale apply, refreshes the revision and asks for a second apply. The stale reason is visible in the quote block. This is BC6.3's F7.
- Blocks: nothing; the stale path works with the fallback. The explicit review is a UX gap.
- Blast radius: lane H (the HUD's `apply_lot` payload) and lane B (the producer reads the flag or adds `review_quote`).
```

```text
### CR-060 — The Terraform tile opens a config sheet, not the terrain tool
- Requested by: lane B (BC6.1)
- Status: open
- Why: `ui/flyout/flyout_content.gd:181` uses `_tile(&"terrain", "Terraform", &"ti-mountain", ConfigSchemas.terrain())`; the Terraform tile opens the config sheet, not `tool:terrain_brush`. The live lot's Edit the shell path and the Studio's Terraform tool need the same tool. The HUD currently opens the Terraform sheet. This is the same shape as CR-023 (Detailing tile).
- Proposed signature: `_tool_tile(&"terrain", "Terraform", &"ti-mountain", &"terrain_brush", "Sculpt the district terrain")` in `ui/flyout/flyout_content.gd`; the HUD's `tool:` action already handles the rest.
- Fallback used meanwhile: The Studio's Terraform tool is reachable through the `tool:terrain_brush` bus action; the Terraform tile opens the config sheet. The live lot's Edit the shell path opens the Studio; the Terraform tool is available there. The player can use the Studio's Terraform tool; the district Terraform tile is a dead end.
- Blocks: nothing; the live lot's Edit the shell path works. The district Terraform tile is a UX gap.
- Blast radius: lane H (`ui/flyout/flyout_content.gd`); lane I (`tool:terrain_brush` handler) needs no change.
```

### 9. Known gaps

- The template panel visual check is not captured. The template session is asserted headless, and the BC6.3 probe has the Templates surface screenshots.
- The live-lot screenshots were taken before the final `_adopt_blueprint` tab-select and `_on_document_changed` guard edits. The live-lot UI code was not changed by those edits; the windowed lane suite was run after them and passes.
- The live-lot HUD's Save & Place is disabled in live mode; the test suite exercises Save & Place in Studio. The live lot uses Apply.
- The live-lot HUD's Save to Library is a Studio action; the test suite exercises Save to Library in Studio. The live lot uses Apply.
- The windowed probe was a temporary file outside the grant; it was deleted. The screenshots are in `agent-runs/building-creator/wave-6/`.
- The live-lot HUD's stale review is a fallback (two presses), not a dedicated review surface (CR-059).
- The Terraform tile is a config sheet, not the terrain tool (CR-060).
- The live-lot HUD's Save & Place is disabled until the warning is accepted; the test suite exercises the post-acceptance path.

### 10. Remaining work

- The integrator can assign the proposed CR ids and record them in `docs/CONTRACT-REQUESTS.md`.
- The integrator can add the Terraform tile change and the `review_quote` HUD action in the HUD lane.
- The integrator can run the integrated windowed check through the real UI: select a parcel, press Edit the Lot in Studio, confirm the live-lot HUD, accept the warning, apply once, confirm the district changes once, and confirm one global undo restores the building and the lot.

### 11. Verdict

**PASS.** The implementation is complete. All four headless gates exit 0. The windowed lane suite exits 0 with 227 assertions and 0 failures. The live-lot visual check ran and the screenshots are saved. The template panel visual check is not captured; the template session is asserted headless. The proposed contract requests are recorded above for the integrator.
