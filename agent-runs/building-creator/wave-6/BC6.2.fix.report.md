# BC6.2 growth handoff fix — report

- Date: 2026-12-10
- Workspace: `D:/projects/Blockscape-creator`
- Scope: the independent BC6 growth-compatibility review, findings F1 and F4; F6 is written into the Wave 7 handoff.
- Status: **PASS (lane scoped)**. The growth handoff is fixed and the focused, parse, architecture and windowed gates pass. The shared full suite is red on one sibling report test; §4 records it.
- Constraint: Wave 7 owns the real facade and mount. No UI, `ParcelRoot`, policy, Git or nested-audit change.

## 1. Files

| Path | Change |
|---|---|
| `systems/zoning/DistrictBuildingGrowth.gd` | F1 explicit Godot placement transform; F4 road-snapshot guard before each placement |
| `tests/test_bc62_growth.gd` | Five new tests: real tower, real terrace at 90°, real-design stable order, stale-road skip, naive-convention negative control |
| `agent-runs/building-creator/wave-6/BC6.2.fix.report.md` | This report |
| `agent-runs/building-creator/wave-6/BC6.2.fix.done` | `PASS` |

No other file changed. The existing `BC6.2.report.md`, `BC6.2.done`, UID sidecars, `ParcelRoot.gd` and the growth policy are untouched.

## 2. F1 — explicit placement transform

The request now carries an additive, explicit Godot placement frame. The current plan fields stay:

- `anchor`, `rotation_deg`, `shell_polygons`, `site_polygons`, `apron_polygon`, `blueprint`, `strict`, `seed` and the signature are unchanged.
- New fields:
  - `placement_transform: Transform3D` — the authoritative frame.
  - `placement_origin: Vector3` — its world plan origin.
  - `placement_yaw_deg: float` — the Godot yaw, `-rotation_deg`.
  - `placement_anchor_kind: &"body_envelope_centroid"` — what `anchor` means.
  - `floor_centroid` and `body_envelope_centroid` — the two blueprint-space centroids, when a blueprint is present.

The public helper and the request use the same rule:

```gdscript
basis = Basis(Vector3.UP, deg_to_rad(-rotation_deg))
origin = anchor + basis * (floor_centroid - body_envelope_centroid)
```

`DistrictBuildingGrowth.placement_transform_for(blueprint, anchor, rotation_deg)` returns this transform. A facade must use `request.placement_transform`; it must not compose `anchor` plus `Basis(UP, +rotation_deg)` itself.

Why this rule: `BuildingInstance` draws relative to the blueprint floor centroid, while the policy shell is the body envelope centred on its own centroid. The old convention was measured at 3.283 m off the tower plan, with 9 of 12 tower body-envelope points outside the request shell and 8 terrace points outside at 90°. The transform maps the floor centroid to the policy envelope's world point and maps the body envelope exactly onto `shell_polygons[0]`.

The failure-memory signature is unchanged: the transform is a deterministic function of the lot, design, revision, anchor, rotation and seed. Equivalent runs still produce identical requests.

## 3. F4 — stale road snapshot refusal

- At plan time the runner takes the road edge snapshot and builds `road_state`:
  - `revision`: `RoadService.get_revision()`;
  - `signature`: a sorted, canonical string of the edge rows (`segment_id`, `a`, `b`, `side`, widths).
- Every request carries `road_revision` and `road_signature`.
- Before each queued placement, `_roads_match()` re-queries the live edges and compares both values. A mismatch returns a `road_stale` skip:
  - no facade call;
  - the lot stays vacant;
  - the result is a skip, not a remembered failure;
  - the next cycle re-plans against the fresh roads.
- The plan order, request signatures and failure memory are unchanged. A prior candidate that drops or edits roads makes the remaining requests skip cleanly; the first placement was checked before its facade call.
- The BC7.1 facade must still re-query roads and re-run the strict policy before `registry.add` / `assign_building`; the runner guard is not a substitute for the facade's own final check.

## 4. Verification

### Focused test

`bash scripts/test.sh bc62_growth` — **142 assertions, 0 failures**, exit 0.

Five new tests:

| Test | Evidence |
|---|---|
| `test_a_real_tower_uses_the_explicit_placement_transform` | Shipped `stock_highstreet_tower` on a 50 × 50 Commercial lot with a real street. Request carries `placement_transform`; body-envelope outside count 0; floor centroid at `anchor + (floor − envelope)`; `instance.parcel_id` equals the lot and the lot lists the instance; zero treasury and zero undo changes. |
| `test_a_real_terrace_at_90_degrees_stays_inside_its_outline` | Shipped `tmpl_terrace_porch` on a 24 × 16 Residential lot; policy rotation 90°, Godot yaw −90°; body-envelope outside count 0; instance and lot are linked. |
| `test_real_designs_keep_stable_order` | Two equivalent districts with both real designs; identical request signatures and facade order; both bodies inside their shells; zero treasury and undo changes. |
| `test_a_road_changed_by_an_earlier_candidate_skips_the_rest` | Two 50 × 50 Commercial lots and a real street. The first tower places; its facade call drops the network; the second request skips `road_stale`, the facade is called once, the second lot stays vacant, `failed = 0`. |
| `test_the_naive_anchor_convention_would_miss_the_outline` | Negative control: the naive `anchor` + `Basis(UP, +rotation)` convention puts body points outside for the real tower and the real 90° terrace; the explicit transform puts 0 outside for both. |

All new tests also run inside the existing suite's fresh `APPDATA`; `Ids`, `GameClock`, `EconomyManager`, `CommandStack`, `RoadService` and the service locator are restored by the existing harness.

### Gates

| Command | Observed result | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 352 scripts, 0 parse failures` · `OK` | **0** |
| `bash scripts/test.sh bc62_growth` | `test_bc62_growth.gd 142 assertions, 0 failures` · `OK` | **0** |
| `bash scripts/test.sh` | `tests: 37601 assertions, 1 failures` · `FAILED` — `test_contract_requests.gd` on two contract ids cited in the sibling `BC6.1.report.md` and `BC6.transaction.fix.report.md`; not BC6.2 | **1** |
| `bash scripts/test.sh architecture` | `test_architecture.gd 623 assertions, 0 failures` · `OK` | **0** |
| Windowed boot: `"$(bash scripts/godot.sh)" --path . --resolution 1280x720 --quit-after 600` | exit 0; `Vulkan 1.4.359 - Forward+ - AMD Radeon RX 9060 XT`; 0 `SCRIPT ERROR` / `ERROR:` lines | **0** |

The full suite is a shared gate. The one failure is a contract-report citation in two sibling fix reports, not the growth seam; the BC6.2 file passes 142/0 in the same run. A focused contract run confirms the same sibling failure and does not cite this fix report (`182 assertions, 1 failure`). The integrator must re-run the full suite after the sibling reports are fixed. Every run used a fresh isolated `APPDATA` and the pinned engine.

## 5. Windowed placement

The growth placement itself is **NOT RUN** in the window. BC6.2 ships no default provider or facade; BC7.1 owns the mount. The boot is clean, but it does not certify a shipped facade.

Exact BC7.1 check after mounting the real provider and facade:

1. Run one growth cycle on a district with a vacant 50 × 50 Commercial lot and the real tower in the pool.
2. Assert one placement, the body envelope inside `shell_polygons[0]`, the floor centroid at the request transform, and no body outside the request shell.
3. Assert `instance.parcel_id` and the lot's building list name each other.
4. Assert zero treasury cents, zero undo/redo entries and zero toasts.
5. Drop or edit the road network after the plan and assert the next queued request is refused as `road_stale`, with the lot vacant.

## 6. Wave 7 handoff — F6 bidirectional lot association

The BC7.1 facade must do all of these:

1. Use `request.placement_transform` for `BuildingInstance.transform`.
2. Set `instance.parcel_id = request.parcel_id`.
3. Add the instance to the registry.
4. Call `manager.assign_building(parcel_id, instance.id, false)`.
5. Confirm both sides: the lot lists the instance id **and** `instance.parcel_id` names the lot.
6. Re-query the live roads and re-run the strict policy before the registry/assign steps; the runner's revision/signature guard is a first line, not the only one.
7. Do not charge the treasury, push an undo entry, protect the lot, or emit a toast.

The request also carries the exact selected variant/colorway, `design_key`, the resolved `blueprint`, shell/site polygons, the strict result and the stable signature. The transform is the only placement frame; do not compose `anchor` plus rotation yourself.

## 7. Boundaries

- No UI edit, no `ParcelRoot` edit, no growth-policy edit.
- No Git write.
- No nested audit.
- Only the two product/test files and this report/marker were written.
- The existing BC6.2 report and marker are untouched. The sibling full-suite failure is recorded, not hidden.

## 8. Remaining work

- BC7.1: the real facade, the real provider mount, the windowed growth check, and the F6 bidirectional association above.
- The review's live-UI findings (F2, F3, F5, F7, F8) are outside this lane.
- The road guard runs before each queued placement; the facade must keep its own fresh-road recheck.
- For a supplied candidate whose custom footprint is larger than the blueprint body, the transform aligns the blueprint body envelope; the BC7.1 facade should inspect that union shell case before it ships.
