# CP3.2 review-fix — straightening a curved street, no-op and failed releases: report

- **Outcome:** PASS on the targeted gates. The bug is fixed and both behaviours are tested.
- **Checkout:** `D:/projects/Blockscape`, branch `main`, shared with the other Wave 3 tasks.
  No git operation of any kind. `PlanEvaluator.gd` was left exactly as my previous follow-up patch
  left it; only my own module and test file changed.

## The bug

`release_at()` in the `CURVE` branch committed only when `absf(new_bulge) > 0.01`. A street that
already had a bulge could therefore never be straightened: the drag previewed `bulge = 0` (the
preview path had no such guard) but the release skipped `apply_edit()`, returning `false` while the
session's gesture stayed open (`preview_edit` had opened it). Consequences: the straightening was
lost, `session.undo()` kept refusing, and the next edit's history entry was absorbed into the stale
gesture.

## The fix (`systems/community/editing/StreetEditModule.gd`)

- `const BULGE_EPSILON := 0.001`.
- `var _action_origin_bulge` captures the edge's bulge **at press time** (from the graph before the
  gesture), so the release compares the new bulge against the original, not against zero. A change
  *to* zero is now a commit: `absf(bulge - _action_origin_bulge) > BULGE_EPSILON`.
- Reading the origin at press time matters because the live preview now feeds back through
  `PlanEvaluator` (`effective_overrides`), so `graph()` during a gesture can already show the
  previewed bulge; comparing with it would always see "unchanged".
- New `_cancel_preview()` calls `ctx.cancel_gesture()`. `release_at()` calls it whenever a real
  gesture committed nothing — a no-op curve, a node dragged away and back, an empty or refused
  draw, or a failed `apply_edit()`. `cancel()` uses the same helper. The session gesture is
  therefore never left open, so undo/redo stay available and the next gesture starts clean.
- `set_edge_curve` with `bulge = 0` already flattens the edge in `StreetOverrides._set_curve()`
  (`is_curve = false`, two-point centreline), so no pipeline change was needed.

No frozen signature, option, hover key or record shape changed.

## Tests added (`tests/test_cp32_street_edit.gd`, 4 tests, 40 assertions; 212 total)

1. `test_curving_then_straightening_commits_both_edits` — curve a straight edge, grab its new apex
   handle, drag back to the chord: the preview shows `bulge 0`, the release stores a second
   `set_edge_curve` record at zero, and the applied edge is straight with a two-point centreline.
2. `test_straightening_a_curved_street_closes_the_gesture` — real session: curve a generated edge,
   drag its mid handle to the chord midpoint; the pipeline's live result already shows
   `is_curve == false`, the release commits the zero bulge, `is_gesture_open()` is false,
   `undo_depth() == 2`, and `undo()` restores the curve.
3. `test_a_no_op_curve_release_cancels_the_preview` — drag away and back on a straight edge: no
   record, `release_at()` returns false, one `cancel_gesture()`; repeated through the real session,
   where the gesture closes and the override list stays empty.
4. `test_a_failed_release_cancels_the_preview` — a refusing ctx: the release reports failure,
   records nothing, and cancels the gesture.

## Commands run (real exit codes)

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh res://systems/community/editing/StreetEditModule.gd` | 0 | `0 parse failures` |
| `bash scripts/check.sh` | 0 | `check: 450 scripts, 0 parse failures` |
| `bash scripts/test.sh cp32_street_edit` | 0 | `212 assertions, 0 failures` |
| `bash scripts/test.sh cp22_preview` | 0 | `151 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | 0 | `787 assertions, 0 failures` |
| `bash scripts/test.sh cp` | 1 | `5495 assertions, 5 failures` — none in a CP3.2 file |

### The 5 red assertions are other tasks' files

1. `test_cp01_baseline :: test_p_is_not_bound_to_anything_else` —
   `res://ui/community/dev/cp35_probe_body.gd` (CP3.5) reads `KEY_P`.
2. `test_cp21_session :: test_inactive_session_consumes_no_pointer_events` (×2) — CP3.1's
   `AreaEditModule.gd` registers for the `area` step before the test's own fake; the test never
   calls `clear_modules()`. Unchanged from my previous report.
3. `test_cp33_lot_edit` (×2, new since the last run) — CP3.3's lot placement/reflow expectations,
   in flight.

All `test_cp2*`, `test_cp31`, `test_cp32`, `test_cp34`, `test_cp35` suites are 0 failures.

## Notes for the integrator

- The preview of a straightening now matches the commit because both come from the same
  `_bulge_for()` maths; no preview/commit divergence is left in the curve path.
- A drag that ends where it started (node or curve) no longer leaves an open gesture, which also
  removes a class of "undo did nothing" reports.
- Windowed check still NOT RUN (no probe in the grant); the visual step is unchanged from
  `CP3.2.report.md` and now includes straightening a curved street back to zero.
- Remaining follow-ups are unchanged: context/selection routing for serial integration, and
  dirty-block reuse so the live preview runs at interactive rate (one pass still measures
  ~141–144 ms for 122 lots in this run).
