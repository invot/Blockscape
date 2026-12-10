# BC1.4 — Building Creator HUD shell (lane H)

**Verdict: PASS.** The shell, its separate CanvasLayer host and the fake-session suite are in place.
All headless gates exit 0 on this checkout. The windowed preview was recorded and reviewed at
1600 × 900.

## 1. What shipped

An original pearl-glass Building Creator shell, mounted on its own CanvasLayer above the Studio
viewport:

- a top bar with the creator title, `Studio` / `Live lot` chip, active tool readout, running
  estimated cost in integer cents, undo/redo and close;
- a bottom-left catalog with all seven DESIGN tabs, a data-driven tool grid, selected and
  unavailable tool states, and a usable empty state for every tab whose tools land later;
- a right context panel with one selection block (rows and tones, read-only in this shell), the
  issue list in words, story navigation, the applied/live quote and the session action buttons;
- a host that registers as `&"building_creator_hud"`, binds and unbinds a session, forwards named
  intents, and stays inert with no session;
- keyboard focus and Enter activation on every control, tooltips that name shortcuts, and
  secondary copy that clears 4.5:1 (5.5:1 under 12 px) on the composited pearl glass over bright,
  green or dark scene backgrounds;
- an explicit responsive layout at 1280 × 720 and 2560 × 1440.

The full-rect root is `MOUSE_FILTER_IGNORE`; only the three `GlassPanel`s stop the pointer. A drag in
the middle of the screen still reaches the camera canvas.

## 2. Files

**Created (all inside the write grant):**

| Path | Purpose |
|---|---|
| `ui/building_creator/creator_catalog.gd` (+`.uid`) | Tab ids, labels, icons, hints, empty-state copy, tolerant tool-row parsing |
| `ui/building_creator/creator_tool_tile.gd` (+`.uid`) | 92 × 82 focusable tile with selected / available states and tooltip |
| `ui/building_creator/building_creator_hud.gd` (+`.uid`) | The shell: top bar, catalog, context/story/quote panel, layout, intents |
| `ui/building_creator/building_creator_hud_host.gd` (+`.uid`) | CanvasLayer 40, ServiceLocator registration, binding and intent forwarding |
| `ui/building_creator/creator_preview.gd` (+`.uid`), `creator_preview.tscn` | Dev-only windowed preview with a fake live-lot session; not mounted by Main |
| `tests/test_bc14_hud.gd` (+`.uid`) | 26 test methods, 371 assertions |

**Edited (inside the grant):** `ui/HUDRoot.gd` (+74 lines). It mounts the host under the scene root
(never inside the district HUD CanvasLayer), exposes `get_building_creator_host()`,
`open_building_creator(session)` and `owns_history_shortcuts()`, and stops the district undo/redo
handler while a creator session is bound. The modal check runs first, so an open district sheet
still consumes Esc. The host is freed with the root HUD.

**Deliberately not edited:** `ui/HUDRoot.tscn`. A CanvasLayer placed in that scene would be a child
node of the district HUD CanvasLayer and would disappear when the Studio hides it. The host is
mounted at runtime under the scene root instead. The grant permits the scene; the seam does not
need it.

**Boundary pass (after the first audit).** The district modal check now runs before the creator
history guard. A refusal message clears on the next accepted action and on a fresh bind. A session
that is freed without `unbind_session()` hides the shell on the next frame and releases Esc and
Ctrl+Z, instead of leaving a live looking draft or a hidden shell that keeps the keys. The pointer
split is exercised with real pushed mouse events, not only rectangles.

**Fix pass (after the BC1.4 review).** B1: a focused `CreatorToolTile` now answers `ui_accept`.
B2: `_sync_stories()` keeps an optimistic story pick until the snapshot names it or moves
elsewhere, so a deferred or debounced session cannot undo the click; `clear_pending_story()` drops
it on a refused intent and on a fresh bind. B3: the `_session == null` unbind path runs the same
cleanup as the normal path. B4: secondary copy uses `TEXT_SECONDARY` / `TEXT_SMALL` (`INK_800`,
the dark ink `MonthlyReportCard.gd` uses for the same finding); no token file was edited. B6: the
line counts below are corrected. Each fix has a test that fails on the pre-fix file — evidence in
`BC1.4.fix.report.md`.

