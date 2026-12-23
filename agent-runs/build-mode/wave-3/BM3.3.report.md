# BM3.3 (H): manipulation controls and measurements

Status: PASS for the task. Base revision 007957d, uncommitted.

## Files
- `ui/build_mode/bm3_3_h/`: `shape_panel.gd`, `number_field.gd`, `gesture_readout.gd`, `placement_bar.gd`, `pivot_settings.gd` (class `BuilderPivotSettings`)
- `ui/block_builder/block_builder_hud.gd`: Shape tab, "Cut out" tool, readout, placement and building row, tighter rail on short screens, panel refits when wrapped lines grow it
- `ui/flyout/flyout_content.gd` (notes grant): "Zoom to pointer" and "Orbit at pointer" cards under Settings, Camera
- `tests/test_bm3_3_h.gd`
- `tests/test_ux22_catalog_settings.gd` (grant from BM3.5): Camera has six controls; the two pivot ids are not §3.3 keys
- `BM3.3.evidence/`: `scenario.gd`, `run.sh`, `scenario100.txt`, `scenario150.txt`, `sheet100.jpg`, `sheet150.jpg`, `resize_150.jpg`

## Gates
| Command | Exit | Result |
|---|---|---|
| `scripts/check.sh` | 0 | 645 scripts, 0 parse failures |
| `scripts/test.sh bm3_3_h` | 0 | 87 assertions |
| `scripts/test.sh architecture` | 0 | 1022 assertions |
| `ux22`, `hud_binding`, `bm1_4`, `bm2_4` filters | 0 | 6161, 694, 78, 80 assertions |
| `scripts/test.sh` (mid-wave, before the last HUD changes) | 0 | 75307 assertions, 0 failures. The gate runs it again |

## Windowed, real builder (1280x720, 100 % and 150 %, scripted input)
`scenario.gd`, no failed check in the final runs:
- House widened and raised by the panel, wing dragged as an extension, recess cut by pointer, upper setback (carved by call), cut-out page.
- Garage added by button; house and garage picked from the list; remove and undo; detached drop over the house refused with its reason; extension accepted as preview; shed dragged on free ground.
- Readouts for move, copy, resize, storeys, pitch, eaves and alignment guides; Esc leaves nothing behind and changes nothing.
- One Apply built three buildings; undo refunded exactly; redo, save, load, reopen with garage and shed; garage deepened, applied and undone.
- Typing B, Del and digits in a measurement does not reach the map (`probe` run earlier today, also in the headless test).
- Both pivot cards reached by the drawer arrows and their clicks stored.

## Repair after BM3.1's run
- A refusal is written once: beside the pointer while a drag shows it there, otherwise in the bar.
- The cross on an unselected building button is red (it was white on pale).
- "Fits this lot." is hidden while a refusal or warning is on screen.
- Gates after the repair: `check.sh` 0 (645 scripts), `bm3_3_h` 96/0, `bm1_4` 78/0, `architecture` 1022/0. Full suite not rerun; the gate runs it.
- Window, 100 % and 150 %: `lines.gd` (`PROBE=lines.gd` with `run.sh`), sheet `lines.jpg`.

## Gate repair round 1
- A refusal or warning in the bar is cleared by the next edit that works, by undo or redo, and by a change of selection (part, cut-out or building). Success messages keep their full time.
- Gates: `check.sh` 0 (647 scripts), `bm3_3_h` 106/0, `bm1_4` 78/0, `architecture` 1022/0. Full suite not rerun.
- Window, 100 % and 150 %: `refusal.gd` (`PROBE=refusal.gd` with `run.sh`), sheet `refusal.jpg`; refused twin cleared by edit, selection and undo.

## Interface for consumers
The actions are those of `BM3.1.interface.md` §3 and §5b. `BuilderPivotSettings.KEYS` maps `camera_zoom_pivot` and `camera_orbit_pivot` to the BM1.4 preference keys. No contract requests.

## Open risks
- At 150 % the drawer's item band is narrower than a settings card, so long cards (the older Camera ones too) are clipped there; owner: flyout drawer lane.
- The top bar's pending cost does not follow a held drag; the readout shows the previewed shell price.
- The readout can cover part of the lot while dragging.
- Fixed after the run: depth could not be typed smaller on a back-flush cut-out. BM3.1 reports it fixed and tested in bm3_1_b; not rerun by BM3.3.
- The main building is listed under its design name ("New building"), from the builder.

## NOT RUN
UI scale 125 %, 1920x1080 and above, and a hand-held mouse (input is synthetic). Final windowed acceptance is the integrator's.
