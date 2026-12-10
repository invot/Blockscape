## BC5.3 — District pool and deterministic candidate ranking (lane Z, Wave 5)

**Verdict: PASS (lane).** The district keeps an Allowed Building Pool that pins
template-wide, variant and colorway choices in the existing `parcels` save section.
Growth filters candidates by those ids, places each design with rotation, setback,
hardscape and a 7.5 m side-access turning apron, judges it through
`BuildingLotPolicy.evaluate_for_growth()`, and ranks the survivors with a seeded stable
order plus a variation penalty for designs already chosen on the three nearest lots.
Protected and occupied parcels are never touched. Repeat seeds reproduce identical
steps. The policy is a pure static function, so BC6.2 can call it from any cadence.

The lane's headless gates are green (`check.sh` 334 scripts / 0, `bc53_growth_policy`
134 / 0, `architecture` 602 / 0) and the focused suite also passes in a windowed
Forward+ process. The **shared full suite is red on one assertion owned by a sibling
lane**: `test_assets_credits` fails because BC5.5's new `assets/materials/building_creator/*`
files landed without a credits row. That file is outside this grant; §2 records the
measured runs and the exact integrator action.

- Lane: **Z · zoning/growth** · Wave 5, task BC5.3 · requires BC4.3 and BC4.4 (both present)
- Checkout: `D:/projects/Blockscape-creator`, branch `codex/building-creator`, base `3e6a2e8`
- Local first: no escalation was used; no nested agents; no commits or tags.

### 1. Files

**Created (all inside the grant):**

| Path | Lines | What it is |
|---|---|---|
| `systems/zoning/DistrictBuildingPool.gd` | 298 | `DistrictBuildingPool`: per-district pins, id filtering and the pool's own versioned save row |
| `systems/zoning/DistrictBuildingGrowthPolicy.gd` | 1310 | `DistrictBuildingGrowthPolicy`: candidate normalisation, pool filtering, placement/rotation, strict evaluation, ranking, plan and sparse fallback |
| `tests/test_bc53_growth_policy.gd` | 724 | 16 test methods, 134 assertions |
| `*.gd.uid` (3) | — | engine-generated UID sidecars for the two new scripts and the test |

**Edited (inside the grant):**

| Path | Change |
|---|---|
| `systems/zoning/ParcelManager.gd` | `_building_pool` member; `get_building_pool` / `set_building_pool` / `get_growth_seed` / `set_growth_seed`; an optional `district_pool` key in `save_state()`; a tolerant read in `load_state()`; `clear()` resets the pool. No existing signature changed. |

`git status` for the lane: `M systems/zoning/ParcelManager.gd`, the two new scripts,
their three `.uid` files and `tests/test_bc53_growth_policy.gd`. No sibling file was
touched. The pre-existing modified `*.import` files in the checkout were left alone.

