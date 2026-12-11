## BC6 — Wave 6 player-workflows review: Studio, live lots, templates, persistence

- Workspace: `D:/projects/Blockscape-creator` (Git Bash `/d/projects/Blockscape-creator`), HEAD `d2200a8`.
- Engine: `Godot Engine v4.8.beta3.official.c51ff06e8` from `scripts/godot.sh`.
- Window: a real 1280 × 720 window at `40,40`. The project's 1600 × 900 canvas is scaled 0.8 into it, so the
  responsive layout is the 1600 × 900 layout, not a native 1280 × 720 layout. Every screenshot is 1280 × 720.
- APPDATA: one unique directory, `/tmp/bc6-review/appdata` (`APPDATA=$(cygpath -w ...)`), recreated for the
  journey run and reused by the fresh-process recovery run. Save slot: `bc6review`.
- Read-only: no production file was edited, no Git write, no nested agent. New files are this report, the
  `.done`, `BC6.review-evidence/**`, and the scratch probes under `shots/bc6_review/**` (gitignored).
- Pinned state: the final hash check of the nine relevant producer files (BuildingStudio, the creator HUD,
  creator_live_block, creator_templates_panel, inspector_card, BuildingRoot, PlaceBuildingTool, building_pool_host,
  building_pool_panel) is identical before and after the final run (`producer.sha256.txt`). BC6.1's report and
  `.done` landed during the review; the community-pool files were edited during the early runs and were stable
  for the final run. No `SCRIPT ERROR` appears in the final journey or recovery log.

**Result: every requested journey ran end to end in the real window. Blank Studio save/pick/place, the protected
revision, the empty lot, move + boundary, the stale refusal and second Apply, Escape while dirty, the camera/tool/
clock restores, one-entry Undo, and recovery of the exact three stock ids all behaved as specified. One functional
gap is open: a design applied through a live lot keeps its template selection in the user library, but the placed
instance loses the template stamp and reopens with no selected variant or colorway (F1). Finish editing was not
exercised because no wall/face was selected; the protected edit used the Templates surface instead (F2 coverage
limit).**

### 1. Commands and exits

Every command used absolute paths or `cd /d/projects/Blockscape-creator`.

| # | Command | Observed | Exit |
|---|---|---|---|
| 1 | `rm -rf /tmp/bc6-review/appdata && mkdir -p /tmp/bc6-review/appdata`; `export APPDATA="$(cygpath -w /tmp/bc6-review/appdata)"`; `timeout 240 "$(bash scripts/godot.sh)" --path . --resolution 1280x720 --position 40,40 res://shots/bc6_review/probe_journeys.tscn` | `BC6R RESULT checks=227 failures=5`; 222 PASS; two failures are the Finishes strip, three are F1 | **1** |
| 2 | same `APPDATA`; `timeout 180 "$(bash scripts/godot.sh)" --path . --resolution 1280x720 --position 40,40 res://shots/bc6_review/probe_recover.tscn` | `BC6RR RESULT checks=37 failures=1`; 36 PASS; the failure is F1 | **1** |
| 3 | `sha256sum <nine producer files> > producer.before`; run 1 and 2; `sha256sum ... > producer.after`; `diff producer.before producer.after` | no output; no producer file changed during the final run | **0** |
| 4 | `grep -c "SCRIPT ERROR" /tmp/bc6-review/journey.log /tmp/bc6-review/recover.log` | `0` and `0` | **0** |

The probe is the check runner and exits 1 when its own check list has failures. A probe parse error can leave the
game window open until `timeout` kills it (exit 124); the early iterations exited 124 for that reason. The final
run had no parse errors and both `RESULT` lines were reached.

Probe sources (scratch, not production): `shots/bc6_review/probe_journeys.gd` / `.tscn`,
`shots/bc6_review/probe_recover.gd` / `.tscn`. Full logs: `BC6.review-evidence/journey.log`,
`BC6.review-evidence/recover.log`.

### 2. What was actually exercised at 1280 × 720

