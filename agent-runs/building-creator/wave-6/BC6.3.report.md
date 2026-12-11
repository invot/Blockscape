## BC6.3 — Lot editing, templates and district pool: report

- Lane: H (Building Creator Wave 6)
- Baseline verified: `d2200a8`, tag `creator-wave-6-start`
- Writes: only the BC6.3 grant (`ui/building_creator/**`, `ui/inspector/inspector_card.gd`,
  `ui/building_pool/**`, `tests/test_bc63_hud_workflows.gd`, `agent-runs/building-creator/wave-6/**`).
  No Git operations. Sibling changes left intact.
- `ui/flyout/flyout_content.gd` was inside the grant and is deliberately **not** edited — see §7.

### 1. Files created

| File | What it is |
|---|---|
| `ui/building_creator/creator_live_block.gd` | `CreatorLiveLotBlock`: Studio estimate vs current charge, retained value, one-line price rule, line-item breakdown, quote status in words, Edit the shell / Move building / Lot boundary, armed move/boundary feedback with a stop label, `DEFAULT_ACTIONS` fallback |
| `ui/building_creator/creator_templates_panel.gd` | `CreatorTemplatesPanel`: browse pills, elevation pills, Shared/Custom openings, colorway swatches, Save / Duplicate / Community pool (Save and the pool stay reachable with an empty library), empty-library state |
| `ui/building_pool/building_pool_panel.gd` | `BuildingPoolPanel`: allowed-design list with per-entry switch and remove, template/elevation/colorway choosers, scope chips, Include, two-press Clear, rows handed in by the HUD as the library fallback, empty-state explanation |
| `ui/building_pool/building_pool_host.gd` | `BuildingPoolHost` (CanvasLayer 41, ServiceLocator key `&"building_pool"`): mounted by the Templates button and by `building_pool`, Esc closes, card fitted to content |
| `tests/test_bc63_hud_workflows.gd` | 20 tests, 238 assertions, local producer-neutral fakes |
| `ui/building_creator/dev/live_lot_probe.gd` + `.tscn` | windowed verification scene (not referenced by Main), same pattern as `studio_probe` |
| `agent-runs/building-creator/wave-6/BC6.3.*.png` (6) | visual evidence, listed in §4 |
| generated `.uid` sidecars for the new scripts | Godot 4.8 imports |

### 2. Files edited

| File | Change |
|---|---|
| `ui/building_creator/building_creator_hud.gd` | live-lot block and Templates surface wiring; `_sync_live_block`, `_live_block_data`, `_live_target`, `_price_note`, `_quote_status`, `_stale_reason`, `_apply_gate`; catalog grows to the full Templates surface and hides the tool strip there; templates-specific tab hint; `note_refused_action` / `reset_live_review`; primary payload gains `confirm_quote_change`; the Community pool button mounts its host and hands it `templates.rows` |
| `ui/building_creator/building_creator_hud_host.gd` | resets the review flag on bind; forwards a refused `apply_lot` to `hud.note_refused_action(action)` |
| `ui/inspector/inspector_card.gd` | `EditOnLot` footer entry for `parcel` and `building` targets, emitting `EventBus.action_requested(&"edit_live_lot", target)`; hidden for other kinds and when the target declares its own `edit_live_lot`; excluded from `get_action_buttons()` |

No `ui/` file imports a `systems/` script; every district contact is `ServiceLocator` + duck-typed calls.

### 3. Commands run (final tree)

```
bash scripts/check.sh              -> exit 0, "check: 352 scripts, 0 parse failures"
bash scripts/test.sh bc63_hud_workflows -> exit 0, 238 assertions, 0 failures (20 tests)
bash scripts/test.sh               -> exit 0, "tests: 37448 assertions, 0 failures"
bash scripts/test.sh architecture  -> exit 0, 623 assertions, 0 failures
windowed probe (below)             -> exit 0, 37 PASS / 0 FAIL
```

Every run used a fresh `APPDATA` (`mktemp -d /tmp/bc63-*`) and `scripts/godot.sh`.

Failures seen and fixed while building (all in this lane):
- Parse gate: `CreatorTemplatesPanel.is_connected()` shadowed `Object.is_connected(StringName, Callable)`;
  renamed to `is_library_connected()`.
- Own tests: the Apply gate consulted `can_apply` before the specific stale/unacknowledged states
  (button said "Apply to district" instead of the next step); one fixture was missing its
  `templates` block. Both fixed in the implementation/test, not by weakening assertions.
- First full run, with sibling lanes mid-write: `test_bc41_tools` 1 failure (BC6.1's new template
  rows in the session catalog) and `test_bc64_creator_integration` 8 failures (BC6.4's own
  transaction fixtures). Both lanes updated; the final full run above is green.
- Mid-review the shared parse gate went red on `tests/test_bc61_workflows.gd` (sibling file,
  transient while BC6.1 edited it). Not touched; retried after that lane's update: 0 parse failures.

### 4. Windowed check — RUN

```
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 \
  res://ui/building_creator/dev/live_lot_probe.tscn      # exit 0, 37 PASS / 0 FAIL
```

