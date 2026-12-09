# FX2 — z-order and report contrast: report

- Date: 2026-12-09
- Lane paths used (all in the FX2 prompt's list):
  `ui/HUDRoot.gd`, `systems/interaction/InteractionRoot.gd`, `ui/economy/MonthlyReportCard.gd`,
  `tests/test_hud_binding.gd`, `tests/test_interaction.gd`.
- Not touched: `docs/CONTRACT-REQUESTS.md`, every file under `ui/chrome/**`, `ui/theme/tokens.gd`,
  `ui/vitals/**`, `ui/minimap/**`, `ui/flyout/flyout_content.gd`, `tests/test_hud_chrome.gd`.
  No git command that changes files was run.
- Scratch files (new, outside the lane list, under the `agent-runs/.gdignore` tree, like FU5's):
  `agent-runs/followups/fx2_driver.gd` (windowed check) and `agent-runs/followups/FX2/*.png`
  (captures), `agent-runs/followups/logs/fx2_driver.txt`. A first probe (`fx2_probe.gd`) was
  deleted: it measured a tree whose bars it had appended itself, so its order line was not the
  shipped order.

## Items

### F2 — the tool options bar drew above the scenario picker and the monthly report card — FIXED

One explicit, named z-order now lives in one place, `HUDRoot`:

```gdscript
Z_HUD_CHROME := 0    # chip, utility bar, flyout, popover, bottom bar, marquee
Z_TOOL_BAR := 10     # ToolOptionsBar, CursorToolbar (lane I scenes, mounted into HUDRoot)
Z_MODAL_SURFACE := 60  # inspector, citizen card, overlay picker, scenario HUD, monthly report
Z_MODAL_SHEET := 70  # ModalHost: the one sheet that pauses the game
Z_TOAST := 100       # toasts
```

- `ui/HUDRoot.gd:47` the band constants; `:342` `layer_for_child_name()` (the table);
  `:357` `apply_layer_order()`; `:383` `_sort_children_by_band()` (stable sort by band).
- `ui/HUDRoot.gd:_ready()` connects `child_entered_tree`, so a surface lane I mounts a frame
  after the HUD is built takes its band at once, and the child list is re-sorted a frame later.
- Why the child order changes too, not only `z_index`: the CanvasItem docs say “the Z index does
  not affect … the way input events are handled”, and GUI picking walks the children last-first.
  A z-only fix drew the picker on top but left the bar eating its clicks — the exact “…or click”
  half of FU5's F2. The band table therefore owns both orders.
- `systems/interaction/InteractionRoot.gd:236` lane I asks the host for the bar's band
  (`layer_for_child_name`) and then calls `apply_layer_order()`, so lane I owns no HUD number and
  the `move_child(instance, modal.get_index())` that caused F2 is gone.
- The modal sheet keeps its old precedence: it is band 70, above the report card, the inspector
  and the scenario HUD, exactly as the last child used to be.

Tests (both would fail on the pre-fix tree, where every surface sat at z 0 and in mount order):

- `tests/test_hud_binding.gd:1532` `test_every_modal_surface_sorts_above_the_tool_bars` — mounts
  the two bars the way lane I does (after `_ready`), then for every modal surface checks its
  band, its z above both bars **and** its child index after them; also the sheet over the cards,
  the toasts last, a late-mounting card, and the picker/completion children of `ScenarioHud`.
- `tests/test_interaction.gd:312` `test_the_tool_bars_take_the_hud_band_from_the_host_table` —
  the real `_instantiate_ui()` against a real `HUDRoot.tscn`: band 10, z under the sheet, child
  index before `ModalHost` and before `ScenarioHud`.

Windowed evidence (`agent-runs/followups/logs/fx2_driver.txt`, Terraform brush armed):

```
FX2 tool=terrain_brush bar=true bar_z=10
FX2 picker open=true z=60
FX2 picker bar_z=10 surface_z=0 bar=[P: (24.0, 496.0), S: (728.0, 164.0)] surface=[P: (540.0, 284.0), S: (520.0, 332.0)] overlap=25440px2 above=true
FX2 click [sorted] at (614.5, 549.0) toggles the checkbox: before=false after=true
FX2 click [old order (bar last)] at (614.5, 549.0) toggles the checkbox: before=true after=true
FX2 report visible=true z=60
FX2 report bar_z=10 surface_z=60 bar=[P: (24.0, 496.0), S: (728.0, 164.0)] surface=[P: (630.0, 344.0), S: (340.0, 211.0)] overlap=7198px2 above=false
```

The 25 440 px² that the picker shares with the bar is now the picker's: a real mouse click at
(614.5, 549.0) — inside the bar's rect and inside the picker — toggles the “Infinite funds”
checkbox. The same click with the bar moved back to the old last position does **not** toggle it,
which is the pre-fix behaviour reproduced. Captures: `FX2/fx2_picker_over_bar.png` (all six
scenario rows, both checkboxes and Start sandbox readable) and `FX2/fx2_report_over_bar.png`
(“Net” and “Treasury” readable over the bar).

### F6 — the monthly report's secondary labels were low-contrast on the glass — FIXED

`ui/economy/MonthlyReportCard.gd:40` `TEXT_SECONDARY := Tokens.INK_700` (the 12 px rows and the
empty-state lines) and `:41` `TEXT_SMALL := Tokens.INK_800` (anything under 12 px: the month
subtitle at 10 px and the section headers, which are also one step up, `FS_TINY` 11 px, because
anti-aliased 10 px caps reach only ~80 % of their ink). No token file was edited.

Measured on the same glass in the old and the new capture (`FX2/fx2_report_over_bar.png` against
`FU5/economy_report.png`; glass `(158,177,155)`; darkest pixel of each label):

| label | FU5 (before) | now | contrast, before → now |
|---|---|---|---|
| month subtitle | `(91,114,144)` | `(15,44,77)` | 2.2:1 → 6.2:1 |
| `REVENUE · $ 0` | `(102,124,146)` | `(35,62,88)` | 1.9:1 → 4.85:1 |
| `No revenue yet` | `(142,160,183)` | `(28,66,112)` | 1.2:1 → 4.5:1 |

Test: `tests/test_hud_binding.gd:1617` `test_the_monthly_report_secondary_text_clears_the_contrast_floor`
— renders the real card with a zero report and reads the five labels it actually drew
(`MonthlyReportCard.get_secondary_labels()`, `:143`): every label must clear 4.5:1 on the glass
FU5 sampled, and every label under 12 px must clear 5.5:1, the headroom the rendered 10 px header
needed (it measured 3.55:1 while its colour measured 4.5:1). TEXT_500 fails the first bound and
TEXT_400 fails it by 4×; INK_700 at 10 px fails the second — so both halves of F6 are pinned.

## Gates (real output, final run on a settled tree)

```
check: 243 scripts, 0 parse failures
check.sh: OK (project parse)
CHECK EXIT=0
tests: 28065 assertions, 0 failures
test.sh: OK
TEST EXIT=0
```

An earlier gate run in this session failed on `tests/test_perf.gd` only
(`Identifier "flyout" not declared`, 1 failure) while another fix agent was writing that file;
`test_perf.gd` is not this lane's path. It passes now that their edit settled.

## Proposed CRs

None. No frozen signature was changed: `layer_for_child_name()` and `apply_layer_order()` are new
public members of `HUDRoot` (a lane-H file), and `InteractionRoot` calls them duck-typed, so no
cross-lane contract file changes.

## Known gaps

- The click half of F2 is proven in the windowed driver, not in the headless suite: the suite
  asserts the band and the child index, which is what decides GUI picking order, but it does not
  synthesize a pointer press (the headless viewport has no pointer pipeline).
- The band table is name-based. A surface mounted under a name it does not know falls back to the
  chrome band silently; a third tool bar added by a renamed scene root would need its name in
  `TOOL_BAR_NAMES`. Stated in the doc comment next to the table.
- The scenario picker's own shade and the `ModalHost` shade now take clicks ahead of the tool bars
  (they are in higher bands), which is the intended reading of “modal”.
- Not re-checked windowed: the monthly report with non-zero rows and the insolvency banner (FU5
  could not produce one either); the contrast test renders the zero report, and the same colours
  apply to every row.
