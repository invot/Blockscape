## BM0.2 — Editable building model audit: report

**Revision.** Audit started at `a63254583100c576fe96177c4c07e0520e2fd810` with a dirty roads/terrain/zoning tree. HEAD moved to `87e35f92fd9c5235cb39195a7c06824b59fe52d9` during the audit; `git diff` between the two shows no change under `systems/building_editor`, `data/Building*`, `ui/block_builder` or `tests/test_block*`. The dirty files at the end (roads, TitleDistrict, CREDITS, vehicle test) are not relied on.

**Files.** Created only this report, `BM0.2.done` and `BM0.2.evidence/` (`main.gd`, `probe.gd`, `probe_district.gd`, two logs). No source, test, content or setting edited.

Below, `BE/` = `systems/building_editor/`. **T** = observed in a probe or test. **I** = read from code, not run.

### 1. How the model works

| Piece | Role |
|---|---|
| `BE/blocks/BlockMass.gd:33` | A section: int `id`, shape box/tower, metres x/z/w/d, `base`, `floors`, look keys, `faces` overrides |
| `BE/blocks/BlockPlan.gd:115` `rebuild_cells` | While `massed`, masses are truth; grid lines and cells are regenerated from them |
| `BE/blocks/BlockPlan.gd:164` `drop_masses` / `:172` `to_masses` | Switch to cell editing / re-derive boxes from cells |
| `BE/blocks/BlockPlan.gd:549` `compile` | Plan to `BuildingBlueprint` (walls, openings, one roof type); plan stored in `blueprint.blocks` |
| `BE/blocks/BlockPlan.gd:700` `from_blueprint` | Any blueprint without `blocks` is rasterised from floor slabs |
| `BE/blocks/BlockSession.gd:94` `load_blueprint` | Opens a design; always `to_masses()` |
| `BE/BuildingShellBuilder.gd:20` | Draws from `blocks` when present, not from `floors` |
| `BE/BuildingRoot.gd:221`, `:288` | Apply/Build: `LiveLotQuote` then `ApplyLotEditCommand`; revision path calls `BuildingRegistry.replace_blueprint` (`:137`) |
| `BE/ExteriorAssembly.gd` (`snapshot_from_blueprint`, `_legacy_snapshot`, `carry_openings`) and `BE/BuildingStudio.gd:1780-1830` | The detailed Studio's second model: `blueprint.authoring` stories/blocks/components with string ids |

**Visible tools versus cell editing.** The Block Builder HUD offers only Select, Block, L, U, Tower, Garden (`ui/block_builder/block_builder_hud.gd:9-17`), and the hotkeys match. All are mass based. `build`, `paint`, `details` and `paint_all` still exist in `BlockSession` (`:17`, `:443`, `:551`, `:611`, `:728`) and `BlockBuilder` (`:650-700`), and they call `drop_masses`, but I found no HUD control or key that selects them. They are reachable through the session API and tests only.

### 2. Risks, with fixture and before/after

**R1 (highest). "Apply changes" with no edit replaces an authored shell, free and silently. T** (`probe_district.log`)
Fixture `tests/fixtures/building_creator/linked_tower_v2.tres` placed, opened, applied untouched.

| Field | Before | After Apply | After undo |
|---|---|---|---|
| `authoring` | present | gone | present |
| `blocks` | empty | present | empty |
| revision | 0 | 1 | 2 |
| charge / message | | 0 cents / none | |

Save then load keeps the stripped version. Same path on `legacy_shell_v1.tres` adds `blocks`. Cause: `_commit_on_site` compares the recompiled blueprint, not whether the player changed anything. Undo recovers it only within the session.

**R2. Opening an imported design rewrites it. T** (`probe.log`, hand-built L in `probe.gd::_imports`)

| Field | Source | Block Builder output |
|---|---|---|
| window | 0.60x0.60 sill 1.90 at (1.08, 0) | 1.20x1.30 sill 0.90 at (1.00, 0) |
| door | 2.40x2.60 at (6.50, 4) | 1.10x2.30 at (5.25, 4) |
| wall material / thickness | timber / 0.4 | facade material / 0.2 (thickness I) |
| props | 1 | 0 |
| style_id | custom_style | greybox |
| cost (cents) | 5,091,100 | 5,047,400 |

