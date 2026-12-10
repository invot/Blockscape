# BC1.1 — Exterior footprint compiler: fix report

- **Prompt:** `agent-runs/building-creator/wave-1/BC1.1.fix.prompt.txt`
- **Review:** `agent-runs/building-creator/wave-1/BC1.1.check.md`
- **Date:** 2026-12-09
- **Routing:** Tier 1 local. No frontier call was made.
- **Write grant used:** `systems/building_editor/ExteriorShapeKernel.gd`,
  `tests/test_bc11_shape.gd`, this report, `BC1.1.fix.done`. `BC1.1.report.md` was corrected because
  the fix prompt names it. No other file was edited; no git command that changes files was run.

Every finding below was checked in the code before it was changed. The review's own probe output is
the "before" evidence: the new assertions check the opposite of the values it measured.

## 1. Items

| # | Review finding | Verdict | Fix | Regression test |
|---|---|---|---|---|
| 1 | §6.1 / §10.1 — 1 cm face sample lands in a neighbouring block, so a block or free wall is swallowed | **FIXED** | `ExteriorShapeKernel.gd:797-857` (`_cycle_sample`, `_sample_reaches`), `:653-671` (only a bounded, validated face can be solid), `:697-705` (`_inside_block_interior` span test), `:1276-1288` | `test_a_ten_millimetre_block_gap_keeps_two_components` (`tests/test_bc11_shape.gd:532`), `test_a_wall_nine_millimetres_from_a_block_is_open_not_buried` (`:549`) |
| 2 | §6.2 / §10.2 — the "1 mm weld" is a 1 mm quantization grid | **FIXED** | `ExteriorShapeKernel.gd:455-480` (weld before spans), `:542-590` (`_weld_nodes`, `_weld_cell`, `_lexicographic_less`); `_node_index` is removed | `test_a_sub_millimetre_wall_gap_welds_closed` (`:569`, 0.6 mm and 0.4 mm), `test_a_sub_millimetre_block_gap_welds_into_one_shell` (`:584`) |
| 3 | §6.3 / §10.3 — `issues` order depends on input order | **FIXED** | `ExteriorShapeKernel.gd:1322-1330` (`_sort_issues`), called at `:253` and `:1333` | `test_reversed_invalid_sources_keep_the_same_issues` (`:624`) |
| 4 | §6.4 / §10.4 — `source_summary` omits half walls and fences | **FIXED** | `ExteriorShapeKernel.gd:1054-1077` (decorations seeded), `:1099-1108` (`decoration` key) | `test_source_summary_includes_decorations` (`:610`) |
| 5 | §6.5 / §10.4 — duplicate `open_wall` issues for one split wall | **FIXED** | `ExteriorShapeKernel.gd:1113-1145` (one issue per source id) | `test_one_open_wall_issue_per_source_after_a_crossing` (`:595`) |
| 6 | §6.6 / §10.5 — the determinism test is not a whole-result comparison | **FIXED** | `tests/test_bc11_shape.gd:78-140` (`_result_signature` covers every result key); the two callers now use it (`:487-489`, `:511`) | `test_reordered_inputs_keep_the_canonical_result` (`:467`) now compares the whole result |
| 7 | §10.5 — false or stale report claims | **FIXED** | `BC1.1.report.md` §1 counts, §2 determinism sentence, §2 weld wording, API constants, `source_summary` row, §4 signature wording, §5 counts, §9 gap 5, new §10 | — |
| 8 | §10.6 — re-run the gates | **FIXED** | see §3 | — |
| 9 | Audit note — a wall 1.2 mm from a block (just above the weld) is untested | **FIXED** | the 0.5 mm sampling floor plus the weld keeps it open; assertion added | `test_a_wall_nine_millimetres_from_a_block_is_open_not_buried` (`tests/test_bc11_shape.gd:549`, 1.2 mm case at `:567`) |

There was no finding that proved wrong, so there is no "NOT A BUG" item and no "NOT FIXED" item.

## 2. What changed, and the before/after evidence

### 2.1 Face sampling (blocking)

Root cause confirmed: `_cycle_sample` always moved the midpoint of the longest half-edge by
`SAMPLE_OFFSET = 0.01` and never checked that the point stayed inside the face. `_classify_faces`
then used that point in `_point_in_any_block` for every cycle, including the unbounded face and the
zero-area back-and-forth face of a free wall.

Fix:

1. Only a **bounded** face (`cycle_area > 0`) with a validated sample can be solid. The unbounded
   face and a zero-area face stay air unless the hole-ownership pass gives them a containing face's
   verdict (that pass is what keeps a wall drawn inside a block buried and a block inside a block a
   no-op).
2. `_cycle_sample` tries half-edges longest first and steps 10, 5, 2.5 and 0.5 mm to the face side.
   A step is accepted only when `_sample_reaches` finds no other span on the straight move. A 1 cm
   step through a 9 mm gap is rejected and the 5 mm step is used.
3. A span with no block source whose midpoint is inside a block interior (more than 1 mm from every
   side) is buried on both sides. That is a containment test, not a sample, so a wall 9 mm outside
   a block is not swallowed.

Before (review §6.1 probe) and after (new tests):

