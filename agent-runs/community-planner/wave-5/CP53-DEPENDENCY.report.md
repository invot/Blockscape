# CP53-DEPENDENCY — `cp53_perf` grid_150: the re-tiled block that touches no moved edge

Read-only diagnosis. **No production file edited, no test file edited, no git writes.** One new
read-only probe plus its log live under `agent-runs/community-planner/wave-5/`.

Question: `tests/test_cp53_perf.gd` line 406 —
`grid_150: every re-tiled block touches a moved edge: got 1, want 0` — i.e. one entry of
`retiled_block_keys` is missing from `dirty_block_keys`. Is that a real geometry dependency the
diagnostic set fails to name, or churn?

**Answer: it is a block that did not exist before the gesture.** The drag's band sweeps away
17.15 m² of the fixture's only sub-200 m² remnant, leaving a 0.69 m² three-point wedge with a
**new** `remnant_<fnv>` key. It must be tiled — there is no cached tiling for a key that has
never been seen — and `dirty_block_keys` is built from frontage edge keys, which a remnant block
does not have (`"loop": {}`). Nothing was rotated or re-wound; no land was lost.

---

## 1. Exact fixture, gesture and keys

`CP53-DEPENDENCY.probe.gd` loads `tests/test_cp53_perf.gd` and calls its own `_cold_result()` and
`_street_drag()`, so the probe cannot drift from what the failing test does.

| | |
|---|---|
| Fixture | `grid_150`, 150 x 150 m, plan boundary 22 500 m² |
| Gesture | `move_node n:collector:entry_0-c:1:b` |
| Motion | `(61.76318, 56.22476)` → `(61.76318, 62.22476)`, **+6.0 m in y** |
| Counters | `tile_calls 3`, `reused_blocks 0`, `graph_reused false`, `blocks 3` |
| `retiled_block_keys` | `block_880207a0`, `block_f77396ec`, **`remnant_66a14deb`** |
| `dirty_block_keys` | `block_880207a0`, `block_f77396ec` |
| **The offender** | **`remnant_66a14deb`** |

Block tables (area m², ring points, items):

| Key | before | after | Δ |
|---|---|---|---|
| `block_880207a0` | 12 679.61, 59 pts, 72 items | 12 673.67, 62 pts, 75 items | −5.93 |
| `block_f77396ec` | 5 497.33, 45 pts, 45 items | 5 565.92, 48 pts, 44 items | +68.59 |
| `remnant_34ee5efd` | 17.84, 4 pts, 1 item | — | **dropped** |
| `remnant_66a14deb` | — | **0.6875, 3 pts, 1 item** | **new** |
| total | 18 194.78 | 18 240.28 | +45.50 |

`appeared = [remnant_66a14deb]`, `dropped = [remnant_34ee5efd]`. The offender is not a block that
was re-tiled in place: it is a key that exists only in the after-state.

## 2. Ring level: actual change, not rotation or winding

Exhaustive over every key of the fixture (`PROBE ring …`, three classes measured: byte equality,
point-set equality, cyclic shift, reversed cyclic shift):

| Key | class | points | area |
|---|---|---|---|
| `block_880207a0` | **changed** | 59 → 62 | 12 679.6066 → 12 673.6747 |
| `block_f77396ec` | **changed** | 45 → 48 | 5 497.3301 → 5 565.9189 |
| `remnant_34ee5efd` | dropped | 4 → 0 | 17.8397 → 0 |
| `remnant_66a14deb` | **new** | 0 → 3 | 0 → 0.6875 |

There is **no rotation-only case, no winding-only case and no byte-identical case anywhere in
this fixture**. Holes are empty on all four blocks (`holes 0 → 0`, bytes and point sets equal), so
holes are not part of this failure. The offender's ring is a genuine 3-point triangle at
`(57.36664, 72.77171) .. (59.12809, 73.57931)`, wound CCW (`signed_area +0.6875`).

