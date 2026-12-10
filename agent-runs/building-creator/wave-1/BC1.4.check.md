# BC1.4 — Building Creator HUD shell (lane H): review

**Reviewer verdict: ISSUES.** The implementation is complete and every gate is green, but the review
found three real defects, one overstated visual claim and two stale report numbers. None of them
breaks a gate; all should be fixed before the serial gate.

## 0. Reviewed state (the tree moved during this review)

BC1.4's own files were still being written while this review started:

- `ui/building_creator/*`, `ui/HUDRoot.gd`: 04:01:45 – 04:03:53
- `tests/test_bc14_hud.gd`: 04:04:19
- `agent-runs/building-creator/wave-1/BC1.4.report.md`: 04:07:44
- `agent-runs/building-creator/wave-1/BC1.4.done` (PASS): 03:53:56 — **older than the last code edit**

The gates below were run at 04:05:49 – 04:06:48 **after** the code stopped changing, and the md5 set
before and after the run is identical (only the timestamp line differs). The report was re-read at
04:09 after its own update. Reviewed md5:

```
0cc4dfe1fa3b7f9fe606261a88d3a9bd  ui/building_creator/building_creator_hud.gd
afa311144903ba1d1cab55752ef156ba  ui/building_creator/building_creator_hud_host.gd
47fd88db4081dc290f86cca502c14bea  ui/building_creator/creator_catalog.gd
9c8d18934b1803d37df57919638275e8  ui/building_creator/creator_preview.gd
5aeea5d744edfca7e77b0409dd463add  ui/building_creator/creator_tool_tile.gd
1ace5bc1e4552fe1ec6ad206bbc2cbcb  ui/HUDRoot.gd
6d3b8f81de531b104b42c4d923299386  tests/test_bc14_hud.gd
```

The first gate run (03:56 – 03:57) was on the earlier 03:50 tree and gave `294 assertions` for
`bc14_hud` and `29,363` for the full suite. Those are exactly the numbers in the first version of the
report, so the report's original numbers were real, not invented; they are stale now.

## 1. Deliverables and acceptance checks

| Task item | Status | Evidence |
|---|---|---|
| Original pearl-glass catalog and contextual controls | DONE | `building_creator_hud.gd:527` catalog panel, `:450` context panel, `:906` each panel is a `GlassPanel`; frame `bc14_shots3/frame00000030.png` |
| Seven named tabs in DESIGN order | DONE | `creator_catalog.gd:10-24` (`TAB_IDS`), `:26-34` labels, `building_creator_hud.gd:607-621` builds seven pills; test `test_seven_named_tabs_switch_through_the_session` |
| Clear tool states (selected / unavailable) | DONE | `creator_tool_tile.gd:76-84` fill, `:196-203` "not available yet" tooltip; `building_creator_hud.gd:687-713` readout; frame 30 shows Roofs → **No tool** |
| Story navigation | DONE (defect B2) | `building_creator_hud.gd:736-780`, `:167-172`; three rows, height and "linked" in words |
| Undo / redo | DONE | `building_creator_hud.gd:177-197` (buttons and exact-match Ctrl+Z / Ctrl+Shift+Z), host `submit`; `test_undo_redo_state_and_keyboard_shortcuts` |
| Running cost in integer cents | DONE | `building_creator_hud.gd:851-869`, `:1114-1118`; `HudFormat.format_money(int)` |
| Session action buttons | DONE | `building_creator_hud.gd:588-592` build, `:1046-1072` handlers; Save to Library, Save & Place / Apply, Acknowledge advisories |
| Separate CanvasLayer host that survives a hidden district HUD | DONE | `building_creator_hud_host.gd:22-23` (key, layer 40); `ui/HUDRoot.gd:294-315` mounts under the scene root, never inside the district layer; `BuildingStudio.gd:427-438` hides `%HUD`; `test_hud_root_mounts_the_creator_outside_the_district_layer` |
| Consumes input only over controls | DONE for the pointer | root `MOUSE_FILTER_IGNORE` (`building_creator_hud.gd:88`), panels STOP (`:906-911`); `test_real_pointer_events_pass_between_chrome_and_world:474` pushes real clicks and proves free centre → world, chrome → consumed. Keyboard Esc / Ctrl+Z is global **while bound**, which is the spec. |
| Register through the proposed ServiceLocator seam | DONE | `building_creator_hud_host.gd:22`, `:202-210`; `find_registered()`, `ensure()` |
| Record the requested key and call surface for approval | DONE | report §5 and §6 (skills/01 §11 format, fallback and blockers present) |
| Inert with no session | DONE | `_ready()` hidden and no input processing; `bind_session` refuses null / method-less objects (`:89-100`); `test_host_registers_the_proposed_key_and_stays_inert` |
| Exercise it with a fake session | DONE | `tests/test_bc14_hud.gd` `FakeSession`, 20 test methods |
| Render snapshots, submit named intents | DONE | `apply_snapshot`, `_refresh`; all emitted actions are DESIGN names |
| Existing assets, typography, focus handling | PARTIAL (B1) | `Icons`, `Tokens`, `ThemeBuilder`, `GlassPanel`, `IconButton`, `HudFormat`; every control is focusable, but a tool tile cannot be activated from the keyboard |
| Responsive HUD layout | DONE | `building_creator_hud.gd:204-242`; `test_layout_holds_at_laptop_and_desktop_sizes` at 1280×720 and 2560×1440 |
| Usable empty state per tab | DONE | `creator_catalog.gd` EMPTY_TITLES/BODIES, `building_creator_hud.gd:687-713`; frame 30 shows the Roofs state |
| Keyboard focus, tooltip discovery | DONE | focus modes asserted in the suite; tooltips name Ctrl+Z / Ctrl+Shift+Z / Esc |
| Readable status over bright / dark backgrounds | PARTIAL (B4) | titles legible; the 11 px secondary copy over the translucent flat glass is faint in frame 30 |

