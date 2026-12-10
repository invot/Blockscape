## BC1.5 — Shared warning and fit evaluation: report

> **Post-review correction (2026-12-09).** The four real review findings were fixed and
> regression tests added; see `BC1.5.fix.report.md`. The original text below is corrected
> where the review proved a claim wrong or stale.

- **Lane:** Z · lot policy
- **Files created:** `systems/zoning/BuildingLotPolicy.gd` (+ `.gd.uid`), `tests/test_bc15_policy.gd` (+ `.gd.uid`)
- **Files edited:** none
- **Tests added:** `tests/test_bc15_policy.gd` — 24 test methods, 237 assertions, all passing (post-fix; the original submission had 19 / 194)
- **Commands run (post-fix re-run):** `scripts/check.sh` (0; 257 scripts, 0 parse failures), `scripts/check.sh res://systems/zoning/BuildingLotPolicy.gd` (0), `scripts/test.sh bc15_policy` (0; 237 assertions), `scripts/test.sh architecture` (0; 478 assertions), `scripts/test.sh` (0; 29,622 assertions, 0 failures)
- **Visual check:** NOT RUN — the deliverable is a pure `RefCounted` evaluator with no node, mesh or scene. Exact integrator check below.
- **Contract requests:** none required. One dependency note / optional CR below; no frozen signature changed and `docs/CONTRACT-REQUESTS.md` was not edited.
- **Known gaps:** listed in §8.

---

### 1. What was built

`BuildingLotPolicy` is one pure entry point for the shared lot decision:

```gdscript
static func evaluate(
    shell_polygons: Array[PackedVector2Array],
    site_polygon: PackedVector2Array,
    parcel: ZoneParcel,
    request: Dictionary = {}
) -> Dictionary
```

- The caller passes **world-space polygons already rotated and translated**. The policy never re-rotates, re-snaps or mutates them, and reads `ZoneParcel.get_polygon()` only as a copy.
- **No price, no treasury, no parcel mutation.** A test asserts the parcel polygon and area are byte-identical after a full evaluation, and that the result carries no cost/price key.
- Inputs are **caller snapshots**: a road edge array (CR-010 keys), a neighbour array (`{id, kind, polygon}`), an optional driveway polygon, and the district rules. The policy calls no service and holds no state; it reads the constants `GridManager.DISTRICT_BOUNDS` and `ParcelManager.ZONE_USES` so the district edge and the zone/use table keep one definition.
- **Severity is split by design.** Advisory issues are rule mismatches a player may acknowledge for the current proposal; blocking issues are physically impossible or conflict with another owner and can never be acknowledged. `ok` means no blocking issue; `can_apply` means no blocking issue and every advisory acknowledged; `strict_eligible` means zero issues.
- **The physical proposal is every shell, the site work and the driveway.** A front apron may cross its own lot line only within `apron_reach_m` of a road; the same strip under a neighbour building, across a neighbour lot or on the road body is blocking. `neighbor_clearance_m` (default 0) lets a caller reproduce BuildingPlacer's old grading-halo refusal without the policy importing terrain.
- **Strict growth** is the same evaluator with `acknowledged` erased: `evaluate_for_growth(...)` adds `eligible` and ignores every manual override.
- **Stable codes** are constants on the class. Issue records carry `code`, `severity` (`&"advisory"` / `&"blocking"`, the token BC1.1's kernel emits and BC1.4's HUD reads), `reason`, `target`, `target_kind`.

Check order (deterministic, one reason per rule and owner):

1. geometry validity of every shell and the site
2. target identity: missing parcel, missing parcel outline, revision mismatch
3. district bounds (inclusive, 0.02 m tolerance)
4. shells + site + driveway vs road body (published `half_width`, fallback 3 m like `BuildingPlacer`)
5. shells + site + driveway vs neighbour building (with optional clearance)
6. shells + site + driveway vs neighbour parcel
7. every shell's fit inside the target parcel
8. every shell vs the setback band
9. site fit: escape is allowed only within `apron_reach_m` of a road (driveway apron)
10. zone/use mismatch
11. height limit
12. ordinary site access
13. driveway geometry validity, then its reach to the site and a road

### 2. Public interface (exact handoff)