This corrects the hypothesis in `MIXED-FINAL.report.md` §5 ("a remnant block exists whose items
change on a re-tile"). The remnant does not re-tile under its old key; the old key disappears and
a new one appears.

## 3. Remnant fingerprint and key assignment

`BlockExtractor` keys a sub-threshold region by its own geometry:
`remnant_<stable_hash("%.1f,%.1f,%.1f" % [centroid.x, centroid.y, |area|])>`.

```
remnant_66a14deb: centre=(58.26201, 73.29114) area=0.6875
                  signature="58.3,73.3,0.7"   recomputed=remnant_66a14deb   matches=true
remnant_34ee5efd: centre=(59.03981, 72.33727) area=17.8397
                  signature="59.0,72.3,17.8"
```

(Both centroids for the same land are corroborated by the earlier diagnostic: `COVERAGE-DIAG`
recorded `block_a350f7e9 area=17.84 centroid=(59.03981, 72.33727)` before remnant keying existed.)

So the offender's key is **not** derived from an edge set at all. The two frontage-carrying blocks
key on their loop's sorted frontage edge keys, and both measured frontage sets carry edges incident
to the moved node — `block_880207a0` holds `g:collector:entry_0-c:1` and `g:link:0`,
`block_f77396ec` holds `g:collector:entry_0-c:1` and `g:collector:entry_0-c:2` — which is why they
*are* in `dirty_block_keys`. `remnant_66a14deb` has `"loop": {}` — no stretches, no frontage,
`frontage_on_moved_junction=[]` — and `PlanEvaluator._affected_block_keys()` iterates
`loop.stretches` and nothing else. A remnant therefore **cannot** enter the dirty set, by
construction, whatever its geometry does:

```
remnant_blocks_after=1 of 3, in_dirty=0
```

That is the whole of the failure: the diagnostic set is frontage/edge-keyed, the offender's
identity is a geometric fingerprint of a region shape that has no frontage.

Note the fingerprint's granularity (0.1 m centroid, 0.01 m² area) is also the only way two
*different* remnant shapes can share a key: a leftover whose centroid and area both round the
same would keep its key and re-tile silently under a matching entry. Not observed here
(`matches=true`, and the old key is numerically distinct in both fields), but it is the one place
where this keying scheme could hide a change rather than over-report one.

## 4. Geometry dependency: the moved junction's band

Where the old remnant's land went, measured two independent ways.

Exact polygon arithmetic:

```
new remnant inside old remnant : 0.6875 of 0.6875 m²
old remnant 17.8397 = 0.6875 in the new remnant + 0.0000 inside surviving blocks + 17.1523 residual
```

Sampled membership of the old remnant (0.25 m grid, 285 samples, 0.0625 m² per sample), classifying
each sample against the **after** blocks and the **after** road reserve rebuilt from the graph
(car-class bands at `half_width`, junction discs at the widest incident half width):

```
block=0.56  road=17.25  neither=0.00 m²
```

The 0.56 m² "block" is the new remnant itself (it is a block, and it lies inside the old ring).
So **17.15–17.25 m² became right-of-way and 0.00 m² is unaccounted for** — no land was dropped.

The dependency is the moved junction's band, and the distances say so. The new remnant's centroid
sits almost exactly on the capsule edges of the three edges incident to the moved node:

| Edge incident to `n:collector:entry_0-c:1:b` | half_width | centroid distance, after (before) | beyond the band |
|---|---|---|---|
| `g:collector:entry_0-c:1` | 10.000 | 11.607 (17.422) | **1.607** |
| `g:collector:entry_0-c:2` | 10.000 | 10.394 (12.695) | **0.394** |
| `g:link:0` | 6.000 | 6.385 (8.874) | **0.385** |

The spot that ends up inside the surviving remnant was 17.42 m from the collector centreline
before the gesture and 11.61 m after: the band moved 5.8 m toward it, which is the 6 m drag. The
old 17.84 m² region was the corner of land between those three capsules; after the sweep, only the
0.69 m² lens between the bands survives, and it is below
`min_block_area_m2 = 200`, so it leaves as a remnant by design (DESIGN §6.4).

## 5. Cold / warm proof

All four paths agree, so the re-tile is a property of the plan, not of the path:

| Check | Result |
|---|---|
| warm pass, no edit | `tile_calls 0, reused 3, signature == cold` |
| drag (incremental) | `tile_calls 3, reused 0` — the measured case |
| second warm pass on the drag result | `tile_calls 0, reused 3, signature == drag` **and** `== fresh cold` |
| fresh cold evaluation of the same drag snapshot | `signature == incremental`, `first_difference ""` |
| offender in fresh cold vs incremental | `present_both true`, `ring_bytes_equal true`, `holes_bytes_equal true` |

The last row is the one that matters for the assertion: a cold evaluation of the same snapshot
produces the identical `remnant_66a14deb` bytes, and the incremental result already equals it. The
re-tile added nothing and lost nothing; it is the only legal treatment of a new key.

Reuse safety is untouched by this: `PlanEvaluator._affected_block_keys()` documents itself as
"Diagnostic only — reuse is still decided by the per-block geometry hash, which is the
conservative answer", and the same test's `incremental drag == fresh evaluation` assertion passes.

## 6. Test state

`bash scripts/test.sh cp53_perf` → **exit 1, 118 assertions, 12 failures**. Eleven of the twelve
are the pinned goldens, `PLAN_SHAPE` and the Gate-4 key pin, which moved under the wave-5 geometry
passes and are tracked elsewhere (`grid_150` golden got `108040-97c735fd-b8f40aa1`, shape got
48/3 vs the pinned 53/4, and so on). **This report owns one of the twelve:**
`test_street_drag_retiles_only_the_blocks_it_touched :: grid_150: every re-tiled block touches a
moved edge: got 1, want 0`.

## 7. Options for the perf lane (not applied — geometry owner's call)

Both are test-only; neither touches production, and neither weakens a geometry check.

1. **Compare against `dirty ∪ new keys`.** The invariant that is actually meaningful is "every
   re-tiled key existed before, or touches a moved edge". A key absent from the previous
   result has no cached tiling and is `retiled` by necessity. Measured here: `retiled ∩
   previous-keys = {block_880207a0, block_f77396ec} ⊂ dirty`, and `{remnant_66a14deb}` is new.
2. **Scope the assertion to frontage-carrying blocks** (`remnant == false`) and add one explicit
   assertion that every *new* block key of a street gesture is re-tiled, with
   `remnant_34ee5efd`/`remnant_66a14deb` as the fixture's worked example.

Option 1 keeps the stronger statement (nothing existing is re-tiled without a reason) and is the
one I would take. Option 2 documents the structural gap in `dirty_block_keys` instead of working
around it. Either way the perf test needs the previous key set in hand, which it already has
through `_cold_result()`.

**Option 1 was implemented afterwards, test-only: see `CP53-DEPENDENCY-REVIEW.report.md`.**

## 8. Commands and artifacts

| Command | Result |
|---|---|
| `bash scripts/check.sh res://agent-runs/.../CP53-DEPENDENCY.probe.gd` | **OK**, 1 script, 0 parse failures |
| `"$(bash scripts/godot.sh)" --headless --path . -s res://agent-runs/community-planner/wave-5/CP53-DEPENDENCY.probe.gd` | exit 0, log below |
| `bash scripts/test.sh cp53_perf` | exit 1, 118 / 12 (one owned here, see §6) |

* `CP53-DEPENDENCY.probe.gd` — read-only; loads `PlanEvaluator` / `PlanGolden` / `BlockExtractor`
  by path **after** the first frame, so `-s` does not hit the pre-autoload `EventBus` compile of
  `GapAlleyModule`.
* `cp53_dependency_probe.log` — full probe output.
* `cp53_dependency_test.log` — the `test.sh cp53_perf` output quoted in §6.

No fuzz suite was run (per the task). The full suite remains the integrator's gate.

## 9. Contract requests

**None.** Nothing was edited; no signature is involved.