| Acceptance check | Status | Evidence |
|---|---|---|
| Fake session switches tabs | DONE | `test_seven_named_tabs_switch_through_the_session`: one `select_tab` with `{"tab_id": &"roofs"}` |
| Leaves room for a drag on the camera canvas | DONE, now observed | `test_real_pointer_events_pass_between_chrome_and_world:474-521` — a real pushed click at the free centre reaches the lower Control |
| Choose a story | DONE | `test_story_navigation_lists_and_selects_stories`: `select_story` with `{"story_id": &"story_b"}` |
| Update cost | DONE | `test_running_cost_updates_and_apply_ends_the_session`: label equals `HudFormat.format_money(1_250_000)`, then 2_000_000 |
| Send undo and apply | DONE | `undo`/`redo` intents, Ctrl+Z / Ctrl+Shift+Z; `apply_lot` with `{"quote_revision": 5}` |
| Enter / leave without intercepting world input over empty space | DONE | real pointer test: free centre reaches the world, catalog and top bar consume, the same point reaches the world again after `unbind_session()`; no unhandled input while unbound |
| Show the fake Studio HUD windowed | DONE (live_lot only) | 34 frames in `/tmp/bc14_shots3`, viewed frame 30 at 1600×900; the preview binds `session_mode = &"live_lot"` (`creator_preview.gd`), so Studio-mode chrome is headless-only |

## 2. Lane discipline

No file outside the write grant (`ui/building_creator/**`, `ui/HUDRoot.gd`, `ui/HUDRoot.tscn`,
`tests/test_bc14_hud.gd`, plus sidecars) was changed by BC1.4.

**BC1.4 files (in grant):** `ui/building_creator/` — `building_creator_hud.gd` (+`.uid`),
`building_creator_hud_host.gd` (+`.uid`), `creator_catalog.gd` (+`.uid`), `creator_tool_tile.gd`
(+`.uid`), `creator_preview.gd` (+`.uid`), `creator_preview.tscn`; `ui/HUDRoot.gd` (modified, +74
lines); `tests/test_bc14_hud.gd` (+`.uid`).

**Other modified / untracked files, attributed:**