Buttons were pressed through their real `BaseButton.pressed` signal after a visibility, screen-rect and enabled
check; the Build sheet ToolTiles were activated through their real `activate()` method. World gestures were real
`InputEventMouseButton` / `InputEventMouseMotion` events delivered to the district `SubViewport`. Escape was
delivered through `Input.parse_input_event` to the focused discard dialog. The
camera was framed at 140 m for the probe (review setup); funds were set to 300,000,000 cents after boot so two
$215k quotes could run (review funding; every charge and refund is still the real economy path).

| Journey | Controls / input exercised | Observed | Evidence |
|---|---|---|---|
| Main → Build → Lots | Build mode button, Build sheet Lots `ToolTile`, Lots options bar Zone select, world marquee drags | Two lots drawn by the real pointer path: `parcel_1` Residential, `parcel_2` Commercial; zoning fees charged; one undo entry per lot | `01.build-lots-1280x720.png` |
| Blank Studio save / pick / place | Inspector lot card; bare-ground click; Build sheet Studio tile; Studio block gesture (10 × 8); HUD Save to Library; Templates tab; saved design row; HUD Save & Place; world placement click | Saved child design `bp_1` / `tmpl_1`; pick reopened it; Save & Place armed the real place tool; one click placed it on lot P; manual placement protected; one undo entry; one real charge; camera and clock returned | `02.studio-saved-pick-1280x720.png`, `03.blank-studio-placed-1280x720.png` |
| Existing protected building edit | Inspector "Edit Building on Lot"; live session; Finishes tab; Templates rows; Accept warnings; Apply | Live revision, clock frozen, city not changed while drafting; Finishes tab had no swatch strip with nothing selected (F2), so a stock `Terrace Porch House` row was opened in the draft; Accept warnings; Apply changed the shell, charged once, one undo restored the exact shell and refunded exactly; camera/tool/clock returned | `04.live-protected-edit-1280x720.png`, `05.protected-edit-applied-1280x720.png` |
| Boundary + move | Live block "Move building" drag; "Lot boundary" drag; Apply; district Undo | Move produced a `relocate` quote with construction 0; boundary + move staged without changing the live lot or shell; one Apply moved the shell by `(+3, +2)` and grew the outline; one undo entry; one Undo restored the exact origin and polygon and refunded the charge | `06.boundary-and-move-staged-1280x720.png`, `07.boundary-move-undone-1280x720.png` |
| Empty commercial lot, stock + user variant/colorway | Inspector "Edit Lot in Studio"; Templates → `tmpl_corner_storefront` → `var_store_brick_custom` → `cw_store_metal`; Templates Save; Accept warnings | Chosen elevation/colorway shown in the session; Save wrote a user design (observed `bp_j` / `tmpl_4`, generated); the library row kept the selected ids | `08.empty-lot-stock-pick-1280x720.png` |
| Injected stale lot / price review | `ParcelManager.touch(parcel_2)` while the live quote was open; Apply | First Apply refused: "The lot changed. Review the new quote, then apply again."; quote revision moved `1651448766 → 3457832671`; HUD primary became "Confirm new price"; nothing built, spent or pushed to undo. Second Apply built once and charged (the shown quote was $215,836.89), one undo entry; one Undo removed it and refunded the exact balance; Redo restored it | `09.stale-price-confirm-1280x720.png`, `10.store-applied-1280x720.png` |
| Escape while dirty | Live store reopened; template change; HUD close X; Discard changes guard; real Escape; close X again; Discard | Guard offered Discard / Keep editing; Escape closed the guard, the dirty live session stayed open and dirty, no city change/charge/undo; the second close + Discard closed the session and left the city untouched; camera/tool/clock returned | `11.discard-guard-1280x720.png` |
| User template pick | Blank Studio; Templates; saved user store row | Reopened `bp_j` with `var_store_brick_custom` / `cw_store_metal` retained | `12.user-template-pick-1280x720.png` |
| District save / same-process load | `SaveService.save_slot(&"bc6review")`; `load_slot`; three stock reference instances added off-lot | Save referenced `bp_1`, `bp_j`, `stock_corner_storefront`, `stock_terrace_porch`, `stock_highstreet_tower`; load restored 5 buildings and 2 lots; all three stock template ids resolved | `13.district-saved-1280x720.png`, `14.after-reload-1280x720.png` |
| Fresh-process recovery | New process, same APPDATA, `load_slot`; Build mode; world select; Inspector "Edit Building on Lot" | 5 buildings, 2 lots, funds 267,137,431 cents; exact three stock ids present and each blueprint reopenable with a non-empty stamp; all three `tmpl_*` ids resolve; user store row `tmpl_4` / `bp_j` still selects `var_store_brick_custom` / `cw_store_metal`; the loaded store opens live. The placed instance still reports an empty stamp (F1) | `15.fresh-recovery-1280x720.png` |