```gdscript
static func default_rules() -> Dictionary
static func evaluate(shell_polygons, site_polygon, parcel, request := {}) -> Dictionary
static func evaluate_for_growth(shell_polygons, site_polygon, parcel, request := {}) -> Dictionary
static func zone_allows_use(zone_value: int, use_tag: StringName) -> bool
static func make_issue(code, severity: StringName, reason := "", target := &"", target_kind := &"") -> Dictionary
static func severity_name(severity: StringName) -> StringName
static func legacy_reason_code(reason_id: StringName) -> StringName
class LotPolicyService — state-free instance facade for ServiceLocator key &"lot_policy"
```

`request` keys (constants on the class):

| Key | Type | Meaning |
|---|---|---|
| `rules` | Dictionary | merged over `default_rules()` |
| `use_tag` | StringName | plain-language use the draft claims |
| `height_m` | float | total height above grade, caller-computed |
| `roads` | Array[Dictionary] | CR-010 edges; **absent** = no snapshot, access checks skipped; empty = no roads |
| `neighbors` | Array[Dictionary] | `{id, kind: "building"\|"parcel", polygon}` |
| `driveway` | PackedVector2Array | optional, already world-space |
| `acknowledged` | Array[StringName] | advisory codes accepted for this proposal |
| `ignore_ids` | Array[StringName] | the building being edited (relocate/revision) |
| `expected_parcel_revision` / `parcel_revision` | int | both present and unequal → `stale_target` |

Rule keys: `setback_m`, `max_height_m` (0 = no limit), `access_distance_m` (default 30 m), `apron_reach_m` (default 4 m), `road_half_width_m` (default 3 m fallback), `neighbor_clearance_m` (default 0 = positive-area overlap only).

Result keys: `ok`, `can_apply`, `strict_eligible`, `issues`, `blocking`, `advisory`, `unacknowledged`, `codes`, `target`; growth adds `eligible`.

Every issue's `severity` is the StringName `&"advisory"` or `&"blocking"`; there is no numeric severity and no `severity_name` field.

### 3. Acceptance evidence

| Acceptance item | Test | Evidence |
|---|---|---|
| Coincident boundary tolerances | `test_coincident_boundaries_are_tolerated` (`test_bc15_policy.gd:100`) | shell + site on the lot outline are clean; a shared edge with a neighbouring lot is not an overlap; a 2 m setback still warns |
| Rotated fit | `test_rotated_shell_fits_and_outside_is_advisory` (`:138`) | 20 × 10 shell at 45° inside a 40 × 40 lot with a 3 m setback is strict-eligible; the same shell at (35,35) raises `outside_parcel`; a rotated shell at (6,20) raises `setback_overhang` |
| Overhang across a setback | `test_setback_overhang_is_advisory` (`:175`) | `(1,18,8,4)` inside a 40 × 40 lot crosses a 3 m setback; severity `advisory`, target `lot_a`, reason names the 3.0 m rule; acknowledgement enables Apply |
| Site access | `test_site_access_is_ordinary_guidance` (`:445`), `test_multiple_shells_access_uses_the_closest` (`:501`) | 5 m from the curb is clean; 95 m raises `no_site_access`; no `roads` key skips; `roads: []` warns; a rule can widen reach; with no site work, the closest shell owns the frontage, not the first array entry |
| Zone/height warnings | `test_zone_and_height_warnings_are_advisories` (`:204`) | industrial on residential → `zone_mismatch`; 12.4 m vs 10 m → `height_limit`; both are advisory, both acknowledged → `can_apply` true but `strict_eligible` false; a matching use under the limit is clean |
| Zone table parity | `test_zone_table_matches_the_registry` (`:250`) | every zone × use matches `ParcelManager.zone_allows_use`; unzoned and unknown zones stay permissive |
| Neighbouring overlap | `test_neighbor_overlap_is_blocking` (`:269`), `test_touching_neighbors_do_not_overlap` (`:303`), `test_site_work_cannot_cross_a_neighbour` (`:322`), `test_neighbour_clearance_rule` (`:353`) | building and parcel overlaps are blocking with the neighbour id; a shared edge is not an overlap; the edited building can ignore itself; site work crossing a neighbour is blocking even inside the apron reach; `neighbor_clearance_m` reproduces the old grading-halo refusal |
| Strict growth rejecting an override | `test_strict_growth_rejects_a_manual_override` (`:554`) | one acknowledged setback: `can_apply` true, `strict_eligible` false, `evaluate_for_growth(...).eligible` false; a clean shell is eligible; a blocking overlap is never eligible |
| District bounds / stale / invalid | `test_district_bounds_are_inclusive` (`:382`), `test_stale_target_blocks` (`:394`), `test_invalid_geometry_blocks` (`:421`) | x = 200 is inside, x = 200.5 blocks; a stale revision, a missing lot and a lot with no outline block; bow-tie and 2-point outlines block; an unknown neighbour kind is skipped, not guessed |
| Driveway reach | `test_driveway_must_reach_site_and_road` (`:516`) | a strip from site to curb is clean; a driveway ending inside the site is blocking ("road"); a detached driveway is blocking ("site") |
| No price, no mutation | `test_no_price_and_no_mutation` (`:594`) | polygon and area unchanged; no `cost`/`price`/`total_cents` key |
| Legacy text routing | `test_legacy_refusal_mapping` (`:621`) | `geometry`/`no_slab`→`invalid_geometry`, `bounds`→`outside_district`, `overlap`→`overlaps_neighbor_building`, `road`→`overlaps_road`, `zone`→`zone_mismatch`; `steep`, `unaffordable`, `no_blueprint` stay outside; `make_issue()` preserves caller text |

