# Building Creator — Wave 1–3 integration handoff for Wave 4

**Verdict: PASS.** The three Wave 1–3 seams that had no owner are now mounted and documented, the
contract inbox carries five new entries with owners, and the combined checkout passes every gate:

| Gate | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 305 scripts, 0 parse failures` · `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh` | `tests: 32990 assertions, 0 failures` · `test.sh: OK` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 561 assertions, 0 failures` · `test.sh: OK` | 0 |
| `bash scripts/test.sh bc15_policy` | `test_bc15_policy.gd 245 assertions, 0 failures` (was 237) | 0 |
| `bash scripts/test.sh contract_requests` | `test_contract_requests.gd 173 assertions, 0 failures` | 0 |

- Checkout: `D:/projects/Blockscape-creator`, branch `codex/building-creator`, HEAD `2c82725`
  (`Wave 6: QA sweep, release hygiene, and follow-up fixes`).
- Wave-3 test files on the combined tree: `bc31_roofs` 504, `bc32_facade` 409, `bc33_details` 571,
  `bc34_site` 769, `bc35_massing` 606 — all 0 failures.
- No git mutation was run: no add, commit, tag, switch, reset or push. The original
  `D:/projects/Blockscape` checkout was not read for a fix and not written.
- No mesh file was edited. No active feature code was edited. The only source edit is the single
  registration in the Zoning root that the brief grants, plus its test.

## 1. Inputs read

`docs/building-creator/README.md`, `docs/building-creator/DESIGN.md`, `skills/01`, `skills/10`,
`docs/CONTRACT-REQUESTS.md`, `agent-runs/building-creator/wave-1/INT1.prompt.txt`, every Wave 1
report and check, `BC2.1.report.md`, `BC2.1.legacy-geometry-fix.report.md`,
`BC2.1.integration-gate.report.md`, `BC2.1.final-fix.report.md`, the five Wave 3 reports, the three
Wave 3 review files, the three Wave 3 fix reports, `docs/building-creator/prompts/BC4.1–BC4.5`, and
the source each seam claims: `ParcelRoot.gd`, `BuildingLotPolicy.gd`, `BuildingStudio.gd`,
`StudioSelection.gd`, `building_creator_hud_host.gd`, `HUDRoot.gd`, `ExteriorDraft.gd`,
`ExteriorDraftHistory.gd`, `MeshSurfaceSet.gd`, `Geom2D.gd`, `ServiceLocator.gd`.

**`INT1` never ran.** The Wave 1 integrator brief is present as a prompt only; there is no
`INT1.report.md` and no `INT1.done`. So none of its five decisions had been applied: no
`&"lot_policy"` key, no `&"building_creator_hud"` key in contract §9, no building-creator seam in
`skills/01`, and no Creator CRs in the inbox. This pass applies them, with the Wave 2–3 findings
folded in.

## 2. What changed

| Path | Change |
|---|---|
| `systems/zoning/ParcelRoot.gd` | `const LOT_POLICY_KEY := &"lot_policy"`, a `_lot_policy` handle, `_register_lot_policy()` called at the end of `_ready()`, and an owner-guarded unregister in `_exit_tree()` |
| `tests/test_bc15_policy.gd` | one test, `test_the_zoning_root_registers_and_releases_lot_policy` (+8 assertions): the real `ParcelRoot.tscn` registers the facade, the key evaluates a clean shell, the root drops only its own registration, and a newer registration survives an older root's exit |
| `skills/01-architecture-contracts.md` | version `v3` (additive note), two rows in the §9 key table, new §13 "Building Creator seam" |
| `docs/CONTRACT-REQUESTS.md` | `CR-051`…`CR-055` (two resolved, three open with owners) |
| `agent-runs/building-creator/wave-3/CREATOR-INTEGRATION.report.md`, `.done` | this report and its marker |

The Zoning root is lane Z's file. It is written here because the brief names it as the one file the
integrator may mount the approved seam in, and because no Wave 4 grant contains it. The edit adds
one ServiceLocator entry and one guard; it does not touch the lot tool, the overlay, input, pricing
or any parcel data.

## 3. Reconciled seams (actual signatures, not the reports' claims)

### 3.1 HUD key — `&"building_creator_hud"` (CR-051, resolved)

`ui/building_creator/building_creator_hud_host.gd` owns the key and registers **itself**:

```gdscript
const SERVICE_KEY := &"building_creator_hud"      # :22
const HUD_LAYER := 40
signal session_bound(session: Object)
signal session_unbound()
static func find_registered() -> BuildingCreatorHudHost
static func ensure(anchor: Node = null) -> BuildingCreatorHudHost
func bind_session(session: Object) -> bool
func unbind_session() -> void
func get_session() -> Object
func is_bound() -> bool
func refresh() -> void
func submit(action: StringName, payload: Dictionary = {}) -> bool
func get_hud() -> BuildingCreatorHud
func layout_for_size(viewport_size: Vector2) -> void
```

`_ready()` (`:67`) registers; `_exit_tree()` (`:78`) unregisters with the owner argument. `HUDRoot`
mounts the host outside the district CanvasLayer and exposes `get_building_creator_host()`,
`open_building_creator(session: Object) -> bool` and `owns_history_shortcuts() -> bool`
(`ui/HUDRoot.gd:266,272,281`).

**Correction to the BC1.4 report's wording:** the host is not registered by BC2.1 and there is no
second registration. One `ServiceLocator.register()` in the host is the whole seam; a lane that
drops the host loses the key, and every reader tolerates that.

### 3.2 Session surface and the settings/selection seam

```gdscript
# systems/building_editor/BuildingStudio.gd, class StudioSession
func get_editor_snapshot() -> Dictionary                                   # :237
func request_editor_action(action: StringName, payload: Dictionary = {}) -> bool   # :259
signal editor_state_changed()                                              # :69
```

Snapshot keys published today: the draft's `session_mode`, `tab_id`, `tool_id`, `story_id`,
`stories`, `selection`, `catalog`, `issues`, `estimated_cents`, `apply_quote`, `can_apply`, `title`,
`story_count`; the history's `can_undo`, `can_redo`, `dirty`; and the session's `lot`, `snap_step`,
`isolated`, `can_save`, `legacy_locked`, `legacy_reason`. **There is no `settings` key** — that is
CR-053.

- **Selection** is `StudioSelection.describe(draft, selection)`: `{kind, id, story_id, label,
  rows: [{label, value, tone}]}` with tone 0 neutral / 1 good / 2 warn / 3 bad, and `{}` when
  nothing is selected. Kinds today: `block`, `component`.
- **Settings intent**: `set_property` carries `{property: StringName, value: Variant}`.
  `_apply_setting_intent()` (`:572`) handles exactly `roof`, `facade`, `wall_thickness` /
  `thickness`, `lot` / `lot_id`, and returns `{"handled": true, "ok": …}`; anything else falls
  through to `ExteriorDraftHistory.apply_intent()`. Each handled setting is one undoable entry
  through `ExteriorDraftHistory.bind_settings()` and a slider drag merges.
- **Intents accepted today**: `save_template`, `save_and_place`, `request_close`, `apply_lot`
  (returns false), `delete_selection`, `frame_view`, `top_view`, `oblique_view`, `select_tool`,
  `set_property`, plus the history's `select_tab`, `select_story`, `add_story`, `remove_story`,
  `select_block`, `move_block`, `resize_block`, `undo`, `redo` and the rest of its table.
- **Catalog** is `{tab_id: [row]}` with tabs `structure`, `roofs`, `openings`, `finishes`,
  `details`, `site`, `templates`; only `structure` has rows — the other six are `[]`, which is the
  integration gap BC4.1 and BC4.5 fill.

### 3.3 Issue records

One shape: `{code: StringName, severity: StringName, reason: String, target: StringName,
target_kind: StringName}`. Severity is `&"advisory"` or `&"blocking"`. `ok` = no blocking issue;
`can_apply` = no blocking issue and every advisory acknowledged; `strict_eligible` / growth
`eligible` = no issue at all. `code`, `severity` and `reason` agree everywhere. The target key has two spellings: `BuildingLotPolicy`
emits `target` + `target_kind`; `MassingPlan`, `FacadeModule`, `ExteriorDetails` and
`SiteValidation` emit `target_id`. Same value, different key — BC4.1 must read `target_id` then
`target`.

### 3.4 Lot policy — `&"lot_policy"` (CR-052, resolved and mounted)

```gdscript
# systems/zoning/ParcelRoot.gd
const LOT_POLICY_KEY := &"lot_policy"
func _register_lot_policy() -> void          # one stateless facade, registered in _ready()
```

The registered object is `BuildingLotPolicy.LotPolicyService`, a `RefCounted` that delegates:

```gdscript
func default_rules() -> Dictionary
func evaluate(shell_polygons, site_polygon, parcel, request := {}) -> Dictionary
func evaluate_for_growth(shell_polygons, site_polygon, parcel, request := {}) -> Dictionary
func zone_allows_use(zone_value: int, use_tag: StringName) -> bool
func make_issue(code, severity, reason := "", target := &"", target_kind := &"") -> Dictionary
```

`_exit_tree()` calls `ServiceLocator.unregister(LOT_POLICY_KEY, _lot_policy)`, so a departing root
cannot erase a newer registration. The pure statics stay directly callable; a reader that finds no
key degrades to the static call.

### 3.5 Assembly

```gdscript
# systems/building_editor/ExteriorAssembly.gd
static func assemble(draft: Dictionary, selection: Dictionary = {}) -> Dictionary
```

Result keys `blueprint`, `authoring`, `stories`, `issues`, `blocking`, `can_save`,
`estimated_cents`, `lot_id`, `selection`. BC4.2 extends the implementation; the signature does not
move.

`skills/01` §13 freezes 3.1–3.5 and §9 lists both keys. Every claim above was read from the source,
not copied from a report; where a report and the source disagree, the report is named as stale
(§6).

## 4. Contract requests filed

| CR | Title | Status | Owner |
|---|---|---|---|
| CR-051 | Building Creator HUD key and session surface | resolved | lane H (BC1.4) + lane B (BC2.1) |
| CR-052 | Lane-neutral lot-policy call | resolved | integrator (this pass) |
| CR-053 | Snapshot has no `settings` row | open | BC4.1 publishes, BC4.5 renders |
| CR-054 | No draft-side history for authored feature buckets | open | **no Wave 4 owner** — integrator decision |
| CR-055 | `MeshSurfaceSet` winding is opposite Godot's front face (CR-009 context) | open | BC4.2 |

CR-053 and CR-054 are the two "optional or unresolved" changes the brief names; CR-055 is the
shared-mesh-winding item, recorded against CR-009's established rule rather than as a new
convention. The inbox guard (`test_contract_requests.gd`, 173 assertions) passes: every id is filed
once, every cited id resolves, and section and status agree.

## 5. Wave 4 grants — actual integration dependencies

The five grants do not overlap by path, so the wave can run in parallel. These are the couplings
that exist anyway.

| Grant | Dependency | State | Owner of the action |
|---|---|---|---|
| BC4.1 | HUD key, session surface, intents | resolved (CR-051) | none |
| BC4.1 | one reversible entry for a feature edit | **missing** — `ExteriorDraft.gd` and `ExteriorDraftHistory.gd` are in no Wave 4 grant | integrator decides before launch (CR-054) |
| BC4.1 | live `settings` rows for BC4.5 | **missing** | BC4.1 publishes (CR-053) |
| BC4.1 | massing catalog merge | `MassingCatalog.added_rows()` is the delta; `catalog_rows()` and `snapshot_fragment()["catalog"]` are the full six-row set | BC4.1 |
| BC4.1 | facade extra runs | `FacadeRuns.collect(story, extra_runs, {"base_y": story_base})` — the row is story-local after the F4 fix; do not add the base twice | BC4.1 |
| BC4.1 | Studio has zero massing references | every Wave 3 module is unreferenced by the Studio (BC3.massing review F12) | BC4.1 |
| BC4.2 | shared mesh winding | wrong side for Godot's front face; three local builders work around it | BC4.2 (CR-055) |
| BC4.2 | `data/BuildingCosts.gd` rates | BC3.5 pins 247,600 ¢ for a 4 × 3 pad at 0.4 m from `WALL_PER_M2` | BC4.2 must re-run `test_bc35_massing` if a rate moves |
| BC4.2 | feature buckets | details/site/massing/roofs/facade each publish `assemble_bucket`/`evaluate` shapes to merge | BC4.2 |
| BC4.3 | `data/BuildingBlueprint.gd` | **no grant** — BC4.3 may use the existing `authoring` payload or file a CR; it may not edit the serializer | BC4.3 |
| BC4.4 | lot policy access | resolved (CR-052); read `&"lot_policy"` and tolerate null | BC4.4 |
| BC4.4 | `ParcelRoot.gd` | not in its grant; the registration is already done | nobody — do not edit it |
| BC4.5 | catalog, intents, issue list | resolved (CR-051) | none |
| BC4.5 | live property values | blocked by CR-053; fixtures are still possible | BC4.5 after BC4.1 |
| all | the prompts say `Working directory: D:\projects\Blockscape` | that is the original checkout, which holds concurrent user work | **run Wave 4 in `D:/projects/Blockscape-creator`** |

