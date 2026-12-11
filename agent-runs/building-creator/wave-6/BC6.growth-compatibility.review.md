# BC6 growth execution and compatibility — independent review

- Date: 2026-12-10
- Workspace: `D:/projects/Blockscape-creator`, branch `codex/building-creator`, HEAD `d2200a8958ebf597fc9bbbb8e7d5b10e445eeead`
- Scope: the Wave 6 staged growth seam (`DistrictBuildingGrowth` request -> placement facade), the real stock templates and pool, the ordinary live-lot UI (`StudioLotContext` / `LiveLotQuote` / `SaveService`), and BC6.4 coverage of the live observer, quote and undo gaps. The final BC7.1 facade mount is **not in the tree**; all facade execution below uses a labelled scratch adapter.
- Method: read-only product code and tests. The only writes are the scratch probes under `dev/`, this report and `BC6.growth-compatibility.review.done`. No production or test file was edited. No Git mutation. No nested agent.

## 1. Verdict

**FAIL — not BC7.1-ready.** The Wave 6 request *data* is internally consistent, deterministic and exact about the selected variant, and the runner's money, undo, protected-lot, tight-lot, stale-lot and teardown behavior is correct. Two compatibility blockers remain:

1. **The request anchor/rotation are not the `BuildingInstance` transform.** The request shell is centred on the **body-envelope centroid**; `BuildingInstance` renders from the **floor-footprint centroid**. A facade that follows the BC6.2 wording (`anchor` + `rotation_deg`) places the real tower **3.283 m off plan**, with **9 of 12** body-envelope points outside the request shell; at 90° the policy and `Basis` also turn opposite ways (**8 points outside** on the terrace). A corrected facade (shell-derived origin, negated rotation) places **0 points outside**.
2. **A legal live quote is stale in a multi-lot district.** `StudioLotContext` sends the **lot** revision, but `BuildingPlacer.gate_footprint()` compares it with the **manager-wide** revision. A two-lot city added through `ParcelManager.add_parcel()` measured `lot_rev=1, manager_rev=2`, so the quote was `stale=true`, `can_apply=false`, reason “The lot changed since this proposal was made.” A loaded city can have the counters coincide until **another** lot changes; the same mismatch then makes this lot stale. The ordinary UI cannot apply on this lot while another lot has moved.

Four smaller gaps follow: no live observer for an open quote, stale roads not rechecked by the runner, the quote accepts an authored driveway outside the lot that growth refuses, and the written facade contract omits `BuildingInstance.parcel_id`. BC6.4 does not exercise the real runner, the real facade or `StudioLotContext`, and its G1 assertion is too weak to detect the rollback bump or a stale retry with the original revision.

## 2. What passed

Probe: `dev/bc6_growth_compat_probe.gd`, entry `dev/bc6_growth_compat_entry.gd`, final output **144 checks, 4 failures**. The four failures are the two root causes above (two geometry checks, two multi-lot quote checks); every other check passed.

| Area | Result |
|---|---|
| Seeded district: occupied protected 40 × 40 Commercial lot, valid 50 × 50 Commercial mixed-use lot, tight 40 × 34 Commercial lot, real `street` road | PASS |
| Real pool: seed 4242, one tower pin, stock `tmpl_highstreet_tower` / `stock_highstreet_tower` | PASS |
| Protected lot keeps its storefront; growth step `protected` | PASS |
| Tight lot refused `hardscape_fit`; 24 × 24 storefront also refused `hardscape_fit` by growth | PASS |
| Request: 1 request, 1 placed, 0 failed; `tmpl_highstreet_tower:var_tower_curtain:cw_tower_slate` | PASS |
| Exact selected variant/colorway in request and blueprint authoring | PASS |
| Request shell equals the policy body envelope at the request anchor/rotation; inside lot; area matches; authored site inside lot | PASS |
| Deterministic order: two equivalent districts produce identical request keys, step order and facade order | PASS |
| Zero treasury change, zero undo/redo entries, zero toast during growth | PASS |
| Stale lot inside a cycle: first lot placed, lot touched by the facade is skipped `stale_target`, no facade call for it, lot vacant | PASS |
| Teardown: clock connection 0, no facade call after a clock emit, `run_cycle` idle `no_district`, `is_ready()` false | PASS |
| Ordinary UI: quote legal, applies, protects the lot, saves, empties, loads, and restores the just-placed record (blueprint id, shell signature, transform, lot association, revision, protection) | PASS |
| Ordinary UI preserves the out-of-lot authored driveway through save/load | PASS |
| G1: legal revision quote, `FAULT_PARCEL` refuses, shell/transform/association restored, treasury refunded, no undo; original-revision retry stale/refused; refreshed retry commits and undoes | PASS |

