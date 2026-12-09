# FX1 — lane A settings: report

- Date: 2026-12-09
- Lane: A. Wrote only `ui/settings/**` and `tests/test_perf.gd` (the temporary windowed
  probe `ui/settings/_fx1_probe.gd` was deleted). No git command that changes files was run.
- Files edited: `ui/settings/game_settings.gd`, `ui/settings/perf_probe.gd`, `tests/test_perf.gd`.

## F1 — 150 % clips the bottom bar — FIXED

**Root cause, verified in a real window.** With `canvas_items` stretch and the default
`keep` aspect the HUD's logical size is the 1600x900 design canvas divided by the factor,
on every window. Before the fix, 150 % applied factor 1.5 -> 1066.7 logical px, and the
live bar needs 1203–1213 px with the legend chip.

**Fix.** `ui/settings/game_settings.gd`:

- `:44` `MIN_LOGICAL_WIDTH` 1120 -> **1240** (live bar 1203–1213 px with the chip, ~30 px margin).
- `:414` `design_size()` reads `display/window/size/viewport_width/height` (1600x900).
- `:425` `max_ui_factor()` = design width / `MIN_LOGICAL_WIDTH` = 1.2903 (129 %).
- `:448` `applied_factor_for(percent)` = min(requested, canvas cap). One live rule, no window
  term: a window can neither make 150 % fit nor lower the scale a player asked for.
- `:402` `_apply_ui_scale()` sets `content_scale_factor` from `applied_factor_for()`.
- `:436` `factor_for(percent, window_width)` keeps its signature and results, marked LEGACY:
  the engine does not use it. `tests/test_interaction.gd:1585-1591` (lane I) pins the old
  window results and cannot be edited from this lane, so the helper stays for that test only.
- The `size_changed` hook now only re-applies the stored scale (it no longer changes the
  factor), which is the invariant F5 depends on.

**Windowed evidence** (real window, real HUD, temp settings file; identical at 1024x768,
1280x720 and 2400x1350 — the scale no longer depends on the window):

```
PROBE percent=80  factor=0.800 hud=(2000.0, 1125.0) bar_min=1207
PROBE percent=100 factor=1.000 hud=(1600.0, 900.0)  bar_min=1207
PROBE percent=125 factor=1.250 hud=(1280.0, 720.0)  bar_min=1205
PROBE percent=150 factor=1.290 hud=(1240.0, 697.5)  bar_min=1203
```

At 150 % the flyout drawer is 1240 x 162 at y=467.5 (on screen). Its tile row is a
`ScrollRow`: the sixth tile ("HOA rules") is still cut inside that scrollable row at 129 %
(the auditor saw it in `p53_scale_150.png`). That row is the user's WIP `ui/chrome/` work and
is not the bar minimum this fix is about; it is recorded as a gap below, not claimed fixed.

**Tests.**

- `tests/test_perf.gd:564` `test_hud_layout_survives_eighty_and_one_fifty_percent`: registers a
  stub heatmap provider and activates it so the **legend chip is visible**; measures the live bar
  (**1213 px** with the chip, printed in the gate log) and checks it fits `MIN_LOGICAL_WIDTH`;
  then applies 80/100/125/150 % **through the HUD's own `GameSettings.set_ui_scale()`**, reads the
  factor the engine got from `root.content_scale_factor`, and lays the HUD out at
  `design / factor` — the engine's real logical size, not `window / scale`. The per-layout checks
  moved to `_audit_layout()` so every case runs the same set.
- `tests/test_perf.gd:195` `test_settings_apply_reaches_the_engine`: pins the canvas cap, the
  strictly increasing scale steps, the applied factor keeping the bar's logical minimum, and the
  fact that the legacy `factor_for()` window budget is not what the engine applies.
- **It fails on the pre-fix clamp.** Removing the canvas cap (i.e. applying the old rule) makes
  the audit fail exactly on the 150 % case:

```
FAIL  test_perf.gd: test_settings_apply_reaches_the_engine :: 150 % gets the canvas cap: got 1.5000, want 1.2903 ± 0.0010
FAIL  test_perf.gd: test_settings_apply_reaches_the_engine :: the applied scale keeps the HUD at the bar's minimum logical width
FAIL  test_perf.gd: test_hud_layout_survives_eighty_and_one_fifty_percent :: 150 % (1.500, 1067 x 600 logical): the HUD is not narrower than the live bar (1067 of 1213)
FAIL  test_perf.gd: test_hud_layout_survives_eighty_and_one_fifty_percent :: 150 % (1.500, 1067 x 600 logical): the bar spans the width: got 1213.0000, want 1066.6666 ± 1.0000
```