The two lots were `parcel_1` (Residential, 1806 m² after the boundary edit) and `parcel_2` (Commercial, 1763 m²).
The protected edit's template switch used `tmpl_terrace_porch`; the commercial store used the stock store template
and its exact `var_store_brick_custom` / `cw_store_metal` ids. The stale injection changed the parcel revision;
the refreshed charge stayed $215,836.89 because a revision touch does not move the site price. The guard and the
second Apply still worked as specified.

### 3. Findings

#### F1 — A live-applied design loses its template stamp on the placed instance

- Severity: functional, against the "stock/user template variant and colorway retention" journey.
- Evidence (final run):
  - After the confirmed Apply, the commercial lot holds the saved user design (`store.blueprint.id == bp_j`), but
    `TemplateSchema.read(store.blueprint)` is empty. The three checks fail:
    `the placed store retained its elevation: `, `the placed store retained its colorway: `,
    `the placed store retained its template handle`.
  - A fresh process loading `bc6review` prints `fresh placed store stamp_empty=true selected={  }`.
  - Reopening that placed store through the Inspector prints
    `fresh live store template= variant= colorway= stamp_empty=true selected={  }`.
  - The user library row and file retain the selection: `template_id tmpl_4`, `blueprint_id bp_j`,
    `selected {variant_id: var_store_brick_custom, colorway_id: cw_store_metal}`; the Templates pick after the
    Apply reopened the same ids (PASS). So the loss is in the placed instance, not in the saved design.
- Concrete repro:
  1. Build → Lots → draw a Commercial lot.
  2. Select the lot → Inspector → "Edit Lot in Studio" → Templates → Corner Store →
     Brick canopy, custom elevations → Metal canopy → Save changes.
  3. Accept warnings → Apply to district.
  4. Select the placed store → Inspector → "Edit Building on Lot".
  5. Read the live session: `get_template_id()`, `get_variant_id()`, `get_colorway_id()` are all empty and
     `TemplateSchema.read(session.blueprint)` is `{}`.
  6. Reopen the same design from the Templates surface: the library row and file still have the ids.
- Likely cause: `StudioLotContext._request()` sends `session.blueprint` to `ApplyLotEditCommand`. The Studio
  handoff path (`save_and_place`) reloads the stored `.tres` so the handoff carries the template record; the live
  Apply does not. The placed revision is therefore a runtime copy without the stamp.
- Suggested fix: before `ApplyLotEditCommand.prepare()` on a live Apply, attach the session's `_template_record`
  to the committed blueprint, or reload/adopt the stored `.tres` exactly as `save_and_place` does. Add a
  windowed assertion that the placed instance's `TemplateSchema.read()` returns the chosen ids and that reopening
  it live preselects them.
- Impact: the building looks correct, but the district does not remember its authoring selection. "Edit Building
  on Lot" shows no template/variant/colorway, and a later save/reload of the placed copy still has none. The
  library design retains them, so re-placing from Templates works; the placed instance does not.

#### F2 — Finish editing was not exercised; the live Finishes tab had no swatch strip with nothing selected

- Severity: coverage limit, not filed as a product failure.
- Evidence: both live revisions pressed the visible Finishes tab and `CreatorPanelControls.get_swatch_ids()`
  returned fewer than two ids, so the probe's "the Finishes tab renders at least two swatches" check failed.
  The Context panel said "Nothing selected. Pick a block or a wall to see its properties." The probe used the
  Templates rows (a real stock template switch) for the protected edit instead; the edit applied.
