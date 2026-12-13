## HV1.5 — Planner labels and lot preview: report

Written 2026-12-12 by the pack paperwork pass. The original run left no report and no `.done`.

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

`bash scripts/test.sh hv15_preview` → `22 assertions, 0 failures`, exit 0 (log:
`agent-runs/hud-v2/audit/paperwork_hv15_preview.log`). It checks two labels on one spot colliding and
a label below being free; clamping at the right edge and the top-left corner and an inside label not
moving; two coincident labels resolved to one, with the dragged one kept and its pill visible while
the dropped one's pill hides; two separate labels both showing; every zone using the one fill
opacity; zone colours staying distinct; the fill colour equal to the zone tint; and one frontage tick
per lot, starting on the frontage side.

### Verdict

`FAIL` in `HV1.5.done`, for one reason: the prompt asked for the frame cost before and after, and no
number was ever measured or recorded. The labels and lot preview are implemented and tested; the
verdict reflects the missing deliverable, not the code.

### Not done, or only partly done

- **The frame-cost before/after numbers the prompt asked for were never measured or recorded.** No
  report and no log holds them. The "before" tree no longer exists on `main`, so the pair cannot be
  produced without checking out the parent commit.
- No screenshot and no windowed record of a dragged edge near the screen edge.
- The suite does not repeat CP5.3's performance budgets.

### Reviewer check

The `mkcheck.sh` step 4 reviewer check was never run for this task. `bash agent-runs/hud-v2/mkcheck.sh 1 HV1.5` exited 0 and wrote `agent-runs/hud-v2/wave-1/HV1.5.check.prompt.txt`; no reviewer has answered it, so there is no `HV1.5.check.md` or `HV1.5.check.done`.

### Visual check

NOT RUN. No `HV1.5.*.png` exists in `agent-runs/hud-v2/wave-1/`.

### Contract requests and known gaps

- Contract requests: none.
- Known gaps: the prompt's frame-cost report is missing; the windowed label pass is missing.
