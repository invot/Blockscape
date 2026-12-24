# BM9.3 (H): finish picker and decoration browser

Base: `2b1ea78` plus siblings' uncommitted files. Contract requests: none.

## Files
| File | What |
|---|---|
| `ui/block_builder/block_builder_hud.gd` | "Decor" on the rail, the two new cards, the picker on the Finish tab, item pictures, Detail tool gesture line |
| `ui/build_mode/bm9_3_h/decor_card.gd` | item browser (search by name, kind or set; favourites; recent) and "This building" (automatic on/off, how many, set, every detail by place) |
| `ui/build_mode/bm9_3_h/detail_card.gd` | selected detail: replace, colours, along / from the wall / turn, lock, unlock, detach, copy, remove, restore, "All N alike" |
| `ui/build_mode/bm9_3_h/finish_picker.gd` | eyedropper ("Sample"), recent, favourites, palettes, paint by scope, "Replace everywhere (N)" with preview |
| `ui/build_mode/bm9_3_h/swatches.gd` | the colour row |
| `tests/test_bm9_3_h.gd` | fixture session (each button's action) and the real `BlockSession` |
| `agent-runs/build-mode/wave-9/BM9.3.interface.md`, `.evidence/` | requests to B; probe, run script, pictures |

No other earlier lane folder or `ui/flyout/` file was changed.

## Interfaces used
`BlockSession` (BM9.1 revision 3): `set_detail_tool`, `add_detail`, `select_detail`, `set_detail(s)`, `lock/unlock/detach/duplicate/remove/restore/move_detail`, `set_detail_rules`, `set_scope`, `choose` (also `{values}` and `scope: matching` + `like`), `affected`, `preview_action`. `FinishShelf` (BM9.4). `decor_library.gd` (BM9.2).

## Behaviour to know
- A palette, or several picked finishes, is one `choose {values}`: one preview and one Undo. "Replace everywhere" is one stroke of one choose per field.
- A headless run never writes the game's shelf file (`finish_picker.may_record()`): older HUD tests press finish swatches, which would otherwise record recent finishes. The focused test names its own shelf file and sets the path back.
- "Lock" is off, with the reason, on detached and added items (B: they never change by themselves).
- "All N alike" changes the item and its colours; Lock and Remove stay per item.

## Commands (scratch `APPDATA` for each)
| Command | Exit |
|---|---|
| `bash scripts/check.sh` | 0 |
| `bash scripts/test.sh bm9_3_h` | 0 |
| `bash scripts/test.sh _h` (all HUD files) | 0 (9787 assertions) |
| `bash scripts/test.sh architecture` | 0 |
| `bash scripts/test.sh` | 1: 123492 assertions, 1 failure |
| `bash .../BM9.3.evidence/run.sh <scratch> 100` and `150` | 0, 43 checks pass, no FAIL, no script error |

The one failure is `test_contract_requests`: CR-104 has no entry in `docs/CONTRACT-REQUESTS.md` yet (BM9.4 adds it at the final gate). The log also holds one `SCRIPT ERROR` in `systems/community/pipeline/PreviewPipeline.gd:244` (not a Wave 9 file; no test failed with it). An earlier full run, taken while BM9.1's view part was landing, also failed `test_bm9_1_b` and `test_bridge_styles`; both passed in this one.

## Observed in the window (1280x720, 100 % and 150 %)
Real mouse and keys: opened Decor, switched automatic details on, searched, placed a chair by clicking in the view (price in the status line), picked it in the view, dragged it, copied it, detached an automatic item and recoloured it, locked a window box, sampled a wall, favourited, saved a palette, replaced matching finishes and undid them with Ctrl+Z, shuffled twice with the own details unchanged. No cut-off text seen; no label repeated between menu levels. At 150 % the Finish tab's lower part and the long building list need scrolling.

## Not run
- The integrated cottage round trip with Apply, resize and reload: the gate's (BM9.4). Shuffle and the real-session behaviour are covered above.
- "Recent" items group and palette rename were not driven in the window.

## Open
- "Show" for links in the builder and the two-tile plant drawer at 150 % (Wave 8 table, "next H task") are not done. "Show" needs the builder's stage to frame a point, which is lane B's.
- An item picked up by the eyedropper is a surface finish only; a detail's colours are copied with "All N alike".
- The "This building" list numbers repeats ("Board shutter 2") without saying left or right; a click in the view picks the exact one.