| Path | Owner |
|---|---|
| `systems/building_editor/StudioCamera.gd` | BC1.3 grant (`systems/building_editor/StudioCamera.gd`, `StudioViewInput.gd`, `tests/test_bc13_camera.gd`) |
| `systems/building_editor/ExteriorDraft.gd`, `ExteriorDraftHistory.gd` | BC1.2 grant |
| `systems/building_editor/ExteriorShapeKernel.gd` | BC1.1 grant |
| `systems/building_editor/StudioViewInput.gd`, `tests/test_bc13_camera.gd` | BC1.3 grant |
| `systems/zoning/BuildingLotPolicy.gd`, `tests/test_bc15_policy.gd` | BC1.5 grant |
| `ui/chrome/**`, `ui/theme/tokens.gd`, `ui/vitals/**`, `ui/minimap/**`, `ui/flyout/flyout_content.gd`, `tests/test_hud_chrome.gd` | the user's own HUD work (named in the check prompt) |
| `docs/building-creator/**`, `agent-runs/**` | the prompt pack / integrator, not BC1.4 |

`docs/CONTRACT-REQUESTS.md` is not in `git status` — BC1.4 did not touch it (the request lives in the
report, as the task requires). `ui/HUDRoot.tscn` is unchanged, which the report states and justifies.

**Layer rules:** `ui/building_creator/*.gd` contains no `res://systems/` and no `res://data/`
(`test_the_creator_folder_imports_no_system_or_data_script`); `scripts/test.sh architecture` passes.
`ui/HUDRoot.gd` imports the new `ui/building_creator` classes only.

## 3. Gate commands (real output, final tree)

```
$ bash scripts/check.sh
check: 257 scripts, 0 parse failures
check.sh: OK (project parse)
exit 0

$ bash scripts/test.sh bc14_hud
test_bc14_hud.gd                308 assertions, 0 failures
tests: 308 assertions, 0 failures
test.sh: OK
exit 0

$ bash scripts/test.sh
tests: 29377 assertions, 0 failures
test.sh: OK
exit 0

$ bash scripts/test.sh architecture
test_architecture.gd            478 assertions, 0 failures
tests: 478 assertions, 0 failures
test.sh: OK
exit 0
```

No failure belongs to another task on this state. The 03:56 run on the 03:50 tree was also green
(`294` / `29,363` / `478`), which matches the first version of the report.

`"$(bash scripts/godot.sh)" --headless --path . res://ui/building_creator/creator_preview.tscn
--quit-after 20` exits 0 on the final tree; the preview scene loads, mounts Main and binds its fake
session with no script error. This is a wiring check only — headless draws nothing.

## 4. Real bugs

**B1 — a focused tool tile cannot be activated (keyboard gap).**
`ui/building_creator/creator_tool_tile.gd:139-146` (`_gui_input`) handles only a left
`InputEventMouseButton`. `focus_mode = FOCUS_ALL` is set at `:55`, and the doc at `:70-71` says "True
when a click or Enter would send the tool intent", but nothing handles `ui_accept`. A plain `Control`
does not activate on Enter the way `BaseButton` does.
*Scenario:* Tab to the Block tile, press Enter → no `pressed` signal, no `select_tool` intent; the
catalog is focusable but mouse-only. The suite checks only `focus_mode`
(`tests/test_bc14_hud.gd:400`), so it stays green.
*Fix:* handle `event.is_action_pressed(&"ui_accept")` in `_gui_input` (call `activate()` and
`accept_event()`), and assert the intent in the suite.

**B2 — a story click is undone by the stale snapshot before the intent leaves.**
`ui/building_creator/building_creator_hud.gd:167-172`: `select_story()` sets `_selected_story_id`,
then calls `_sync_stories()`, which at `:773-775` immediately overwrites it from the **old** snapshot
`story_id`. The highlight moves only when the session later emits `editor_state_changed`.
*Scenario:* a session that publishes snapshots on a deferred/debounced call shows the previous story
still pressed after the click; a session that never emits makes the click look ignored. Tabs do not
have this problem — `select_tab` (`:156-165`) sets `_active_tab` and `_refresh()` never writes it
back. The fake session is synchronous, so `test_story_navigation_lists_and_selects_stories` cannot
catch it.
*Fix:* emit the intent before re-syncing, or make `_sync_stories()` keep an optimistic
`_selected_story_id` until the snapshot changes.