The growth request is not the problem in item 1: `shell_polygons`, `site_polygons`, `footprint_area_m2`, `rotation_deg` and `anchor` all describe the policy's plan exactly. The problem is the transform contract a BC7.1 facade needs to turn that plan into a `BuildingInstance`.

## 3. Findings

### F1 — BLOCKER: request anchor/rotation do not place the body on the request outline

`DistrictBuildingGrowthPolicy` builds a candidate's **body envelope**, moves it so its **envelope centroid is the local origin**, then rotates and translates it by the request `anchor`:

- `systems/zoning/DistrictBuildingGrowthPolicy.gd:196-213` — `footprint = body_envelope(...)`, `centroid = ZoneGeom.centroid(footprint)`, `local_footprint = point - centroid`.
- `systems/zoning/DistrictBuildingGrowthPolicy.gd:648-689` — `rotated = _rotate(footprint, angle)`, `shell = rotated + anchor`.
- `systems/zoning/DistrictBuildingGrowthPolicy.gd:1721-1730` — `_rotate` is counter-clockwise in 2D: `(x cos − y sin, x sin + y cos)`.

`BuildingInstance` and `BuildingShellBuilder` use the **floor-footprint centroid**:

- `data/BuildingInstance.gd:31-40` — `get_local_footprint()` subtracts `blueprint.footprint_centroid()`.
- `systems/building_editor/BuildingShellBuilder.gd:26` — mesh vertices are built relative to `blueprint.footprint_centroid()`.
- `BuildingPlacer` uses `Basis(Vector3.UP, rotation)`, whose positive rotation is the opposite sign in plan XZ.

A facade that creates the instance with `transform.origin = anchor` and `basis = Basis(UP, deg_to_rad(rotation_deg))` therefore shifts the rendered body by the envelope centroid and, at non-zero rotation, turns it the wrong way. Measured with the real stock tower on the 50 × 50 lot at rotation 0:

```text
tmpl_highstreet_tower body_bbox=(-12.35,-10.35,33.7,20.7)
envelope_centroid=(3.278267,-0.181105) floor_centroid=(0.0,0.0)
request anchor=(23.77827,24.8189) rotation=0
naive facade: 9/12 body-envelope points outside the request shell
max shift=3.283 m
```

The rotated fixture (`tmpl_terrace_porch`, 24 × 16 lot, request rotation 90°) is worse: the naive body has **8** envelope points outside; the corrected body has **0**. The request outline itself matches the policy exactly in both cases, so this is a seam-contract mismatch, not bad plan data.

A corrected scratch facade uses the request shell and the blueprint's floor centroid:

```gdscript
basis = Basis(Vector3.UP, -deg_to_rad(rotation_deg))
offset = basis * Vector3(floor_centroid.x - envelope_centroid.x, 0.0,
                         floor_centroid.y - envelope_centroid.y)
origin = anchor + offset
```

With this, the tower and terrace bodies are inside the shell (0 outside). BC7.1 must use this rule, or derive the transform by mapping the blueprint's body envelope onto `shell_polygons`. The BC6.2 report's wording (“the anchor is plan XZ; the rotation is degrees”, `agent-runs/building-creator/wave-6/BC6.2.report.md:112-120`) does not state which centroid the anchor is, or that `Basis` needs the negated angle. `tests/test_bc62_growth.gd` uses a symmetric fake and never builds a rendered body, so it cannot catch this.

**Required test:** real tower at 0° and real terrace at 90° through a scratch facade; assert every body-envelope point is inside `shell_polygons[0]` and the floor centroid is at the expected world point. The request data alone is not sufficient evidence.

### F2 — BLOCKER: a legal live quote is stale in a multi-lot district

`StudioLotContext` records the **lot** revision and sends it as `expected_parcel_revision`:

- `systems/building_editor/StudioLotContext.gd:250` — `request["expected_parcel_revision"] = _lot_revision_base`.
- `StudioLotContext.gd:135, 266-269` — `_lot_revision_base = parcels.get_parcel_revision(lot)`.

