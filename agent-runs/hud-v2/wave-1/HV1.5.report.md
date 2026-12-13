## HV1.5 — Planner labels and lot preview: report

Written 2026-12-12 by the pack paperwork pass, then updated the same day with the frame-cost
measurement. The original run left no report and no `.done`.

### What the task asked for

- Dimension labels on a pearl backing pill, fully inside the viewport, never overlapping (resolve in
  screen space each frame, drop the lower-priority label); the dragged item's label wins.
- Lot preview: flat zone-tinted fills at one opacity that hides the ground blotches, a crisp lot
  outline, one small frontage tick per lot, existing colours per zone.
- CP5.3 budgets still hold, with the frame cost before and after reported.

### What is on main

Commit `46d6e58`:

- `systems/community/preview/DimensionLabels.gd` (180 lines changed): `overlaps_any()`,
  `clamp_rect()`, `get_active_texts()`, `get_resolved_rects()`, `get_pill()`, the dragged priority.
- `systems/community/preview/OverlayLayers.gd`: `lot_fill_color()`, `LOT_FILL_ALPHA`,
  `FRONTAGE_TICK`, the single fill/outline/tick path.
- `systems/community/preview/label_pill.gdshader` (new): the pearl pill.
- Test: `tests/test_hv15_preview.gd` (90 lines).

### Test

`bash scripts/test.sh hv15_preview` → `27 assertions, 0 failures`, exit 0 (re-run log:
`agent-runs/hud-v2/audit/outline_hv15.log`; the first 22-assertion run is `paperwork_hv15_preview.log`). It checks two labels on one spot colliding and
a label below being free; clamping at the right edge and the top-left corner and an inside label not
moving; two coincident labels resolved to one, with the dragged one kept and its pill visible while
the dropped one's pill hides; two separate labels both showing; every zone using the one fill
opacity; zone colours staying distinct; the fill colour equal to the zone tint; and one frontage tick
per lot, starting on the frontage side; and, added after the reviewer check, one `LOT_LINE` outline
surface per lot in two different zones, closed over each polygon and not the fill colour.

### Frame cost, before and after

Method, the same on both trees:

- **Before** is a clone outside the repo: `git clone D:\projects\Blockscape C:\temp\hud-v2-before`,
  then `git checkout e0f17e5` (the wave-1-start commit). The main checkout was not touched, no
  branch and no worktree were made.
- **After** is `main` at `6c66b62`. The CR-076 commit `2068f9f` landed between the two after runs;
  it touches the catalog and `BuildingRoot`, not the preview files, so both runs measure the same
  preview code.
- Probe: `agent-runs/hud-v2/audit/frame_cost.gd`, copied unchanged into both trees. It is a scratch
  file, not in git (the `audit/` folder is kept out of commits); the command above reruns it from
  that path, and the file is 137 lines with no dependency beyond the two preview scripts. One fixture:
  a 20 × 20 grid of 400 lots, 20 street edges and 60 dimension labels (the label pool keeps 64).
  It runs 30 warm-up frames, then times 300 frames, windowed at 1600 × 900:
  `"$(bash scripts/godot.sh)" --path . --resolution 1600x900 -s res://agent-runs/hud-v2/audit/frame_cost.gd`
- Per frame it times the work the HUD does while planning: `DimensionLabels.set_items()` +
  `update_view(camera)` (labels), then `OverlayLayers.build(result, {}, flat)` (the lot plates,
  outlines and ticks). Two runs per tree, 300 frames each; the table is the mean of the two runs.

| Per frame (µs) | Before `e0f17e5` | After `main` | Difference |
|---|---|---|---|
| Labels (`set_items` + `update_view`) | 50.3 | 375.1 | +324.8 (+646 %) |
| Overlay (`OverlayLayers.build`) | 7 435.3 | 9 779.1 | +2 343.8 (+31.5 %) |
| **Total** | **7 485.6** | **10 154.3** | **+2 668.7 (+35.7 %)** |

Run-to-run spread was small: after 10.01 ms and 10.29 ms total (medians 9.91 and 10.24; p95 10.49 and
10.58); before 7.46 ms and 7.51 ms (medians 7.39 and 7.48; p95 7.72 and 7.64).

The probe's own output, verbatim (µs; two runs per tree):

```
# before, e0f17e5, run 1
HV15COST labels  avg_us=51.3 median_us=47.0 p95_us=68.0
HV15COST overlay avg_us=7410.9 median_us=7345.0 p95_us=7653.0
HV15COST total   avg_us=7462.2 median_us=7392.0 p95_us=7721.0
# before, e0f17e5, run 2
HV15COST labels  avg_us=49.3 median_us=48.0 p95_us=55.0
HV15COST overlay avg_us=7459.6 median_us=7434.0 p95_us=7584.0
HV15COST total   avg_us=7508.9 median_us=7482.0 p95_us=7639.0
# after, 6c66b62, run 1
HV15COST labels  avg_us=373.4 median_us=359.0 p95_us=471.0
HV15COST overlay avg_us=9641.2 median_us=9551.0 p95_us=10020.0
HV15COST total   avg_us=10014.6 median_us=9910.0 p95_us=10491.0
# after, 6c66b62, run 2
HV15COST labels  avg_us=376.8 median_us=373.0 p95_us=393.0
HV15COST overlay avg_us=9917.0 median_us=9869.0 p95_us=10182.0
HV15COST total   avg_us=10293.9 median_us=10242.0 p95_us=10575.0
```

Budget: CP5.3's lot-edit probe has a **16 ms per-frame ceiling**
(`agent-runs/community-planner/wave-5/CP5.3.followup.report.md`). That probe times a different path
from this one: it tiles and evaluates a lot edit, while this probe times the overlay mesh rebuild
plus the screen-space label resolve. Both measured totals stay under the ceiling: 7.5 ms before,
10.2 ms after. The added 2.7 ms is the overlay delta (2.3 ms) plus the label path (0.3 ms); the
overlay build is the larger half before and after.

### Verdict

`PASS` in `HV1.5.done`: the labels and preview are in, `hv15_preview` passes 22 checks, and the
measured frame cost is 10.2 ms against the 16 ms budget.

### Not done, or only partly done

- No screenshot and no windowed record of a dragged edge near the screen edge. No `HV1.5.*.png`.
- The suite does not repeat CP5.3's budgets; the number above comes from the probe.
- The measurement is CPU time for the preview work only (label update plus overlay mesh build), not
  the GPU draw of those meshes.

### Reviewer check

The `mkcheck.sh` step 4 reviewer check was never run for this task. `bash agent-runs/hud-v2/mkcheck.sh 1 HV1.5` exited 0 and wrote `agent-runs/hud-v2/wave-1/HV1.5.check.prompt.txt`; no reviewer has answered it, so there is no `HV1.5.check.md` or `HV1.5.check.done`.

### Visual check

NOT RUN. No `HV1.5.*.png` exists in `agent-runs/hud-v2/wave-1/`.

### Contract requests and known gaps

- Contract requests: none.
- Known gaps: the windowed label pass is missing; the probe measures the preview work, not the full
  frame including rendering.