**B3 — the "freed session reads as null" path hides the shell but keeps the keyboard captured.**
`ui/building_creator/building_creator_hud_host.gd:117-124`: the `_session == null` branch of
`unbind_session()` only sets `visible = false` and returns. It skips `hud.set_input_enabled(false)`
and `hud.visible = false`, which the normal path (`:126-133`) does. `_process()` (`:214-220`) reaches
that branch for exactly the case its own comment names: "A freed Object reference can read as null".
*Scenario:* a bound session is freed and the reference reads as null; the layer hides, but
`BuildingCreatorHud` still has `set_process_unhandled_input(true)`, so Esc and Ctrl+Z stay captured
and the district loses its own undo behind an invisible shell. `test_a_freed_session_closes_the_shell`
(`tests/test_bc14_hud.gd:523`) asserts only `is_bound()` and `visible`, so it passes either way.
*Fix:* run the same cleanup in both branches (input off, panel hidden), or call the full path.

**B4 — the readability claim is wider than the evidence (visual).**
In `/tmp/bc14_shots3/frame00000030.png` (1600×900, flat glass path, no blur) the catalog fill is
visibly translucent: the terrain and the building's roof edge read through it, and the secondary
line "Gable, hip, flat and parapet roof pieces appear here." is faint gray on that green. The titles
and the primary ink are legible; the 11 px secondary copy is not comfortable.
`test_status_and_body_ink_stay_readable_over_any_scene`
(`tests/test_bc14_hud.gd:575-600`) measures `Tokens.TEXT_900` against **opaque** `PEARL_100` /
`PEARL_50`, not the shader's composited fill, so it cannot catch this. The report's §8 now says the
flat fallback is "proven separately by the headless contrast test"; that test proves the fallback is
selected, not that its on-screen text passes.
*Fix:* raise the fill alpha or darken the 11 px ink for the body copy (`TEXT_500` → `TEXT_700`), then
re-shoot frame 30; or narrow the claim to "primary text".

**B5 — float cents are silently truncated (note, not a breach).**
`ui/building_creator/building_creator_hud.gd:1114-1118` accepts `estimated_cents` as `float` and
truncates with `int()`; `:861` does the same for `apply_quote.total_cents`. No money is stored as a
float here and `HudFormat.format_money(cents: int)` forces int at the boundary, so this is tolerant
input rather than a float-money rule break. Still, a producer that publishes cents as a float loses
the fraction without a warning.

**B6 — report numbers that no longer match the tree (stale, not fabricated).**
§2 says `ui/HUDRoot.gd` is `+73 lines`; `git diff --stat` now shows **74** insertions (the modal
reorder at `ui/HUDRoot.gd:169-176` added a comment line). §9 says "the 1,272-line shell"; the file is
**1,258** lines. Both are leftovers from before the 04:01 edit. The rest of §3 (308 / 29,377 / 478 /
257, all exit 0) matches this review exactly.

## 5. DESIGN.md seams

| DESIGN.md seam | Code | Result |
|---|---|---|
| Proposed key `&"building_creator_hud"` | `building_creator_hud_host.gd:22` | match |
| HUD host on its own layer above the Studio | `:23` (`HUD_LAYER 40`) vs `Main.tscn` HUD layer 10 | match |
| `bind_session(session: Object)` | `:89` — declared `-> bool` | match; the return value is additive |
| Unbind on close | `:117`; `ui/HUDRoot.gd:318` frees the host | match |
| `get_editor_snapshot() -> Dictionary` | `:150-155` | match |
| `request_editor_action(action: StringName, payload: Dictionary) -> bool` | `:163-165` | match |
| `editor_state_changed` | `:100-102`, `:197`; accepts 0/1/2 args | match |
| Snapshot fields (`session_mode` … `dirty`) | `building_creator_hud.gd:624-634` `_refresh()` reads every one; missing fields degrade | match, no field required |
| Intent names | `:1046-1072` (`select_tool`, `select_story`, `undo`, `redo`, `save_template`, `acknowledge_advisories`, `apply_lot`, `save_and_place`, `request_close`), `:156-172` (`select_tab`, `select_story`) | match; `set_property` reserved, not sent (documented) |
| Tab ids | `creator_catalog.gd:10-24` | match, exactly the seven DESIGN ids |
| Issue `severity` = `advisory` \| `blocking` | `building_creator_hud.gd:812-824` | match |
| `apply_quote` = `{total_cents, revision}` | `:851-869` | match |