`BuildingPlacer.gate_footprint()` compares it with the **manager-wide** revision:

- `systems/building_editor/BuildingPlacer.gd:304` — `result["parcel_revision"] = _parcel_revision()`.
- `BuildingPlacer.gd:311-316` — if `expected` is set, it is compared with that manager-wide value and `stale=true` on mismatch.
- `BuildingPlacer.gd:364-367` — `_parcel_revision()` calls `parcels.get_revision()`.

In a two-lot city added through the normal registration path, the manager revision is 2 after the second `add_parcel`, while the first lot's revision is 1. The probe measured:

```text
two-lot quote: lot_rev=1 manager_rev=2 stale=true can_apply=false
reason=The lot changed since this proposal was made.
```

A save that restores equal counters can hide the mismatch until another lot is touched; after that touch, the expected lot revision and the manager revision differ again. BC6.1's live tests use one-lot fixtures, and BC6.4 has no `StudioLotContext` test, so the gate passed. The ordinary UI cannot rely on this in a real multi-lot district.

**Fix:** in `BuildingPlacer.gate_footprint()`, use the resolved `lot.id` and `parcels.get_parcel_revision(lot.id)` for both `result["parcel_revision"]` and the stale comparison. Then `LiveLotQuote`'s `lot_revision` and the gate's `parcel_revision` describe the same counter. Add a two-lot quote test to BC6.1/BC6.4.

### F3 — MAJOR: an open live quote has no observer for external city changes

`StudioLotContext` connects only to its own session signals (`StudioLotContext.gd:31-35` and `_connect_session()`); it does not connect `EventBus.parcel_changed`, `building_placed` or `building_removed`. With a one-lot city (so F2 does not mask it), the probe opened a legal storefront quote, called `parcels.touch(lot)`, and measured:

```text
stored quote revision unchanged
stored quote can_apply stays true
stored quote stale=false
```

Only `apply_lot()` re-stages the quote, detects the stale lot, refreshes the revision bases and asks the player to review. Until that click, the HUD shows an enabled Apply for a stale quote. BC6.1's `test_live_stale_quote_requires_review_then_applies()` touches the lot and immediately applies; it never asserts the quote state between the two. BC6.4 has no `StudioLotContext` call at all.

**Fix:** while a context is open, observe `parcel_changed` for its `parcel_id` and `building_placed`/`building_removed` for its building; re-stage and publish a review state. Add a test that touches the lot externally and asserts `can_apply` is false before the player acts.

### F4 — MAJOR: stale roads are not rechecked by the runner

`DistrictBuildingGrowth._execute_request()` re-reads the lot (`:258-280`) but not the road network. The facade receives the request and the runner does not pass a fresh road snapshot or a road revision. The BC6.2 endpoint steps require re-checking the lot and geometry, not roads.

The probe dropped the road network after the plan through a contract-faithful facade:

```text
placed=1, RoadService.is_ready()=false
```

A strict facade that re-queries `RoadService` and runs `BuildingLotPolicy.evaluate_for_growth` with the fresh edges refused the same request as `road_stale` and left the lot vacant. So the seam is fixable at BC7.1, but the current runner cannot guarantee it. The ordinary `LiveLotQuote` / `ApplyLotEditCommand` path does re-read roads; growth bypasses that safety.

**Fix:** make the BC7.1 facade query the live roads and re-run the policy before `registry.add` / `assign_building`, or add a road revision to the request and have the runner skip a changed network. Add a stale-road test to BC6.4.

### F5 — MAJOR: the live quote ignores the blueprint's authored site work

`LiveLotQuote` samples the terrain around the shell (`LiveLotQuote.gd:104`) and calls `gate_footprint()` with only the shell polygon (`LiveLotQuote.gd:217`); the sampled site is used for grading, not the policy. It never adds `DistrictBuildingGrowthPolicy.site_polygons_from_blueprint(blueprint)` to the physical proposal. Growth does add those polygons and checks them against the lot, which is why the same storefront is refused as `hardscape_fit` there.

Measured on a 24 × 24 Commercial lot with the real corner storefront:

```text
shell body 16.7 x 16.3, floor 16 x 14, buildable 18 x 18 -> fits
authored driveway 26 x 4.5 -> x 119..145
lot x 120..144 -> 1 m outside on each side
ordinary UI quote: issues=0, can_apply=true, apply succeeds
save/load keeps the out-of-lot driveway
```

This is the “tight lot with an invalid driveway” case for the ordinary UI: the shell fits, the authored site does not, and the quote accepts it. The growth policy refuses the same design. BC6.4's quote tests do not include authored site work.

**Fix:** include the blueprint-authored site polygons in `LiveLotQuote`'s policy proposal (and in the quote's site/charge delta if the site is priced). Add the 24 × 24 storefront case to BC6.4.

### F6 — MINOR: the written facade contract omits `BuildingInstance.parcel_id`

`BuildingInstance.parcel_id` is a saved field (`data/BuildingInstance.gd:17`). `ParcelManager.assign_building()` updates the lot's list but does not set the instance's field (`systems/zoning/ParcelManager.gd:307-314`). The BC6.2 endpoint steps say “add it to BuildingRegistry and call assign_building”; they do not say to set `instance.parcel_id`.

A contract-literal facade in the probe placed a building whose lot listed the id but whose `instance.parcel_id` was empty. The runner only confirms the lot side, so this passes the runner. The context has a `get_parcels_for_building()` fallback, which hides the gap in some paths, but the record is one-sided and save/load preserves the empty field.

**Fix:** add `instance.parcel_id = parcel_id` to the BC6.2 contract and to the BC7.1 facade; add a test that asserts both sides. This is a documentation/contract gap, not a reason to change `assign_building()`.

### F7 — MINOR: a live-UI placement carries no template identity

`BuildingStudio.StudioSession` opens a template, selects the variant/colorway and assembles the shell, but the placed blueprint in the probe had:

```text
authoring template keys = []
TemplateLibrary.resolve_blueprint(live.blueprint) -> ok=false
after save/load -> ok=false
```

The shell is still the exact geometry (signature and save/load pass), but the placed record cannot resolve its variant/colorway. The growth-request tower does carry `authoring.template.selected` (`var_tower_curtain` / `cw_tower_slate`). BC6.4's variant test resolves through `TemplateLibrary.resolve()` (which stamps the record) and `_build()`, not through the Studio session, so it does not cover the live path.

**Fix:** stamp `authoring["template"]` on the session blueprint when a template is opened/selected, or reattach the record from `template_id` on save. Add a live-session variant save/load test. This is secondary to F1/F2 but it blocks “exact selected variant” for a building placed with the ordinary UI.

### F8 — COVERAGE: BC6.4 does not exercise the seam it certifies

`tests/test_bc64_creator_integration.gd` has 13 tests and 274 assertions, all green (measured 274/0), but:

- It has **no** call to `DistrictBuildingGrowth.run_cycle()`, no `place_growth()` facade, and no `StudioLotContext` or `BuildingStudio`.
- Its only growth test calls `DistrictBuildingGrowthPolicy.plan()` directly (`tests/test_bc64_creator_integration.gd:603`), then inspects plan steps. It never places a body, so F1 is invisible.
- It has no two-lot live quote (F2), no external `parcel_changed` while a quote is open (F3), no stale road (F4), and no authored site outside the lot (F5).
- Its G1 check is weaker than the claim around it:
  - `:893` injects `FAULT_PARCEL`; `:914-919` asserts `revision_after >= revision_before`, which passes if the rollback changes nothing.
  - `_city_state()` erases the registry revision and every instance revision (`:301-314`), so the bump is excluded from “unchanged”.
  - The retry at `:922` is `_prepare(request.duplicate(true))`; `_revision_request()` (`:205-216`) never sets `expected_building_revision` or `expected_parcel_revision`. The retry therefore commits, and the test never proves that a retry with the **original** expected revision is stale.
  - It reads `save_state()` only to erase `revision` (`:309-314`); it never compares the registry revision.

The comment at `:914-917` says a retry that carries `expected_building_revision` is told its quote is stale, but the test does not carry it. The test name and assertion certify content equality, not the monotonic revision behavior.

## 4. BC6.4-G1 independent reproduction

A clean single-lot city (so F2 does not mask the result), one UI-placed storefront, lot=2 / manager=2, a real roof change from PARAPET to GABLE, and `expected_building_revision=0`, `expected_parcel_revision=2`:

```text
G1 change: roof 4 (PARAPET) -> 1 (GABLE); signatures differ; the exact hash varies with the generated blueprint id
G1 prepare: can_apply=true noop=false charge=1330700
G1 faulted commit=false toasts=["The lot could not take the building."]
G1 deltas: building revision +2, registry revision +2
G1 original retry: stale=true, can_apply=false
  commit=false, toast="The lot or building changed. Review the quote and apply again."
G1 refreshed retry: commit=true, undo=2
  roof=GABLE; undo restores PARAPET; revision rises again
```

Answer to the G1 question: **yes, the rollback still changes both counters, by +2 each in this path.** `_apply_building()` calls `registry.replace_blueprint()` before `_apply_parcel()` raises the fault; `_rollback()` calls `replace_blueprint()` with the previous blueprint, so the instance and registry revisions bump twice. The city content, transform and association are restored, the charge is refunded, and the undo stack is unchanged; the counters are not.

The retry with the original expected revision is correctly stale and refused. A refreshed retry commits, and the subsequent undo restores the original roof and raises the revision again. BC6.4's G1 test does not prove either the +2 bump or the stale original-revision retry.

## 5. Evidence and commands

Pinned engine: `Godot 4.8.beta3.official.c51ff06e8`. Every run used a fresh isolated `APPDATA` and `LOCALAPPDATA`.

```bash
cd /d/projects/Blockscape-creator

rm -rf /tmp/bc6_probe_appdata && mkdir -p /tmp/bc6_probe_appdata
export APPDATA="$(cygpath -w /tmp/bc6_probe_appdata)"
export LOCALAPPDATA="$APPDATA"
timeout 180 "$(bash scripts/godot.sh)" --headless --path . \
  -s res://dev/bc6_growth_compat_entry.gd
# exit 1 — 144 checks, 4 failures
#   F1: 9/12 tower points outside; 8 terrace points outside
#   F2: two-lot quote lot_rev=1 manager_rev=2 stale=true can_apply=false
```

Lane gates, each with its own fresh `APPDATA`:

```bash
bash scripts/test.sh bc62_growth                  # 83 assertions, 0 failures; exit 0
bash scripts/test.sh bc64_creator_integration     # 274 assertions, 0 failures; exit 0
bash scripts/test.sh bc61_workflows               # 227 assertions, 0 failures; exit 0
# bc61 prints 2 leaked ObjectDB instances / 1 resource at exit; test.sh exits 0.
```

The full suite was not run: no product or test file changed, and the three lanes above cover the growth seam, the creator integration and the live-lot context. The final BC7.1 facade mount is absent, so the geometry and stale-road checks use the labelled scratch `GrowthFacade`; they do not certify a shipped facade.

## 6. Scope and files

- Written: `dev/bc6_growth_compat_probe.gd`, `dev/bc6_growth_compat_entry.gd` (and their generated `.uid`), this report, `BC6.growth-compatibility.review.done`.
- No production, test or data file edited. No commit, tag, push, checkout or reset.
- `ui/building_creator/dev/live_lot_probe.gd` was already untracked before this review; it is not part of this work.
- The existing `.import` modifications in `git status` are engine rewrites, not edits from this review.

## 7. Required follow-ups before BC7.1 mounts

1. Fix F1 in the facade: derive the instance transform from `shell_polygons` or apply `basis = Basis(UP, -deg_to_rad(rotation_deg))` and `origin = anchor + basis * (floor_centroid - envelope_centroid)`. Add the real tower 0° and terrace 90° placement tests.
2. Fix F2 in `BuildingPlacer.gate_footprint()`: compare `expected_parcel_revision` with `get_parcel_revision(lot.id)`, not `get_revision()`. Add a two-lot `StudioLotContext` test.
3. Add the live observer (F3) and the authored-site gate (F5) to the live quote. Add BC6.4 tests for an external touch and the 24 × 24 storefront.
4. Require a live road recheck in the BC7.1 facade (F4) and test a dropped network after the plan.
5. Update the BC6.2 contract: state the anchor/rotation/centroid rule and set `instance.parcel_id` (F6). Stamp the template record on the live session blueprint (F7).
6. Strengthen BC6.4-G1: assert strict `> 0` for both counters, read the registry revision, retry with the **original** expected revision and assert stale/refused, then refresh and commit.