`legacy_shell_v1`: 0 of 7 openings identical, count and cost unchanged. `linked_tower_v2`: `authoring` (site, details, finishes, openings, roofs buckets, story ids) dropped, cost unchanged, so price does not detect the loss. Arc plus diagonal fixture: 5 walls to 20, parts 1 to 6, cost 4,652,700 to 5,140,100 (+10.5%).

**R3. Overwrite of the player's library file. I.** `load_design` keeps the id for user designs (`BlockSession.gd:123`); Save or "Build it" writes `session.blueprint()` under it (`BuildingRoot.gd:209`, `:230`). With R2 this replaces the authored `.tres`.

**R4. Studio and block plan disagree. T** (`probe.gd::_studio_on_blocks`, starter cottage)
- Roof set to Flat in the Studio: `roof_type` 1 to 0, price 2,801,500 to 2,556,500, but `blocks.roof` and the mass roof stay `gable`, so the drawn roof should not change (drawing: I, from `BuildingShellBuilder.gd:20`).
- One geometry edit: `blocks` removed, `authoring` created, walls 4 to 6, openings 10 to 4. Hand-set block faces are lost (I).

**R5. Face overrides are anchored to a bay index and an absolute storey. T** (`probe.gd::_tower`, `_grid_drift`; key `"dir:level:bay"`, `BlockPlan.gd:155-160`)

| Gesture | Edited window, plan metres |
|---|---|
| initial (L3) | x 6.25 |
| width 7.5 to 12, right wall | x 6.00 |
| left wall moved 4.5 m out | x 1.50 (jumps 4.5 m) |
| a neighbouring part adds a grid line (separate fixture) | x 8.38 to 8.00 |
| floors 6 to 3 to 6 | hidden, then restored (kept) |
| section `base` 0 to 1 | stays on absolute L3, so it is one storey lower within the section (trial only) |

**R6. Automatic details reshuffle when the grid moves. I.** `face_hash` (`BlockPlan.gd:434`) hashes cell indices; `make_lines` (`:285`) re-splits bays on every mass edge.

**R7. Cell editing destroys sections. T, but API-only today** (`probe.gd::_tools_drop`)
One `paint_at`: parts 2 to 0; `alternate` spacing and `arch` windows lost (openings 32 to 36, cost 11,581,900 to 11,688,300); tower becomes boxes. Then selecting Select: 6 new boxes, all cottage/paint/auto/pitch 38/gables auto, new ids, selection 0, **no undo entry**. Trim lost (I).

**R8. Section ids are reused. I.** `next_mass_id` is max+1 (`BlockPlan.gd:78`), so deleting the newest part and adding one reuses its id. `apply_look_to_all` erases every other section's face overrides (`BlockSession.gd:408`).

**R9. Forward compatibility. I.** `BlockPlan.from_dict` returns null for any `version` other than 1 (`:819`); it and `BlockMass.from_row` drop unknown keys. A version bump makes an older build fall back to the plain shell; a new optional key is silently lost if an older build resaves.

**R10. One building per lot. T** (`probe_district.log`): with communities on, a second detached instance on an occupied lot is refused (`BuildingRegistry.gd:57-70`); load validation also rejects a district that has two (`district_load_problem`, `:373-420`, I). One blueprint cannot hold a detached part either: `_checked` refuses a disconnected plan (`BlockSession.gd:324`), and the footprint is one floor-0 loop.

**R11. Draft and history. I.** The new-building draft is memory only (`BuildingRoot.gd:160`). `set_paint` changes the plan with no undo entry (`BlockSession.gd:721-726`). Undo does not restore selection.

**Held up. T:** block plans survive `to_dict` and `.tres` round trips with equal cost; 0 of 27 stock designs change through `to_masses`; face overrides survive shrinking and regrowing.

### 3. Proposed volume model (for BM0.1 to accept or change)

