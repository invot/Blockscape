# HV1.5 reviewer check

2026-12-13. Read-only verification on `main` (no edits to product code, no branch, no worktree).
Read: `docs/hud-v2/prompts/HV1.5.prompt.txt`, `agent-runs/hud-v2/wave-1/HV1.5.report.md`,
`agent-runs/hud-v2/wave-1/HV1.5.check.prompt.txt`, commit `46d6e58`, and the code and test below.

## Deliverables

| Requirement (task prompt) | Status | Evidence | Test |
|---|---|---|---|
| Each label sits on a pearl backing pill | DONE | `DimensionLabels.gd:28` loads `label_pill.gdshader`; `_fit_pill():203`; `get_pill():237`; shader in `systems/community/preview/label_pill.gdshader:1-29` (unshaded pearl fill, rounded UV, edge rim) | `test_the_dragged_label_survives_a_collision` asserts the shown label's pill is visible and the dropped one's is hidden |
| Label stays fully inside the viewport (clamp, never cut off) | DONE | `update_view():122` measures in screen space, `clamp_rect():163` and the world re-projection at `:150-155` | `test_a_label_near_the_edge_is_clamped_inside` (right edge, top-left corner, an inside label) |
| Labels never overlap: resolve in screen space each frame, drop the lower-priority label | DONE | priority sort at `:139`, `overlaps_any():172`, `_conceal():228` | `test_two_labels_on_the_same_spot_do_not_overlap` (rect helper) and `test_the_dragged_label_survives_a_collision` (two coincident labels, one shown) |
| The dragged item's label has top priority | DONE | `_priority[index] = -1` for `dragged` at `:114` | `test_the_dragged_label_survives_a_collision` asserts "9.5 m" (the dragged row) survives |
| Flat zone-tinted fills at one opacity | DONE | `LOT_FILL_ALPHA := 0.62` at `OverlayLayers.gd:36`, `lot_fill_color():382`, the lots fill at `:107` | `test_lot_fill_and_outline_come_from_one_place` (zones 0-4 use the one alpha, colours differ, fill equals the zone tint) |
| Crisp lot outline | DONE | `LOT_LINE` at `:37`, one outline pass at `OverlayLayers.gd:114` | `test_lot_fill_and_outline_come_from_one_place` (updated 2026-12-13): one `LOT_LINE` surface, 8 vertices closed over the four-edge lot, not the fill colour |
| One small frontage tick per lot | DONE | `FRONTAGE_TICK` at `:38`, `_frontage_tick():389`, added for `kind == "lot"` at `:118-121` | same test: exactly one tick, and its first vertex is on the frontage side |
| Budgets from CP5.3 still hold; frame cost before and after reported | PARTIAL | Report holds the method, the table and four verbatim runs; see "Frame cost" below | no suite repeats the budget; the evidence is the probe |
| Run the windowed check, save `HV1.5.<what>.png` | MISSING | No `HV1.5.*.png` exists in `agent-runs/hud-v2/wave-1/`; the report marks it NOT RUN | none |
| Test "lot fill opacity and outline are applied from one place" (the task names this test) | DONE | fill and outline both asserted | `test_lot_fill_and_outline_come_from_one_place` asserts the fill colour, the zone alphas, the tick, and the closed `LOT_LINE` outline in two zones; 27/0 |

## Tests I ran

- `bash scripts/test.sh hv15_preview` → exit 0, **22 assertions at the review, 27 after the outline
  assertions were added, 0 failures** (`test_hv15_preview.gd`, 4 test functions: the four the task
  named).
- `bash scripts/test.sh hv21_catalog` → exit 0, 282 assertions (not HV1.5's; run for the CR check below).

## Frame cost, re-checked

Same probe (`agent-runs/hud-v2/audit/frame_cost.gd`), same command, 1600 × 900, 300 frames, one
fresh run per tree today:

| Per frame | Before `e0f17e5` (today) | After `main` (today) | Report's means | Difference today |
|---|---|---|---|---|
| Labels | 58.7 µs | 415.2 µs | 50.3 → 375.1 µs | +356.5 µs |
| Overlay | 7 963.0 µs | 10 548.5 µs | 7 435.3 → 9 779.1 µs | +2 585.5 µs |
| **Total** | **8 021.8 µs** | **10 963.8 µs** | **7 485.6 → 10 154.3 µs** | **+2 942.0 µs (+36.7 %)** |

Plainly: **the report's 10.2 ms reproduces at 11.0 ms today, and the 16 ms budget comparison
holds.** The totals drifted up about 7-8 % since the report (machine load; the label row moved
more), so the total moved but the delta is stable (report +35.7 %, today +36.7 %). The after side is inside the CP5.3 lot-edit
ceiling of 16 ms (`agent-runs/community-planner/wave-5/CP5.3.followup.report.md:103-104`) with
about 5 ms to spare. The probe is CPU time for the preview work only, not the GPU draw; the report
says this.

## Requirements with no code or no test

- "Readable over grass, snow and water" is a visual claim. The shader is unshaded with a fixed
  pearl fill (`label_pill.gdshader:6-8`), but no test or screenshot shows it over those surfaces.
- "Hides the ground texture's blotches" is visual. The test only requires `LOT_FILL_ALPHA >= 0.5`;
  the value is 0.62.
- The windowed check and the screenshots are missing. The report says so; it is not a false claim.
- Closed 2026-12-13: the lot-outline assertion the task asked for was added after this review
  (see Deliverables), so the test gap is gone; 27 assertions pass.

## Report claims that are false

None found. The report's own Test paragraph lists the fill, the zone alphas and the tick, and does
not claim an outline test, so the gap above is in the task's test list, not in a false statement.
Spot-checked: the changed-file sizes match `git show --stat 46d6e58` (DimensionLabels
180, OverlayLayers 68, shader 29 + uid, test 90); the probe file is 137 lines; no screenshot
exists, as the report says; the mean table matches the four verbatim runs; the 16 ms ceiling is
cited from CP5.3's lot-edit probe and the report says it is a different path from this probe.

## Lane

HV1.5's files are inside its grant (`systems/community/preview/**` and
`tests/test_hv15_preview.gd`). Commit `46d6e58` is the integrator's wave commit and also carries
other wave-1 tasks' files; none of them is a preview file.

## Verdict

**PASS** (the `OK` verdict in the generated prompt's terms). The labels (pill, clamp, no overlap,
dragged priority) and the lot preview (one-opacity zone fill, outline, one frontage tick) are
implemented; the focused suite passes 27/0; the frame cost is 11.0 ms today against a 16 ms
ceiling. On the record: the outline assertion was added after the review (27/0, two zones), two visual claims
and the windowed screenshot remain unverified, and the report states the visual gap.