No file outside the grant was changed. The user's in-progress HUD work (`ui/chrome/**`,
`ui/theme/tokens.gd`, `ui/vitals/**`, `ui/minimap/**`, `ui/flyout/flyout_content.gd`,
`tests/test_hud_chrome.gd`) and the sibling Wave 1 files were not touched. `docs/CONTRACT-REQUESTS.md`
was not edited.

**Routing.** No `claude -p` or `codex exec` call was made for this lane, and no Tier 3/4 trigger
fired. The shell was written and checked in this coding session; a separate local-model drafting
pass was not used.

## 3. Commands run (real output)

```
$ bash scripts/check.sh
check: 257 scripts, 0 parse failures
check.sh: OK (project parse)                                   exit 0

$ bash scripts/test.sh bc14_hud      # after the fixes
test_bc14_hud.gd                371 assertions, 0 failures
tests: 371 assertions, 0 failures
test.sh: OK                                                    exit 0

$ bash scripts/test.sh bc14_hud      # same suite, fixes reverted on purpose
test_bc14_hud.gd                365 assertions, 18 failures
tests: 365 assertions, 18 failures
test.sh: FAILED (exit 1)                                       exit 1

$ bash scripts/test.sh
tests: 29,579 assertions, 0 failures
test.sh: OK                                                    exit 0

$ bash scripts/test.sh architecture
test_architecture.gd            478 assertions, 0 failures
tests: 478 assertions, 0 failures
test.sh: OK                                                    exit 0
```

One intermediate full run, while BC1.5 was still writing `test_bc15_policy.gd`, reported failures in
that file. It is a parallel lane's file and was not touched. The final run above is green, and
`bash scripts/test.sh bc15_policy` passes 194 assertions on its own.

## 4. Acceptance checks

| Acceptance item | Evidence |
|---|---|
| Fake session switches tabs | `test_seven_named_tabs_switch_through_the_session` — seven ids in DESIGN order, press `roofs`, one `select_tab` intent with `{"tab_id": &"roofs"}` |
| Leaves room for a drag on the camera canvas | `test_pointer_passes_over_the_camera_canvas` — root IGNORE, panels STOP, centre and a 400 × 200 area free, no full-screen shield |
| Choose a story | `test_story_navigation_lists_and_selects_stories` — three rows, height and `linked` words, `select_story` with `{"story_id": &"story_b"}`; `test_a_deferred_story_pick_is_not_undone_by_the_stale_snapshot`; `test_a_refused_story_pick_falls_back_to_the_snapshot`; `test_a_fresh_session_does_not_inherit_the_old_pick` |
| Update cost | `test_running_cost_updates_and_apply_ends_the_session` — label equals `HudFormat.format_money(1_250_000)`, re-reads after `editor_state_changed` |
| Send undo and apply | `test_undo_redo_state_and_keyboard_shortcuts` (`undo`/`redo`, Ctrl+Z and Ctrl+Shift+Z), `test_running_cost…` (`apply_lot` with `{"quote_revision": 5}`) |
| Enter and leave without intercepting world input over empty space | `test_pointer_passes_over_the_camera_canvas` and `test_real_pointer_events_pass_between_chrome_and_world` — a pushed click reaches the lower Control at the free centre and is consumed over the catalog and top bar; no unhandled-input processing while unbound; a refused close keeps the session open |
| A session freed behind the caller | `test_a_freed_session_closes_the_shell` and `test_a_null_session_reference_releases_the_keyboard` — the shell hides on the next frame and releases Esc / Ctrl+Z instead of showing a dead draft or keeping the keys |
| Host inert with no session | `test_host_registers_…` — hidden layer, hidden panel, no key capture, a null or non-session object is refused |
| Separate layer survives a hidden district HUD | `test_hud_root_mounts_the_creator_outside_the_district_layer` — host is not inside the district CanvasLayer, draws above it, and stays visible after `district.visible = false` |
| Seven named tabs and clear tool states | `test_seven_named_tabs…`, `test_tool_states_come_from_the_snapshot_catalog` — selected ink tile, disabled fence tile with a reason, tool readout |
| Usable empty states | `test_every_tab_shows_a_usable_empty_state_until_its_tools_land` — all seven name their module and invent no tiles |
| Keyboard focus, tooltips, readable status | `test_a_focused_tool_tile_activates_with_the_keyboard` (a pushed Enter sends `select_tool`), focus modes asserted, shortcut tooltips asserted, `test_secondary_copy_clears_the_contrast_floor_on_the_glass` (12 px ≥ 4.5:1, 10/11 px ≥ 5.5:1 on the glass sampled from frame 30 and on the flat fallback over white, green and dark backdrops) |
| Responsive layout | `test_layout_holds_at_laptop_and_desktop_sizes` — 1280 × 720 and 2560 × 1440: inside the viewport, no panel overlap, free centre, catalog 420…760 px wide |
| No layer violation | `test_the_creator_folder_imports_no_system_or_data_script` plus `scripts/test.sh architecture` |

