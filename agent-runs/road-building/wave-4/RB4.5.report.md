# RB4.5 H report — Preview what the lane will change

Revision: Wave 4 `codex/road-building`. Status: PASS for overlay logic/labels/headless and 2D windowed evidence; in-game 3D mounting/visual comparison NOT RUN.

Files: `ui/road_building/road_lane_overlay.gd`, `tests/test_rb4_5_h.gd`, `tests/acceptance/road_building/rb4/{board.gd,board.tscn}`, evidence in `RB4.1.evidence/`.

Commands: `rb4_5_h` 54 assertions 0 failures exit 0; `hud_binding` 708/0; architecture 1107/0; contract 718/0; windowed board exit 0 `RB4 window failures []`; screenshots 03 and 04 reviewed (labels, side, cost, split marker, ghost strip, Continue teal vs Merge amber).

Covered: Add lane inspector button; both sides; arrival labels distinct (Continue beside vs Merge into lane), detail names split 62 m, taper 17 m, join target/single successor; cost in district currency; displaced bay count + hatching hint; blocked warning uses `!` text and explanation, Accept disabled; unavailable plus cannot be hit; 32 logical px hit radius via I; high UI scale (2x) grows hit height/title font; 420x300 small-window fit at normal scale; keyboard focus mode on buttons; click-only Continue/Merge/Flip/Accept/Cancel; Accept charges displayed amount once and emits `closed`.

NOT RUN / gaps: overlay is not mounted in `HUDRoot` and does not render inside the real 3D district; comparison against actual applied pavement/curb on a curved host, split nose and color-independent rendering in-game need manual review; screenshots are a 2D harness over a dark backdrop; no SVG paint transition.
