## BC6 — HUD routing review: Community → District → Allowed Pool

- Workspace: `D:/projects/Blockscape-creator` (Git Bash `/d/projects/Blockscape-creator`), engine
  `4.8-beta3` from `scripts/godot.sh`, a fresh `APPDATA` for every run (`/tmp/bc63rev*`).
- Read-only review. No production file was created or edited, no Git write, no nested agent.
  `D:/projects/Blockscape` was never opened. Only `agent-runs/building-creator/wave-6/**` and the
  scratch folder `shots/bc63-hud-routing/**` are new.
- Method: read the BC6.3 files against the frozen seams (skills/01 §13) and the BC6.1 producer
  (`StudioLotContext`, `BuildingRoot`), ran the pinned gates, then ran one scratch probe that uses
  the same autoloads and district service as the game. The probe is the reproducer for §3.

**Result: the BC6.3 headless gates are green and pin persistence works. Discoverability does not.
The district has no route to the Allowed Pool, and the approved `building_pool` action has no
listener until the Studio mounts it. Six findings and one minor mismatch follow.**

### 1. Gates (real output, final tree)

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 352 scripts, 0 parse failures` | **0** |
| `bash scripts/test.sh bc63_hud_workflows` | `test_bc63_hud_workflows.gd 238 assertions, 0 failures` | **0** |
| `bash scripts/test.sh inspector` | `test_inspector.gd 312 assertions, 0 failures` | **0** |
| `bash scripts/test.sh hud_binding` | `test_hud_binding.gd 580 assertions, 0 failures` | **0** |
| `bash scripts/test.sh architecture` | `test_architecture.gd 623 assertions, 0 failures` | **0** |
| Scratch probe (§3) | `probe: 19 PASS, 0 FAIL` | **0** |

Probe command (headless, its own `APPDATA`):

```bash
cd /d/projects/Blockscape-creator
export APPDATA=$(mktemp -d /tmp/bc63rev-XXXX)
"$(bash scripts/godot.sh)" --headless --path . -s res://shots/bc63-hud-routing/entry.gd
```

The gate suite does not cover any item in §3. It calls `pressed.emit()` and reads text; the
community test pins the row count and four titles but never asserts that a pool row is absent. No
test mounts the host before the Studio, and none closes a session with the card open.

### 2. Routes, as found

| Route | Status |
|---|---|
| Community → District → *(row)* | **Missing.** `FlyoutContent.community_tabs()` has six rows: two stats, Terraform, Finances, Local laws, HOA rules. No `building_pool` row exists in `ui/flyout/`, so there is nothing to press. |
| `EventBus.action_requested(&"building_pool", null)` | **Dead until the Studio opens once.** The only `BuildingPoolHost` mount is the Templates button (`ui/building_creator/building_creator_hud.gd:2274`, `BuildingPoolHost.ensure()`). With no host, the emit reaches no listener and shows nothing. |
| Studio → Templates → "Community pool…" | **Works.** The button mounts the host, hands it `templates.rows` and opens the card on layer 41 (probe: host registered, card open, design listed). |
| Inspector → "Edit Lot in Studio" / "Edit Building on Lot" | **Wired.** `ui/inspector/inspector_card.gd` emits `edit_live_lot` with the bound parcel/building `Object`; `BuildingRoot` accepts `ZoneParcel` and `BuildingInstance` (`systems/building_editor/BuildingRoot.gd:58`, `_is_live_target`). Inspector suite 312/0. |

### 3. Findings

Each finding is reproduced by the probe unless it says "code only". The probe mutates no file and
no save; it builds its own district pool and frees every node it adds.

#### F1 — Community → District has no Allowed Pool row (discoverability dead end)

- Evidence: probe printed
  `Community/District rows: ["stat:Population", "stat:Parcels", "terrain", "finances", "local_laws", "hoa_rules"]`.
  `ui/flyout/flyout_content.gd:177-205`. The string "Allowed pool" / "Allowed Building Pool" does
  not appear anywhere under `ui/flyout/`.
- Reproduction: open the district, Community sheet, District tab. Six rows, no pool.
- Impact: a player who has never opened the Studio cannot find the pool. The BC6.3 acceptance line
  ("a new player can discover the entry points") is only met from inside the creator.
- Why the lane did not add it: the report is correct that `tests/test_hud_binding.gd:334` pins the
  tab at six rows (`check_eq(district.size(), 6, ...)`). That test is outside lane H's grant.
- Suggested fix (integrator, not this lane): add the seventh `_tile(&"building_pool", "Allowed
  pool", &"ti-grid-dots", {}, …, launch_action_id(&"building_pool"))` row, bump that pin to 7, and
  mount the host at startup first (F2).

#### F2 — the `building_pool` action is inert without a Studio session

- Evidence: probe `BuildingPoolHost.find_registered() == null` before the emit; the connection
  count of `EventBus.action_requested` is unchanged by the emit; `0` toasts reached the player.
  `BuildingPoolHost` is constructed only in `building_creator_hud.gd:2274` (plus tests and the
  windowed probe). Nothing in `scenes/Main.gd`, `HUDRoot` or `scenes/Main.tscn` mounts it.
- Reproduction: start the game, emit `building_pool` (or add the F1 row as-is and press it).
- Impact: adding the district row alone produces a button that does nothing. This is the exact
  "approved action bus" route BC6.3 §5.3 claims, so the claim holds only after the Studio has
  opened the pool once.
- Suggested fix: mount one `BuildingPoolHost.ensure()` from `HUDRoot._ready()` (cheap, inert while
  closed), or have the creator host mount it on bind. Keep the emit as the single entry point.

#### F3 — the card keeps the last session's library when a new session has none

- Evidence: probe prints `a session with no templates still lists tpl_a: true`. Cause:
  `_on_pool_requested` calls `set_template_rows(raw)` only when `raw` is a non-empty array
  (`building_creator_hud.gd:2277-2280`), and `BuildingPoolPanel._library_rows()` falls back to
  `_fallback_rows` when no provider or service exists (`building_pool_panel.gd:248-263`). The
  fallback is never cleared.
- Reproduction: session A publishes two designs; open the pool; close; bind a session whose
  `templates.rows` is `[]`; reopen from Templates. A's designs are listed and can be pinned.
- Impact: the card states a library that the open session does not have, and a pin can be created
  for an id that is not in the current library (the pool accepts any valid id). Growth then pins a
  design the player cannot see or open.
- Suggested fix: call `set_template_rows(raw)` on every open, and let an empty array clear the
  fallback rows (`_rows`, `_selected_template`). The empty-state text already exists.

#### F4 — a full pool grows the card off the screen; there is no scroll

- Evidence: probe with 20 entries at a 1280 × 720 window printed
  `card height 979.0, content needs 979.0, card bottom 1075.0, last entry bottom 789.0, viewport 720`.
  `layout_for_size` computes a 688 px height, but `Control.size` cannot go below
  `get_combined_minimum_size()`, so the clamp has no effect. The card has no `ScrollContainer`.
- Reproduction: include 20 designs, reopen the pool on a 720 px window. The 20th entry is already
  below the screen, and Include / Clear pool are lower still. On the 1600 × 900 canvas (868 px of
  room) the same card is 979 px, so this is not a laptop-only case.
- Impact: the controls that add pins, clear the pool and state the count become unreachable. The
  exact entry count depends on the library row count; 20 entries already overflow both canvases,
  and the probe prints the empty card at 440 × 366, so the limit is roughly 10–15 designs.
  `MAX_ENTRIES` is 256.
- Suggested fix: put the entries + Include + footer in a `ScrollContainer` with a max height, or
  cap the visible list and add a "… and N more" row.

#### F5 — closing the card drops keyboard focus instead of returning it

- Evidence: probe opened the card from a focused opener. Focus moved to Close (PASS). After
  `close_pool()` the focus owner was `<Object#null>`.
- Impact: a keyboard player loses their place after every visit. The next Tab starts from the first
  focusable control in the tree (district HUD), not the Templates tab.
- Suggested fix: remember the control that opened the card and `grab_focus()` it on close; also
  restore it when the card closes itself on Esc.

#### F6 — the card outlives the Studio session that mounted it

- Evidence: probe opened the pool from a bound creator session, then called
  `unbind_session()`. Result: `the pool card is still open after the session ended: true`.
  `BuildingCreatorHudHost.unbind_session()` only hides its own layer; nothing calls
  `BuildingPoolHost.close_pool()`. The host is on layer 41, above the creator (40) and the Studio
  (30).
- Reproduction: Templates → Community pool… → press Apply (or Close/Esc on the Studio, or a
  refused session). The Studio and its HUD go away; the pool card stays over the district.
- Impact: the card now floats over a live city. Its root control is a full-rect
  `MOUSE_FILTER_IGNORE` (`building_pool_host.gd` `_ensure_root`), so clicks outside the card fall
  through to whatever is under it — by then the district HUD and world input are live again
  (`BuildingRoot._set_district_input_blocked(false)`). Pin edits still write district state. This
  is the one window where pointer leakage has a real target.
  While a Studio session is open the world SubViewport has `gui_disable_input = true`, so an
  outside click appears to hit nothing; I could not observe a hit headless.
- Suggested fix: close the pool when the creator host unbinds (connect `session_unbound`), or make
  the pool root `MOUSE_FILTER_STOP` while open if the card is meant to be modal.

#### F7 — minor, code only: `confirm_quote_change` is sent but never read

- Evidence: the HUD adds `confirm_quote_change: true` on the first Apply after a refusal
  (`building_creator_hud.gd:2251-2256`; test pins it at `test_bc63_hud_workflows.gd:326`).
  `StudioLotContext.apply_lot()` reads only `quote_revision`, `stale`, `is_noop`, `ok`, `can_apply`
  and `affordable` (`systems/building_editor/StudioLotContext.gd:518-571`). The string
  `confirm_quote_change` does not appear in `systems/`.
- Impact: none today. The refreshed snapshot's revision makes the second press apply, so the button
  works. The documented payload key is decorative, and a producer change that keeps the revision
  while the issue set moves would still apply on the second press.
- Suggested fix: read the flag in the producer (refuse a retry when the issue set changed and the
  flag is absent), or remove it from the handoff text so the next lane does not build on it.

Two smaller keyboard notes, code only:

- `BuildingCreatorHud.handle_shortcut()` consumes `ui_cancel`, `undo` and `redo` without checking
  the focus owner or an open card. With the pool open, Ctrl+Z undoes the draft behind the card.
- The pool host wins Esc only because it is mounted after the creator host (Godot delivers
  `_unhandled_input` in reverse tree order). If the F1 row is added and the integrator mounts the
  host at startup, mount order can reverse and Esc would close the Studio first. Handling Esc from
  `_input` (or checking `BuildingPoolHost.find_registered().is_open()` in the creator shortcut
  handler) removes the ordering dependency.

### 4. Pin persistence — works

- Include writes one entry through the real `DistrictBuildingPool`: `{id, template_id:"tpl_a",
  variant_id:"", colorway_id:"", scope:"template", enabled:true}` (probe, 3 PASS).
- `to_state()` → `load_state()` on a fresh pool restores the entry with its id, and a new card lists
  it enabled with the label `Cozy cottage — every elevation and colorway` (probe, 2 PASS).
- The save path is BC5.3's `district_pool` key inside `ParcelManager.save_state()`, and a disabled
  entry keeps its position. Not re-tested here (BC5.3 / BC6.4 own it).
- What the card does **not** do: it never asks for a save, and it does not mark the district dirty.
  There is no dirty flag to set today, so this matches the rest of the codebase; a player who
  quits without saving loses the pin exactly as they lose any other edit.
- A pin whose `template_id` is absent from the current library is labelled with
  `CreatorCatalog.humanize(id)` (for example `Tmpl 07`), not with the saved name — the pool stores
  ids only. That is acceptable but worth knowing when a library card is deleted.

### 5. Inspector entry and dispatch payloads

- One extra footer button, `EditOnLot`, above the frozen action row. Shown for `parcel` and
  `building` kinds only; label varies ("Edit Lot in Studio" / "Edit Building on Lot"); hidden when
  the target already declares `edit_live_lot`; excluded from `get_action_buttons()` so
  `test_inspector`'s counts stay valid.
- Payload: `EventBus.action_requested.emit(&"edit_live_lot", _target)` — the parcel or
  `BuildingInstance` object, not an id. `BuildingRoot` accepts both (`_is_live_target`), and falls
  back to the current selection when the target is null.
- `Relocate` and `Edit Shell in Builder` are unchanged for buildings. A parcel keeps its own
  actions plus the new button.
- Consumer/producer check for the live block: the HUD's defaults send `select_tab {tab_id:
  "structure"}` and `lot_action {action_id: "move"|"boundary"}`. `StudioLotContext` accepts
  `select_tab` (through the session) and `lot_action` (`:327`), and `lot_action` reads
  `action_id` then `action`. That seam matches. `apply_lot` carries `quote_revision` and the
  optional flag in F7.

### 6. Keyboard focus and pointer

- Open: focus moves to the card's Close control (probe PASS).
- Tab order: measured with the engine's own `find_next_valid_focus()` from Close. The chain reaches
  the entry switch, its remove button, the template pill, the three scope pills, both choice pills,
  Include and Clear (probe: `missing []`). Every control in the card is reachable. The probe's tree
  has no other focusable control, so it cannot show where Tab goes after the card; in the real HUD
  the next stop is whatever follows the host's layer, and that is not measured.
- Close: focus is dropped, not returned (F5).
- Esc: closes only the pool today, but the result depends on mount order (see the second note in
  §3).
- Pointer: the card stops its own clicks; the root does not. Clicks outside the card reach the
  layer below by design (host comment). While the Studio is open the world viewport is input
  disabled, so nothing acted on those clicks; with the card orphaned by F6 the district is live
  again.

### 7. Not checked

- Windowed pointer and key events. Headless `Viewport.push_input` delivered no GUI mouse input in
  this review, so a click-through is not observed; the pointer section is geometry plus the host's
  own documented intent, not a recorded hit. This is why F6 says "appears". Exact check for the
  integrator: open a district with one empty lot, Studio → Templates → Community pool…, then click
  the world outside the card and confirm the selection does not change; repeat after pressing Apply
  with the card still open.
- The integrated `edit_live_lot` route (inspector → `StudioLotContext` → the live block) is BC6.1's
  surface; this review only checked the entry button and the payload.
- District/Studio player transactions, save-file writes and apply invariants: owned by the separate
  reviewer.
- No windowed screenshot was taken; the review is routing and state, not visual style.

### 8. Files

- `agent-runs/building-creator/wave-6/BC6.hud-routing.review.md` (this file)
- `agent-runs/building-creator/wave-6/BC6.hud-routing.review.done`
- Scratch, safe to delete after the wave: `shots/bc63-hud-routing/entry.gd`,
  `shots/bc63-hud-routing/probe.gd` (the reproducer for every probe line quoted above).
  Not referenced by the game, the gates or `scenes/Main.tscn`.
- The probe uses a small `get_building_pool()` stub as the `&"parcels"` owner and a plain row list
  as the library, because a scratch script cannot import the BC6.3 test fixtures. The pool object
  it edits is the real `DistrictBuildingPool`, reached through the same duck-typed call the panel
  makes in the game.

### 9. Recommended order for the integrator

1. Mount `BuildingPoolHost.ensure()` once at startup (F2). Without it, F1's row is a no-op.
2. Add the Community → District row and bump `tests/test_hud_binding.gd:334` to 7 (F1).
3. Clear the fallback library on every open (F3) and close the pool on `session_unbound` (F6).
4. Scroll or cap the card body (F4) and restore focus on close (F5).
5. Decide on `confirm_quote_change` with BC6.1 (F7).