The probe instantiates the real `scenes/Main.tscn` (real theme, blur chain, district services),
binds the real `BuildingCreatorHudHost` to a fake live session whose snapshot and quote follow the
BC5.1/BC6.1 shapes, then drives it by button press. The pool card is opened by pressing the
Templates tab's own "Community pool…" button, so the production mount path is what gets captured:

| Frame | Observed |
|---|---|
| `BC6.3.live-lot.wide.png` (1600 x 900) | "Live lot · draft, not applied" badge; right column reads PARCEL / Commercial lot / warning, LIVE LOT 12 × 30 m lot, Studio estimate § 52,000, Current charge § 10,400 (bold), Value you keep § 41,600, the one-line price rule, PRICE BREAKDOWN Construction § 8,000 + Site grading § 2,400, "1 warning needs your OK before Apply.", Edit the shell / Move building / Lot boundary; footer "Accept warnings (1)" enabled and Apply disabled reading "Accept warnings first" |
| `BC6.3.live-lot.compact.png` (1280 x 720) | the same canvas at scale 0.8; every panel ends inside the frame, prices and warnings still legible, no clipped rows |
| `BC6.3.live-lot.review.png` | after Accept + a session-refused Apply: warning line gone, "The quote changed. Check the new price, then apply again." in the warning ink, Accept gone, primary button enabled reading "Confirm new price" |
| `BC6.3.templates.png` | Templates tab: "Choose a design, then its elevation, openings and colorway."; LIBRARY Cozy cottage / Corner workshop, summary "Cozy cottage · 2 elevations · 2 colorways"; ELEVATION Side elevation chosen; OPENINGS Custom chosen; COLORWAY Slate swatch ringed; Save changes / Duplicate elevation / Community pool… all on screen |
| `BC6.3.pool.empty.png` | pool card top centre: "No designs are allowed yet", "Automatic growth skips every vacant lot until you include at least one design below. Your treasury and the manual Build tools are unaffected.", footer "No designs included · growth stays idle" |
| `BC6.3.pool.png` | the real district pool after Include, opened from the Templates button: the session's own two designs are listed, entry "Cozy cottage — every elevation and colorway" with switch and remove, Whole template scope, "Included the whole template.", "1 design included · growth uses them in a stable order" + Clear pool |

What this check does **not** prove: BC6.1's own route (`edit_live_lot` → `StudioLotContext`) was not
available to press, so the probe binds the host directly. The district HUD is therefore still
visible under the creator panels in these frames (its scenario card and Terraform sheet show at the
edges); the Studio route hides that layer. Keyboard tab order and pointer bleed are asserted
headless, not captured: the frames do not show a distinct focus ring.

### 5. Interface handoffs

#### 5.1 Snapshot keys the HUD now reads (all optional, all additive)

- `apply_quote`: `estimated_cents`, `charge_cents` (or `total_cents`), `retained_cents`,
  `items` `[{id,label,cents}]`, `blocking` `[{code,reason}]`, `unacknowledged` `[{code,reason}]`
  (or an int count), `stale` / `site_stale` + `reason` / `site_reason`, `affordable`, `can_apply`,
  `is_noop`, `kind`, `revision`.
- `lot_actions`: `[{id, label, hint, enabled, tone, action, payload}]`. Missing → the three defaults.
- `live_target`: `{label|name, meta|summary}`; otherwise the selection label plus `lot`.
- `lot`: `bounds` (Rect2) or `width`/`depth` (or `size_x`/`size_z`) or `area_m2`.
- `templates`: `rows` (BC4.3 `list_templates()` shape), `selected_id`, `variant_id`, `colorway_id`,
  `layout` (`shared`|`custom`), `can_save`, `can_duplicate`, `dirty`, `empty_text`.
  Missing/not an Array of rows → the Templates tab keeps its catalog tiles (pins BC4.5).
- `issues` (advisory count still supplies the accept control when a quote publishes no
  `unacknowledged` list — keeps BC1.4 green).

#### 5.2 Intents sent through the HUD's frozen `intent(action, payload)`

`select_tab {tab_id}`, `lot_action {action_id}` (defaults `move`, `boundary`), `acknowledge_advisories`,
`apply_lot` (+ `confirm_quote_change: true` on the first Apply after a refusal), `open_template
{template_id}`, `select_variant {template_id, variant_id}`, `set_opening_layout {template_id,
variant_id, layout}`, `select_colorway {template_id, colorway_id}`, `save_template {}`,
`duplicate_variant {template_id, variant_id}`.

#### 5.3 Approved action bus

- `edit_live_lot` with the inspector's own target **Object** (the parcel or the building instance
  the card is bound to), from `ui/inspector/inspector_card.gd`; `BuildingRoot` reads it as an Object
  and falls back to the current selection.
- `building_pool` with `null`, from any lane; the host listens and opens. The Templates panel's own
  "Community pool…" button mounts the same host directly and hands it the session's library rows,
  so the pool is reachable without a flyout listener.

#### 5.4 District services (read only, duck-typed)

