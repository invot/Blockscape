# BC5.3 fix — colourway scope and the rendered body envelope (lane Z, Wave 5)

**Verdict: PASS.** F2 and F3 from `BC5.pool-runtime-assets.review.md` are fixed and
proven against the shipped templates. The 40 × 36 m tower lot now accepts the tower
with its baked body and driveway **fully inside the lot** (measured: body 33.325 ×
20.45 m at (0.125, 0.125); 0 of 7,500 body vertices and 0 of 4 site vertices outside).
A 26 × 24 m lot that fits only the old floor-0 slab is refused. A colourway-only pin
allows one variant, not every variant that shares the colourway, on both the library
path and the caller-supplied candidate path — including a candidate built from a
resolved variant blueprint, where the library row overrides the blueprint's stamped
selection. The full suite is green (36,533 assertions, 0 failures), and the pinned
engine repeated the plan signature in two windowed processes.

- Lane: **Z · zoning/growth** · Wave 5 fix pass · base `3e6a2e8`
- Workspace: `D:/projects/Blockscape-creator`, branch `codex/building-creator`
- Local first, pinned `Godot 4.8-beta3 (official c51ff06e8)`, a fresh `APPDATA` for
  every run, no git operation, no shared contract edit, no nested worker agent.

## 1. Files

| Path | Lines | Change |
|---|---:|---|
| `systems/zoning/DistrictBuildingPool.gd` | 342 | `entry_allows_design()` / `all_allows_design()`; the raw `entry_allows()` contract is now explicit |
| `systems/zoning/DistrictBuildingGrowthPolicy.gd` | 1,769 | variant-scoped colourway membership; rendered body + site envelope; multi-piece site work; detail/attachment reach; legacy site buckets |
| `tests/test_bc53_growth_policy.gd` | 1,114 | 4 new tests (+ the shipped fixtures); 254 assertions (was 134) |

`ParcelManager.gd` is **not** edited: it is owned by the atomic transaction agent. The
only file this fix needed there is a zone-table row, reported in §4. The shipped
`.tres` files are read by explicit path; the creator-folder catalog scan stays the
BC6.1 handoff.

## 2. F2 — a colourway pin is variant-scoped

A pool entry still stores only ids. The design decision moved into one rule:

```gdscript
static func entry_allows_design(entry, template_id, variant_id, colorway_id,
        selected_variant_id) -> bool
```

- A **colourway** pin (empty variant) allows only the candidate whose
  `variant_id` equals the selected variant. An unknown selection refuses it: growth
  never guesses.
- A **variant** pin and a **template** pin are unchanged.
- `entry_allows()` keeps its 4-argument signature and its raw-id meaning (a colourway
  matches every variant that carries it); its comment says so, and
  `entry_allows_design()` is the rule the policy uses.

The selected variant is carried on the supplied-candidate path from, in order:

1. a `library` row passed in the plan context (`selected.variant_id`, keyed by
   `template_id` and `blueprint_id`) — the template's stored selection is the
   authority,
2. the row's own `selected_variant_id` (new additive key),
3. the supplied blueprint's `authoring.template.selected.variant_id`.

The order matters: `BlueprintLibrary.resolve_variant()` stamps the *requested*
variant into the resolved copy's template record, so reading the blueprint first
would let a preview keep the variant it just resolved. The library row wins.

Tests (`test_a_colorway_pin_is_scoped_to_the_selected_variant`): the shipped store
supplies two caller candidates, `var_store_render` and `var_store_brick_custom`, both
with `cw_store_metal`. The pin allows exactly
`tmpl_corner_storefront:var_store_render:cw_store_metal`, 1 of 2 rows. The same
two-row set with no blueprint and a library row gives the same result. A candidate
built from `BlueprintLibrary.resolve_variant(store, var_store_brick_custom,
cw_store_metal)` is allowed by its own stamped selection when no library row is
supplied, and is refused when the library row selects `var_store_render` (idle,
`variant_missing`). With no selection of any kind the plan is idle `all_ids_stale`
and the stale code is `variant_missing`. The windowed probe repeats the 1-of-2 result.

## 3. F3 — the plan outline is the rendered body and site

`normalize_candidate()` no longer starts from floor 0. For a row with a blueprint it
builds the **body** from authored data, in plan space:

| Piece | Source |
|---|---|
| every floor slab | `BuildingBlueprint.get_floor_slab(i)` for all floors (upper wings count) |
| every massing platform | `MassingPlan.evaluate(authoring.features.massing)["platforms"][].parts[]`, kind `slab` |
| authored details | every story's `features.details` rows (porch, stair, awning, rail) |
| the selected variant's attachments | `authoring.template.variants[selected].attachments` (balcony, awning) |
| the caller's supplied footprint | unioned in, never shrunk |