Mismatches: none in names, signatures or snapshot fields. Two notes for the integrator:

1. DESIGN says an issue carries a stable `code` and a target identity; the HUD consumes only
   `severity` and `reason` and prints the reason. That is a display-only subset, not a coupling
   problem, but two issues with the same text render twice.
2. DESIGN says Escape cancels a gesture first, then leaves the tool or offers discard. The HUD maps
   Esc only to `request_close`; there is no `cancel_gesture` intent in DESIGN. BC2.1 must keep the
   staged Esc behaviour in the session and refuse `request_close` while a gesture is open. Record
   this in the BC2.1 handoff.

## 6. Do the report's claims match reality?

True and reproduced here: the 20 test methods / 308 assertions, `29,377`, `478`, `257`, every exit
0; "the modal check runs first" (`ui/HUDRoot.gd:170` before `:175`); "a refusal message clears on the
next accepted action and on a fresh bind" (`building_creator_hud_host.gd:109`, `:171`); "the pointer
split is exercised with real pushed mouse events" (`tests/test_bc14_hud.gd:474`); "frame 33 is blank"
(21 KB vs ~500 KB for a drawn frame); "no file outside the grant was changed"; "`ui/HUDRoot.tscn` is
unchanged"; "the Studio already hides `%HUD`" (`BuildingStudio.gd:427-438`).

Stale or overstated:

- `+73 lines` → **74** insertions.
- `1,272-line shell` → **1,258** lines.
- "legible over bright or dark scene backgrounds" → true for titles/primary ink, **not demonstrated**
  for the 11 px secondary copy; see B4 and frame 30.
- "the shader's flat fallback is proven separately by the headless contrast test" → the test proves
  `is_blur_active() == false` and opaque token contrast, not the composited fill. Overstated.
- "A session that is freed without `unbind_session()` hides the shell on the next frame" → true on
  the `is_instance_valid` path; on the null path it hides but keeps the keyboard captured (B3).
- "An earlier default capture (24 frames) … showed the Structure state" → **not re-verifiable**: the
  24-frame folder `/tmp/bc14_shots` now holds the Roofs/`--empty-tab` capture (frame 23 shows Roofs
  and No tool), overwritten by the later run. The final 34-frame runs in `shots2`/`shots3` exist and
  match §8. Not contradicted, but a reviewer cannot re-check the Structure frame.
- "No `claude -p` or `codex exec` call was made" → unverifiable from the tree; a process claim, not a
  product claim.

Not a false claim, but worth stating for the gate: the only windowed evidence is
`session_mode = live_lot`. Studio-mode chrome and the 1280×720 / 2560×1440 sizes are headless
assertions only.

## 7. Required before the serial gate

1. **B1**: handle `ui_accept` on a focused `CreatorToolTile`; add one test that asserts the
   `select_tool` intent from a key event.
2. **B2**: do not let `_sync_stories()` overwrite a just-clicked story from the old snapshot; add a
   deferred-session test.
3. **B3**: make the `_session == null` branch of `unbind_session()` clear input and panel visibility
   like the normal branch; extend `test_a_freed_session_closes_the_shell` to assert
   `is_processing_unhandled_input()` is false.
4. **B4**: raise the flat-glass contrast for the secondary copy (or darken that ink) and re-shoot
   frame 30; then keep or narrow the "legible over any scene" sentence.
5. **B6**: correct `+73` → `+74` and `1,272` → `1,258`.
6. Re-run all four gates after the fixes; refresh §3 if any number moves.
7. **`.done` is from 03:53:56, before the 04:01–04:04 edits.** Rewrite it after the fixes. The current
   `PASS` was written for a tree that no longer exists.

Everything else in the task is delivered: originals only, integer cents, no system imports, no
frozen signature changed, a clean ServiceLocator degradation, and a substantive suite (no
assert-nothing tests). The work is close to shippable; it is not shippable with the three defects and
the two wrong numbers.
