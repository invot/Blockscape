# CP5.3 review-fix — thread safety, cache-key audit, region-with-island coverage

Lane **P** · Community Planner Wave 5 · shared checkout `D:/projects/Blockscape` on `main`.
No git mutation (no add, commit, checkout, stash). Writes stayed in the CP5.3 kernel grant
(`systems/community/generation/**`, `systems/community/pipeline/**`, `tests/test_cp53_perf.gd`)
plus this report, its evidence and its `.done`. QA's `tests/test_cp55_invariants.gd` was read
and run, never edited.

**Outcome: PASS** on everything the review named (thread safety, cache keys, the three Gate 4
island blocks, the CP5.5 lot-access repros). Two defects the review asked me to reach if they
were in the same patch are **not**: the curving-case overlap is *blocks crossing by 216.24 m²*
(block extraction, not partitioning) and one 1 m² lot-to-lot overlap sits in strip placement.
Both are pinned and routed with numbers in §7.

## 1. `PlanJob`: the shared int is now behind a `Mutex`

The review was right and this was a real defect, not a theoretical one:

- `PlanJob._live_revision` was read by the WorkerThreadPool task (`PlanEvaluator` calls
  `job.is_stale(revision)` after generation, after block extraction and after tiling) and written
  by the main thread (`PreviewPipeline` calls `job.supersede(...)` on every submitted snapshot).
  GDScript's threading contract requires explicit synchronisation for shared mutable memory; an
  unsynchronised `int` read is a data race even though it "looks atomic".
- `PreviewPipeline._active_jobs` / `_peak_jobs` had the same shape: incremented inside the worker
  (`_work_into`), read by the main thread (`get_stats`).

What changed:

| File | Change |
|---|---|
| `PlanJob.gd` | `var _mutex := Mutex.new()`; `supersede()`, `is_stale()`, `live_revision()` all lock/unlock. `supersede()` stays **monotonic** (`maxi`), so a late frame cannot un-cancel an older pass — that is what makes "a superseded job yields without publishing" hold under a fast drag, not just in a quiet test. |
| `PreviewPipeline.gd` | `var _stats_mutex := Mutex.new()`; the active/peak pair is incremented and read under the lock. |

Preserved, and asserted: `MAX_CONCURRENT_JOBS = 1` (one job, the previous one superseded before a
new task is queued), `cancelled_jobs`/`stale_discarded` counts, `preview_drag()` frames that are
never published as a result, and `deliver_pending()` refusing anything that is not the newest
revision. New test `test_the_supersede_token_is_monotonic_and_never_rolls_back` pins the token
semantics; `test_a_live_job_is_not_cancelled`, `test_a_stale_revision_is_cancelled_and_publishes_nothing`
and `test_one_planner_job_at_a_time_and_stale_results_never_emit` already pin the pipeline side.

The mutex is two instructions per stage boundary; measured cost is noise (the 400 m lot edit is
8.4–14.4 ms across runs, unchanged from before the patch).

## 2. Cache-key audit: settings in, dirty geometry out

Three keys exist, and each one was checked against what its stage actually reads:

| Key | Covers | Verdict |
|---|---|---|
| `_graph_key()` (street graph) | boundary, resolved entries, **the whole `params` dict** (so every setting: pattern, seed, lot width/depth, block length, curviness, setbacks, rear alleys, greenway, profile widths, perimeter street, tag tolerance, min block area), street-kind override rows, `existing` | Every generator input is in the key. A settings change cannot reuse a stale graph. |
| `_blocks_hash()` (block stage) | boundary, `graph_key`, resolved **zones**, `tag_tolerance_m`, `min_block_area_m2`, `rear_alleys`, `set_block_alley` rows | Zone edits and alley toggles move the key even though they do not touch the graph — that was already right. Settings arrive through `graph_key`. |
| per-block cache key (lot stage) | **block key**, polygon, holes, resolved per-block params (all settings + per-block depth), the block's lot-kind and garage override rows, **`alley` flag**, **loop signature** | Strengthened — see below. |

Two gaps closed, both in the direction of "never reuse dirty geometry":

1. **The block key is now part of the per-block hash.** Every cached lot row carries
   `block_key` inside it, so two blocks with the same ring must never share a tiling. (With
   `_unique_block_key()` the twins have distinct keys, so this also makes the twin's rows
   self-consistent by construction.)