- Repro: open a live revision with nothing selected, press Finishes. The tab is present but the probe found no
  usable swatch strip. Select a wall/face first before judging finish editing; that was not done here.
- Impact: unclear whether a player can change a finish in a live revision from the Finishes tab. The requested
  "existing protected building edit" was covered by the template switch, not by a finish change. This is the one
  requested surface I could not confirm.

#### Minor observation — a toast is partially hidden by the live creator header

`09.stale-price-confirm-1280x720.png` shows a top-center toast clipped by the "Building Creator" header while a
live lot is open; the quote-refresh message is readable in the right-hand panel. This is a polish issue, not part
of the requested journeys, and no player action was blocked by it.

### 4. Save and reference recovery on the exact three stock ids

| Exact id | Template handle | Same-process reload | Fresh process |
|---|---|---|---|
| `stock_terrace_porch` | `tmpl_terrace_porch` | in the save; blueprint reopens; template resolves | in the load; shell reopens; stamp non-empty; template resolves |
| `stock_corner_storefront` | `tmpl_corner_storefront` | in the save; blueprint reopens; template resolves | in the load; shell reopens; stamp non-empty; template resolves |
| `stock_highstreet_tower` | `tmpl_highstreet_tower` | in the save; blueprint reopens; template resolves | in the load; shell reopens; stamp non-empty; template resolves |

The saved building ids were `["bp_1", "bp_j", "stock_corner_storefront", "stock_terrace_porch",
"stock_highstreet_tower"]`. The fresh process restored the same five, the two lots and the saved funds
(267,137,431 cents). The user store design `bp_j` also reopened by id and its library row kept
`var_store_brick_custom` / `cw_store_metal`. These checks pass; F1 is the placed-instance copy, not the saved
design or the stock references.

### 5. Limits and not-checked

- Finish editing after selecting a wall/face was not tested. The live Finishes tab had no swatch strip with
  nothing selected; the protected edit used the Templates surface (F2).
- The stale injection was a parcel-revision bump, so the refreshed charge was unchanged. A price-changing
  external edit (boundary or terrain) was not injected; the guard, the refreshed revision and the second Apply
  were observed.
- UI buttons were pressed through `BaseButton.pressed` after visible/rect/enabled checks; this is the real
  callback, not an OS-level mouse click. World events went through the district SubViewport, and Escape through
  `Input.parse_input_event`.
- The 1280 × 720 window runs the 1600 × 900 canvas at 0.8. This was the requested window size, but it is not a
  native 1280 × 720 layout.
- The blank Studio shell was a plain 10 × 8 block; no door or window was authored. Save & Place still accepted it
  and placed it on lot P.
- The community pool / focus and the building-pool card are reviewed separately. Early runs hit transient parse
  errors in the untracked `ui/building_pool/*` files while they were being edited; the final run used the settled
  files, had no `SCRIPT ERROR`, and the producer hash diff is empty.
- Visual style, motion and non-720 window sizes were not reviewed.

### 6. Evidence

- `agent-runs/building-creator/wave-6/BC6.review-evidence/01..15.*.png` — 1280 × 720 screenshots listed above.
- `.../journey.log` — full final journey log, `BC6R` check lines and the `RESULT` line.
- `.../recover.log` — full final fresh-process log, `BC6RR` lines and the `RESULT` line.
- `.../producer.sha256.txt` — hashes of the nine relevant producer files; unchanged by the final run.
- Scratch probes: `shots/bc6_review/probe_journeys.gd`, `probe_recover.gd` and their `.tscn` files. They are
  gitignored and not referenced by the game or the gates.

### 7. Verdict

**The Wave 6 player journeys pass in the real window.** The blank Studio save/pick/place, the protected live
revision, the empty lot, move + boundary, the stale warning and second Apply, Escape-while-dirty, the
camera/tool/clock restores, one-entry Undo, and same-process plus fresh-process recovery of the exact three stock
ids all behaved as specified. **F1 must be fixed before claiming that a placed live design retains its stock/user
variant and colorway**; the saved user design and its Templates row do retain them. F2 is a coverage limit on
finish editing, not a confirmed failure.
