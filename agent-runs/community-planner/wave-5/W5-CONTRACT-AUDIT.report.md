# W5-CONTRACT-AUDIT — the Wave 5 additive delta beyond CR-069

Read-only preparation for the integrator while the full seeded gate runs. **Nothing was edited
outside this report/marker; no game, docs, test or contract file was touched; no suite was run.**
Only the Community Planner lane's working-tree diff and its `agent-runs/community-planner/wave-5/`
reports were read; unrelated Claude changes were not inspected.

Tree audited: `main` at `e656781` plus the uncommitted Community Planner Wave 5 work
(`git status`: 27 modified + the new pipeline/commit/preview/test files). `skills/01` is still **v5**
and `docs/CONTRACT-REQUESTS.md`'s newest entry is **CR-069 (resolved)**.

**Verdict: four additive seams needed contract documentation; they are now CR-070–CR-073 and
skills/01 is v6 (see `W5-CONTRACT-FIX.report.md`).** The remnant flag is a private kernel seam and
needs no CR. CR-5.4-A is satisfied by the tree (its requested keys exist); CR-5.4-B (settings
store) remains open.

---

## 1. Exact contract delta (what §14 must say)

### D1 — `PlanEvaluator.evaluate()` cancellation token (P1, unfiled; reported as CR-CP5.3-a)

`skills/01` §14 freezes the two-argument evaluator. The tree adds one optional argument:

```gdscript
static func evaluate(
    snapshot: Dictionary, previous: Dictionary = {}, job: RefCounted = null
) -> Dictionary
```

- `job == null` (or an object without `is_stale`) is exactly today's behaviour; every existing
  2-argument caller is unchanged (`tests/test_cp22_preview.gd`, `test_cp55_invariants.gd`,
  `CommunityPlannerSession`, `PreviewPipeline` before this change).
- The token's only contract is `is_stale(revision: int) -> bool`. `PlanJob` implements it with
  `supersede(revision)` / `live_revision()`; the int is mutex-guarded because one thread reads it
  and another writes it.
- A cancelled pass returns **the same top-level keys** as a normal result, plus
  `cancelled: true`, with empty collections, `ok: false`, `quote.total_cents = 0` and
  `timings_usec.cancelled_at`. **Normal results do not carry `cancelled`**, so a consumer reads
  `bool(result.get("cancelled", false))`.
- `RESULT_VERSION` stays `1`; no existing key's meaning changes.

Two companion additions on the same seam:

```gdscript
static func incremental_report(result: Dictionary) -> Dictionary
# -> {tile_calls, reused_blocks, blocks, graph_reused,
#     retiled_block_keys, dirty_block_keys, total_usec, stages_usec}
```

and the `timings_usec` keys `tile_calls`, `reused_blocks`, `block_count`, `graph_reused`,
`retiled_block_keys`, `dirty_block_keys`. They are path instrumentation: `PlanGolden` and
`test_cp22_preview` already ignore `timings_usec`, so a cold and a warm pass still compare equal.

`PreviewPipeline.preview_drag(snapshot: Dictionary) -> Dictionary` is the CP5.2 fast path on the
same worker (submit + synchronous partial result); it is additive and has no frozen predecessor.

### D2 — Planner snapshot milestones (P1; CR-5.4-A, already implemented)

`get_planner_snapshot()` publishes three additive booleans (lines 314–321):

| Key | Value | Derivation |
|---|---|---|
| `area_closed` | `bool` | `plan.is_closed()` |
| `entry_accepted` | `bool` | `not plan.entries.is_empty()` |
| `pattern_chosen` | `bool` | explicit pick, not "pattern differs from default": a fresh plan starts `false`; a loaded/revision plan counts as authored (`_pattern_authored_before_session`); undo/redo recompute it |

This resolves **CR-5.4-A** exactly as proposed (flat booleans; no `tips` sub-dictionary). The
existing `steps[].done` remains truthful but only `area` is ever `true` there, so `PlannerTips`
reads the explicit keys first — a snapshot without them still falls back. No signature change.

### D3 — Site metadata snapshot and generator handoff (P1, unfiled; CP4.2/CP5.1)

```gdscript
func get_site_metadata() -> Dictionary
```

and an optional `site` key in `get_planner_snapshot()` **and** in the generator snapshot
(`_snapshot_for()`), plus `params.adopted_edges` and `entries[].pair_id` on that generator
snapshot. A plan with no neighbour, no road and no entry publishes **no** `site` key, so old
fixtures stay byte-identical.