2. **`alley` and the loop signature are in the hash.** `LotTiler` reads the block's loop (which
   stretches face a street, and where) and `full_depth` from the `alley` flag. Today the loop is
   derived from the street graph and the per-block cache is only consulted when `_blocks_hash()`
   matches, so neither *can* move alone. They are in the key anyway because this is a correctness
   seam: a future generator that retags a block's frontage without moving its polygon must not
   silently reuse lots placed against the old tagging. `_loop_signature()` is a compact
   `[edge_key, kind, s0, s1]` list per stretch.

No parameter is read by a stage without being in that stage's key; the only intentional
coarseness is unchanged and documented in the code (any `params` change regenerates everything,
which is over-invalidation by design, not a staleness risk).

## 3. The three Gate 4 region-with-island blocks

### What the defect actually was

The leftover of a block was `block − union(items)`, and the union was built by greedily merging
rings but **keeping only merges that returned a single ring**. Godot returns `[outer, hole…]` for
a merged region that encloses a hole, so any group of items containing an island stayed
fragmented. Measured on `block_250e5383/alley_a`: 190 items merged into **26 rings**; subtracting
26 rings that touch the subject edge-on left a **38 943 m² non-simple keyhole** twin plus a
**318.4 m² positive ring that was exactly `lot_145`'s area**. The twin was dropped by a centroid
test (losing reserved area, 17 % area error); the 318 m² ring was emitted as `commons` on top of
the lot (the overlap).

### The fix, without a schema change

An item stays one simple ring; what changes is how the leftover is *partitioned*:

| Helper | Job |
|---|---|
| `_leftover_parts()` | The only way a leftover becomes an item. Subtracts the block's holes (so a piece straddling a zone hole keeps the part outside it — reserved area is not dropped), then hands each piece to `_disjoint_parts()`. |
| `_disjoint_parts()` | Subtracts the items the piece still touches. This is what makes a twin vanish: a 318 m² ring that *is* `lot_145` minus `lot_145` is empty. Guarded by an AABB prefilter and a depth bound. |
| `_simple_parts()` | Splits a keyhole ring at its repeated vertices (`_split_self_touching`), then frees each island with a **1 mm horizontal slit** (`_slit_apart`) — an annulus is not a simple ring, an annulus with a slit is — and decomposes each resulting simple ring with `Geometry2D.decompose_polygon_in_convex()`. This is the "verified partition using an existing geometry helper" the review asked for. |
| `_convex_parts()` | Decomposes a simple-but-non-convex ring; falls back to the ring itself when the decomposition refuses it. |
| `_append_core()` | Runs the emission **twice**: a merge can leave a sliver (measured 0.594 m² on the `garden_suburb` preset), and the allocator must not leave area that the measurement will call uncovered. |
| merge guard | A sliver ≤ 2 m² is absorbed into the nearest lot **only if the grown lot still clears every neighbour** (measured: absorbing a 1 m² sliver pushed `lot_5` 0.9993 m² into `lot_16`). Otherwise it stays `commons`. |
| `check_coverage()` | Measures the leftover with the **same** partition, so a correctly tiled block can no longer be reported as having phantom "untyped" area (that was `garden_suburb`: err 0.0002, one phantom patch). |

Reserved area: every slit removes 1 mm × its length (≈0.3 m² over a 300 m region, three orders of
magnitude below the 0.5 % tolerance), islands are cuts not deletions, and nothing is dropped
unless subtracting the items leaves nothing.

### Result

| Fixture | Blocks failing before the follow-up | after the follow-up | **after this review-fix** | Worst area error | Overlap pairs |
|---|---|---|---|---|---|
| `grid_150` | 1 of 4 | 0 of 4 | **0 of 4** | 0.4850 → **0.0023** | 12 → **0** |
| `mixed_400` | 22 of 54 | 3 of 54 | **1 of 54** | 1.4983 → **0.0146** | 77 → **1** |
| `courts` | 0 of 2 | 0 of 2 | **0 of 2** | 0.0001 → **0.0002** | 0 → 0 |

`block_250e5383/alley_a` (74 866.8 m², 198 items) and `block_79b52cf1` now pass Gate 4 outright.

## 4. CP5.5 repros: a band without street access is now `commons`

`tests/test_cp55_invariants.gd::test_one_case_reproductions` named it exactly: lots whose only
frontage stretch is `{kind: "boundary", edge_key: ""}`. I reproduced all three cases and dumped the
evidence before touching anything (case 0 grid, no perimeter street — 11 of 25 lots; 4 of the 11
were sub-2 m² slivers at the plan edge):