### 4. Refresh map (what changes which issues)

Re-run `evaluate()` after any of these inputs changes; the result is a snapshot and an acknowledgement belongs to one proposal only.

| Changed input | Issues to refresh |
|---|---|
| Shell polygons | `invalid_geometry`, `outside_district`, `overlaps_road`, `overlaps_neighbor_building`, `overlaps_neighbor_parcel`, `outside_parcel`, `setback_overhang` |
| Site polygon | `invalid_geometry`, `outside_district`, `site_outside_parcel`, `no_site_access`, `driveway_unreachable`, `overlaps_road`, `overlaps_neighbor_building`, `overlaps_neighbor_parcel` |
| Target parcel polygon / zone | `outside_parcel`, `setback_overhang`, `site_outside_parcel`, `zone_mismatch`, `stale_target` |
| `use_tag` / `height_m` | `zone_mismatch`, `height_limit` |
| Rules (`setback_m`, `max_height_m`, `access_distance_m`, `apron_reach_m`, `road_half_width_m`, `neighbor_clearance_m`) | `setback_overhang`, `height_limit`, `no_site_access`, `site_outside_parcel`, `overlaps_road` (fallback width), `overlaps_neighbor_building` (clearance) |
| Road snapshot | `overlaps_road`, `no_site_access`, `driveway_unreachable`, `site_outside_parcel` |
| Neighbour snapshot | `overlaps_neighbor_building`, `overlaps_neighbor_parcel` (shells, site work AND driveway) |
| Driveway polygon | `invalid_geometry`, `overlaps_road`, `driveway_unreachable`, `overlaps_neighbor_building`, `overlaps_neighbor_parcel` |
| Revision values | `stale_target` |

DESIGN.md also says an acknowledgement clears when **the geometry, rules or issue set changes**. The policy does not store acknowledgements; the caller must clear them when this table says an issue can move, then evaluate again. `can_apply` is recomputed from the current set.

### 5. How manual placement routes today's refusal text through the shared issues

The current `BuildingPlacer.compute()` (`systems/building_editor/BuildingPlacer.gd`) returns `reason_id` + `reason`. BC2.1 keeps the words, changes the owner of the rule, and moves the zone check from a hard refusal to an override:

| `reason_id` today | Text today | Shared code | Severity after BC1.5 | Route |
|---|---|---|---|---|
| `no_blueprint` | "No blueprint selected." | — | — | stays in BuildingPlacer; not a lot rule |
| `no_slab` | "Close the outer walls." | `invalid_geometry` | blocking | `make_issue(code, &"blocking", reason, id)` keeps the text |
| `geometry` | "The footprint is not a valid outline." | `invalid_geometry` | blocking | same |
| `bounds` | "Outside the district." | `outside_district` | blocking | same |
| `steep` | "Site too steep to build on." | — | — | stays in `BuildingSitePrep` (terrain, not lot policy) |
| `overlap` | "Overlaps an existing building." | `overlaps_neighbor_building` | blocking | caller must supply the neighbour id; the placer does not expose `overlaps` |
| `overlap` (clearance) | "Too close to an existing building." | `overlaps_neighbor_building` | blocking | same code; caller passes the existing text and `neighbor_clearance_m` (the grading-halo radius) when it applies; the default 0 is a pure positive-area test |
| `road` | "Too close to a road." | `overlaps_road` | blocking | caller supplies `segment_id` from `query_edges_in_rect` |
| `zone` | "This parcel does not allow a %s building." | `zone_mismatch` | **advisory** | the exact text is the policy's zone reason; BC2.1 must stop returning `valid = false` for this check and let the acknowledgement govern |
| `unaffordable` | "Not enough funds." | — | — | stays in the quote/commit path (integer cents); the policy never prices |