The context block and issue list are read-only in this shell. Property editing is BC4.5's
`set_property` intent, not BC1.4.

## 5. Requested key and call surface (for approval)

This is the DESIGN.md seam, recorded here because the integrator owns
`docs/CONTRACT-REQUESTS.md` and the first serial gate has not run.

**ServiceLocator key:** `&"building_creator_hud"` -> `BuildingCreatorHudHost` (CanvasLayer 40).

**Host (BC1.4):**

```gdscript
const SERVICE_KEY := &"building_creator_hud"
const HUD_LAYER := 40
static func find_registered() -> BuildingCreatorHudHost
static func ensure(anchor: Node = null) -> BuildingCreatorHudHost
func bind_session(session: Object) -> bool
func unbind_session() -> void
func get_session() -> Object
func is_bound() -> bool
func refresh() -> void
func submit(action: StringName, payload: Dictionary = {}) -> bool
func get_hud() -> BuildingCreatorHud
func layout_for_size(viewport_size: Vector2) -> void
```

**Session surface consumed (DESIGN.md, unchanged):**

```gdscript
func get_editor_snapshot() -> Dictionary
func request_editor_action(action: StringName, payload: Dictionary) -> bool
signal editor_state_changed        # the host accepts 0, 1 or 2 arguments
```

**Snapshot fields consumed:** `session_mode` (`studio` | `live_lot`), `tab_id`, `tool_id`, `story_id`,
`stories`, `selection`, `catalog`, `issues`, `estimated_cents`, `apply_quote`, `can_apply`,
`can_undo`, `can_redo`, `dirty`. Missing fields read as empty or false; no field is required.

`stories` accepts a dictionary row (`id`, `label`, `height_m` / `height`, `linked` / `is_linked`), a
bare id, or a number. `catalog` accepts `{tab_id: [rows]}` or a flat array with a `tab` key; a row is
`{id, label, icon, available, hint}`. `selection` is `{kind, label, rows: [{label, value, tone}]}`.
`issues` is `[{severity: "advisory" | "blocking", reason}]`. `apply_quote` is
`{total_cents, revision}`.

**Intents sent (all named in DESIGN.md):**

| Intent | Payload |
|---|---|
| `select_tab` | `{"tab_id": StringName}` |
| `select_tool` | `{"tool_id": StringName}` |
| `select_story` | `{"story_id": StringName}` |
| `undo`, `redo`, `save_template`, `save_and_place`, `request_close` | `{}` |
| `apply_lot` | `{"quote_revision": int}` |
| `acknowledge_advisories` | `{"quote_revision": int}` |

