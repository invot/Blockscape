# BC6.3 pool-routing fix — Community → District → Allowed Pool

- Workspace: `D:/projects/Blockscape-creator` (Git Bash `/d/projects/Blockscape-creator`).
- Engine: the pinned `4.8-beta3` from `scripts/godot.sh`. Every run used its own fresh
  `APPDATA` (`/tmp/bc63fix*`).
- Scope: the six findings F1–F6 of `BC6.hud-routing.review.md`, plus the requested proof.
  Writes stayed inside `ui/building_pool/**`, `ui/flyout/flyout_content.gd`,
  `ui/HUDRoot.gd` (one mount and its teardown), `tests/test_bc63_hud_workflows.gd` and
  `tests/test_hud_binding.gd`. No Git write. No edit to `building_creator_hud.gd`,
  `creator_catalog.gd`, `inspector_card.gd`, widgets, themes, or `D:/projects/Blockscape`.
- Scratch verification tooling (not referenced by the game): `shots/bc63-pool-routing/`
  and three screenshots in this folder.

**Result: F1–F6 are fixed and reproduced in the real game. PASS.**

## 1. Files

| File | Change |
|---|---|
| `ui/flyout/flyout_content.gd` | Seventh District row, `Allowed pool` (`id: building_pool`, action `launch:building_pool`, `ti-grid-dots`). |
| `ui/HUDRoot.gd` | One `BuildingPoolHost.ensure()` mount in `_ready` (after the creator host), freed in `_exit_tree`. No other change. |
| `ui/building_pool/building_pool_panel.gd` | Library resolver, visit-scoped row cache, scrolling entry list, fixed include/footer controls, note wording, lifecycle cleanup. |
| `ui/building_pool/building_pool_host.gd` | Focus capture/return, hidden-opener fallback, Esc in `_input`, modal root while open, outside-click dismiss, creator-session teardown, natural-height layout. |
| `tests/test_bc63_hud_workflows.gd` | 5 new tests (stock library, no stale rows, 20-entry scroll + focus, outside click, session end with the key guard) and stricter existing ones. |
| `tests/test_hud_binding.gd` | Pin 6 → 7 rows, the row's action id, one startup-mount test, and pool-host cleanup in `_free_hud()`. |
| `shots/bc63-pool-routing/probe.gd`, `probe.tscn` | Windowed proof against the real `scenes/Main.tscn` at 1280 × 720. |

## 2. Findings

### F1 — no Community → District row

`community_tabs()` now ends with a `_tile` whose action is
`FlyoutContent.launch_action_id(&"building_pool")`. The HUD's existing `launch:` path strips
the prefix and emits the approved `building_pool` action; the drawer closes itself.

Proof: `test_hud_binding` pins 7 rows and the action id. The windowed probe presses the real
`ToolTile` (`id == building_pool`) and the card opens
(`BC6.3.pool-routing.flyout.png`).

### F2 — the action had no listener before the Studio

`HUDRoot._ready()` mounts one host under the scene root (same anchor as the creator host), so
the action works from a new district. The host is inert while closed and freed when the HUD
leaves. A second mount is never made: `ensure()` returns the registered one.

Proof: startup-mount test in `test_hud_binding`; probe "HUDRoot mounts the pool host at
startup" with no Studio session bound.

### F3 — stale rows leaked to a later, empty session

The panel no longer keeps a private fallback that outlives its opener. Resolution order per
refresh:

1. a Callable passed to `open_panel()` (or `set_library_provider()`, sticky until close);
2. the mounted creator session's `templates.rows` — a bound session is authoritative, and an
   empty session answers `[]`;
3. a registered `&"building_library"` / `&"blueprint_library"` service;
4. rows handed in by the opener with `set_template_rows()`;
5. the current read-only template snapshot, `BlueprintLibrary.list_templates()`.

`open_panel()` rebinds the visit, `close_panel()` drops the provider, the opener rows, the
session cache and the snapshot, and `session_unbound` clears the opener rows too. A selected
template that is no longer in the rows falls back to the first current design, so Include can
never point at a deleted design.

The session snapshot is built once per visit (the card is modal), not on every Include press.

The note is source-aware: a bound session with no designs says "This session has no saved
designs yet…", not "The design library is not connected", and the card exposes
`is_library_note_visible()` so tests assert the note is actually shown.

Proof: `test_a_later_empty_session_cannot_read_the_previous_library`; probe lists the 3
shipped stock designs before any Studio and shows no note.

### F4 — a full pool grew past the screen and had no scroll

The entries live in a `ScrollContainer` inside a bare-Control wrapper with a 120 px minimum.
The include controls and the count/Clear footer stay in the fixed column, so they are always
reachable. The host sizes the card to `get_natural_height()`, clamped to
`viewport - TOP_INSET - EDGE`; the scroll takes the remainder. The empty state sits in the
fixed column instead of a 120 px band, so the empty card is compact again.

Measured in the real game at 1280 × 720 (physical):

- 21 entries: natural height 1019, card height 788 logical, bottom **707.2 px** of 720;
- entry list scrolls (`max 626 > page 397`) and the last row is inside the card after scrolling;
- `BC6.3.pool-routing.full.png` shows the scrolled card with Include and Clear still visible.

Focused test: `test_a_full_pool_scrolls_at_1280x720_and_the_opener_gets_focus_back`.

### F5 — closing dropped focus

The host remembers `gui_get_focus_owner()` before the card takes focus and returns it on
close. If the opener was hidden (the flyout closes after a launch row), focus walks forward
to the next visible control **outside the card**, never onto a closing control.