The pieces are hulled by `Geometry2D.convex_hull()` and grown by `BODY_MARGIN_M`
(0.35 m), which covers the half wall thickness, trim and parapet caps. A hull is
conservative: a strict fit can refuse an L-shaped body but can never accept one
outside the lot. A detail box is placed on its host slab edge: width along the wall,
reach away from it. A stair or ramp adds the solver's own run (0.28 m tread per
0.18 m riser, or 1:12, plus the 0.9 m landing). That is why the terrace's 3.54 m
porch-and-stair reach and the store's 1.63 m awning reach are now inside the outline.

The blueprint's own site plan is the second envelope:
`SitePlan.preview(authoring.features.site, {shell})` → one or more pads, in plan
space. The bucket is read in every form the bake accepts: a plan dictionary, a
one-element plan array, or the older bare array of item rows. The site pads are
recentred with the body, rotated and translated with it, and each must lie inside the
**lot** (site work may cross the setback; the body may not). `step["site_polygons"]`
carries the exact pieces; `step["site_polygon"]` and `candidate["hardscape"]` keep a
single-polygon form for existing callers (the merged loop, or the largest pad when
the pads stay apart — never a hull across a gap, which could cross a concave lot's
notch).

The rendered-body test (`test_the_shipped_tower_uses_its_rendered_body_and_site_envelope`)
assembles each shipped template through `ExteriorAssembly.assemble()` and checks every
non-site mesh **vertex** (point-in-polygon, 1 cm tolerance) against `body_envelope()`,
not just its AABB:

| Template | Envelope (m) | Rendered body (m) | Result |
|---|---|---|---|
| Terrace Porch House | 9.70 × 16.24 (incl. porch + stair) | 9.244 × 15.662 | inside |
| Corner Store and Drive-Through | 16.70 × 16.30 (incl. awning) | 16.45 × 15.85 | inside |
| High Street Mixed-Use Tower | 33.70 × 20.70 (incl. plaza) | 33.325 × 20.45 | inside |

The tower fixture: a 40 × 36 m unzoned lot, no setback, seed 4242. The step chooses
the tower at the same deterministic pen; every shell and site point is inside the lot.
A 26 × 24 m lot is refused `no_fit`. A 38 × 38 m lot refuses the tower with a 3 m
setback (`setback`, because 32 × 32 m cannot hold the 33.7 m body in either rotation)
and accepts it without the setback — the setback now reads the rendered body.

## 4. F4 — `mixed_use` (report only; `ParcelManager.gd` owned elsewhere)

`ParcelManager.ZONE_USES` (unchanged) is:

| Zone | Allowed use tags |
|---|---|
| RESIDENTIAL | `residential`, `civic` |
| COMMERCIAL | `commercial`, `civic` |
| CIVIC | `civic` |
| INDUSTRIAL | `industrial` |
| PARK | `park` |

`mixed_use` is in no row, so the tower grows only on unzoned ground (`zone = -1`).
**Needed policy change (integrator / owner of `ParcelManager.gd`): add `mixed_use` to
the COMMERCIAL row.** A high-street mixed-use tower is a commercial lot use. Decide
separately whether a civic mixed-use building belongs in CIVIC; do not add it to
RESIDENTIAL, INDUSTRIAL or PARK without content that uses it.

Existing allowances tests and what they prove:

- `tests/test_zoning.gd::test_zone_use_gating_matches_the_building_rule`: residential
  takes residential and civic, refuses industrial; park refuses commercial; unzoned
  is permissive; an empty use is never vetoed. It does not mention `mixed_use`.
- `tests/test_bc15_policy.gd::test_zone_table_matches_the_registry`: all five zones ×
  six tags (`""`, residential, commercial, civic, industrial, park) match
  `BuildingLotPolicy.zone_allows_use` to `ParcelManager.zone_allows_use`; unzoned and
  an unknown future zone are permissive. It reads both tables, so adding a row keeps
  it green and it will automatically prove the new row's parity.
- `BuildingLotPolicy.zone_allows_use()` reads `ParcelManager.ZONE_USES`, so the change
  is one row in one table with no signature change and no policy edit.

No test asserts the tower on a zoned lot. The new fix tests keep the tower on unzoned
ground, exactly where the current table allows it.

## 5. Larger lots, legacy candidates, determinism

- `test_shipped_designs_place_on_large_lots_with_stable_steps`: three 60 × 50 m lots,
  all three shipped designs, chosen 3 with `fallback: none`; the reversed candidate
  array produces an identical `steps` array. Every chosen shell and site point is
  inside its lot.
- `test_legacy_candidates_still_place_unchanged`: a footprint-only row (no blueprint)
  keeps its exact 10 × 10 m outline, is chosen, and repeats identically. The existing
  `test_the_library_facade_resolves_variants_and_colorways` still resolves a legacy
  no-authoring blueprint through the library facade (the envelope falls back to its
  floor slab plus margin).
- The windowed probe prints the same plan signature
  `08042f019fa416b24c8e238146d7385b6753348af0e39e8d249c2eb75f10b070` in two separate
  processes for the three-design, three-lot plan. The focused suite already proved
  the same seed repeats every step.