`set_property` is reserved but not sent: this shell has no property editor (BC4.5 owns it). Unknown
actions are never emitted by the HUD; the session still owns the clean refusal of a malformed
payload.

## 6. Proposed contract request (skills/01 §11 format)

```markdown
### CR-nnn — Building Creator HUD service key and session surface
- Requested by: lane H (BC1.4)
- Why: the Studio hides the district HUD, so the creator needs its own CanvasLayer and a
  late-bound handle. DESIGN.md names the seam but the key is not in contract §9 yet.
- Proposed signature:
    ServiceLocator key &"building_creator_hud" -> BuildingCreatorHudHost
    func bind_session(session: Object) -> bool
    func unbind_session() -> void
    Session: get_editor_snapshot() -> Dictionary,
             request_editor_action(action: StringName, payload: Dictionary) -> bool,
             signal editor_state_changed
    Intents: select_tab, select_tool, select_story, undo, redo, save_template,
             save_and_place, apply_lot, request_close, acknowledge_advisories
    Payloads: tab_id / tool_id / story_id / quote_revision as above.
- Fallback used meanwhile: the host is still reachable through
  HUDRoot.get_building_creator_host() and BuildingCreatorHudHost.find_registered(); dropping
  the one ServiceLocator.register() call in _register() changes no call site.
- Blocks: BC2.1 Studio binding; BC4.5 catalog controls; BC6.3 lot workflows.
```

Secondary naming choices that need a nod, not a new key: `apply_lot` and
`acknowledge_advisories` carry `quote_revision`; `select_story` carries `story_id`. The host treats
an ending intent (`request_close`, `save_and_place`, `apply_lot`) as closed only when the session
returns `true`.

## 7. Interface handoffs

**BC2.1 (Studio integration).** Create one session object with the three members above. When the
Studio opens, call `BuildingCreatorHudHost.find_registered().bind_session(session)` or
`HUDRoot.open_building_creator(session)`. Publish `stories`, `catalog`, `selection` and the quote in
the snapshot shapes above. If the Studio closes through its own Esc or close button (not through
`request_close`), call `unbind_session()` there. If the session is freed without that call, the host
hides itself on the next frame, but the explicit unbind is still the clean path. The Studio already
hides `%HUD`, and the creator layer stays visible.

**BC4.5 (catalog and controls).** Add rows to the snapshot `catalog`; the HUD needs no edit for a new
tool. `set_property` is the reserved intent for a property editor; it is not implemented in BC1.4.

**BC6.3 (lot workflows).** The shell already shows the live-lot quote, `can_apply`, advisories and
`apply_lot`. Template and pool controls belong in the Templates tab rows.

**Integrator.** Resolve the CR above at the first serial gate. The full suite and the architecture
suite are green on the current checkout after the fix pass; the worktree is not clean because the
user's HUD work and the sibling Wave 1 files are present, and none of those were changed here.

## 8. Visual evidence (windowed)

```
"$(bash scripts/godot.sh)" --path . res://ui/building_creator/creator_preview.tscn \
  --write-movie /tmp/bc14_shots/frame.png -- --frames=22 --empty-tab
```

The preview mounts Main, hides `%HUD` exactly as the Studio does, binds a fake live-lot session and
records with the real Vulkan Forward+ renderer. `--frames=22` records, frees the preview tree and
quits, so the run exits clean. The final observed run wrote 34 PNG frames and a `frame.wav`, exit 0,
with no `ObjectDB` leak warning. Frame 33 (the last PNG) is blank because the tree is freed before
quit; frame 30 is the readable final state.

A first capture (24 frames) at 1600 × 900 showed the Structure state. That folder was overwritten
by a later Roofs / `--empty-tab` run, so the Structure frame cannot be re-checked now; this list is
what that capture showed:

- top bar flush with the top edge inset 16 px: cottage glyph, **Building Creator**, subtitle
  “Live lot · draft, not applied”, ink **Live lot** chip, **TOOL Block**, estimated
  **§ 48,250**, undo/redo/close icons;