`site` keys (plain data, deterministic): `boundary`, `neighbours` (`NeighbourSnap.snap()` result:
welds, slivers, clipped, shared_edges, overlap_before/after_m2, ok, issues), `adoption`
(`ExistingRoadAdoption.collect()` rows), `links` (`ExternalLinker.resolve()`), `pairs`
(`{a_id, b_id, midpoint}`), `entries` (this plan's entry rows with `pair_id` stamped), `ok`,
`issues`. The pair is **published, not persisted**: `EntryNode` has no `pair_id`, so a save/load
round trip loses it (carryover C9).

### D4 — Planner revision surface (P2, unfiled; CP5.1)

Additive session/command surface used by `CommunityRoot` and the HUD:

```gdscript
func open_revision(source: CommunityPlan) -> bool
func is_revision() -> bool
func get_revision_base() -> CommunityPlan
func adopted_segment_ids(source: CommunityPlan) -> Array[StringName]
```

plus the new public classes `CommunityReviseCommand`, `DeleteCommunityCommand`,
`CommunityRoadEdit`, `PlanDiff`, `PlanGolden`, `PlanJob`, `CommunityInspectTarget`. None renames or
re-signs a frozen name; the minimal documentation is the four session methods and the commit
result's `diff`/`graph`/`previous` handoff (`_prepare_revision()`), since those cross the commit/HUD
lane boundary. `open_revision()` marks the duplicate `is_committed = true` and keeps
`get_revision_base()` as the committed original; `commit` routes to `CommunityReviseCommand`.

---

## 2. Private seams — no CR, no contract change

| Seam | Where | Why it is private |
|---|---|---|
| **Remnant block flag** | `BlockExtractor.extract()` emits a sub-`min_block_area_m2` region as a block with `key = "remnant_<hash>"`, `remnant: true`, empty `loop`/`rear_line`; `LotTiler.tile()` short-circuits it to typed `commons` | The public evaluator block rows are built as `{key, polygon, holes, alley}` (PlanEvaluator 190–197) and **drop `remnant`**. The flag never crosses the pipeline seam; only direct `BlockExtractor` callers/probes see it. The visible consequence is shape (extra `remnant_*` blocks, typed commons), which is the CP6.1 golden decision (C4), not an API contract. |
| Gate 4 coverage tolerance | `ValidationGates.COVERAGE_TOLERANCE_RATIO` and `_coverage_issue()` | Private helper; `run()`/issue codes/severities/shapes unchanged. It restates DESIGN §6.4 in the gate (0.5 % area slack, 0.05 m² overlap) and fails closed on unknown/untyped/outside. Behavioural, already backed by `test_cp41_commit`, not a signature. |
| Evaluator stage cache | `_blocks_cache.graph_key` / `graph_base`; per-block `hash()` | Private stage state, never in public rows; the public result is byte-identical cold vs warm (goldens). |
| Save scalar tolerance | `CommunityPlan._plain_key_map()` / `_copy_key_map()` | Save **format** is unchanged (`String` keys, `Array[String]` ids). A historical scalar map (`{key: "parcel_3"}`) now reads as a one-element list and is re-saved normalised. Data compatibility, no CR; it is what lets old saves round-trip without erasing ids. |
| `PlanJob` mutex / `LotTiler` completion internals | `PlanJob._mutex`, `_clipper_parts()`, `_cover_residue()`, `_isolate()` | Private implementation of the public behaviour above. |

---

## 3. Carryovers for CP6.1 (updated after Wave 5 close-out)

Latest evidence: `S2-COMMIT.report.md`, `STREET-REVIEW.report.md`, `SEED-CANARY.report.md`,
`SAVE-REVIEW.report.md`; goldens from `SEED-CANARY` §4. The tree moved during Wave 5, so a count
below is only current for the run that printed it.

### Current blockers

| # | Blocker | Owner / evidence | State |
|---|---|---|---|
| B1 | **Seeded full-suite result is still pending.** `cp55_repro` is green (266/0), but the full seeded gate has not reported on the settled tree. Do not treat any earlier fuzz count as the release number until it does. | Integrator; running gate | **current, blocks release verdict** |
| B2 | **cp53 goldens / `PLAN_SHAPE` are still deliberately un-rebaselined.** Last run 131/11; the plan really changed (mixed_400 has 0 failing blocks where the test pins `[block_b15f463f]`, block/lot counts moved), so this is an owner decision, not a silent edit. | CP5.3 / integrator; `SEED-CANARY` §4, `MIXED-FINAL` §6 | **current, intentional red** |
| B3 | **S3 park polylines: Wave 6 handoff, not Wave 5.** `PlanEvaluator._carve_zones()` reads a path's `points` (then `polygon`) while `ParkZoneLayout` emits `polyline`, so the park's trails never enter `result["paths"]`. The zoned release fixture lives in Wave 6. | CP2.5 (`PlanEvaluator`/`ParkZoneLayout`); `wave-6/RELEASE-FIXTURES` blocker 2 | **Wave 6** |
| B4 | **CR-5.4-B settings store** (tip dismissal / reduced motion persistence) and **`EntryNode.pair_id` save persistence** stay open by instruction; neither is promised by the v6 text. | Lane H / data owner; `CP5.4.report.md`, `SITE-HANDOFF.report.md` | open, P2 |

### Green / closed on the current tree

| # | Item | Evidence |
|---|---|---|
| G1 | **S2 playable alley commit**: 200×120 m, one real road entry + 25 street records; 2 distinct alley edges, 84 committed parcels, **24 rear-alley garages**, treasury charged, all ids resolve, 140×100 m refusal regression still passes. `cp55_repro` **266/0**. | `S2-COMMIT` §2/§3, `SEED-CANARY` §4 |
| G2 | **cp32 street-edit tests**: **249/0** (was 212/6) after the test-only reserve/membership review; no production tolerance changed. | `STREET-REVIEW` §2 |
| G3 | **Seed canaries**: cases 25/35/42 clean (`check_coverage` phantom twins suppressed, no item overlaps a placed ring), both alley settings agree; `cp14` 154/0, `cp45` 895/0, `cp34` 201/0, `be_street_loops` 31/0. | `SEED-CANARY` §1–§4 |
| G4 | **S3 save/reload maps**: canonical provider payloads compare exactly and every id resolves after reload; quote 3 815 458 == 3 815 458. | `SAVE-REVIEW` |
| G5 | **Mixed_400 / courts Gate 4**: 0/27 and 0/4 failing; grid_150 leak 0 after remnant typing; scenario 3 quick repro reload green. | `MIXED-FINAL` §4, `COVERAGE-FIX` §2 |
| G6 | **Contract documentation**: D1–D4 are now CR-070–CR-073, skills/01 is v6, and skills/12 records the public surfaces/defaults. This closes C8. | `W5-CONTRACT-FIX.report.md` |

### Historical reds — do not carry as current

- **S2-R2 (180×120, six entries)** evaluated to 0 alley edges with all-`gap` frontage tagging, and its
  commit hit “The avenue curve is 17 m; its minimum radius is 60 m.” That fixture is no longer the
  scenario-2 release test; the playable S2 fixture commits cleanly (G1) and the 140×100 m case is
  kept as a refusal regression.
- **11 alley lots with `garage = front`** were measured on the older S2-R2 snapshot; the committed
  playable fixture reports 0 wrong garages and 24 `rear_alley` (G1). Re-check only if the carve
  fixture changes again.
- **cp32 212/5–6** override failures were the test oracle, not production; the reviewed oracle is
  249/0 (G2).
- **`cp55_invariants` 343/7 and the fuzz counts** (639 crossing pairs / 2,400, 215 coverage reds,
  20 outside, 8,904 lot pairs) predate the union/remnant/canary fixes and the final seeded run;
  report the seeded result, not these numbers.
- **cp53 118/12** is historical; the latest pre-gate count is 131/11, still blocked on B2.

## 4. Files/commands used

- Read: `git status`, `git diff --stat`, the diffs of `PlanEvaluator`, `CommunityPlan`,
  `ValidationGates`, `CommunityPlannerSession`, `CommunityRoot`, `PreviewPipeline`, `ParcelManager`;
  `skills/01` §11/§14; `docs/CONTRACT-REQUESTS.md` (CR-069 and the index); Wave 5 reports
  `W5-GATE-REVIEW`, `COVERAGE-FIX`, `MIXED-FINAL`, `S2-QA`, `SITE-HANDOFF`, `UNION-FIX`,
  `UNION-REVIEW`, `CP5.1`, `CP5.3`, `CP5.4`, `CP5.5.review-fix`, `ALLEY-HANDOFF`.
- Not run: any suite (including the full/seeded gate), any git mutation, any doc/game edit.
- No file outside the Community Planner lane and this report directory was inspected.
