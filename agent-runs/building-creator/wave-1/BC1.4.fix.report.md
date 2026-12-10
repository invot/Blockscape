# BC1.4 — Building Creator HUD shell (lane H): fix report

**Verdict: PASS.** Every real bug from `BC1.4.check.md` §4/§7 is fixed, each with a test that was
proven to fail on the pre-fix file. B6's numbers and the stale claims are corrected. All gates exit
0. The windowed frame was re-shot, viewed and measured.

## 1. Items

### B1 — a focused tool tile cannot be activated — FIXED

Real: `_gui_input` handled only a left mouse button, so `focus_mode = FOCUS_ALL` was the only
keyboard support. A focused tile now answers `ui_accept` (Enter, keypad Enter, Space) and consumes
it.

- Code: `ui/building_creator/creator_tool_tile.gd:139` (`_gui_input`), the new branch at `:144`.
- Test: `tests/test_bc14_hud.gd:389` `test_a_focused_tool_tile_activates_with_the_keyboard` — grabs
  focus, pushes a real `InputEventKey` through the viewport (`root.push_input`), and asserts one
  `select_tool` with `{"tool_id": &"wall"}`, the readout change, and that an unavailable tile
  (`FOCUS_NONE`) stays inert.
- Pre-fix evidence: `Enter on a focused tile sends one intent: got 0, want 1`.

### B2 — a story click is undone by the stale snapshot — FIXED

Real: `select_story()` set `_selected_story_id` and then called `_sync_stories()`, which overwrote it
from the old snapshot `story_id` before the intent left.

The fix keeps an optimistic pick: `select_story()` paints the pressed row directly and records
`_pending_story_id`; `_sync_stories()` applies the snapshot `story_id` only when the session
publishes the pick, has not moved the story, or really moved it elsewhere. A changed snapshot (undo,
another actor) still wins.

The audit found two exits the snapshot cannot reach, now closed: `clear_pending_story()`
(`:196`) drops the pick and repaints from the snapshot. The host calls it when a session refuses an
intent (`building_creator_hud_host.gd:169`) and when a fresh session binds (`:106`), so a refused
pick is not left pressed and a reopened Studio does not inherit the last pick.

- Code: `ui/building_creator/building_creator_hud.gd:184` (`select_story`), `:196`
  (`clear_pending_story`), `:86` (`_pending_story_id`), `:777` (`_sync_stories`), `:831`
  (`_sync_story_selection`); `ui/building_creator/building_creator_hud_host.gd:89` (`bind_session`),
  `:162` (`submit`).
- Tests: `tests/test_bc14_hud.gd:207` `test_a_deferred_story_pick_is_not_undone_by_the_stale_snapshot`
  (deferred session; the pick survives a stale `editor_state_changed` and a real `story_c` move takes
  over), `:240` `test_a_refused_story_pick_falls_back_to_the_snapshot`, `:266`
  `test_a_fresh_session_does_not_inherit_the_old_pick`.
- Pre-fix evidence: `the pick is pressed before the session answers`, `the old story is not
  re-pressed`, `a stale snapshot keeps the pick`, plus `the pick is optimistic` from the rebind test.

### B3 — the null-session unbind keeps the keyboard captured — FIXED

Real: the `_session == null` branch set `visible = false` and returned, skipping
`set_input_enabled(false)` and the panel hide. Both paths now run one cleanup.

- Code: `ui/building_creator/building_creator_hud_host.gd:119` (`unbind_session`).
- Tests: `tests/test_bc14_hud.gd:665` `test_a_freed_session_closes_the_shell` now also asserts the
  panel is hidden and `is_processing_unhandled_input()` is false; `:687`
  `test_a_null_session_reference_releases_the_keyboard` drives the null branch directly
  (`host._session = null`, `_process(0.0)`) and asserts a `ui_cancel` shortcut is no longer consumed.
- Pre-fix evidence: `the panel hides with the layer`, `a dead session releases Esc and Ctrl+Z`,
  `the panel hides`, `the keyboard is released`, `no shortcut is captured behind a hidden shell`.

### B4 — the readability claim was wider than the evidence — FIXED