## F5 — `perf_probe.gd --shots` always captured 1.00 — FIXED

**Cause.** The probe wrote `root.content_scale_factor` directly. A scale change moves the logical
viewport, the engine emits `size_changed`, and the HUD's `GameSettings.refresh_window_scale()` then
re-applies its **stored** `ui_scale` (100), so every capture came out 100 %.

**Fix.** `ui/settings/perf_probe.gd:199` `_capture_shots()`:

- points `GameSettings.current.settings_path` at `user://perf_probe_settings.cfg` first, so the
  player's `user://settings.cfg` is never written;
- calls `settings.set_ui_scale(percent)`, the value the HUD re-applies;
- restores 100 %, resets the path and deletes the temp file at the end;
- prints `requested`, the `effective` factor from the engine, and the resulting HUD size;
  `:103` `_print_table()` now prints `hud_viewport` as design canvas / factor too (the old
  window / factor line reported a layout the engine never shows).

**Windowed run** (`--resolution 1600x900`, real window, PNGs saved):

```
SHOT  requested 0.80  effective 0.80  hud 2000x1125  -> .../p53_scale_80.png (0)
SHOT  requested 1.00  effective 1.00  hud 1600x900   -> .../p53_scale_100.png (0)
SHOT  requested 1.50  effective 1.29  hud 1240x698   -> .../p53_scale_150.png (0)
```

1.50 reports 1.29 because the game clamps it (F1); it is no longer a silent 1.00.

**Test.** `tests/test_perf.gd:325` `test_a_direct_content_scale_write_is_lost_on_a_resize`: a direct
`content_scale_factor` write is lost on the next `size_changed` (GameSettings re-applies the stored
`ui_scale`), while `set_ui_scale` survives. That is the mechanism the probe now follows.

## Gates (real output, after every edit)

```
check: 242 scripts, 0 parse failures
check.sh: OK (project parse)

tests: 28063 assertions, 0 failures
test.sh: OK
```

## Proposed CRs

None. No frozen signature changed: `GameSettings` is not in `skills/01`, and the change adds
`design_size()`, `max_ui_factor()` and `applied_factor_for()`. `factor_for()` keeps its signature
and its old results.

## Cross-lane notes (not edited)

1. `tests/test_hud_binding.gd:1516` presses **Done** on the Graphics sheet against an HUD whose
   `GameSettings` still uses the real `user://settings.cfg`, and the sheet sets shadows to "low".
   Every `scripts/test.sh` run therefore rewrites the player's preferences file (mtime moved to
   02:39 today; content this checkout's `ui_scale=100`, `shadows="low"`). Lane H owns that test; it
   needs the throwaway `settings_path` trick `test_perf.gd` uses. I did not touch it.
2. `tests/test_interaction.gd:1522` and `:1558` (lane I) still describe the clamp as
   `window / 1120`. The assertions pass unchanged, but the prose is stale. The clean follow-up
   (audit recommendation) is to delete `factor_for()` and have lane I assert the canvas rule; that
   needs lane I's file, so it is out of this lane.
3. `ui/vitals/vitals_module.gd:198` (user WIP) says "1120 px logical window"; it is 1240 now.
4. The 150 % chip cannot apply as a true 150 %: 150 % leaves 1066 logical px of a 1600 px canvas
   for a 1206 px bar, so the clamp lands on 129 % on **every** window and the card says
   `150 % chosen · 129 % fits the HUD`. A true 150 % needs a wider design canvas (Core,
   `project.godot`) or a narrower bar (HUD lane), not a settings change.

## Known gaps

- The flyout's scrollable tile row still cuts its sixth tile at 129 %. It is the user's WIP
  `ui/chrome/` drawer and is not measured by this audit; the bar — F1's named minimum — is fixed.
- `MIN_LOGICAL_WIDTH` is a measured constant (1213 px + ~27 px), not read from the live bar at
  startup. The audit fails if the bar grows past it, so the drift is caught, not silent.
- `test.sh` ran with other fix agents editing this checkout; the gate lines above are from the
  final run after my last edit.
