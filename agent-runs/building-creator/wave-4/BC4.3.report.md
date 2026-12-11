# BC4.3 — Variant, colorway and template persistence

**Verdict: PASS (lane).** The template library endpoint, the variant resolver and the Shared/Custom
opening state machine are implemented and covered by 217 passing assertions. The shared headless
gate is green (`check.sh` 316 scripts / 0 parse failures, `architecture` 573/0, `bc43_templates`
217/0). The full suite is red on two assertions owned by another lane (BC4.2's winding change; an earlier
run also hit one cross-run `user://` collision) — measured and attributed in §8, not hidden.

- Lane: **B · templates** · Wave 4 · task BC4.3
- Checkout: `D:/projects/Blockscape-creator`, branch `codex/building-creator`, baseline `1750f08`
- No commit, tag, reset, stash or push. Nothing outside the grant was edited.
- Serializer (`data/BuildingBlueprint.gd`) was **read only**; no `data/` file was touched.

## 1. Files

**Created (all inside the grant):**

| Path | Lines | What it is |
|---|---|---|
| `systems/building_editor/features/templates/template_schema.gd` | 840 | `TemplateSchema`: the record inside `authoring["template"]`, validation, capture, Shared/Custom state machine, duplicate, geometry signature |
| `systems/building_editor/features/templates/variant_resolver.gd` | 382 | `VariantResolver`: variant + colorway → independent placement-ready `BuildingBlueprint` |
| `systems/building_editor/features/templates/template_library.gd` | 430 | `TemplateLibrary`: capture / save / copy / rename / select / duplicate / layout, browse rows, resolve by id |
| `tests/test_bc43_templates.gd` | 824 | 10 tests, 217 assertions |
| `…/templates/*.gd.uid`, `tests/test_bc43_templates.gd.uid` | — | engine-generated UID sidecars for the files above |

**Edited (inside the grant):**

| Path | Change |
|---|---|
| `systems/building_editor/BlueprintLibrary.gd` | append-only block: `user_path()` (public wrapper of the existing `_user_path`) and 16 template delegate statics. No existing signature changed; the file's original body is untouched. |

`git status` for the lane: `M systems/building_editor/BlueprintLibrary.gd`, `?? features/templates/`,
`?? tests/test_bc43_templates.gd`. `data/`, `ui/`, `project.godot`, `core/` and every sibling file
are untouched.

## 2. Shape of the stored record