- right panel: CONTEXT / BLOCK / “Block 2 · 8.0 × 6.0 m”, height 2.80 m, floor area 48.0 m² in
  green, setback 0.4 m short in amber, two “Warning:” lines, STORIES 1–5 with 2 selected and 3–4
  marked “linked”, APPLIED CHARGE § 51,200 / Quote revision 7, then Acknowledge advisories, Save to
  Library and the ink Apply to district button;
- catalog: seven pills (Structure … Templates) on one row, Structure active, hint “Blocks and walls
  draw the exterior shell.”, tiles Block (selected, ink), Wall, Half wall, Fence (light, disabled);
- the centre of the screen is world only; the shell does not cover it;
- pearl glass is legible over the green terrain and the blue sky; this frame uses the blur chain.
  The fallback is measured, not photographed: `test_secondary_copy_clears_the_contrast_floor_on_the_glass`
  composites the shader's flat pearl fill (0.90–0.94 alpha) over white, green and dark backdrops and
  holds the 12 px copy to 4.5:1 and the 10/11 px copy to 5.5:1. An earlier wording said the headless
  contrast test proved the fallback; it proves the ink against the composite, not the render.

The final capture above is the Roofs state (frame 30): the same chrome and side panel, the tool
readout at **No tool**, the Roofs pill in ink, the icon, “Roof tools are not connected yet” and
“Gable, hip, flat and parapet roof pieces appear here.” The previous Structure tool is not claimed.

**Post-fix re-shoot (B4).** The same command into `/tmp/bc14_shots5`, 34 frames, exit 0. Frame 30
at 1600 × 900 shows the empty-state body and the tab hint in `INK_800`: the “Gable, hip, flat and
parapet roof pieces appear here.” line reads as navy over the green terrain that shows through the
glass, where it was faint `TEXT_500` grey before. Measured on that still with Pillow, ink against
the glass it sits on:

| copy | ink | glass | ratio |
|---|---|---|---|
| empty body 12 px | `(15,44,77)` | `(157,174,155)` | 6.02:1 |
| tab hint 11 px | `(18,47,79)` | `(192,205,219)` | 8.41:1 |
| context row 11 px | `(18,47,79)` | `(196,208,220)` | 8.67:1 |

The same 12 px line on that glass measured 2.24:1 before the fix.

Not seen in a window: 1280 × 720 and 2560 × 1440. Movie Maker forced the project's 1600 × 900 window
size; those two sizes are covered by the layout assertions, and the exact windowed check for the
integrator is to open `creator_preview.tscn` at those resolutions. The screenshots are in the system
temp folder, not committed.

## 9. Known gaps

- `set_property` is not sent; BC1.4 has no property editor. It is listed for BC4.5.
- Story add, duplicate, delete, isolate and link/detach are not in this shell. BC1.4 asks for story
  navigation; those operations belong with BC4.5/BC2.1.
- The HUD does not reverse the story order; it renders the snapshot order. The session owns
  top-first presentation.
- `acknowledge_advisories` has no “already acknowledged” flag. The button shows while an advisory
  issue and a quote exist; the session must clear the issue or raise the revision.
- A session without `editor_state_changed` binds with a warning and refreshes only on submit. The
  documented contract includes the signal; a minimal test double still drives the shell.
- A tool id that belongs to another tab reads as **No tool** once any catalog row exists. An early
  catalog-less session keeps the humanised id.
- If the Studio hides or closes while its session object is still alive, it must call
  `unbind_session()`; a freed session is detected and releases the keys, but a live hidden one is
  the owner's call.
- Follow-up for BC4.5: split the 1,314-line shell into top-bar, catalog and context widgets when the
  property editor lands. `CreatorToolTile` stays separate because `ui/widgets/tool_tile.gd` is outside
  this lane's grant and has no unavailable or focus-ring state.
- Windowed evidence is one size (1600 × 900); the other two sizes are headless layout assertions.
- `ui/HUDRoot.tscn` is unchanged, for the CanvasLayer reason in §2.
