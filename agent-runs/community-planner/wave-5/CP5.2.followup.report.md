# CP5.2 follow-up — the gesture itself is magnetic

Lane: P (feel). No git mutations. Writes: `systems/community/preview/**`,
`systems/community/editing/**`, `tests/test_cp52_feel.gd`, and the view wiring in
`systems/community/CommunityRoot.gd` granted by the integrator after the CP5.1 review marker
(`wave-5/CP5.1.review-fix.done`, present). `CommunityPlannerSession.gd` was **not** touched.

This closes items 1 and 2 of the CP5.2 report's "Remaining work": the gap was that
`AlignmentGuides.build()` / `PlanOverlay.snap_point()` existed but every module still dragged the
raw pointer, and nothing called `nudge()`.

## 1. Files

| File | Change |
|---|---|
| `systems/community/editing/PlanEditModule.gd` | New gesture-scoped magnetic helper. `snapped_drag_point(point, shift) -> {point, snapped, guides, suspend}` caches `AlignmentGuides.context(preview_result)` **once per result revision** and reuses it for the whole gesture, so a drag is arithmetic, not a plan scan. `snap_enabled()` opt-out, `reset_snap_reference()` on activate/deactivate. A ctx without `get_preview_result()` (test stubs) gets the raw point back, so snapping never invents geometry. |
| `systems/community/editing/LotEditModule.gd` | `_drag_divider()` snaps the pointer before `LotBrush.nearest_s` and `LotReflow.move_divider`. Shift tracked from press/motion/release events. `get_hover()` now publishes `refused`, `reason` and `suspend` so the overlay can nudge and drop guides. |
| `systems/community/editing/StreetEditModule.gd` | `move_to()` and the moved-`release_at()` path snap the aim point (press still picks with the raw point, so pressing never misses the item under the cursor). Shift tracked from motion/press/release. `get_hover()` publishes `refused`, `reason`, `suspend`. |
| `systems/community/preview/PlanOverlay.gd` | `_track_refusal(hover)`: one nudge per refused gesture, keyed on `key\|handle\|reason`, so repeated motion inside a refusal does not shake every frame; `refused` as well as a `refuse` cursor hint both trigger it. Cleared on `clear()`. |
| `systems/community/CommunityRoot.gd` | View wiring only: `_process` → `_sync_overlay_hover()` forwards `session.get_hover()` to `set_drag({"hover": hover})` when its signature (key/kind/handle/position/suspend/refused/hint/widths/angle/guides) changes. Needed because a drag does not emit `planner_state_changed` per motion. Reset when the overlay is refreshed or hidden. |
| `systems/community/preview/dev/cp52_pointer_probe.gd` / `_body.gd` (+`.uid`) | New windowed probe: real `Main`, real session, real modules, real overlay, pointer events only. |
| `tests/test_cp52_feel.gd` | +14 assertions: module magnet (raw / snapped / Shift), one-nudge-per-refusal (reason change, cursor-hint-only), reduced-motion `ProjectSettings` source. Now 96 assertions. |

## 2. Commands and real results

| Command | Result |
|---|---|
| `bash scripts/check.sh <each edited file>` | **exit 0**, 0 parse failures |
| `bash scripts/test.sh cp52_feel` | **exit 0** — `tests: 96 assertions, 0 failures` |
| `bash scripts/test.sh cp36_integration` | **exit 0** — 103 assertions, 0 failures |
| `bash scripts/test.sh cp32_street_edit` | **exit 0** — 212 assertions, 0 failures |
| `bash scripts/test.sh cp22_preview` | **exit 0** — 151 assertions, 0 failures |
| `bash scripts/test.sh architecture` | **exit 0** — 863 assertions, 0 failures |
| `bash scripts/test.sh cp33_lot_edit` | **exit 1** — 168 assertions, **1 failure**, `test_fifty_seeded_random_edits_keep_coverage` (`got 3, want 0`). Pure `LotReflow` coverage fuzz over 50 seeded edits; no module pointer path is involved. Same failure count as before this change and inside the generation lane, which is being edited concurrently. Not mine, not in this grant. |
| windowed probe | **PROBE PASS**, 5 shots |

Full `scripts/test.sh` was deliberately **not** re-run (wave-5 shares the checkout and the
integrator owns the full-suite gate; CP5.5's fuzz suite is ~10 minutes).

## 3. Real pointer workflow (windowed, `Main` → `P` → preset plan → pointer only)

Probe: `"$(bash scripts/godot.sh)" --path . -s res://systems/community/preview/dev/cp52_pointer_probe.gd`

| Step | Number |
|---|---|
| starting plan | `garden_suburb` preset applied through the session; 100 lots, **51** lot lines found by hovering with motion events |
| lot line hover | overlay draws the guide — **268** guide vertices, width labels `["20.1 m", "24.5 m"]` |
| Shift on the same hover | hover reports `suspend=true`, overlay guide vertices **268 → 0**; release → **268** (`CP5.2f.shift.png`) |
| live drag (press, 1 m motion) | guide **258** vertices, labels `["20.0 m", "24.5 m"]` (`CP5.2f.drag.png`) |
| Shift inside the drag, then release | guides 0, restored to **258** |
| release | undo depth **0 → 1** — exactly one history entry per gesture |
| refusal | a 45 m drag is refused (`unknown_lot_line`), hover `refused=true`, overlay `is_nudging()` **true** (`CP5.2f.nudge.png`) |
| street step | a pointer-drawn street commits a history entry; its Shift motion reaches the module (`suspend=true`) |
| reduced motion | `set_reduced_motion(true)` → `is_reducing_motion()`, `PlanMotion.is_animating()` false |

Staging note: the first probe version drew the district boundary by hand, and the resulting
polygon **crossed itself** (the HUD's validator said "The area crosses itself"), so every re-flow
was refused with `coverage` and no drag could commit. The probe now applies an installed preset
instead; the hand-drawn path is still the fallback when no preset exists.

## 4. Honest limitations

1. **Street node drags draw no overlay geometry.** The street module's hover publishes `angle_deg`
   and `clamped`, not plan-space guide segments, and `AlignmentGuides` drops a guide whose
   `target_key` is the dragged item's own key — a node on a street edge is exactly that case. The
   street drag therefore proves wiring (Shift reaches the module, the press keeps the hover) but
   `get_guide_vertex_count()` stays 0. The visual guide evidence is the lot line drag, whose labels
   and alignment guide are both drawn.
2. **Magnetism's visible effect on a lot line is the station quantisation.** `LotBrush.nearest_s`
   already quantised the divider; the snap now feeds it a point 1.5 m-consistent with the plan's
   lines. The label widths are the observable (`24.5 m` stays pinned while the pointer moves within
   reach). The pure kernel behaviour is asserted in `test_cp52_feel` (0.9 m approach → lands on the
   line; Shift → raw point, no guides).
3. `cp33_lot_edit`'s coverage fuzz fails (3/50) in this shared tree for `LotReflow`, which is
   outside this grant and is being edited by another wave-5 lane. I did not weaken or skip it.
4. Cursor hints are still published, not applied (lane I/H).

## 5. Contract requests

**None.** No frozen signature changed: `snapped_drag_point()` is new on the base module,
`get_hover()` gained optional keys (`refused`, `reason`, `suspend`) that existing readers ignore,
and the only `CommunityRoot` additions are `_process`-driven view wiring.
