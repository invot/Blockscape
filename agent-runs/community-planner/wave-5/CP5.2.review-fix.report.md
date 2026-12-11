# CP5.2 review-fix — stale guide lines and a preference that reached only the first frame

Lane: P (feel), review-fix scope. No git mutations. Writes: `systems/community/CommunityRoot.gd`
(view wiring only — the grant that followed the CP5.1 marker), `systems/community/preview/PlanOverlay.gd`,
`systems/community/preview/PlanMotion.gd`, `tests/test_cp52_feel.gd`, and this report. No
`CommunityPlannerSession.gd` edit; full suite not re-run.

## 1. The two review findings

**1. Stale guides.** `CommunityRoot._sync_overlay_hover()` built a string signature in which the
guide rows were collapsed to their **count** whenever there were more than four:

```gdscript
str(guides) if guides is Array and (guides as Array).size() <= 4 else str((guides as Array).size())
```

A drag whose hover keeps five or more guide rows while their endpoints move (a lot line's two
width labels plus alignment segments is exactly that case) therefore produced an unchanged
signature: the overlay was never re-fed and kept drawing the previous geometry. The same code also
formatted ~12 values into a fresh `String` on every frame of every drag.

**2. Reduced motion only at construction.** `PlanMotion._init()` read the preference once and
kept it; `PlanOverlay.set_reduced_motion()` existed but nothing re-read the preference. Toggling
the accessibility setting while the planner was open left the live overlay animating.

## 2. Fix

| File | Change |
|---|---|
| `CommunityRoot.gd` | `_hover_signature: String` → `_hover_fingerprint: int` (`-1` sentinel; fingerprints are masked to 32 bits). New `static hover_fingerprint(hover) -> int`: an FNV-1a digest over kind/key/handle/hint hashes, the `suspend`/`refused` flags, the lot widths and angle, the drag point, and **every guide row's geometry** — bound to 8 rows and at most 4 sampled points per `PackedVector2Array` (first, last, middle, quarter) plus the point count. Hashing is integer arithmetic: nothing is allocated per frame. New `sync_hover_once(hover) -> bool` forwards only when the digest changes and is directly testable. `_sync_overlay_hover()` is now guard + one call; the fingerprint resets when the overlay is refreshed or hidden. |
| `PlanMotion.gd` | `_preference` records the last preference read; `sync_preference() -> bool` re-reads it and adopts a change. An explicit `set_reduced_motion()` holds until the preference itself changes, so a probe or HUD toggle is not undone on the next frame. |
| `PlanOverlay.gd` | `_refresh_reduced_motion()` calls `sync_preference()` from `tick()`, `set_result()` and `set_drag()` — the setting reaches the live overlay on the next frame. New `get_guide_build_count()` counts `_refresh_guides()` so "an idle pointer rebuilds nothing" is measurable. |

## 3. Commands and real results

| Command | Result |
|---|---|
| `bash scripts/check.sh <each edited file>` | **exit 0**, 0 parse failures |
| `bash scripts/test.sh cp52_feel` | **exit 0** — `tests: 110 assertions, 0 failures` (was 96; +14 for the review-fix) |
| `bash scripts/test.sh cp36_integration` | **exit 0** — 103 assertions, 0 failures |
| `bash scripts/test.sh cp22_preview` | **exit 0** — 151 assertions, 0 failures |
| `bash scripts/test.sh architecture` | **exit 0** — 863 assertions, 0 failures |
| windowed probe `cp52_pointer_probe.gd` | **PROBE PASS**, 6 shots, undo depth 8; the earlier lot-line numbers are unchanged (268 guide vertices on hover, 258 mid-drag, 0 under Shift, labels `["20.1 m","24.5 m"]` → `["20.0 m","24.5 m"]`) |

`cp33_lot_edit` was not re-run for this fix: `CommunityRoot`/`PlanOverlay`/`PlanMotion` are not in
its path, and its one known failure is the generation lane's `LotReflow` coverage fuzz.

## 4. Regression tests added (`tests/test_cp52_feel.gd`)

| Test | Asserts |
|---|---|
| `test_hover_fingerprint_follows_guide_geometry_above_four_rows` | identical hover → identical digest; **five** guide rows where the fifth row's endpoint moves → digest changes; a middle row moving → digest changes. This is the exact case the old count-only digest missed. |
| `test_sync_hover_once_forwards_a_change_and_idles_flat` | stub overlay: first hover forwarded, identical copies dropped (`updates == 1`), moved fifth row forwarded (`updates == 2`). |
| `test_overlay_rebuilds_once_per_forwarded_hover_only` | real `PlanOverlay`: one guide rebuild per forwarded hover, and **five** repeat forwards with the same hover leave `get_guide_build_count()` unchanged — no idle rebuild. |
| `test_live_overlay_adopts_the_current_reduced_motion_preference` | the live overlay's `is_reducing_motion()` equals `PlanMotion.read_reduced_motion()` after a preference flip, and `sync_preference()` adopts the current read rather than the construction-time one. |

## 5. Notes

* The probe logs one engine line, `ERROR: Convex decomposing failed!`, from the street-draw phase's
  geometry (a street edge overlapping the preset's street). It is engine-side, precedes this
  review-fix and does not fail the probe.
* Guides are still not rebuilt speculatively: the fingerprint is computed from the hover only, so a
  plan change (new result) arrives through `set_result()`, which resets the fingerprint.

## 6. Contract requests

**None.** `sync_hover_once`, `hover_fingerprint`, `sync_preference` and `get_guide_build_count` are
additive; no frozen signature changed.