- `ServiceLocator.get_service(&"parcels")` → `get_building_pool()`; the panel calls `get_entries()`,
  `add_entry(template_id, variant_id, colorway_id)`, `set_entry_enabled(entry_id, enabled)`,
  `remove_entry(entry_id)`, `clear()` — each guarded by `has_method`.
- Library, in order: a `Callable` passed to `open_pool(parcels, library)`; a `&"building_library"`
  or `&"blueprint_library"` service with `list_templates()`; the rows handed in by the HUD's
  `set_template_rows()` from the session's `templates.rows`. Only when all three are empty does the
  panel state that no library is connected.
- The host registers `&"building_pool"` and unregisters only itself.

#### 5.5 Test/probe seams

`BuildingCreatorHud.get_live_block()`, `get_templates_panel()`, `note_refused_action()`,
`reset_live_review()`; `BuildingPoolHost.find_registered()/ensure()/open_pool()/close_pool()/is_open()/get_panel()/get_root_control()`;
`CreatorLiveLotBlock.get_estimate_text()/get_charge_text()/get_item_texts()/get_status_text()/get_mode_note_text()`;
`CreatorTemplatesPanel.is_library_connected()/get_template_count()/...`;
`BuildingPoolPanel.get_pool()/get_pool_count()/get_empty_text()/get_entry_ids()/get_status_text()/...`.

### 6. Contract requests (skills/01 §11 format; additive, nothing frozen changed)

```
### CR — ParcelManager needs a published pool accessor for HUD readers
- Requested by: lane H (BC6.3)
- Why: the Community pool editor reads the district's allowed-design pool through ServiceLocator
  (ui/ may not import systems/); BC5.3 already implements the method but §13 does not name it.
- Proposed signature: func get_building_pool() -> DistrictBuildingPool   # ParcelManager
- Fallback used meanwhile: duck-typed call with has_method; without it the panel shows the
  "district not loaded" empty state and Include is disabled.
- Blocks: nothing (BC5.3 ships the method).
```

```
### CR — live-lot edit intents on the creator session
- Requested by: lane H (BC6.3)
- Why: the live block needs one named route for "move building" and "edit lot boundary".
- Proposed signature: intent &"lot_action" with payload {action_id: &"move" | &"boundary"}
- Fallback used meanwhile: the HUD forwards whatever rows a session publishes in `lot_actions`
  (id/label/action/payload) unchanged, so BC6.1 can name its own action without a HUD edit; the
  two ids above are only the default rows shown when `lot_actions` is absent.
- Blocks: nothing.
```

### 6b. Live-lot mode feedback (audit follow-up)

BC6.1's `StudioLotContext` publishes `move_mode`, `boundary_mode`, `boundary_staged` and `moving`.
The block now names the armed mode ("Move mode: drag the shell…"), turns the default Move/Lot
boundary controls into "Stop moving"/"Stop boundary", and restores the labels when the mode ends.
A published `lot_actions` list keeps its own labels. The staged-outline and relocation-preview
states get their own sentence, so a press never reads as a no-op.

### 7. Flyout row — exact integrator diff (not applied)

`tests/test_hud_binding.gd` pins the Community / District tab at 6 rows and is outside this grant,
so adding the row here would break the shared gate. The pool is discoverable and reachable from the
creator's Templates tab today ("Community pool…"). The integrator can add the seventh row and bump
that pin:

```gdscript
# ui/flyout/flyout_content.gd, in community_tabs()'s district_rows, after `hoa_rules`:
		_tile(
			&"building_pool",
			"Allowed pool",
			&"ti-grid-dots",
			{},
			"Choose which designs automatic growth may build",
			launch_action_id(&"building_pool")
		),
```

`launch_action_id` already strips to the action the drawer emits, and `BuildingPoolHost` listens for
`building_pool`, so no other change is needed.

### 8. Known gaps / remaining work

- Integrated route not exercised here: inspector `Edit the Lot in Studio` / `Edit Building on Lot` →
  BC6.1's live session → this block. Integrator check: select a parcel, press the entry, confirm the
  price block above appears, apply once, confirm the district changes exactly once.
- The live-session intents (`select_tab`, `lot_action`, `apply_lot`) were proven against the test /
  probe fake, not against `StudioLotContext` itself; its `lot_action(move|boundary|cancel|restore)`
  seam matches the payloads this lane sends.
- The pool's rows come from the session's `templates.rows` until a shared library service registers;
  if BC6.1 changes that block shape, the pool card lists nothing and says so (the Templates tab
  would notice first).
- The inspector entry is proven headless only (label, routing payload, hidden for other kinds, no
  duplicate when declared, parcel with `[]` still shows 0 action buttons); no windowed capture.
- Hover styling comes from the shared theme and was not captured; keyboard tab order, focusability
  and pointer bleed are asserted in the headless suite.
- The pool editor writes in-memory state through the real `ParcelManager`; persistence and the
  failed-apply invariants belong to BC5.3 / BC6.4 and were not re-tested here.
- Clearing the pool is a two-press confirmation; there is still no undo for a cleared pool.
- Screenshots are 1600 x 900 and 1280 x 720 windows of the fixed 1600 x 900 canvas; no narrower
  aspect was captured (the pool card falls back to `viewport.x - 32` below 760 px by code).