`BuildingBlueprint.authoring["template"]` — primitives only, so it survives `.tres`, `to_dict()`,
`from_dict()` and JSON. `BuildingBlueprint.validate()` ignores the extra key, so no serializer change
was needed (the integration note's "use the existing authoring payload" path).

```
{
  version: 1,
  template_id: "tmpl_1",              # stable, Ids.next(&"tmpl")
  name: "Garden Terrace",
  style_id: "greybox",                # stable style identity (also copied to blueprint.style_id)
  selected: {variant_id: "var_1", colorway_id: "cw_1"},
  shared_openings: {story_id: [ FacadeOpenings row … ]},
  variants: [{
    variant_id: "var_1", name: "Brick gable", style_id: "greybox",
    roof: "GABLE",                    # BuildingBlueprint.RoofType name
    facade: "brick",                  # BuildingCosts facade id
    layout: "shared",                 # "shared" | "custom"
    custom_openings: {story_id: [ row … ]},   # parked while layout == shared
    attachments: [ DetailPlacement.to_dict() … ],
    slots: {wall_field: "masonry_brick"}       # per-variant finish assignments
  }],
  colorways: [{colorway_id: "cw_1", name: "Slate", slots: {…}}]
}
```

A template shares **one** `stories` array (plan, story ids, heights, blocks, components). A variant
owns only roof, style id, facade, slot assignments, attachments and the active opening layout.

## 3. Public schema for BC5.3 and BC6.1 (exact)

```gdscript
# systems/building_editor/BlueprintLibrary.gd
static func resolve_template(template_id: StringName, variant_id := &"", colorway_id := &"") -> Dictionary
static func resolve_variant(blueprint: BuildingBlueprint, variant_id := &"", colorway_id := &"") -> Dictionary
```

`template_id` accepts either handle the browse row publishes: `blueprint_id` (the `.tres` name) or
the record's `template_id`. The blueprint id is tried first, then a scan; both resolve (tested).

Success result keys (both functions):

| Key | Type | Meaning |
|---|---|---|
| `ok` | bool | true |
| `reason_code` | StringName | `&""` |
| `reason` | String | `""` |
| `blueprint` | BuildingBlueprint | independent deep copy; placement-ready |
| `template_id` | StringName | stable template id |
| `variant_id` | StringName | the variant that was resolved |
| `colorway_id` | StringName | the colorway that was applied (`&""` = none) |
| `style_id` | StringName | the variant's stable exterior style id (also on `blueprint.style_id`) |
| `roof` | StringName | `FLAT` / `GABLE` / `HIP` / `MANSARD` / `PARAPET` |
| `facade` | StringName | priced facade id; a colorway's `wall_field` finish wins over the variant facade |
| `slots` | Dictionary | `String slot → String catalog id`, variant map overlaid by the colorway |
| `openings_layout` | StringName | `&"shared"` or `&"custom"` |
| `attachments` | Array[Dictionary] | the variant's `DetailPlacement.to_dict()` rows |
| `story_ids` | Array[StringName] | shared story ids, bottom to top |
| `heights` | PackedFloat32Array | shared story heights |
| `geometry_signature` | int | hash of stories + heights + blocks + components + **resolved roof**; colors excluded |
| `signature` | int | `blueprint.get_signature()` |
| `shell_cents` | int | `blueprint.calculate_base_cost()` — the shell only; attachments and site are priced by BC4.2, so a quote must call the assembly, not read this |
| `issues` | Array[Dictionary] | advisory only: `{code, severity:"advisory", reason, target_id}` |
| `template` | Dictionary | the record, stamped with the resolved selection |

Refusal result: the two resolve functions return the same keys with `ok:false`, `blueprint:null`,
empty ids/arrays and a `reason_code` from the table below. The library endpoints return
`{ok:false, reason_code, reason, blueprint_id, template_id, path, template:{}}` and carry no
`blueprint` key. Read `ok` first; never a half-loaded template.

```gdscript
# library surface (all return {ok, reason_code, reason, …})
static func list_templates() -> Array[Dictionary]
static func template_row(template_id: StringName) -> Dictionary
static func capture_template(blueprint: BuildingBlueprint, template_name := "") -> Dictionary
static func save_template(blueprint, template: Dictionary) -> Dictionary
static func save_template_copy(blueprint, template: Dictionary, new_name := "") -> Dictionary
static func rename_template(template_id, new_name: String) -> Dictionary
static func select_template(template_id, variant_id := &"", colorway_id := &"") -> Dictionary
static func add_template_variant(template_id, variant_name, roof, facade, layout := &"shared") -> Dictionary
static func duplicate_template_variant(template_id, variant_id, new_name := "") -> Dictionary
static func set_template_opening_layout(template_id, variant_id, layout: StringName) -> Dictionary
static func set_template_custom_openings(template_id, variant_id, story_id, rows: Array) -> Dictionary
static func add_template_colorway(template_id, name: String, slots: Dictionary) -> Dictionary
static func template_colorway_slots(template_id, colorway_id) -> Dictionary
static func user_path(id: StringName) -> String
```

Browse row (`list_templates()` / `template_row()`):

```
{template_id, blueprint_id, name, style_id, stock_only,
 variant_count, colorway_count,
 variants: [{variant_id, name, style_id, roof, facade, layout, attachment_count}],
 colorways: [{colorway_id, name, slot_count}],
 selected: {variant_id, colorway_id}}
```

Reason codes: `template_missing`, `template_malformed`, `variant_missing`, `colorway_missing`,
`not_a_blueprint`, `resolved_invalid` (resolver); `blueprint_missing`, `template_no_authoring`,
`stock_locked`, `save_failed`, `save_verify_failed` (library); `template_bad_id`,
`template_bad_name`, `template_bad_style`, `template_bad_variant`, `template_bad_colorway`,
`colorway_bad_slot`, `colorway_bad_finish`, `variant_bad_layout`, `template_limit` (schema).

**Contract for a caller:**
1. Browse with `list_templates()`, show `variants` / `colorways`.
2. Preview with `resolve_template(id, variant, colorway)`; the result is a copy — edit it freely.
3. Persist a choice with `select_template(...)`; persist a variant edit with
   `set_template_opening_layout` / `duplicate_template_variant` / `add_template_variant` /
   `set_template_custom_openings` (the full row list is the move/add/remove/resize seam); add a
   colorway with `add_template_colorway`.
4. Place `result.blueprint`. The resolved resource carries `authoring.template.selected` = the
   variant it was resolved with, so `resolve_variant(instance.blueprint)` reopens the exact design
   even after the library selection moves on (tested).
5. Never write a stock row: `stock_only:true` means read-only; `save_template` refuses it and
   `save_template_copy` mints fresh ids.

**Slot vocabulary** (`slots` keys): `wall_field`, `wall_base`, `trim`, `cornice` → finish ids;
`frame` → frame profile id; `glass` → glass id. `trim` here is the wall trim band finish; an
opening's trim profile stays on the opening row.

## 4. How persistence stays inside the existing paths

- `save_template` copies the blueprint, attaches the record to `authoring`, and calls
  `BlueprintLibrary.save_user()` — same `user://blueprints/<id>.tres`, same id rules, same stock
  fork protection, same version stamp.
- `save_user` validates before writing, so a template can never store a shell that the library would
  refuse to load.
- `save_template` refuses a stock id (`stock_locked`) exactly like the Studio's fork rule;
  `save_template_copy` is the fork path (fresh `bp` and `tmpl` ids, source untouched).
- The read-back in `_persist` uses `ResourceLoader.CACHE_MODE_REPLACE`: a second save under the same
  id is visible to the next `load_blueprint()` in the same process. Without it a rename or a
  selection change read back stale (found by the first test run, fixed).
- No call writes under `res://`. A test asserts no `res://assets/blueprints/<id>.tres` exists after
  a save, and that `is_stock_only` / `shadows_stock` are unchanged.
## 5. Behaviour the tests pin

| Acceptance | Test |
|---|---|
| shared/custom toggles preserve parked edits | `test_shared_and_custom_openings_park_the_custom_layout`: custom seeds from shared, the row is resized, shared resolves 1.2 m, the parked map still holds 2.0 m, custom resumes 2.0 m |
| colors alone preserve geometry/signature shape | `test_a_colorway_remaps_named_slots_only`: `geometry_signature` equal, same slab, same wall count and endpoints, only slots/paint/units differ |
| missing ids clearly resolve or refuse | `test_missing_ids_resolve_or_refuse_clearly`: unknown template / variant / colorway refuse with named codes; an empty id uses the stored selection; a legacy shell is `template_missing` |
| duplicated variants are independent | `test_duplicated_variants_are_independent`: new variant id, new opening id, edit the copy, source unchanged, both resolve their own width |
| a custom layout is editable through the API | `set_custom_openings` replaces the row list (2.6 m resolves), an empty list removes every opening, the shared row stays at 1.2 m |
| a colorway is addable through the API | `add_colorway` appends a third colorway, it resolves and keeps the shape, an unknown slot is refused; `add_template_colorway` persists one and resolves it |
| a resolve is deterministic | two fresh resolves of one variant + colorway produce the same `signature`, so a signature-keyed mesh cache holds |
| legacy library files remain usable | `test_legacy_library_files_stay_usable`: v1 shell loads, saves, lists, gains no template row; stock library intact |
| malformed import | `test_malformed_imports_are_refused`: garbage JSON refused; a broken `template` block loads as a plain blueprint but refuses to resolve or save |
| reopened placed blueprint | `test_a_reopened_placed_blueprint_keeps_its_variant`: select, resolve, `BuildingInstance` dict round trip, reopen, resolve → same variant, colorway, signature and geometry |
| variants share plan and heights | `test_variants_share_plan_and_heights_but_change_roof_and_style`: same story ids/heights/slab/walls, different roof, facade, style id and attachments |
| save copy / no stock mutation | `test_save_copy_never_shadows_a_stock_design`: stock id refused, copy gets fresh ids, stock price unchanged, no shadow |
| save, reopen, rename, browse | `test_a_template_saves_through_the_library_and_reopens`: 2 variants, 2 colorways, selection and name survive `.tres`; browse row counts them |

## 6. Commands and observed results

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 316 scripts, 0 parse failures` · `check.sh: OK (project parse)` | **0** |
| `bash scripts/test.sh bc43_templates` | `test_bc43_templates.gd 217 assertions, 0 failures` · `test.sh: OK` | **0** |
| `bash scripts/test.sh architecture` | `test_architecture.gd 573 assertions, 0 failures` | **0** |
| `bash scripts/test.sh` | `33934 assertions, 2 failures` — both in `test_building_math`, see §8 | 1 |
| `bash tests/acceptance/studio_pointer_acceptance.sh` | `41 checks, 0 failures` · `pointer acceptance: OK` · PNG 1600×900 | **0** |

The full suite was repeated four times. Failure sets moved while siblings wrote files
(`StudioFeatureTools.gd`, `building_creator_hud*.gd`, `test_bc45_catalog.gd`, `test_bc42_assembly.gd`);
`check.sh` itself went 0 → 5 parse failures → 0 across those runs. The lane's own suite was 184/9 on its first
run (that run found the stale `ResourceLoader` cache and the unnamed default colorway) and 217/0
in the final run.
## 7. Windowed evidence

`bash tests/acceptance/studio_pointer_acceptance.sh` opened the real Studio window at 1600×900,
drove 41 checks (draw two blocks and a wall, move and resize, add a fence and a half wall, save) and
wrote `shots/bc21/pointer_studio.png`. I opened that capture: the Building Creator chrome, the
**Templates** tab in the catalog, the story panel, `ESTIMATED $46,492`, and the 3D shell preview are
all visible. That proves the Studio still boots and saves with the new library statics compiled in;
it does **not** show template UI, which does not exist until BC6.1.

Template-specific visual check: **not applicable** — BC4.3 has no UI. The exact integrated check for
the integrator: open Studio → Templates tab → save a template with two variants and two colorways →
switch variant and colorway → Save & Place → reopen the placed building.

## 8. Shared-gate failures observed (not lane B)

| Failure | Evidence |
|---|---|
| `test_building_math :: test_hip_and_mansard_build_without_downward_faces` (2) | BC4.2 winding work: `MeshSurfaceSet.gd` and `BuildingShellBuilder.gd` are modified in the tree (CR-055). Reproduced alone: 403 assertions, 2 failures. |
| `test_contract :: test_save_service_registry :: the probe save is removed: got 7` (two earlier runs only; not in the final run) | Passes alone (`contract` 570/0, 0 failures). In the full run `SaveSlots.delete_slot("contract_probe")` returned `ERR_FILE_NOT_FOUND`; `user://` is shared by every process and every agent on this machine, so a concurrent run removes the probe. Not reproducible in isolation. |

Earlier in the same window I also observed and did not touch: `test_bc42_assembly` 7 failures,
`test_bc45_catalog` and `test_bc14_hud` parse errors, `test_assets_credits` missing
`_ledger_probe/probe_model.glb`, and 5 parse failures in `ui/building_creator/**` while lane H was
mid-write. All of them cleared or moved on their own.

## 9. Contract requests

**None.** The record rides the existing `authoring` Dictionary, which `validate()` accepts and
`to_dict()` / `from_dict()` already round-trip. No frozen signature changed; the only library edits
are new statics.

One limitation recorded rather than requested: a colorway cannot remap a **roof** material because
BC3.1 has no roof finish catalog (`FacadeCatalog` covers wall slots, frames and glass). `roof` is a
per-variant choice today, and a `roof` key in a colorway is refused as `colorway_bad_slot`. If
DESIGN.md's "roof slot" is taken literally, a later wave needs a roof finish catalog first: proposed
`FacadeCatalog.roof_finishes()` plus a `roof` entry in `TemplateSchema.SLOT_IDS`; fallback is the
current per-variant roof; blocker is the missing catalog, not this lane.

## 10. Handoffs and remaining work

- **BC6.1 (Build UI):** mount `BlueprintLibrary.list_templates()` in the Templates tab and route
  `open_template`, `select_variant`, `select_colorway`, `duplicate_variant`, `set_opening_layout`
  to `resolve_template` / `select_template` / `duplicate_template_variant` /
  `set_template_opening_layout` / `set_template_custom_openings` / `add_template_colorway`.
  Every call returns `{ok, reason_code, reason}` for the toast; `resolve_template` accepts either
  the row's `blueprint_id` or its `template_id`.
- **BC5.3 (growth and placement):** resolve before quoting; keep `variant_id` and `colorway_id` on
  the pool entry; reopen a placed design with `resolve_variant(instance.blueprint)`.
- **BC4.1 (Studio dispatcher):** `ExteriorAssembly.assemble()` rebuilds `authoring` from the
  snapshot and therefore drops the `template` key. A Studio session started from a template must
  save through `BlueprintLibrary.save_template(blueprint, record)` (which re-attaches the record) or
  re-capture before saving. `assemble()` is outside this grant and was not changed.
- **Paint precedence:** a colorway replaces player paint rows on the slots it names (`wall_field`,
  `wall_base`, `trim`, `cornice`) and leaves other slots alone. Intended and documented in
  `VariantResolver._apply_slots`.
- **Not done, by design:** no UI, no commit, no `docs/CONTRACT-REQUESTS.md` edit (integrator-only),
  no `data/` edit.

## 11. Checkout hygiene

The first write batch landed in `D:/projects/Blockscape` because the editor's file tools resolve the
project root there, while the terminal runs in `D:/projects/Blockscape-creator`. I caught it when
`scripts/check.sh` reported the new files missing. Remedy, exactly: copied the three modules and the
test into `D:/projects/Blockscape-creator`, appended only the endpoint block to the creator's
`BlueprintLibrary.gd`, removed the three new scripts and the test from `D:/projects/Blockscape`, and
ran `git checkout -- systems/building_editor/BlueprintLibrary.gd` there. `git status` in the
original checkout now lists only its pre-existing work (no `features/templates/`, no
`test_bc43_templates.gd`, no `BlueprintLibrary.gd`). Everything reported above was produced in
`D:/projects/Blockscape-creator` and verified by file path and `git status`.

A later check (02:41) found `D:/projects/Blockscape`'s `BlueprintLibrary.gd` modified again — a
22-line `is_stock_only` / `shadows_stock` addition that this lane did not make. The original
checkout still has no `features/templates/`, no `test_bc43_templates.gd` and none of the BC4.3
delegates, and I left its other work untouched.