### 2. Commands run (pinned Godot 4.8-beta3, isolated `APPDATA`)

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh res://systems/zoning/DistrictBuildingPool.gd` | `check: 1 script, 0 parse failures` · `OK` | **0** |
| `bash scripts/check.sh res://systems/zoning/DistrictBuildingGrowthPolicy.gd` | `check: 1 script, 0 parse failures` · `OK` | **0** |
| `bash scripts/check.sh res://tests/test_bc53_growth_policy.gd` | `check: 1 script, 0 parse failures` · `OK` | **0** |
| `bash scripts/test.sh bc53_growth_policy` | `test_bc53_growth_policy.gd 134 assertions, 0 failures` · `test.sh: OK` | **0** |
| `bash scripts/check.sh` | `check: 334 scripts, 0 parse failures` · `check.sh: OK (project parse)` | **0** |
| `bash scripts/test.sh architecture` | `test_architecture.gd 602 assertions, 0 failures` · `test.sh: OK` | **0** |
| `bash scripts/test.sh` (first run, before BC5.5's assets landed) | `tests: 35356 assertions, 0 failures` (then 55 test files) · `test.sh: OK` | **0** |
| `bash scripts/test.sh` (after the audit fixes, two runs) | `tests: 35564 assertions, 1 failure` — `test_assets_credits.gd 27 assertions, 1 failures`, the uncredited `assets/materials/building_creator/*` row; every other file green, including `test_bc53_growth_policy.gd 134/0` | 1 |
| `bash scripts/test.sh assets_credits` | `27 assertions, 1 failures` — same sibling assertion, reproduced alone | 1 |
| `bash scripts/test.sh bc53_growth_policy` (same session as the failure) | `134 assertions, 0 failures` · `OK` | **0** |
| windowed runner: `"$(bash scripts/godot.sh)" --path . -s res://tests/run_tests.gd -- bc53_growth_policy` | `Vulkan 1.4.359 - Forward+ - AMD Radeon RX 9060 XT` · `134 assertions, 0 failures` | **0** |

`APPDATA` was a fresh `/tmp/bc53-*` directory for every Godot run. The focused suite was
run in a windowed Forward+ process, not headless.

**Shared-gate note.** The full-suite failure is `test_assets_credits` and the files it
lists are all `assets/materials/building_creator/**` written by the parallel BC5.5 lane:
the credits ledger has no row for them yet. This grant cannot edit `assets/CREDITS.md`
or `test_assets_credits.gd`. Two retries, minutes apart, reproduced it while
`architecture`, the focused lane suite and every other file stayed green. **Integrator
action:** add the BC5.5 material rows to the credits ledger (or let BC5.5 finish), then
re-run `bash scripts/test.sh`. No BC5.3 file is involved.

### 3. What shipped

**Pool (one per district).** An entry is
`{id, template_id, variant_id, colorway_id, scope, enabled}` with primitives only.
Scope is derived, never trusted: colorway non-empty → `colorway`, variant non-empty →
`variant`, otherwise `template`. `add_entry` refuses an empty/invalid template id and
a duplicate triple (returning the existing entry); `remove_entry`,
`set_entry_enabled`, `clear` and `duplicate_pool` are the BC6.3 editing surface.
`entry_allows()` is the only membership rule, so a stale id can only answer "not
allowed", never resolve to a different design.

**Persistence.** `ParcelManager.save_state()` appends
`"district_pool": {"version": 1, "seed": int, "entries": [...]}` **only** when the pool
has an entry or the seed is non-zero. A Wave 4 section is byte-identical and loads with
an empty pool and seed 0. `load_state()` clears the pool first, then loads known rows;
a newer pool version, a non-array `entries`, a non-dictionary row, a duplicate id or a
duplicate triple is warned and skipped, never a failed district load. Loaded entry ids
are passed through `Ids.observe()`, so `Ids.next()` cannot hand one out again.

**Candidate sources.** `plan()` accepts either supplied rows (`context.candidates`) or
the approved BC4.3 facade (`context.library` + `context.resolver` with
`resolve_template(tid, vid, cid)`). A template-wide pin expands to every variant and
colourway the row publishes (capped at 24 combinations), a variant pin to every
colourway of that variant, and a colourway pin to the selected/first variant with that
colourway. A missing provider is a readable idle plan. `candidate_options` supplies
per-template side-access/hardscape data for library designs until BC7.1 mounts the
real defaults.

**Placement.** Every candidate tries the context rotations (default 0/90/180/270). For
each rotation it tests a deterministic anchor set (buildable centre, four bound-corner
pairings, every buildable vertex against every footprint corner). The footprint must
fit the setback-inset of the lot (area containment, 0.1 m² tolerance). Among valid
placements it prefers the largest minimum clearance, then the deepest apron, then the
earlier rotation and anchor. No fit reports `setback` when a setback is active, else
`no_fit`.

**Strict evaluation.** The placed shell and its site polygon go through
`BuildingLotPolicy.evaluate_for_growth()` with the candidate's zone tag, height, the
growth rules, optional roads/neighbours and the lot as its own ignored neighbour. No
acknowledgement is ever forwarded; growth cannot reuse a manual override. Zone, height,
setback, district, road, neighbour and access issues all make the candidate ineligible.

**Hardscape and turning.** A candidate's local hardscape polygon moves with the
footprint and must lie inside the lot; a side-facing garage needs a 7.5 m deep,
3 m wide apron on one of the four faces, and that apron must lie inside the lot.
The 7.5 m requirement is a **floor**, not a default: `normalize_candidate()`, `_place()`
and `_best_apron()` clamp any smaller `turning_depth_m` (a 4 m candidate or a 4 m
`candidate_options` row still needs 7.5 m), so the strict filter cannot be weakened
through its input. Below the threshold the candidate is ineligible with
`turning_clearance`; an unfittable pad is `hardscape_fit`. Both are advisory issues in
the record (a manual caller could acknowledge them) but strict growth requires zero
issues, so they filter. A face with no boundary in the outward direction now reports
0 m, never an unlimited depth.

**Ranking.** Sort key: eligible first, then variation penalty, then an FNV-1a hash of
`seed|parcel|design key`, then the design key. The penalty reads the three nearest lots
(centroid distance, id tie-break) that have a used design: +3 for the exact design,
+1 for the same template family. `used_designs` seeds the run and is extended with each
choice, so nearby lots in one plan influence each other. No Dictionary iteration order
is read.

**Sparse fallback.** Fewer eligible designs than vacant lots → designs repeat in the
same deterministic order and `fallback` is `repeat_designs`. Empty pool, missing
provider, an entirely stale pool, or an allowed set with no designs → `status:
&"idle"` with `empty_pool`, `provider_missing`, `all_ids_stale` or `no_candidates`, and
`fallback: &"idle"`. Lots that cannot take a design are
`no_fit`/`turning_clearance`/`setback`/`hardscape_fit`; if none can, the plan is
`refused` with `fallback: &"stable_refusal"`. Nothing mutates parcels, locks, treasury
or the command stack in any branch.

### 4. Interface handoffs (exact)

```gdscript
# systems/zoning/DistrictBuildingPool.gd
func get_seed() -> int
func set_seed(value: int) -> void
func get_count() -> int
func is_empty() -> bool
func get_entries() -> Array[Dictionary]              # deep copies
func get_entry(entry_id: StringName) -> Dictionary
func has_entry(entry_id: StringName) -> bool
func add_entry(template_id: StringName, variant_id := &"", colorway_id := &"") -> Dictionary
func remove_entry(entry_id: StringName) -> bool
func set_entry_enabled(entry_id: StringName, enabled: bool) -> bool
func clear() -> void
func duplicate_pool() -> DistrictBuildingPool
func to_state() -> Dictionary
func load_state(state: Dictionary) -> Error
static func all_allows(pool, template_id, variant_id, colorway_id) -> bool
static func entry_allows(entry, template_id, variant_id, colorway_id) -> bool
static func scope_for(variant_id, colorway_id) -> StringName
static func normalize_entry(raw: Dictionary) -> Dictionary

# systems/zoning/DistrictBuildingGrowthPolicy.gd (all static, schedule-independent)
static func required_turning_depth_m() -> float                 # 7.5, the floor
static func default_growth_rules() -> Dictionary                # policy defaults + 3 m setback
static func design_key(template_id, variant_id, colorway_id) -> String   # "t:v:c"
static func design_family(key: String) -> String
static func normalize_candidate(raw: Dictionary) -> Dictionary
static func allowed_candidates(pool, candidates: Array[Dictionary]) -> Array[Dictionary]
static func stale_entries(pool, candidates: Array[Dictionary]) -> Array[Dictionary]
static func rank(pool, parcel, candidates, context := {}) -> Array[Dictionary]
static func plan(pool, parcels: Array[ZoneParcel], context := {}) -> Dictionary
static func plan_for_district(manager: ParcelManager, context := {}) -> Dictionary

# systems/zoning/ParcelManager.gd (additive)
func get_building_pool() -> DistrictBuildingPool
func set_building_pool(pool: DistrictBuildingPool) -> void
func get_growth_seed() -> int
func set_growth_seed(value: int) -> void
```

**Plan result:** `ok, status (&"planned"|&"idle"|&"refused"), seed, pool_size,
resolved, chosen, vacant, idle_reason, fallback, stale_entries, steps`.

**Step:** `parcel_id, parcel_revision, reason, ranked, design_key, template_id,
variant_id, colorway_id, family, rotation_deg, anchor (Vector2), height_m, use_tag,
footprint_area_m2, apron_depth_m, shell_cents, shell_polygons, site_polygon,
apron_polygon, blueprint (BuildingBlueprint|null), strict`.

**Context for BC6.2:** `seed`, `rules`, `roads` (omit to skip access), `neighbors`,
`candidate_options`, `rotations_deg`, `used_designs`, `stale_parcel_ids`,
`parcel_revisions`, `limit`, plus `candidates` or `library` + `resolver`.

- **BC6.2:** call `DistrictBuildingGrowthPolicy.plan_for_district(parcels, context)`
  once per bounded cycle. Keep `parcel_revisions` and `stale_parcel_ids` current, then
  re-check vacancy and placement before executing; this lane does not place. An idle
  plan has `steps == []` and a named `idle_reason`, and is safe to log once per cycle.
- **BC6.3:** every pool edit goes through `ParcelManager.get_building_pool()` and the
  methods above; the pool is already inside the `parcels` save, so no new provider and
  no UI import of a system is needed. `enabled: false` keeps the row without allowing
  it.
- **BC7.1:** the real `candidate_options` for side access and hardscape, and the
  `library`/`resolver` mount, are the only remaining data wiring.

**Pool save row:** `"district_pool": {"version": 1, "seed": int, "entries": [{id,
template_id, variant_id, colorway_id, scope, enabled}]}`. `ParcelManager`'s section
version stays **2** and `get_save_version()` stays **1**: the key is additive, absent
on old saves, and ignored by an older reader.

### 5. Acceptance evidence (tests)

| Acceptance | Test |
|---|---|
| allowed ids filter correctly | `test_allowed_ids_filter_the_candidate_set`, `test_the_library_facade_resolves_variants_and_colorways` |
| strict rules never accept overridden cases | `test_strict_rules_never_accept_an_acknowledged_case` (zone + height with `acknowledged`, plus a direct `evaluate_for_growth` assertion) |
| the 7.5 m side-access case fails below threshold | `test_side_access_needs_the_seven_point_five_metre_turning_apron` (17×12 lot: 10 m shell → 7.0 m fails `turning_clearance`; 9.5 m shell → 7.5 m chosen; a 4 m request is clamped to 7.5 and still fails) |
| repeat seeds reproduce identical rank | `test_repeat_seeds_reproduce_an_identical_rank` (whole `steps` arrays equal; a second seed is also repeatable) |
| nearby designs affect ordering | `test_nearby_designs_change_the_order` (exact penalty 3; the used design drops to second) |
| a singleton candidate still works | `test_a_singleton_candidate_still_places` (3 lots, one design, `repeat_designs` fallback, `plan_for_district` parity) |
| stale/removed ids | `test_stale_or_removed_ids_are_reported_never_used` (`template_missing`, `variant_missing`, `colorway_missing`; all-stale is idle) |
| protected parcels | `test_protected_and_occupied_parcels_are_untouched` (locked lot, protected id with a cleared flag, occupied lot, one free lot; revision and associations unchanged) |
| rotation, setback, hardscape | `test_rotated_extents_fit_only_when_rotated`, `test_setback_shrinks_the_buildable_lot`, `test_hardscape_must_fit_inside_the_lot` |
| pool persistence and old saves | `test_pool_persists_template_variant_and_colorway_pins` (save→load→save equality, no key on an empty pool, Wave 4 section, hand-edited v9 pool) |
| empty / disabled / missing source is idle | `test_an_empty_pool_or_missing_provider_is_a_stable_idle` (empty pool, missing resolver, disabled pool with no candidates) |
| stale target | `test_a_stale_target_is_skipped` |

### 6. Visual evidence

- **Windowed runner: PASS.** Pinned 4.8-beta3 opened a Vulkan Forward+ window on the
  RX 9060 XT and ran the focused suite: 134 assertions, 0 failures, exit 0. This runs
  the geometry, policy and persistence paths with the rendering server up, but the
  test scene has no camera, so **no frame was captured**.
- **Integrated visual: NOT RUN.** This lane has no render or UI wiring (UI editing is
  BC6.3, placement is BC6.2/BC7.1), so there is nothing to mount in the district. The
  exact integrator check: save a district with a pool of two templates and one
  variant/colourway pin, run `plan_for_district` with the library mounted, and confirm
  each chosen step's `shell_polygons`/`site_polygon` land inside its lot with the apron
  on the garage side; then load the save and confirm the pool, seed and entry scopes are
  identical. The wave's integrated windowed check remains the integrator's.

### 7. Contract requests

**None.** No frozen signature was changed. The new class names, the three
`ParcelManager` methods and the optional `district_pool` save key are additive and do
not need a contract edit. `ParcelManager.get_save_version()` stays 1 and the section
version stays 2 because an old reader ignores the extra key and a new reader defaults a
missing one — the same rule BC5.2 used for `curbs`. `docs/CONTRACT-REQUESTS.md` was not
edited (integrator-owned).

### 8. Known gaps / remaining work

- **Rotation model:** orthogonal rotations (plus any caller-supplied `rotations_deg`).
  Free 45° placement and the building's own authored rotation are BC6.2's placement
  transform; the policy's footprint is the AABB-safe plan outline.
- **Hardscape** is one local polygon per candidate. A design with several detached
  pads needs either a merged polygon or a later additive candidate key.
- **Side access** does not know which side faces the street. The rule is "some face has
  a 7.5 m apron inside the lot"; a street-aware rule belongs with the BC5.2 curb plan
  and BC6.2's final re-check.
- **`parcel_revision`** in a step is `-1` unless the caller passes `parcel_revisions`;
  BC6.2 owns the current revision and the pre-execution re-check.
- **Library data for side access** comes from `candidate_options` until BC7.1 mounts
  it. Library designs default to no side access and no hardscape.
- **No price is computed here.** `shell_cents` is passed through as integer cents for
  BC6.1's quote; this lane spends nothing and cannot double-charge.
- **Shared full suite:** see §2. The only red assertion is `test_assets_credits`, owned
  by the parallel BC5.5 asset lane and outside this grant.

### 9. Lane discipline

Only the four granted paths, the three engine-generated `.uid` sidecars and the two
named report artifacts were written. `project.godot`, `core/`, `data/`, `ui/` and every
sibling lane are untouched. No git operation changed the shared checkout; the
integrator commits and tags.