Proof: focused test (visible opener and hidden-opener neighbour), probe "closing returns
focus to the opener", and "focus is not left on a hidden card control" after an outside
click.

### F6 — the card outlived its Studio session

The host connects to the registered creator host's `session_unbound` (locator key, no import)
and closes itself, clears the session rows, and returns the pointer to the district. The
full-rect root is `MOUSE_FILTER_STOP` only while the card is open; a click outside the card
dismisses it and is consumed there. Esc is handled in `_input`, so it wins before the creator
HUD's `_unhandled_input` and before the district.

Proof: `test_a_creator_session_end_closes_the_pool`,
`test_an_outside_click_closes_the_pool_without_reaching_the_district`, and the probe's
sentinel: with no card open the sentinel receives the click; with the card open it receives
nothing; the unhandled Esc count stays 0.

## 3. Gates (final tree)

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 352 scripts, 0 parse failures` | **0** |
| `bash scripts/test.sh bc63_hud_workflows` | `283 assertions, 0 failures` (25 tests) | **0** |
| `bash scripts/test.sh hud_binding` | `589 assertions, 0 failures` | **0** |
| `bash scripts/test.sh architecture` | `623 assertions, 0 failures` | **0** |
| `bash scripts/test.sh` | `37,627 assertions, **1 failure**` | **1** |
| Windowed probe (`shots/bc63-pool-routing/probe.tscn`) | `44 PASS, 0 FAIL` | **0** |

**The one full-suite failure is not this lane's and is not in a granted file.**
`test_contract_requests.gd` reports that one of the two contract requests proposed by
BC6.1 (the live-lot stale-quote review and the Terraform tile) has no valid entry in
`docs/CONTRACT-REQUESTS.md`: first the entries were missing, then one was inserted above
the `## Format` section and parsed under `Resolved` while its status said `open`, and the
latest run still finds no valid entry for it. That file is integrator-owned and was being edited by
another lane while this repair ran; this lane did not edit it or `BC6.1.report.md`, and the
failure reproduced across all three states without any change in this lane. It needs the
integrator to record the two requests once (under `## Open`, both are `open`).

This report deliberately does not repeat the request ids, because the contract test scans
the reports too and would then cite this file for the same integrator-owned gap.

Probe command:

```bash
cd /d/projects/Blockscape-creator
export APPDATA=$(mktemp -d /tmp/bc63-poolfix-XXXX)
"$(bash scripts/godot.sh)" --path . res://shots/bc63-pool-routing/probe.tscn
```

## 4. Windowed proof detail (1280 × 720, real Main)

44 PASS, 0 FAIL:

1. real HUD mounts, pool host mounted at startup, no Studio session visited;
2. Community → District → the real `Allowed pool` tile opens the card;
3. the card lists all 3 shipped stock templates by name, preselects one, Include is enabled;
4. Include writes one pin into the district's real `DistrictBuildingPool`;
5. the pin survives the pool's `to_state()` → `load_state()` round trip and a close/reopen;
6. 21 entries keep the card at 707.2/720 physical and the list scrolls to the last row;
7. opening moves focus to Close; closing returns it to the opener;
8. Esc closes the card and the unhandled-input sentinel sees 0;
9. an outside click closes the card and the sentinel below sees 0 (the same click reaches it
   when no card is open — the control case);
10. ending a bound creator session closes the card and restores the pointer filter.

Screenshots: `BC6.3.pool-routing.flyout.png`, `BC6.3.pool-routing.stock.png`,
`BC6.3.pool-routing.full.png`.

## 5. Seams, boundaries, follow-ups

- **Read-only snapshot vs the service seam.** `BlueprintLibrary.list_templates()` is called
  directly from the panel as the last fallback. That is the requested "current read-only
  template snapshot"; it is the one deliberate exception to the panel's late-bound rule and
  is documented as such. The clean long-term owner is the approved `&"building_library"`
  service (BC6.2/BC7.1), registered at startup. When that exists, delete the direct call; no
  other lane file is needed for the pool itself.
- **Creator key guard.** Both pool files use the literal `&"building_creator_hud"` (a direct
  class reference would close a `BuildingCreatorHud → BuildingPoolHost → creator host`
  class cycle). `test_a_creator_session_end_closes_the_pool` pins the literal to
  `BuildingCreatorHudHost.SERVICE_KEY`, so a rename fails the suite.
- **Two library owners.** The bound creator session is the declared authority; opener rows
  are a fallback for a district with no session. The Templates button still hands its rows
  over, so a future host change keeps working.
- **F7 (`confirm_quote_change`)** is producer-owned (`StudioLotContext`) and was not touched.
- **Integrator contract-request bookkeeping** (the one full-suite failure) is described in §3.
- No change to `building_creator_hud.gd`, `creator_catalog.gd`, `inspector_card.gd`,
  widgets or themes. `ui/flyout/flyout_content.gd` gained only the row; the pinned
  Community District count moved from 6 to 7 in `test_hud_binding.gd`.

## 6. Tests added or tightened

- `test_a_new_district_lists_the_stock_templates_before_the_studio`
- `test_a_later_empty_session_cannot_read_the_previous_library`
- `test_a_full_pool_scrolls_at_1280x720_and_the_opener_gets_focus_back` (incl. hidden opener)
- `test_an_outside_click_closes_the_pool_without_reaching_the_district`
- `test_a_creator_session_end_closes_the_pool` (incl. the creator-key guard)
- `test_hudroot_mounts_the_pool_host_before_any_studio` (`test_hud_binding`)
- Existing pin test now includes the pool's save/load round trip; the pointer test asserts
  `STOP` while open and `IGNORE` after close; the Escape test calls `_input`.
