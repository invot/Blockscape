## Wave 5 site handoff — live neighbour snapping/pairing and external link metadata

Lane **P** · Wave 5 · shared checkout `D:/projects/Blockscape` on `main`. Narrow cross-lane grant:
`systems/community/CommunityPlannerSession.gd`, `systems/community/WorldSnapshot.gd`,
`systems/community/site/**`, plus the minimal tests in `tests/test_cp51_revise.gd`. No
`CommunityRoot`/preview/pipeline/generation file was touched, no frozen signature changed, no git
mutation was run. Read first: CP4.2's report, follow-up and review-fix.

### Files

| File | State | Change |
|---|---|---|
| `systems/community/CommunityPlannerSession.gd` | edited | new `get_site_metadata()`, live boundary snap on every `set_edges`, site metadata in `get_planner_snapshot()` and in the generator snapshot (`site`, `params.adopted_edges`, `entries[].pair_id`) |
| `tests/test_cp51_revise.gd` | edited | +2 tests, +29 assertions (live exact snap, live pairing + generator handoff, determinism) |

`WorldSnapshot.gd` and `systems/community/site/**` needed no change: CP4.2 already publishes
`communities`, `road_edges`, `road_nodes` and `community_entries`, and the three site modules are
pure. This task is the session caller CP4.2's handoff listed as items 1–3.

### 1. Live neighbour snapping (exact points, not approximations)

On every boundary replacement (`set_edges`, including the wave-3 `entries` companion record), the
session now snaps the authored ring to the live neighbour communities:

1. takes the **authored** ring (one point per `CommunityEdge.start`), not the 1 m-sampled
   `WorldSnapshot.plan_polygon()`, so index ↔ edge mapping is exact;
2. queries the world with the drawn bounds grown by the weld radius (a neighbour's AABB can touch
   the boundary without `Rect2.intersects` seeing it — the shared edge is excluded by default);
3. runs `NeighbourSnap.snap()`;
4. applies the result only when it is `ok`, `clipped == 0` and the vertex count is preserved, so a
   vertex weld or a ≤ 0.5 m sliver projection lands on the neighbour's **exact** `Vector2` while a
   clip that would rebuild the ring is left to the gate that reports it (never a silent reshape of
   the player's curves);
5. writes `start`/`end` back per edge, reversing the published CCW ring when the plan is drawn CW.

`test_session_snaps_a_drawn_boundary_to_a_live_neighbour_exactly`: neighbour 0–100 square, drawn
100.4–200.4 square. The two shared corners come back as exactly `(100, 0)` and `(100, 100)`
(`check_eq` on `Vector2`), the far corners stay at `200.4`, `overlap_after_m2 == 0` and the
published boundary equals the exact point list. Calling `get_site_metadata()` twice gives a
byte-identical `var_to_str` (same plan + world ⇒ same rows).

### 2. Live entry pairing and the generator handoff

`get_site_metadata()` pairs this plan's entries with the neighbours' published entries through
`NeighbourSnap.pair_entries()` (5 m, same mode, nearest wins, ties on id), so two entries facing
each other across a shared edge share one `pair_id` as soon as the plan or entry list changes.

The plan file is **not** rewritten: the pairing lives on the site rows, and `_snapshot_for()` stamps
it onto the entry rows the generator already reads (`entries[].pair_id` → `StreetSynth`'s
`g:pair:<pair_id>`). The same stamping adds `params.adopted_edges` from
`ExistingRoadAdoption.collect()` (published half widths and spans), which is CP4.2's item 1 without
editing the generator: `generate()` already accepts `params.adopted_edges`.

A plan with no neighbour, no road and no entry gets neither `site` nor a changed `params`, so every
existing snapshot fixture stays byte-identical (verified by cp21/cp31/cp36/cp41 staying green).

`test_session_pairs_entries_and_publishes_them_to_the_pipeline`: own entry and neighbour entry are
the same point `(100, 50)` → one pair, `distance == 0.0`, our site row and the preview snapshot's
entry row carry the `pair_id`, the `EntryNode` itself has no `pair_id` meta, and the entry is
reported `unlinked` (advisory) when no road exists.

### 3. External site metadata

`get_site_metadata()` (and the `site` key of `get_planner_snapshot()`) is plain data:

```
boundary    PackedVector2Array   snapped boundary
neighbours  Dictionary          NeighbourSnap.snap(): welds, slivers, clipped, shared_edges,
                                overlap_before/after_m2, ok, issues
adoption    Dictionary          ExistingRoadAdoption.collect(): true-width rows, span ids
links       Dictionary          ExternalLinker.resolve(): kinds, edges, junctions, preview,
                                issues, unlinked
pairs       Array[Dictionary]   pairing rows (a_id, b_id, exact midpoint)
entries     Array[Dictionary]   this plan's entries as site rows, pair_id stamped
ok          bool                usable snap (no self-crossing, no overlap left)
issues      Array[Dictionary]   snap + adoption + link advisories/blockers
```

Deterministic by construction: the site helpers sort neighbours and entries by id, `NeighbourSnap`
processes vertices in order, and nothing reads a clock or an id generator. It is cached for the
current `revision` and invalidated by boundary/entry edits, load, discard and teardown, so the HUD
can poll it without rebuilding the world snapshot every frame (a cross-community change lands on the
next edit or reopen; `revision` is the invalidation key).

### Checks (exact)

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 501 scripts, 0 parse failures` |
| `bash scripts/test.sh cp51_revise` | **0** | `254 assertions, 0 failures` (was 225) |
| `bash scripts/test.sh cp21_session` | **0** | `229 assertions, 0 failures` |
| `bash scripts/test.sh cp42_site` | **0** | `171 assertions, 0 failures` |
| `bash scripts/test.sh cp31_area_edit` | **0** | `148 assertions, 0 failures` |
| `bash scripts/test.sh cp36_integration` | **0** | `103 assertions, 0 failures` |
| `bash scripts/test.sh cp41_commit` | **0** | `216 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | **1** | `867 assertions, 1 failure` — **another lane's file**: `systems/community/pipeline/dev/cp53_island_diag.gd` accesses private `LotTiler._u` in `test_no_cross_lane_private_access` |

The architecture failure is not from this change: the same suite passed at 863 assertions before
that untracked `pipeline/dev` probe appeared, and it is outside this grant (`pipeline/**`). Left for
its owner. Full suite deliberately not run (integrator owns the gate); no git mutations.

### Limits / next

- Live snapping applies only to vertex-preserving snaps (weld/sliver). A clip (real overlap) is
  reported through `site.neighbours.issues`/`ok` and stays the gate's decision.
- Pairing is published, not persisted: `EntryNode` has no `pair_id` field, and `data/community/**` is
  outside this grant. The generator path is complete; a save/load round trip of pairs needs a field
  on `EntryNode` (a `data/` CR, not filed here).
- The site cache is keyed on the session `revision`; another community committing while the planner
  sits idle is picked up on the next edit/reopen, not on a timer.
- Curved boundaries are not snapped live (their sampled ring has more points than edges); their
  metadata still reports the snap/slivers from the sampled polygon.