## 6. Commands and exits

All runs from `/d/projects/Blockscape-creator` with a fresh
`APPDATA=$(mktemp -d /tmp/bc53fix-*)`.

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 339 scripts, 0 parse failures` · `OK` | **0** |
| `bash scripts/test.sh bc53_growth_policy` | `254 assertions, 0 failures` · `OK` | **0** |
| `bash scripts/test.sh` | `tests: 36533 assertions, 0 failures` · `OK` | **0** |
| `bash scripts/test.sh architecture` | `608 assertions, 0 failures` · `OK` | **0** |
| windowed focused: `"$(bash scripts/godot.sh)" --path . -s res://tests/run_tests.gd -- bc53_growth_policy` | `Vulkan 1.4.359 · Forward+ · AMD Radeon RX 9060 XT` · `254 assertions, 0 failures` | **0** |
| windowed probe: `"$(bash scripts/godot.sh)" --path . --resolution 1280x720 -s res://shots/bc53fix_boot.gd -- <png>` | `FIX_SUMMARY {"checks":13,"fails":0}` | **0** |

The windowed probe is a gitignored `shots/` harness (the same pattern the review
used). It loads the shipped tower, plans it on the 40 × 36 m lot, bakes it with
`RuntimeBake.build()`, mounts the resulting `RuntimeBakeInstance` in a Forward+ window,
and checks **every baked body and site vertex** in world space against the lot:

```
runtime_body  vertices=7500 bounds=[P: (0.125, 0.125), S: (33.325, 20.45)]
runtime_site  vertices=4    bounds=[P: (26.35, 12.35), S: (4.0, 20.0)]
lot           [P: (0.0, 0.0), S: (40.0, 36.0)]
outside body = 0, outside site = 0
```

The review's old plan put the body's max x at 41.10 m, 1.10 m outside. The fixed plan
puts the body's max x at 33.45 m, 6.55 m inside. The probe also confirms the 26 × 24 m
refusal, the 3 m setback refusal on 38 × 38 m, and the colourway scope. Capture:
`/tmp/bc53fix/tower3.png` (1280 × 720); the tower and its pad were visible in the
frame, with the body inside the pad. `plan_ms` was **4.597 ms** for the tower and
**8.897 ms** for three designs on three lots, so the authored-data envelope does not
turn the plan into a render-cost job.

## 7. Interface changes (all additive; nothing frozen changed)

```gdscript
# DistrictBuildingPool.gd
static func entry_allows_design(entry, template_id, variant_id, colorway_id,
        selected_variant_id) -> bool
static func all_allows_design(pool, template_id, variant_id, colorway_id,
        selected_variant_id) -> bool

# DistrictBuildingGrowthPolicy.gd
static func allowed_candidates(pool, candidates, selected_variants: Dictionary = {})
static func body_polygons(blueprint) -> Array[PackedVector2Array]
static func body_envelope(blueprint) -> PackedVector2Array
static func site_polygons_from_blueprint(blueprint) -> Array[PackedVector2Array]
const BODY_MARGIN_M := 0.35
```

Candidate rows gained `selected_variant_id` and `site_polygons`; steps gained
`site_polygons`. `step["footprint_area_m2"]` now means the body envelope area (the
hull), not floor 0; no current consumer reads it, and the field name is unchanged.
`entry_allows()` / `all_allows()` keep their signatures. No new save key, no
`ParcelManager` edit, no contract request. BC6.1/BC6.2 can call `body_envelope()` /
`site_polygons_from_blueprint()` to quote the same outline the plan uses.

## 8. Limits

- A convex hull is conservative for an L-shaped body: a tight concave lot can be
  refused when an exact L would fit. Growth never accepts an outside body.
- The body envelope reads authored plan pieces, not a bake. A future detail family
  that publishes no width/depth falls back to a small square; the three shipped
  templates are covered.
- A multi-piece site keeps every piece in `site_polygons`; the single-polygon field
  the lot policy sees is the largest pad, so a second pad's road/neighbour overlap is
  not re-checked by `BuildingLotPolicy` (each pad is still checked against the lot).
- The `0.35 m` body margin is a plan cushion for wall faces and trim, not a measured
  per-material overhang.
- Road-aware access, street-side selection and the actual placement remain BC5.2 and
  BC6.2. The zone table remains `ParcelManager`'s (see §4).
- The catalog scan for `assets/blueprints/creator/` is BC6.1. The fixtures load the
  three files by explicit `res://` path; `BlueprintLibrary.list_templates()` is still
  empty until BC6.1 registers the folder.

## 9. Lane discipline

Only the three granted files, the two named artifacts and the gitignored `shots/`
probe were written. `ParcelManager.gd`, `assets/CREDITS.md`, `docs/CONTRACT-REQUESTS.md`
and every sibling lane are untouched. No commit, tag, push or reset was run.