The new codes with no legacy text today: `outside_parcel`, `setback_overhang`, `site_outside_parcel`, `height_limit`, `no_site_access` (advisories); `overlaps_neighbor_parcel`, `stale_target`, `driveway_unreachable` (blocking). Their default texts are in `BuildingLotPolicy.REASONS`; `make_issue()` is the one place a caller can override a text without changing the code. Site work is part of the physical proposal: a strip that reaches its own curb is legal, but the same strip under a neighbour building or across a neighbour lot is `overlaps_neighbor_*` blocking.

Concrete integration order for BC2.1:

```gdscript
var result := BuildingLotPolicy.evaluate(
    shells,        # world-space, rotated
    site,          # world-space, rotated
    target_parcel,
    {
        "rules": district_rules,
        "use_tag": draft.use_tag,
        "height_m": assembly.total_height(),
        "roads": RoadService.query_edges_in_rect(bounds),
        "neighbors": snapshot.buildings_and_parcels(),
        "driveway": draft.driveway_polygon,
        "acknowledged": session.acknowledged_codes,
        "ignore_ids": [editing_id],
        "expected_parcel_revision": quote_revision,
        "parcel_revision": current_revision,
    }
)
# result.issues feeds the HUD; result.can_apply gates the apply button.
```

### 6. Gate results (real output)

Post-fix re-run from `D:\projects\Blockscape` on 2026-12-09, after the review fixes and the sibling fix agents' later test landings:

| Command | Exit | Observed |
|---|---|---|
| `bash scripts/check.sh res://systems/zoning/BuildingLotPolicy.gd` | **0** | `check: 1 script, 0 parse failures` / `check.sh: OK (res://systems/zoning/BuildingLotPolicy.gd)` |
| `bash scripts/test.sh bc15_policy` | **0** | `test_bc15_policy.gd  237 assertions, 0 failures` / `tests: 237 assertions, 0 failures` / `test.sh: OK` |
| `bash scripts/test.sh architecture` | **0** | `test_architecture.gd  478 assertions, 0 failures` / `tests: 478 assertions, 0 failures` / `test.sh: OK` |
| `bash scripts/check.sh` | **0** | `check: 257 scripts, 0 parse failures` / `check.sh: OK (project parse)` |
| `bash scripts/test.sh` | **0** | `tests: 29622 assertions, 0 failures`; `test_bc15_policy.gd 237 assertions, 0 failures` / `test.sh: OK` |

**Attribution.** None. All BC1.x tests are green in the post-fix run: BC1.1 244, BC1.2 358, BC1.3 268, BC1.4 371, BC1.5 237. Earlier runs while the wave was still writing hit transient failures in BC1.2's in-flight test file, `test_assets_credits.gd` (a temporary asset probe), and `test_save.gd`/`test_hud_binding.gd` (shared save slots while two runs overlapped); each was retried after the sibling settled or alone, and the final run above is green. The integrator still owns the integrated windowed check (§7).

### 7. Visual evidence

**NOT RUN.** BC1.5 produces data, not pixels: the class is a `RefCounted` with no node, material, mesh or scene, and the grant has no visual file. There is nothing to see until BC2.1 renders the issue list and the apply gate.

Exact check for the integrator, using the engine resolver:

```bash
"$(bash scripts/godot.sh)" --path . --quit-after 90
```

and, once BC2.1 is integrated: open Studio, drag a block across a 3 m setback and confirm the advisory appears with its reason and target; acknowledge it and confirm Apply is available; overlap a neighbour building and confirm Apply stays blocked after any acknowledgement; change the geometry and confirm the acknowledgement clears; after Apply, `Ctrl+Z` reverses exactly once. Wave completion still needs this integrated windowed pass.

### 8. Known gaps and remaining work

