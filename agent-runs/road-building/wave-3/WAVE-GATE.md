# Road building Wave 3 · PASS

Baseline `000e2444b11d582c36b3dd3a7d1ec7ab9857509b` = `road-building-wave-2-end` = `road-building-wave-3-start`. Accepted revision identified by `road-building-wave-3-end`. All four lane reports passed (RB3.1 C, RB3.2 R, RB3.3 I, RB3.4 H). Reviewed road curve, interaction, HUD and core seam changes against additive contract v14 (`skills/01-architecture-contracts.md` §15) and `docs/CONTRACT-REQUESTS.md` CR-201 (resolved). No frozen signature changed. Godot 4.8.beta3.official.c51ff06e8 resolved by `scripts/godot.sh`; Git Bash with isolated scratch APPDATA under `build/`. All commands exited 0.

| Command | Result |
|---|---|
| `bash scripts/check.sh` | 719 scripts, 0 parse failures, exit 0 |
| `bash scripts/test.sh` | 93,838 assertions, 0 failures, exit 0 (log `build/rb3-full.log`) |
| `bash scripts/test.sh rb3_1_c` | 127 assertions, 0 failures |
| `bash scripts/test.sh rb3_2_r` | 204 assertions, 0 failures |
| `bash scripts/test.sh rb3_3_i` | 64 assertions, 0 failures |
| `bash scripts/test.sh rb3_4_h` | 129 assertions, 0 failures |
| `bash scripts/test.sh rb2_1_c` | 50 assertions, 0 failures |
| `bash scripts/test.sh rb2_2_i` | 220 assertions, 0 failures |
| `bash scripts/test.sh rb2_4_r` | 52 assertions, 0 failures |
| `bash scripts/test.sh rb2_5_h` | 210 assertions, 0 failures |
| `bash scripts/test.sh save` | 170 assertions, 0 failures |
| `bash scripts/test.sh interaction` | 334 assertions, 0 failures |
| `bash scripts/test.sh hud_binding` | 706 assertions, 0 failures |
| `bash scripts/test.sh ux14_messages` | 231 assertions, 0 failures |
| `bash scripts/test.sh architecture` | 1099 assertions, 0 failures |
| `bash scripts/test.sh contract` | 715 assertions, 0 failures (404 + 311) |
| Windowed `tests/acceptance/road_building/rb3/board.tscn -- --dev` | exit 0, `RB3 window failures []` |

Integration repairs before the gate: `_handle_left_button` indentation restored the tool-less click-selection branch (`interaction` 3 failures → 0); the bend-grip press zone now needs a span longer than `2 × radius + 0.25 m` so a tiny straight preview still commits/refuses its end click (`ux14_messages` 2 failures → 0); HUD guide text uses an existing colour token; the board fixture moved the existing street to z = −18 and the side-road grid end to (10, 6) after visual review showed road end caps touching, then the board was rerun exit 0 and the silhouettes rechecked. Every affected filter, architecture, contract, the full suite and the windowed board were rerun after the repairs.

Windowed exercise (RB3.1.evidence, lane copies in RB3.3/RB3.4 evidence): paused angled camera over a procedural shoreline with an active traffic overlay and one existing east–west street. Enter Roads (top-down orthographic map, overlay suspended, first-run guide visible), drag the bend grip of a straight shoreline preview with grid off, append an S as a second authored curve, snap the next end to the existing street node, enable grid and draw a side road from the shoreline junction, move the original bend with the anchor API, undo/redo it, capture close and far silhouettes, Apply once, save, undo to baseline, redo, reload and verify authored curves, one charge, and camera/overlay/pause restoration. Screenshots 01–09 were reviewed; snap labels (`Snap: Free draw`, `Snap: Grid`), local span metric, guides visibility and the first-run guide match the HUD report.

Kept: Wave 1 surface recipes, Wave 2 plan staging/history/apply and existing district saves (legacy rows keep old keys; missing curve keys load as legacy). Limitations: real mouse-wheel/right-drag/hover feel remains a human check; the windowed board drives real production tool/controller APIs with exact world hits rather than OS mouse events; baseline shutdown allocation warnings remain.