```
NOACCESS block_d0578982/lot_0 block=block_d0578982 alley=false area=114.1 frontage_m=15.6
         stretches=[{ "edge_key": &"", "kind": &"boundary", "length_m": 15.65 }]
```

`FrontageLoop.classify()` returns `boundary`/`zone`/`gap` with an empty `edge_key` by
construction — those cannot serve a lot. `LotTiler._demote_unserved()` now turns any `lot` without
a served stretch into a typed `commons` (DESIGN §6.4 step 5 has the kind for it): the polygon does
not move, the area stays typed, the coverage stays exact, and the quote stops selling land nobody
can drive to.

| Case | Before | After |
|---|---|---|
| case 0, grid, **no** perimeter street | 11 lots with no access | **0** |
| case 0, grid, **perimeter street** (control) | 7 lots with no access | **0** |
| case 0, curving, no alleys | 8 lots with no access | **0** |

New test `test_lots_without_street_access_are_typed_commons` keeps it honest on `grid_150`
(no lot fronts only the boundary; the band is carried as commons).

## 5. Golden hashes: every move is semantic, and each one is explained

| Fixture | CP5.3 (perf-only) | after follow-up | after **review-fix** | Why it moved this time |
|---|---|---|---|---|
| `grid_150` | `114394-d26a07cc-b1d9b64a` | `110144-a8e3b363-7e9a148b` | `111826-bd3bcab8-79589cf2` | 59 unserved lots demoted to `commons`; leftover emitted as simple rings |
| `mixed_400` | `988414-69649468-d8172882` | `945602-ef979038-bf527dce` | `1185655-95c76c02-a160d976` | 68 demoted lots, island leftovers partitioned, merge guard |
| `courts` | `77652-54ca5ebd-de914411` | `77638-ad3d8e5c-2c55bc9a` | `79787-47e3e95f-437d2a27` | 21 demoted lots |

**These are not perf regressions and are not hidden:** the lot counts in `PLAN_SHAPE` moved with
them (112 → 53, 822 → 754, 48 → 27) because the demoted bands are still items of the same block,
still covering their area, just not sellable lots. The constants block in `tests/test_cp53_perf.gd`
spells out both causes, and the *performance* claim is asserted separately and still holds: cold,
warm, lot-edit, street-drag and parameter-change passes produce the identical signature on all
three fixtures.

## 6. Timings (same machine, headless)

| Fixture | cold | warm | lot edit | drag |
|---|---|---|---|---|
| `grid_150` | 101.2 ms | 0.9 ms | 2.9 ms | 132.0 ms |
| `mixed_400` | 2 551.0 ms | 7.3 ms | 8.4 ms | 2 181.7 ms |
| `courts` | 118.3 ms | 1.0 ms | 3.0 ms | 160.8 ms |

Against the follow-up (98.1 / 2 478.8 / 113.9 cold; 6.4 / 9.4 warm+lot): the extra partition work
is inside run-to-run noise on the lot path and ~3 % on the cold 400 m pass. **The lot-edit budget
(16 ms) is still met**; the 400 m full budget (250 ms) is still missed and is still advisory
(DESIGN §7, unchanged finding).

## 7. What is still open, with numbers, and who owns it

1. **`block_b15f463f`** (791.7 m²) still fails Gate 4: 1 overlap pair, 1.46 % area error
   (~11.6 m²). Pinned by key in the partition test so a second failure or a new key is a
   regression. Owner: lane P `LotTiler`, next pass at the depth-bounded `_disjoint_parts` path.
2. **Curving case 0 overlap — not a partitioning bug.** The CP5.5 test's own reproduction prints
   `block_7d8a17b9 crosses block_89fb7b1c by 216.2438 m2`: the two *blocks* overlap, so their lots
   must. `BlockExtractor`/curved-street carving owns it (CP4.2 kernel family, same as CP4.5
   finding C). Fixing it in `LotTiler` would be masking it. **Routed, not touched.**
3. **Mixed case 3: one 1 m² lot-to-lot overlap** (`lot_5 × lot_16`, 0.9993 m²) in a block with a
   carved alley; area error 0.0003, i.e. inside the 0.5 % invariant, but the pair still trips
   `check_coverage().ok`. It is strip placement, not the leftover partition. Routed to
   `AlleyCarver`/`LotTiler` strip geometry.