1. **Authority.** `blocks.masses` is the only authored truth for block buildings; cells, grid lines and `floors` are derived. Retire cell editing, or make it emit masses. `to_masses` runs on import only, never on a tool change.
2. **Section anchor.** `sid` = mass `id`, never reused: optional plan key `next_id`, default max+1.
3. **Face anchor.** `{sid, face: 0..3 or "roof", storey: relative to the section base, from: "start"|"end"|"center", at_m: snapped 0.25}`. Resolve to the nearest bay after rebuild. Out of range = dormant, never deleted. `from` is the edge nearest at edit time, so moving the far wall leaves the window in place.
4. **Detail seed.** Hash `(plan.seed, sid, face, storey, anchor)` instead of cell indices. This changes the look of existing designs, so apply only to plans carrying an opt-in key (BM2.1 decides).
5. **Override strategy.** Entries are `{anchor, field, value, state: custom|locked|suppressed}`; absent means automatic. Shuffle, restyle and "apply to all" skip custom and locked.
6. **Old saves.** Keep `VERSION = 1` and add optional keys only. No `next_id`: max+1. Old `faces` `"dir:level:bay"`: convert on load against the grid that load produces, `storey = level - base`; keep writing `faces` until C drops old-build support. No `masses`: `to_masses` as today.
7. **Non-block shells** (no `blocks`, or `authoring` present): the Block Builder must not overwrite them. Either open read-only with "Open in detailed editor", or "Convert a copy" under a new id. An untouched session must be a no-op.
8. **Studio on block shells.** Studio save must either keep `blocks` in step or explicitly convert to a copy; never keep a stale plan.

Interface example (additive, inside `blueprint.blocks`):

```gdscript
{"version": 1, "next_id": 3, "seed": 7,
 "masses": [{"id": 1, "x": 0.0, "z": 0.0, "w": 8.0, "d": 6.0, "base": 0, "floors": 2, "faces": {}}],
 "overrides": [{"sid": 1, "face": 0, "storey": 1, "from": "start", "at_m": 5.0,
                "field": "detail", "value": "tall", "state": "custom"}]}
```

For BM1.x consumers today: one gesture = `begin_stroke()` ... `end_stroke()`; previews = `trial_add/trial_mass/trial_remove`; commit = `commit_trial`; a draft is `plan.to_dict()` plus `design_id`, `mode`, `instance_id`, `lot_id`.

**Disconnected accessories.** Keep each blueprint connected. A property = one lot with one primary `BuildingInstance` plus accessory instances carrying an additive `primary_id: StringName` (`""` = primary), each with its own blueprint, cost, revision and undo. Grouped edits are one district transaction (BM3.5). Needs changes in `BuildingRegistry.accepts_instance` and `district_load_problem`, `BuildingRoot.gd:131` (opens `ids[0]`), and demolish/relocate grouping. Older builds would refuse such a district.

### 4. Contract requests for BM0.1 (serial entry; no §11 file edited by me)

| Request | Caller | Fallback | Blocks |
|---|---|---|---|
| Untouched or lossy Block Builder sessions must not replace a shell (R1-R3). Behaviour fix in lane B, no signature change | BM1.1, BM1.2 | Disable Apply for shells without `blocks` or with `authoring` | Wave 1 draft safety |
| Optional `blocks` keys `next_id`, `overrides` (section 3) | BM2.x, BM3.x, BM9.x | Current `"dir:level:bay"` | Wave 2 locked windows |
| `BuildingInstance.primary_id` and "one primary per lot" rule (B and Z) | BM3.4, BM3.5 | One building per lot | Wave 3 detached garage |

Ownership to settle with BM0.4: `BE/blocks/BlockBuilder.gd` (lane B path) also owns the builder's pointer, keys and camera.

### 5. Commands and exit codes

| Command | Exit |
|---|---|
| `bash scripts/check.sh` | 0 (rerun at the end with the probe scripts in the tree: 594 scripts, 0 parse failures) |
| `bash scripts/test.sh contract` | 0 (679 assertions, 0 failures) |
| `bash scripts/test.sh architecture` | 0 (949 assertions, 0 failures) |
| `bash scripts/test.sh` | 0 (66,421 assertions, 0 failures) |
| `godot --headless ... BM0.2.evidence/main.gd -- probe.gd` | 0 |
| same with `probe_district.gd` | 0 |
| `godot --path . -- --dev` and the windowed check | **NOT RUN** |

**Windowed check NOT RUN:** run rules leave the real window to the integrator's final gate. No district, treasury, frame time or visual observation is claimed here.

### 6. Coverage gaps for implementation waves

- No test for an untouched Apply leaving the shell identical.
- No test for import fidelity (opening positions/sizes, props, authoring, curves); existing import test checks width and that a door exists.
- `test_block_masses.gd:89` checks the override value survives a resize, not where it lands.
- No Studio-on-block-shell test; no forward-compat or JSON round-trip test with `blocks`.
- Not exercised: a window authored in the Studio through its facade tool (the loss is shown at the level of the whole `authoring` record), relocate, growth-placed buildings.