Two sequencing notes. BC4.1's acceptance ("smoke the final tool-to-mesh path with the integrated W4
output") crosses into BC4.2's output; it is a wave-gate check, not a BC4.1-alone check. And BC4.2's
winding flip changes the visible side of every existing shell, so its own re-run list includes
`test_building_math`, `test_bc21_studio`, the three feature suites and both Studio acceptance
scripts.

## 6. Windowed evidence, checked against the fix passes

I viewed all eight committed images at native size.

| Image | Size | What it shows | Status against the fix pass |
|---|---|---|---|
| `BC3.roof-detail.fix.roofs.png` | 1600×900 | hip (green), a second hip/pyramid (blue), a large shed/slab (pink) and a barrel (tan), each on a plinth; every roof face is visible from above | **post-fix**; this is the only roof capture (BC3.1's own `shots/bc31/` was gitignored and is absent) |
| `BC3.2.preview.png` | 1600×900 | five openings on one grey wall: a two-panel curved storefront with mullions, a 1.8 m window, a bay, a 1.2 m window, a door; trim rings and glass at depth | pre-`BC3.facade-site` fix. It cannot evidence D1 (reversed wall) or D2 (malformed anchors) — those were value-level and the image shows neither |
| `BC3.roof-detail.fix.details.png` | 1600×900 | porch with skirt, posts, rail and stairs; glass-railed balcony; columned loggia; awning; skybridge — tops lit, not black | **post-fix**; this is the corrected details capture |
| `BC3.3.preview.png` | 1600×900 | the same five fixtures with a black canopy and black deck tops | **pre-fix** — it is the photograph of review finding D1 (inside-out detail faces). Superseded by the image above; keep it as the finding's evidence |
| `BC3.4.preview.png` | 1280×720 | side-load garage, L-shaped driveway, cream parking pad, small signs/lights on grass | pre-fix; shows no shell, lot line, curb, stall division or issue overlay, so it cannot evidence D3 or G1 |
| `BC3.4.parking.png` | 1280×720 | three rows at 45°, 60° and 90°, each with a grey drive aisle and one dark access-aisle stripe | pre-fix; the occupied-loop fix is invisible here (it is a value change), and no stall line or fixture-in-aisle is drawn |
| `BC3.5.preview.png` | 1600×900 | 20-story tower, 8 m glazed lobby with two curved bays, setbacks at 6 and 16, trim bands, two white access strips; caption "1 detached" | pre-massing-fix; no image was re-captured after it, so the massing fixes have value-level evidence only |
| `BC3.5.base.png` | 1600×900 | lobby close-up: two curved glazed bays, trim bands, two white access strips | pre-massing-fix; the split-level pads and their retaining walls are not legible from this camera |

Conclusion: the images are consistent with their own reports and two are demonstrably pre-fix
(`BC3.3.preview.png` shows the defect the review named). Four predate their fix pass, and the
massing fix has no new capture at all. **No image proves a review fix**, because every review
finding was a value-level defect; the proof is in the assertions (504 / 409 / 571 / 769 / 606). The
wave gate's windowed acceptance remains the integrated Studio run (open Studio, switch all six
tabs, make one change from each, reverse a floor-stack edit once) — it is **NOT RUN** here.

## 7. Review-fix reconciliation