4. **CP5.5 fuzz left to the integrator**, per instruction. The last full-file run of
   `test_cp55_invariants.gd` was 433 assertions / 73 failures, all inside that in-flight file; the
   access class of failure is gone (see §4) and the two remaining classes are 2 and 3 above.
5. **Save-migration note:** a plan saved before `_unique_block_key()` that had records on an
   aliased key now applies them to the first component only; that is the intended repair, and the
   note belongs in the CP5.5 save work (unchanged from the follow-up).

## 8. Tests added in this pass

| Test | Proves |
|---|---|
| `test_the_supersede_token_is_monotonic_and_never_rolls_back` | the mutex-guarded token: newest revision live, older stale, a late older submission cannot roll it back |
| `test_lots_without_street_access_are_typed_commons` | no `lot` item fronts only the plan boundary; the band is `commons` |
| `test_block_keys_are_unique_across_a_plan` | (follow-up) distinct components never share a key |
| `test_lot_keys_are_unique_across_a_plan` | (follow-up) no aliased lot keys |
| `test_items_partition_each_blocks_buildable_area` | every block partitions within Gate 4; the one residual block is pinned by key |
| `test_the_plan_shape_did_not_move_with_the_fixes` | lots/blocks pinned; street length and quote path-independent |
| `test_golden_hashes_are_unchanged_after_the_optimisation` | cold == warm == lot edit == drag == param change on all three fixtures |

`tests/test_cp53_perf.gd`: **118 assertions, 0 failures**.

## 9. Commands run (real exit codes)

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 497 scripts, 0 parse failures` |
| `bash scripts/test.sh cp53_perf` | **0** | `118 assertions, 0 failures` |
| `bash scripts/test.sh cp22_preview` | **0** | `151 assertions, 0 failures` |
| `bash scripts/test.sh cp32_street_edit` | **0** | `212 assertions, 0 failures` |
| `bash scripts/test.sh cp34_gaps_alleys` | **0** | `175 assertions, 0 failures` |
| `bash scripts/test.sh cp36_integration` | **0** | `103 assertions, 0 failures` |
| `bash scripts/test.sh cp45_presets` | **0** | `965 assertions, 0 failures` |
| `bash scripts/test.sh cp41_commit` | **0** | `233 assertions, 0 failures` |
| `bash scripts/test.sh cp25_zones` | **0** | `265 assertions, 0 failures` |
| `bash scripts/test.sh cp21_session` | **0** | `229 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | **0** | `863 assertions, 0 failures` |
| `bash scripts/test.sh cp55_invariants` | 1 | `433 assertions, 73 failures` — all in CP5.5's own in-flight file; §7.4 |
| `-s systems/community/pipeline/dev/cp53_probe.gd` | **0** | three fixtures, `cp53_review_fix_probe.log` |
| `-s systems/community/pipeline/dev/cp53_coverage_probe.gd` | **0** | per-block Gate 4 verdicts, `cp53_review_fix_coverage.log` |

Not run: the full suite (CP5.5 and the integrator own that gate; the review said to leave the broad
CP5.5 fuzz to them).

**Temporary diagnostics removed:** `cp53_island_diag.gd` and `cp55_repro_diag.gd` (and their
`.uid` sidecars) were deleted from `systems/community/pipeline/dev/` — they were what tripped
`architecture::test_no_cross_lane_private_access` on `LotTiler._union_rings`, and that test is green
again. Only the two evidence probes remain, and they touch no private member.

## 10. Files

| File | Change |
|---|---|
| `systems/community/pipeline/PlanJob.gd` | `Mutex` around the shared revision; monotonic `supersede()` |
| `systems/community/pipeline/PreviewPipeline.gd` | stats (active/peak) behind a `Mutex` |
| `systems/community/pipeline/PlanEvaluator.gd` | block key + `alley` + `_loop_signature()` in the per-block cache key |
| `systems/community/generation/LotTiler.gd` | `_demote_unserved`/`_has_legal_access`; `_leftover_parts`, `_disjoint_parts`, `_simple_parts`, `_slit_apart`, `_convex_parts`, `_split_self_touching`, `_overlaps_other_lots`; two-pass `_emit_leftover`; `check_coverage` measures with the same partition |
| `tests/test_cp53_perf.gd` | re-recorded goldens with reasons, `PLAN_SHAPE`, one pinned residual block, two new tests |

No schema change, no new public signature, no new file in `data/`, no contract request. Nothing
outside the CP5.3 grant was written; `tests/test_cp55_invariants.gd` was not touched.
