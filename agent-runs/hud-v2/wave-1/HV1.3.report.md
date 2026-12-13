## HV1.3 — Sliver lots and grouped advisories: report

Written 2026-12-12 by the pack paperwork pass. The original run left no report and no `.done`.

### What the task asked for

- Sliver lots: after tiling and every re-flow, a lot that is neither manual nor pinned and is under
  its zone's minimum area or width merges into its frontage neighbour (smaller first, never across a
  gap, alley or street), repeated until stable, deterministic, still gap-free.
- Issues gain `group`, `group_label` and `focus`; no `reason` contains an internal id
  (`block_…`, `lot_…`).
- Housekeeping notes such as "Pruned a branch under 45°" appear once per evaluation with a count, as
  `info`, never blocking or advisory.
- `commit_confirm.advisory_groups` (sorted by count) and the flat `advisories` key kept.
- Goldens rebaselined only for lot-count changes, with old and new counts listed.

### What is on main

Commit `46d6e58`:

- `systems/community/generation/LotTiler.gd` (+155): `_sliver_station()`, the merge pass and the
  pinned/manual skip.
- `systems/community/commit/ValidationGates.gd` (+118): issue `group` / `group_label` / `focus`,
  `advisory_groups()`, the group labels.
- `systems/community/generation/StreetGraph.gd` (+26): the pruned-branch note once, with a count and
  `info` severity.
- `tests/test_cp53_perf.gd`: the three golden signatures and their lot counts.
- Test: `tests/test_hv13_commit_quality.gd` (124 lines).

Golden changes in that commit (all three moved; this is the record the prompt asked for):

| Fixture | Lots before | Lots after | Blocks |
|---|---|---|---|
| `grid_150` | 48 | 36 | 3 (unchanged) |
| `mixed_400` | 535 | 438 | 27 (unchanged) |
| `courts` | 30 | 18 | 4 (unchanged) |

The comment in `test_cp53_perf.gd` also records that `mixed_400`'s signature was already stale before
HV1.3 (`959863…` in the tree, `959278…` in the pinned constant).

### Test

`bash scripts/test.sh hv13_commit_quality` → `848 assertions, 0 failures`, exit 0. **84 assertions**
at the task's own run (`agent-runs/hud-v2/wave-1/wave1.test.log`); the suite was later changed by
Wave 3 (HV3.1) and by the 2026-12-13 reviewer, so the current count is 848.

At the task's commit the id check ran on the presets `courts` and `grid`. `grid` is not a library
preset id, so that half built no plan and checked nothing; Wave 3 changed it to `alley_grid` and
added the empty-snapshot guard (`19b02ea`). The suite checks the station choice (merge into the
smaller neighbour), a pinned sliver kept with one advisory, the generated plans for ids in reasons,
group/label/focus presence, the pruned note once as info, the grouping and sorting, and the
same-seed determinism. The reviewer added the 1/5/34 m² block fixture, a manual-lot case, and the
CP55 repro fixtures (four cases + scenario 2) through the same id and grouping rules.

Limits worth stating: the code's end-to-end sliver bound is **at most two** leftover slivers
(`left <= 2`), not the prompt's stricter "makes none". The new 60 m × 4.8 m fixture makes lots of
1.00, 5.00 and 34.0 m² before the merge; all three merge away, and one 22.8 m² wedge stays because
dropping its station would leave untyped land — within the bound. The new test asserts the named
sizes are gone and the count stays at or under two.

### Not done, or only partly done

- No screenshot of the grouped Review and no windowed record. The prompt asked for the CP41 probe plan
  with grouped advisories and no internal ids in a window.
- The strict "no sliver survives" acceptance is not asserted end to end (see above); the bound is
  `left <= 2` and the reviewer's fixture proves the three named sizes merge away.
- Implemented but not tested: the merge skips manual lots as well as pinned ones
  (`systems/community/generation/LotTiler.gd:439-463`, `_is_manual`); the suite covers pinned lots
  only.

### Reviewer check

`agent-runs/hud-v2/wave-1/HV1.3.check.md` (2026-12-13) first returned FAIL for the missing
fixture and CP55 matrix and for the two wrong claims above. The tests are now added and this report
is corrected; the check is updated to PASS.

### Visual check

NOT RUN. No `HV1.3.*.png` exists in `agent-runs/hud-v2/wave-1/`.

### Contract requests and known gaps

- Contract requests: none.
- Known gaps: the windowed Review pass is missing; up to two slivers may survive a generated plan.