| Review | Verdict | Fix pass | What the fix covers | Residual |
|---|---|---|---|---|
| `BC3.massing.review.md` | FAIL | `BC3.massing.fix.report.md` — PASS, marker `BC3.massing.fix.done` = PASS | F1 stale `remove_platform` plan, F2 anchor detach + stack-id ownership, F3 insert identity + exact plan undo (`MassingHistory`), F4 facade base applied once, F5 upper sunken pad retaining wall, F6 load issues on `evaluate()`, F7 non-finite bulge, F8/F9 schema and codec, F10 wall-rate face cost, F11 catalog delta note | Studio wiring is BC4.1 (review F12); `snapshot_fragment()["catalog"]` is the full set — merge `added_rows()` |
| `BC3.roof-detail.review.md` | FAIL | `BC3.roof-detail.fix.report.md` — all five items fixed (marker `BC3.roof-detail.fix.done` says only "done", not PASS) | D1 detail faces outward (`DetailSurfaceSet`), D2 courtyard pick, D3 slanted concave outline refused with alternatives, D4 dome pinned to the eave, C1 `ok == usable` | F5 courtyard roof still needs a separate roof piece in BC4.2; new code `roof_outline_not_rectilinear` is additive |
| `BC3.facade-site.review.md` | FAIL | `BC3.facade-site.fix.report.md` — PASS (the fix pass started from the brief, not the file; its §1.1–1.4 match D1, D2, D3 and G1) | D1 reversed/split wall identity and face, D2 malformed anchors never abort evaluation, D3 parking overlap on occupied loops (37.49 m² overstatement removed), D4 text `side` no longer lucky, G1 access-aisle obstruction | G2 turning radius still published but not drawn; G3 seam opening refusal; G5 `SitePlan.propose` no-op reports ok; N1 non-finite origin; N2 paint anchor in a split gap |

Shared finding, still open: **`MeshSurfaceSet`** (CR-055). The massing fix, the roof-detail fix and
the site module all built their own winding-correct accumulator instead of editing it, and the
roof-detail fix says so explicitly ("`MeshSurfaceSet` is untouched for the assembly handoff"). The
source still flips on `cross.dot(normal) < 0` at `MeshSurfaceSet.gd:24-25` and `:36-39`, which is
the opposite of `Geom2D`'s documented front-face rule.

I measured it on this checkout instead of trusting the reports. A temporary headless probe added one
quad with `Vector3.UP` through `MeshSurfaceSet`, committed it and read the stored triangle back with
`Geom2D.faces_up()`:

```text
PROBE quad_requested_up faces_up=false cross_y=1.0
```

The front face points down, so the helper is inverted. The probe file was deleted. `BC3.5.report.md`
records the sign as having moved to `> 0`; the source and the measurement say otherwise, so that
report is the stale side of the drift.

## 8. Carried gaps with an owner

| Gap | Owner | Note |
|---|---|---|
| CR-053 `settings` rows | BC4.1 → BC4.5 | without it the Studio card stays the only settings surface |
| CR-054 feature history | integrator (launch decision) | extend BC4.1's grant to `ExteriorDraft.gd` + `ExteriorDraftHistory.gd`, or accept capture/restore |
| CR-055 shared winding | BC4.2 | re-run every shell suite with the flip |
| Site G2 turning radius | unassigned | no Wave 4 grant holds `features/site/**`; recommend BC4.1's site tool report it, or a Wave 5 pass |
| Site G3 seam opening refusal | BC4.1 | make the refusal honest ("wall face is 3.00 m") rather than a false size |
| Site G5 `propose()` no-op | BC4.1 | check `item_id` before treating a proposal as placed |
| Site N1 non-finite origin, N2 paint anchor in a split gap | BC4.1 / BC4.2 | value-level; record a decision, no signature change |
| Massing: `next_draft_story_id()` peeks the global counter | BC4.1 | insert immediately before the gesture, no id minted in between |
| Massing: `from_stories()` does not prune orphans | BC4.1 | `remove_story()` is the exact-pruning path; `evaluate()` reports `massing_feature_orphaned` |
| Three Worktree facts | note for the checkpoint | (1) the checkout carries many `M *.import` entries and CRLF churn that predate this pass and were not touched; (2) `ui/chrome/**`, `ui/theme/tokens.gd`, `ui/vitals/**`, `ui/minimap/**`, `ui/flyout/flyout_content.gd`, `tests/test_hud_chrome.gd` still show the user's in-progress HUD work — never staged by me; (3) `data/BuildingBlueprint.gd`, `BuildingStudio.gd`, `BuildingRoot.gd`, `BlueprintLibrary.gd`, `StudioCamera.gd`, `HUDRoot.gd` and `test_building_math.gd` carry the BC2.1 deliverables |

## 9. What I did not do

- No commit, tag, branch, reset, stash or push. The tree is exactly as the waves left it plus §2.
- No mesh, no builder, no `BuildingStudio.gd`, no `ui/**`, no `project.godot`, no `core/`.
- No windowed run: the Studio is headless in this pass. The five isolated preview scenes were not
  re-rendered; I verified the committed images instead. The integrated Studio acceptance for Wave 3
  is still owed at the wave gate.
- No agent and no frontier model was used (local-only pass, per `AGENTS.md` §8).