1. **Height is caller-supplied.** The policy does not measure the shell or roof; BC1.1/BC4.2 must supply the total height including roof. Until then the height rule can only be exercised by tests.
2. **`BuildingPlacer` does not expose overlap ids.** Its `overlaps` local is discarded unless `replace_existing` is set, so BC2.1 must build the neighbour snapshot from the registry rather than the placer result. This is a Building-lane change, not a Zoning one.
3. **The `zone` refusal must be relaxed by BC2.1.** The policy marks it advisory; a caller that still returns `valid = false` for `zone` cannot use the override.
4. **Building clearance is caller-supplied.** `neighbor_clearance_m` defaults to 0, i.e. a pure positive-area test. To reproduce BuildingPlacer's old "Too close to an existing building" refusal, BC2.1 must pass the grading-halo radius (terrain pixel spacing × 1.5); the policy cannot derive it without importing terrain. Site work is now included in both neighbour checks, so an apron strip cannot bypass them.
5. **The apron exemption is distance-only** (within `apron_reach_m` of a road), not directional. A caller that models the apron direction can pass a site polygon without the apron.
6. **Access is straight-line distance to the nearest curb edge**, not a routed driveway. BC5.2 owns curb cuts and connection planning.
7. **No terrain slope and no money.** `steep` stays in `BuildingSitePrep`; affordability stays in the quote/commit path. The policy derives no cents and writes no parcel.
8. **Windowed check not run** — no visual surface. The integrator must run the integrated windowed check; the wave gate also requires it.
9. **Per-call allocations.** `evaluate()` allocates a few dictionaries and resamples the site perimeter at 1 m. That is fine for a throttled preview; BC2.1 should not call it per frame without a change check (advisory, not measured here).
10. **Unknown neighbour kinds are skipped.** A newer snapshot kind cannot be guessed as a building; if a future kind needs a rule, add a code and a branch rather than reusing a neighbour code.

Remaining consumers, in wave order:

- **BC2.1** — call `evaluate()` from the draft preview, build the road/neighbour snapshots, feed `issues` to the HUD, keep acknowledgements per proposal, relax the `zone` refusal, and pass `neighbor_clearance_m` when the grading halo applies.
- **BC4.4** — after a parcel line moves, re-evaluate and rely on `stale_target` when the quote revision is stale.
- **BC5.1** — pass `expected_parcel_revision`/`parcel_revision`; keep every cent in the quote, never in the policy.
- **BC5.3 / BC6.2** — use `evaluate_for_growth()`; `eligible` is already acknowledgement-free.
- **BC7.1** — integrated windowed check and the four DESIGN release scenarios.

### 9. Contract requests / proposed exception

**Resolved after review.** The integrator chose the ServiceLocator route: the creator reaches lot policy through key `&"lot_policy"`. The object to register is a stateless `BuildingLotPolicy.LotPolicyService` instance; the Zoning root (`systems/zoning/ParcelRoot.tscn`, script `ParcelRoot.gd`) registers it and unregisters it in `_exit_tree()`. The pure static functions stay the implementation and remain directly callable. The original §11-format note is kept below for the record.

```markdown
### Proposed — a `&"lot_policy"` service key for the Building Creator evaluator
- Requested by: lane Z (BC1.5)
- Why: BC2.1/BC5.1 (lane B) and BC5.3/BC6.2 (lane Z growth) must call the pure
  evaluator; lane B must not edit `systems/zoning/`.
- Proposed signature: `ServiceLocator.get_service(&"lot_policy")` returns an object
  exposing `evaluate(...)`, `evaluate_for_growth(...)`, `make_issue(...)` and
  `legacy_reason_code(...)`.
- Fallback used meanwhile: a direct static call to `BuildingLotPolicy`, the same
  pure-calculator pattern as lane B's `BuildingSitePrep` calling lane T's
  `SitePrepCalculator`; no frozen API is touched.
- Blocks: nothing. BC2.1 can proceed on the fallback today.
```

The integrator owns `docs/CONTRACT-REQUESTS.md`; this report does not edit it.

### 10. Files

| Path | Role |
|---|---|
| `systems/zoning/BuildingLotPolicy.gd` | evaluator, codes, reasons, rules, strict growth |
| `systems/zoning/BuildingLotPolicy.gd.uid` | Godot 4.8 UID sidecar |
| `tests/test_bc15_policy.gd` | 24 deterministic tests, 237 assertions (post-fix) |
| `tests/test_bc15_policy.gd.uid` | Godot 4.8 UID sidecar |

No file outside the BC1.5 grant was edited. The uncommitted HUD files (`ui/chrome/**`, `ui/theme/tokens.gd`, `ui/vitals/**`, `ui/minimap/**`, `ui/flyout/flyout_content.gd`, `tests/test_hud_chrome.gd`) and the parallel BC1.x files are untouched by this lane.