| Input | Before | After |
|---|---|---|
| two 10×4 blocks, gap 0.010 | `area=40.0`, `components=1`, `is_closed=true`, `issues=[]` | 2 components, `area=80.0`, `is_closed=true` |
| two 10×4 blocks, gap 0.009 | `area=40.0`, one component | 2 components, `area=80.0` |
| 4 m wall 9 mm from a 4×4 block | `buried_length=4.0`, `open=0`, `closed=true` | 1 open span, `buried_length=0.0`, `open_length=4.0`, `closed=false` |
| 4 m wall 11 mm from a block (control) | open | open |
| 4 m wall 1.2 mm from a block (just above the weld) | not covered | 1 open span, not buried |

### 2.2 Weld

Root cause confirmed: `_node_index` keyed nodes with `roundi(point / 0.001)`; 0.6 mm and 0.4 mm
apart points could land in different cells or snap the wrong way.

Fix: all piece endpoints are collected first, then welded with a true 1 mm neighbour search over a
3 × 3 cell window. Each cluster snaps to its lexicographically smallest point, so a 0.6 mm gap
closes with no coordinate drift and the node position cannot depend on insertion order.
`_split_points` and `_attribute` still use the same `WELD_TOLERANCE`.

| Input | Before (review §6.2) | After |
|---|---|---|
| 4-wall 4×4 ring, east wall at 4.0006 | `closed=false`, loops 0, `open_wall` ×2, `no_envelope` | closed, `area=16.0`, no open span |
| same ring at 4.0004 | closed with `area=16.0016` | closed, `area=16.0` |
| two 4×4 blocks 0.6 mm apart | not welded (masked by the old sample bug) | one component, closed, `area≈32.0` |

### 2.3 Issues, summary and dedupe

- `_sort_issues` sorts by `code`, then `target_id`, then `reason`, and runs on both return paths
  (`compile` and `_empty_result`). Two compiles of the same invalid sources now return the same
  array in any input order.
- `source_summary` seeds half walls and fences with `kind`, `open_length = length`,
  `on_envelope = false` and `decoration = true`. Blocks and walls get `decoration = false`, so every
  entry has the same keys.
- `_open_spans` reports one `open_wall` issue per wall id while `open_spans` still lists every free
  piece. Two crossing walls: 4 spans, 2 issues.

### 2.4 Test signature

`_drawing_signature` became `_result_signature`. It now covers `compiled`, `has_envelope`,
`is_closed`, `area`, `bounds`, `orphan_courtyards`, loops, components, spans, `source_summary`,
`open_spans`, decorations and issues, so the reorder and repeated-call tests pin the whole result.
The new reversed-invalid-source test pins the issue order directly.

## 3. Gates (real output, 2026-12-09, after the fixes)

```text
$ bash scripts/check.sh
check: 257 scripts, 0 parse failures
check.sh: OK (project parse)
exit 0

$ bash scripts/test.sh bc11_shape
test_bc11_shape.gd              244 assertions, 0 failures
tests: 244 assertions, 0 failures
test.sh: OK
exit 0

$ bash scripts/test.sh
test_bc11_shape.gd              244 assertions, 0 failures
tests: 29561 assertions, 0 failures
test.sh: OK
exit 0

$ bash scripts/test.sh architecture
test_architecture.gd            478 assertions, 0 failures
tests: 478 assertions, 0 failures
test.sh: OK
exit 0
```

The full suite was red on one intermediate run while BC1.3's fix agent was editing
`tests/test_bc13_camera.gd` and `tests/test_bc12_draft.gd` (29,550 assertions, 1 failure:
`test_bc13_camera.gd :: test_an_auto_detected_modal_ends_a_live_stroke`, `Out of bounds get
index '3'` at `tests/test_bc13_camera.gd:710`). No BC1.1 file is used by that suite. The retry on
the settled tree is the green run above (BC1.3 now reports 268 assertions, BC1.2 358). The stderr
`WARNING:`/`ERROR:` lines are the expected negative-path output of other suites (SaveService,
BuildingBlueprint JSON parsing, ServiceLocator replacement, and so on); the runner exited 0.

The new assertions would have failed before the fix: the review's probe measured the exact old
values in §6.1, §6.2, §6.3, §6.4 and §6.5 of `BC1.1.check.md`, and the assertions check the
opposite of each.

## 4. Files

| Action | Path |
|---|---|
| edited | `systems/building_editor/ExteriorShapeKernel.gd` (1,201 → 1,351 lines) |
| edited | `tests/test_bc11_shape.gd` (530 → 684 lines, 22 → 29 test methods, 205 → 244 assertions) |
| edited | `agent-runs/building-creator/wave-1/BC1.1.report.md` (corrections) |
| created | `agent-runs/building-creator/wave-1/BC1.1.fix.report.md` |
| created | `agent-runs/building-creator/wave-1/BC1.1.fix.done` |

No file outside the fix grant was edited. The user's uncommitted HUD work and the other BC1.x lanes
were not touched.

## 5. Contract requests

**None.** No frozen signature, autoload, `data/` type or `project.godot` key was changed. The
kernel is still a pure `RefCounted` with static functions, and `docs/CONTRACT-REQUESTS.md` was not
edited.

## 6. Remaining work

- The integrator's windowed Studio smoke is still the wave-gate check (`BC1.1.report.md` §6). BC1.1
  has no scene or HUD; it was not run here.
- A bounded pocket thinner than 0.5 mm is kept as air. That is conservative and documented in
  `BC1.1.report.md` §9.5.
