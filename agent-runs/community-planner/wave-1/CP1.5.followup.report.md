# CP1.5 follow-up — probe over the real district

## What changed (lane H grant only)

- `ui/community/dev/planner_hud_probe_body.gd` — the probe now instantiates
  `scenes/Main.tscn` (the real district and its `HUDRoot`, no `CommunityRoot` yet) and
  mounts the fake-session planner over it. Four pattern cards with original polyline
  thumbnails (Grid: cross streets; Curving: two s-curves with a connector; Courts: spine
  and bulb with a branch; Mixed: rect core between two wavy rings). The probe also measures
  the pointer surface by hovering the free canvas, the planner's hint strip and the Commit
  button, and it fails loudly if the body script does not compile (no more hanging window).
- `ui/community/community_planner_hud.gd` — `set_bottom_inset(px)` / `get_bottom_inset()`:
  the planner docks above the district's bottom bar instead of covering the minimap, modes
  and treasury. 0 is the bare-HUD case (all existing tests). Column stretch ratios widened
  the Pattern section (0.9 / 1.35 / 1.0) so four cards fit one row at 1280.
- `tests/test_cp15_hud.gd` — two assertions for the inset: content ends at 680 on a 720
  viewport and the hint strip follows it.

No file outside `ui/community/**` and `tests/test_cp15_hud.gd` was touched. No git state
was changed.

## Commands run (real output, exit codes)

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh res://ui/community/community_planner_hud.gd` | **0** | `check: 1 script, 0 parse failures` |
| `bash scripts/check.sh res://ui/community/dev/planner_hud_probe_body.gd` | **0** | `check: 1 script, 0 parse failures` |
| `bash scripts/check.sh` (project) | **0** | `check: 404 scripts, 0 parse failures` |
| `bash scripts/test.sh cp15_hud` | **0** | `test_cp15_hud.gd 255 assertions, 0 failures` |
| windowed probe (real district) | **0** | `PROBE district=true hud=true bound=true` · `PROBE OK: 2 captures` |

Probe command:

```
"$(bash scripts/godot.sh)" --path . -s res://ui/community/dev/planner_hud_probe.gd
```

## Pointer surface (measured, both sizes)

Hover is read with `Viewport.gui_get_hovered_control()` after a real mouse motion:

| Point | 1280×720 | 2560×1440 |
|---|---|---|
| free canvas (centre, 33 % down) | `ViewportHost:SubViewportContainer` | `ViewportHost:SubViewportContainer` |
| planner hint strip (empty glass) | `ViewportHost:SubViewportContainer` | `ViewportHost:SubViewportContainer` |
| Commit button | `Commit:Button` | `Commit:Button` |

So with the district HUD live and the planner bound, bare-world drags still land on the
world viewport; only real planner controls take the pointer.

## Visual evidence (viewed, not just captured)

- `agent-runs/community-planner/wave-1/evidence/cp15_hud_over_district_1280x720.png`
- `agent-runs/community-planner/wave-1/evidence/cp15_hud_over_district_2560x1440.png`

At 1280×720: district chip, utility bar, boundary fence and the real terrain are visible;
step rail `(0,64) 184×272`; quote pill `(480,8) 320×58` (`§ 16,745`, `Balance after § 83,255`);
counts `(353,72) 575×28`; hint strip `(0,434) 1280×28`; bottom panel `(0,462) 1280×218` docked
above the district bar, which is fully visible at `680..720` with its modes, zoning, pips,
treasury and date. Four cards in one row, all labels whole: Grid (ink, picked), Curving,
Courts, Mixed. Issues read "Advisory: …" with the gold info glyph and "Blocking: …" with the
red X, plus Fix.

At 2560×1440: the same five panels at full size (content `(0,1140) 2560×260`), the district
bar clear at the bottom, four cards in one row, the centre and the world band open.

## Handoffs recorded (#1–#3 from the CP1.5 report)

1. **CP2.1 — mount and feed the host.** Nothing mounts it yet. Call
   `CommunityPlannerHudHost.ensure_for_session(session)` on open; declare
   `signal planner_state_changed`; publish the DESIGN §11 keys; keep `active = false` after
   close so the shell hides. Also call `get_hud().set_bottom_inset(BottomBar.HEIGHT)` (or
   hide the district drawer) so the planner docks above the district chrome — this follow-up
   proves that path and now ships the inset API.
2. **CP2.2 / CP4.1 — publish the commit surface.** `quote.items`, `quote.balance_after_cents`,
   `commit_confirm.quote_revision` and `commit_confirm.advisories` are what turn Commit into
   the confirm modal; without them the HUD emits `commit` and opens nothing (by design).
3. **CP1.3 / CP1.4 — pattern previews.** `patterns[].preview` takes a single
   `PackedVector2Array` or an array of polylines at any scale; the probe's four thumbnails are
   the shape reference. No UI edit is needed when the real generator supplies them.

## Observed gap (not a lane H fix)

The district drawer (Sandbox/Scenarios, Population/Finances/…) is open behind the planner
and ghosts through the pearl glass; its tab strip also sits under the rail's first chip at
1280. The planner does not open the drawer — `HUDRoot` opened it for Community mode. CP2.1
should close the drawer (or hide it while the planner is bound) when it mounts the host; that
also clears the ghosting. Recorded here rather than patched in `ui/community/`, because the
drawer is district chrome owned by the same lane but not by this prompt's surface.

## Gaps

- Fake session and no `CommunityRoot`: the integrated windowed gate with a real plan is still
  the integrator's (CP2.1/CP2.2).
- The probe's pattern thumbnails are schematics, not the generator's own streets.
- `scripts/test.sh` (full) was not re-run in this follow-up; the last full run before it was
  red only on CP1.3's `test_cp13_street_synth.gd`, and this follow-up changes lane H files
  plus its own test only. `scripts/check.sh` (project) is green.