Real and measurable, and worse than the review estimated. With the blur chain active the shader
mixes about half the scene into the panel: `mix(pearl, backdrop, 0.85 * (1 - 0.94 * 0.45))` is a
0.49 backdrop share (`ui/theme/shaders/glass_panel.gdshader:37`), then 0.90–0.94 alpha on top. On
the glass actually drawn in frame 30 the old `TEXT_500` empty-state copy measured **2.24:1**.

Fix follows the existing convention instead of editing a token: `TEXT_SECONDARY := Tokens.INK_800`
(and `TEXT_SMALL` at the under-12 px sites, the same ink for the same reason) —
`ui/economy/MonthlyReportCard.gd:40-41` uses the same dark ink for the same finding. Both the 12 px
body and the 11 px hint take `INK_800` because a 12 px line loses ink at 4.6:1 on the real glass.
`ui/theme/tokens.gd` was not edited.

- Code: `ui/building_creator/building_creator_hud.gd:42-44` (the constants), `:589` (tab hint),
  `:641` (empty-state body), plus every 10/11 px caption on the glass: brand caption, TOOL caption,
  status, ESTIMATED, CONTEXT, story count, QUOTE caption and revision, `_section()`, context row
  captions, “No stories yet”, “No issues”, the context placeholder.
  Test accessors: `:384` (`get_empty_body_label`), `:389` (`get_tab_hint_label`).
- Test: `tests/test_bc14_hud.gd:789` `test_secondary_copy_clears_the_contrast_floor_on_the_glass`
  reads the colours the real labels carry and measures them against two references: the glass
  sampled from frame 30 (`157,174,155`) and the flat fallback (pearl at 0.90 alpha over white,
  green and dark backdrops). Bar: 12 px ≥ 4.5:1, 10/11 px ≥ 5.5:1.
- Pre-fix evidence: `12 px body copy clears 4.5:1 on the sampled glass (got 2.24)`, `11 px hint …
  (got 2.24)`, and six flat-path failures at 4.43 / 3.73 / 3.58.
- Visual: re-shot frame 30 (see §3). Measured on the final still: body 12 px `(15,44,77)` on
  `(157,174,155)` = **6.02:1**; tab hint 11 px = **8.41:1**; a context row 11 px = **8.67:1**.

### B5 — float cents are silently truncated — NOT A BUG (note only, no change)

The review itself marks it a note, not a breach, and the code agrees: `_estimated_cents()`
(`building_creator_hud.gd:1170`) and the quote read (`:919`) call `int()` on a tolerant `Variant`;
no money is stored as a float, and `HudFormat.format_money(cents: int)` forces the integer at the
display boundary. Tightening it would reject a producer's integer cents published as `1250000.0`,
which is the more forgiving failure. Left as is.

### B6 — stale report numbers and overstated claims — FIXED

`git diff --stat -- ui/HUDRoot.gd` reports **74 insertions**. `wc -l` now reports **1,314** lines for
`building_creator_hud.gd` (1,258 after the original task; the fix pass added 56). The task report now
carries the current values: 74, 1,314, 26 test methods, 371 assertions, 29,579 in the full suite.

Claims corrected in `BC1.4.report.md`:

| Old claim | Now |
|---|---|
| “legible over bright or dark scene backgrounds” | narrowed to the measured copy: 12 px ≥ 4.5:1 and 10/11 px ≥ 5.5:1 on the sampled glass and the flat fallback |
| “the shader's flat fallback is proven separately by the headless contrast test” | replaced: the test proves the ink against the composite, not the render |
| “a session that is freed … hides the shell on the next frame” | now also says it releases Esc and Ctrl+Z, which is true after B3 |
| “an earlier default capture (24 frames) … showed the Structure state” | marked not re-checkable: the folder was overwritten by the later Roofs run |
| `+73 lines` | `+74 lines` |
| `1,272-line shell` | `1,314-line shell` |
| B4 “clears 4.5:1 with headroom” (my first fix pass) | replaced with the measured numbers (6.02 / 8.41 / 8.67:1) |

## 2. Lane discipline

Files changed in this pass, all inside the fix grant:

| Path | Change |
|---|---|
| `ui/building_creator/creator_tool_tile.gd` | B1: `ui_accept` branch |
| `ui/building_creator/building_creator_hud.gd` | B2: optimistic pick and `clear_pending_story()`; B4: secondary ink constants and their call sites; two test accessors |
| `ui/building_creator/building_creator_hud_host.gd` | B3: one unbind cleanup; B2: clear the pick on refusal and on bind |
| `tests/test_bc14_hud.gd` | six new tests (four new in the first pass, two lifecycle tests after the audit), two extended assert blocks, `FakeSession.defer` |
| `agent-runs/building-creator/wave-1/BC1.4.report.md` | B6 corrections |
| `agent-runs/building-creator/wave-1/BC1.4.fix.report.md` | this file |

`ui/HUDRoot.gd` and `ui/HUDRoot.tscn` were **not** edited in this pass (the 74 inserted lines are the
original task's). `ui/theme/tokens.gd`, the user's in-progress HUD files, the other Wave 1 files and
`docs/CONTRACT-REQUESTS.md` were not touched. No contract request is needed: no frozen signature
changed and the proposed `&"building_creator_hud"` CR stays as recorded in §6 of the task report.

Known gap left open, deliberately: the shell is still one 1,314-line file. Splitting it belongs with
BC4.5, which lands the property editor; this pass adds two small methods, not a new concern.

## 3. Gates and windowed check (real output)

```
$ bash scripts/check.sh
check: 257 scripts, 0 parse failures
check.sh: OK (project parse)
CHECK EXIT=0

$ bash scripts/test.sh bc14_hud
test_bc14_hud.gd                371 assertions, 0 failures
tests: 371 assertions, 0 failures
test.sh: OK
BC14 EXIT=0

$ bash scripts/test.sh
tests: 29579 assertions, 0 failures
test.sh: OK
FULL EXIT=0

$ bash scripts/test.sh architecture
test_architecture.gd            478 assertions, 0 failures
tests: 478 assertions, 0 failures
test.sh: OK
ARCH EXIT=0
```

No gate failure belongs to another lane on this run. The full suite includes the sibling BC1.1,
BC1.2, BC1.3 and BC1.5 files, all green.

**Pre-fix proof run** (the four fixes reverted in place, then restored from a `/tmp` copy; the
restored files pass the suite again):

```
$ bash scripts/test.sh bc14_hud
test_bc14_hud.gd                365 assertions, 18 failures
tests: 365 assertions, 18 failures
test.sh: FAILED (exit 1)
```

The 18 failures are the B1/B2/B3/B4 assertions listed under each item above, nothing else.

**Windowed re-shoot (B4):**

```
"$(bash scripts/godot.sh)" --path . res://ui/building_creator/creator_preview.tscn \
  --write-movie /tmp/bc14_shots5/frame.png -- --frames=22 --empty-tab
Movie Maker mode enabled, recording movie in 1600×900 @ 60 FPS...
34 frames at 60 FPS (movie length: 00:00:00:34), recorded in 00:00:19
MOVIE EXIT=0
```

Frame 30 was opened and viewed at 1600 × 900, then measured with Pillow: the Roofs empty state,
seven pills, the ink Roofs pill, **No tool**, and “Gable, hip, flat and parapet roof pieces appear
here.” in the darker ink at 6.02:1 on the glass it actually sits on. The centre of the screen is
still world only. The same limits as before: one window size (Movie Maker forces 1600 × 900),
`live_lot` mode, and stills live in the system temp folder.

## 4. What this report does not prove

- B4 is one still plus a colour-level check of the labels' ink against the sampled glass. It does
  not sample rendered glyph pixels in the suite; the measured 6.02:1 comes from the still, and the
  suite's bar is the conservative 4.5/5.5:1 on the sampled fill.
- A night scene would darken the composite below where a dark ink can pass; that needs the shared
  glass fill or a light ink, which is outside this lane's grant. The check covers the day-lit Studio
  backdrops that the preview and the design use.
- The 1280 × 720 and 2560 × 1440 sizes remain headless layout assertions; Studio-mode chrome is
  headless too.
