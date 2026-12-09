# FU5 — windowed visual QA: report

- Date: 2026-12-09
- Engine: Godot 4.8-beta3 (`4.8.beta3.official.c51ff06e8`), Vulkan 1.4.359 Forward+, AMD RX 9060 XT.
- Read-only run. No project file was edited. Every file written is under `agent-runs/followups/FU5/`.
  No git command that changes files was run.
- Method: windowed `--write-movie` captures and a windowed `-s` driver that mounts the real
  `Main.tscn`, drives the real HUD/services and saves `root.get_texture().get_image()`.
  The driver is `agent-runs/followups/FU5/fu5_driver.gd` (under the existing `agent-runs/.gdignore`).
- Tree state: `git status` lists 9 modified files under `ui/**` (a compact-bar / drawer / vitals
  redesign: `bottom_bar.gd`, `flyout_drawer.gd`, `mode_button.gd`, `mode_switcher_module.gd`,
  `flyout_content.gd`, `mini_map_module.gd`, `mini_map_view.gd`, `tokens.gd`,
  `vitals_module.gd`). That work is treated separately in §"Uncommitted ui/**"; findings that do
  not depend on it are marked as such.
- Other agents edited this shared checkout while the run was in progress: `docs/CONTRACT-REQUESTS.md`,
  `skills/01-architecture-contracts.md` and `tests/test_contract_requests.gd` were clean at the
  start and modified by the end. They are not this run's changes and were not read for a verdict.

## Findings

| id | severity | what I saw | capture | likely owner | failure scenario |
|---|---|---|---|---|---|
| **F1** | **P1 real** | **150 % UI scale clips the bottom bar and the flyout on every window.** At a 1600x900 window, choosing 150 % applies 143 % and the HUD lays out at 1120x630; the bottom bar is **1206 px** wide, so money `$ 250,00…`, the date and the HOA-rules tile are cut at the right edge. At 2400x1350, 150 % applies a true factor 1.5 and the HUD lays out at **1066x600**; the same 1206 px bar overflows by 140 px: the money/date, the last pip column and the whole HOA-rules tile are gone. | `scale_150_1600.png`, `scale_150_2400.png`, `crop_150_right.png`, `scale_100_1600.png`, `scale_80.png` | `ui/settings/game_settings.gd:44` (`MIN_LOGICAL_WIDTH := 1120.0`; the live bar needs 1206), `:405` (`_apply_ui_scale()` clamps with the **window** width), `:411` (`factor_for()`); the audit model is wrong at `tests/test_perf.gd:570` (`logical = window / scale`) | A player picks 150 % (the settings card offers it) and can no longer read the treasury, the date or the last flyout tile. 150 % can never fit: the design canvas is 1600 and 150 % leaves 1066 logical px for a bar that needs 1206. The headless gate stays green because it models the logical width as `window / scale` (1600 at 2400/150) instead of the engine's `1600 / scale` (1066). |
| **F2** | **P1 real** | **The tool options bar draws above the scenario picker and the monthly report card.** With Terraform active, opening the Scenario picker puts the white Terraform bar over the picker's lower-left (about 40 % of its height): two scenario rows and the `Infinite funds` checkbox are hidden. Opening the monthly report puts the same bar over the report's lower-left: the `Net` label is hidden (the `$ 0` value is visible). | `modal_scenario_picker.png`, `economy_report.png`, `crop_economy.png` | `systems/interaction/InteractionRoot.gd:234` (`host.move_child(instance, modal.get_index())` inserts the bar *after* the earlier modal surfaces); `ui/HUDRoot.gd:474` (ScenarioHud) and `:487` (MonthlyReportCard) insert those surfaces at the same index first. Child order is printed as `10:ScenarioHud 11:MonthlyReportCard 12:ToolOptionsBar 13:CursorToolbar 14:ModalHost`. | A player opens the scenario picker or a monthly report while a tool is active and cannot read or click the covered controls. Both are modal surfaces that must be above the tool bar (ModalHost, index 14, is correctly above it). |
| **F3** | **P2 real, known** | **Traffic and metric heatmaps have no world-space renderer.** Enabling Traffic (legend "Traffic" with a green swatch, `get_heatmap()` non-null) leaves the district unchanged — only the roads are visible. Enabling Noise or Land value in Data mode also leaves the world unchanged; only the 14x14 legend swatch beside the minimap changes. | `demo_traffic.png`, `crop_road.png`, `data_noise.png`, `data_land_value.png`, `crop_minimap_traffic.png` | no consumer of `OverlayService.get_heatmap()` in `ui/` (only `ui/overlays/overlay_catalog.gd` and `overlay_legend_chip.gd:79`). Providers exist at `systems/metrics/MetricOverlayProvider.gd:46` and `systems/mobility/TrafficOverlayProvider.gd:59`. Already recorded as a P2.3 gap in `agent-runs/wave3/P3.2.report.md:29`. | The player turns Traffic, Noise or Land value on and sees no data on the map. The legend swatch is the only evidence, so the "one overlay at a time" HUD promise is not observable. |
| **F3b** | **P2 real, known** | **Pollution has no HUD tile.** `MetricConfig.overlay_specs()` registers a pollution provider, but the HUD catalogue has no `pollution` id, so it cannot be switched on from the Data picker or the top strip. The prompt's pollution check therefore cannot be done from the UI. | `flyout_data.png` (Noise, Traffic, Safety, Education, Land value, Grids, Zoning — no Pollution) | `ui/overlays/overlay_catalog.gd:21` (`SPECS` has no `pollution` entry), provider registered at `systems/metrics/MetricsRoot.gd:18`; the limitation is stated in `data/MetricConfig.gd:145` ("Pollution has no chip in the frozen HUD catalogue") | The player cannot enable pollution, so that metric is invisible even though the field computes. |
| **F4** | **P3 cosmetic, known** | **The utility overlay is a hairline with no lot markers.** `--demo-utilities` draws three 1-px service lines with small source markers. All three status colours do render: sampled from the original frame at x=800, red `(181,134,128)` at y=439, green `(127,197,156)` at y=447, amber `(241,209,118)` at y=454, against terrain `(92,118,75)`. But a 1-px line is hard to trace at the default 350 m camera, and **lots get no marker** — only sources and interconnects do — so the line colour is the only clue. The legend chip beside the minimap says **"Zoning"** although the visible layer is the grid (the info overlay wins the chip). | `demo_utilities_data.png`, `crop_utility_lines.png`, `crop_minimap_zoning.png` | `systems/utilities/UtilityOverlay.gd:160` (one `PRIMITIVE_LINES` surface — 1 px, width cannot be set) and `:145` (only `SOURCE`/`INTERCONNECT` nodes get a marker, lots get none); legend priority at `ui/overlays/overlay_legend_chip.gd:176`. The 1-px limitation is already recorded in `agent-runs/wave3/P3.1.report.md:54`. | A player cannot see which end of a line is an unserved lot, and the legend names the wrong layer. Not a crash; the line width is known. |
| **F5** | **P2 dev tooling** | **`perf_probe.gd --shots` cannot capture a UI scale.** All three requests print `effective 1.00`: `requested 0.80 effective 1.00`, `requested 1.00 effective 1.00`, `requested 1.50 effective 1.00`, at 1600 and at 1920. The three PNGs are 100 % captures. | `probe_80.png`, `probe_100.png`, `probe_150.png`, `logs/perf_probe_shots.txt` (the `SHOT` lines print `effective 1.00` for all three) | `ui/settings/perf_probe.gd:193` writes `root.content_scale_factor` directly; the HUD's `GameSettings` appears to re-apply its own `ui_scale` (100) on the next layout/resize (hypothesis — the printed `effective 1.00` is the fact). The probe should call `GameSettings.set_ui_scale()` or stop the HUD from re-applying. | The P5.3 visual scale evidence is invalid: nobody has actually looked at 80/143/150 % from this probe. It also hid F1. |
| **F6** | **P4 nit** | The monthly report's secondary text (`REVENUE · $ 0`, `No revenue yet`, `No expenses yet`) is low-contrast over bright terrain. The glass covers the card (pixels inside are 162,177,158 against terrain 96,121,79), but the grey labels sit at the edge of legibility. | `crop_economy.png` | `ui/economy/MonthlyReportCard.gd` (`TEXT_500`/`TEXT_400` on glass), shared `ui/theme/shaders/glass_panel.gdshader` | A player reading a report on a bright district must strain; not blocking. |
| **F7** | **P4 nit** | The placement ghost fill switches blue (valid) / red (invalid) clearly, and the fresnel rim is present but only a ~1-px lighter edge; the footprint line is hidden under the shell from a 28° view. | `ghost_valid.png`, `ghost_invalid.png`, `crop_ghost.png` | `systems/building_editor/ghost_preview.gdshader` (`rim_strength` 1.4, `rim_power` 2.5), `systems/building_editor/BuildingGhost.gd` | The ghost reads as a flat tint at a distance; a player may not see the "valid" rim glow. Cosmetic. |
| **F8** | **P4 nit, uncommitted ui** | The minimap is 52 px after the compact redesign; its 10x10 grid and the traffic swatch are hard to read. The legend swatch for Traffic is a 2-px green dash at this size. | `crop_minimap_zoning.png`, `crop_minimap_traffic.png` | `ui/theme/tokens.gd` (`MINIMAP_SIZE` 76 -> 52, modified), `ui/minimap/mini_map_view.gd` (modified) | The map is decorative at this size; a player cannot read lots or an overlay swatch. Cosmetic. |

### F1 evidence (numbers, not impressions)

```
SCALE requested=150 chosen=150 effective=143 factor=1.429 hud=1120x630
RECTS scale_150 ... BottomBar=(0,562 1206x68) FlyoutDrawer=(0,400 1120x162)

SCALE requested=150 chosen=150 effective=150 factor=1.500 hud=1066x600
RECTS scale_150 ... BottomBar=(0,532 1206x68) FlyoutDrawer=(0,370 1066x162)

SCALE requested=100 chosen=100 effective=100 factor=1.000 hud=1600x900   # on a 2400x1350 window
MINS hud=(1600.0, 900.0) bottom=(1206.0, 68.0) flyout=(615.0, 66.0) vitals=(376.0, 48.0) mini=(292.0, 52.0) modes=(452.0, 52.0)
```

The engine's logical size is the 1600x900 design canvas divided by the factor, not the window
divided by the factor: 100 % on a 2400x1350 window still lays out at 1600x900. The headless audit
(`tests/test_perf.gd:570`) uses `window / scale`, so its 2400/150 case tests 1600x900 and passes;
the real game tests 1066x600 and clips. Even the old 1101 px bar would not fit 1066.

**Why the gate misses it (measured):** the live bar needs **1206** with the overlay legend chip
visible. Hiding that one chip drops the bar to **1096** and the minimap module from 292 to 182 (chip
102 px + 8 px gap; `logs/chipmin.txt`). The bare-HUD audit mounts no lane root, so no overlay is
active, the chip is hidden, and the audit prints **1097**. It never measures the width the live HUD
must hold. A permanent test must mount a lane root (or otherwise make the chip visible) and model
the logical width as `1600 / factor`.

## What passed (seen in the frames)

- **Boot, 1600x900** (`boot160000000044.png`): district chip (Blockscape, Pop. 0, Founded 2026),
  utility strip (icons, {1m} chip, two round buttons), flyout with all six Community tiles,
  bottom bar with minimap, six view buttons, mode switcher, five pip meters, money and date.
  Scenario panel ("Sandbox / No scenario running / Scenarios"). No overlap between the tool
  options bar and the flyout or bottom bar (0 px² at 80 %, 100 %, 143 %).
- **True 1280x720 window** (`scale_100_1280.png`): the design canvas is downscaled to 1280x720;
  every panel, the six flyout tiles, the money and the date remain inside the frame and legible.
  (A `--write-movie` with `--resolution 1280x720` still records 1600x900, so this capture is the
  honest one.)
- **UI scale 80 % and 100 %** (`scale_80.png`, `scale_100_1600.png`): nothing clipped; the tool
  bar docks above the flyout; the chip/utility bar do not touch.
- **Flyouts** (`flyout_community.png`, `flyout_build.png`, `flyout_data.png`, `flyout_settings.png`):
  four modes, all tiles visible at 100 %; Build shows 10 tiles in one row, Settings shows Graphics /
  Sound / Music volume / Difficulty / Game with the four buttons. No clipping.
- **Zoning overlay / lot outline** (`demo_zoning.png`): two park lots with hatched fill and an
  outline, the minimap shows them, the legend says "Zoning".
- **Placement ghost** (`ghost_valid.png`, `ghost_invalid.png`, `crop_ghost.png`): the fill is blue
  when valid and red when invalid; the fresnel rim is faintly there (left edge 94,153,231 vs inner
  wall 87,134,184).
- **Citizen card** (`citizen_card.png`): mounts for a live `AgentInspector`, title, six rows,
  mood, "No strong opinion yet", Follow; 260x219 at (670,340), not clipped.
- **Monthly report** (`economy_report.png`): the real service report (January · Year 1, zero revenue
  and expenses in an empty district), Net and Treasury rows render; the card is 340x209 and the
  glass covers it (see F6 for contrast and F2 for the tool-bar overlap).
- **Scenario panel + objective toast** (`demo_scenario.png`): "Quiet Residential Haven",
  "1 / 2 objectives complete", row "Create 2 park lots of at least 900 m2 - 100% (done)" and the
  toast "Objective complete: Create 2 park lots of at least 900 m2". No overlap with the chip or
  the utility bar.
- **District Overview modal** (`modal_district_overview.png`): opens from the chip, centered,
  dark shade, title/body/Close, no clipping; closes.
- **Crowds** (`crowd_far00000069.png`, `crowd_close00000069.png`): 1,200 walkers, near LOD meshes
  and far billboards; `--closeup` shows the 60 m / 140 m band boundary. No missing bodies.
- **Windowed perf suite** (`logs/test_perf_windowed.txt`): `test_perf.gd 210 assertions, 0 failures`,
  `tests: 210 assertions, 0 failures`, exit 0. The V-sync test ran windowed (not skipped); the only
  SKIP is the export artifact (`build/blockscape.exe` absent, export templates not installed).

## Commands actually run

```bash
# version + boot captures (movie writer always records the 1600x900 design canvas)
"$(bash scripts/godot.sh)" --version
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 \
  --write-movie agent-runs/followups/FU5/boot1600.png --quit-after 45
"$(bash scripts/godot.sh)" --path . --resolution 1280x720 \
  --write-movie agent-runs/followups/FU5/boot1280.png --quit-after 45     # records 1600x900

# windowed driver (real Main.tscn, real HUD/services; PNG via root.get_texture().get_image())
DRV="res://agent-runs/followups/FU5/fu5_driver.gd"
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 -s "$DRV" -- --mode=layout
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 -s "$DRV" -- --mode=scale --percent=80
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 -s "$DRV" -- --mode=scale --percent=100
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 -s "$DRV" -- --mode=scale --percent=150
"$(bash scripts/godot.sh)" --path . --resolution 2400x1350 -s "$DRV" -- --mode=scale --percent=100
"$(bash scripts/godot.sh)" --path . --resolution 2400x1350 -s "$DRV" -- --mode=scale --percent=150
"$(bash scripts/godot.sh)" --path . --resolution 1280x720  -s "$DRV" -- --mode=scale --percent=100
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 -s "$DRV" -- --mode=flyouts
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 -s "$DRV" -- --mode=mins
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 -s "$DRV" -- --mode=ghost
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 -s "$DRV" -- --mode=citizen
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 -s "$DRV" -- --mode=economy
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 -s "$DRV" -- --demo-scenario --mode=demo --action=scenario
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 -s "$DRV" -- --demo-scenario --mode=demo --action=zoning
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 -s "$DRV" -- --demo-utilities --mode=demo --action=utilities
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 -s "$DRV" -- --demo-roads    --mode=demo --action=traffic

# the dev scale probe, for F5 (prints effective 1.00 for 0.80 / 1.00 / 1.50)
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 -s res://ui/settings/perf_probe.gd -- --shots
"$(bash scripts/godot.sh)" --path . --resolution 1920x1080 -s res://ui/settings/perf_probe.gd -- --shots

# crowds (standalone harness)
"$(bash scripts/godot.sh)" --path . res://systems/sim/tier_b/CrowdPreview.tscn \
  --write-movie agent-runs/followups/FU5/crowd_far.png --quit-after 70
"$(bash scripts/godot.sh)" --path . res://systems/sim/tier_b/CrowdPreview.tscn \
  --write-movie agent-runs/followups/FU5/crowd_close.png --quit-after 70 -- --closeup

# the V-sync / perf suite with a real window (scripts/test.sh forces --headless)
"$(bash scripts/godot.sh)" --path . -s res://tests/run_tests.gd -- perf
# -> test_perf.gd 210 assertions, 0 failures; tests: 210 assertions, 0 failures; exit 0
```

Per-run stdout/stderr is in `agent-runs/followups/FU5/logs/` (`scale80.txt`, `scale150_1600.txt`,
`scale150_2400.txt`, `mins.txt`, `economy.txt`, `test_perf_windowed.txt`, …). No run printed a
`SCRIPT ERROR`; the only exit-time noise is the movie writer's
`ObjectDB instances leaked` / `resources still in use`, which the P3.1 report already traced to
`--write-movie` (the normal driver runs print none).

## Checks I could not run, and why

1. **A true 150 % on a 1600x900 window.** `GameSettings` clamps it to 143 %; I ran a 2400x1350
   window for the true 150 % (F1). A 1280x720 window at 150 % is clamped to 114 %, and a 1400x800
   window to 125 %; neither is the 150 % case.
2. **The scenario completion modal.** It needs the second objective (one full day under 65 dB(A));
   I did not run a day. The picker is in the same `ScenarioHud`, at the same z-index as F2, so the
   overlap finding applies to it too, but I did not see that modal.
3. **The monthly report with non-zero rows.** The empty district gives a zero report. A report with
   long revenue/expense lists and the insolvency banner/loan buttons was not produced.
4. **A real click-selected citizen.** There is no pointer-driving harness; I emitted
   `EventBus.selection_changed` with the live `AgentInspector` (index 0, valid) from the real
   `SimService`. The card rendered real rows; a click on a walker was not tested.
5. **A metric/traffic heatmap in the world.** There is no world-space consumer (F3), so no pixels
   exist to look at; only the legend swatch was checked.
6. **A 30°/45° junction at close range.** The road crop (`crop_road.png`) shows the demo T/Y at
   ~3x; the white bands at the junction read as crosswalks, no gap or z-fight was visible, but I
   did not orbit the camera or inspect an acute case.
7. **The utilities grid at close range.** `--demo-utilities` leaves the camera at 350 m; the lines
   are 1-px hairlines at that distance (F4). A closer look would not change the line width, but it
   would show the markers better.
8. **A repeatable scale test.** The capture driver is a one-off under `agent-runs/followups/FU5/`
   (`.gdignore`), so `scripts/test.sh` cannot reproduce these frames. The next step is a permanent
   test that mounts a lane root (so the legend chip is visible) and uses the engine's
   `1600 / factor` logical size.

## Uncommitted `ui/**` — separate note

The 9 modified files are a compact-bar redesign: bar 100->68 px, drawer 250->162 px, minimap
76->52 px, vitals on a 2-column grid, tokens reduced. Two observations belong to that work:

- The new vitals comment says the bar stays "narrow enough for a 1120 px logical window", but the
  **live bar's combined minimum is 1206 px** (measured in the real HUD). The bare-HUD audit prints
  1097 px because it mounts no lane root, so the overlay legend chip is hidden; with the chip
  hidden the live bar measures 1096 (chip 102 px + 8 px gap, `logs/chipmin.txt`). Either the right
  cluster must shrink or `MIN_LOGICAL_WIDTH` must rise to ~1240; F1 is worse because the bar grew.
- The sixth flyout tile (HOA rules) is the first casualty when the drawer is narrower than the
  tile row: at 143 % it is cut to a sliver, at 150 % on 2400 it is gone. The tile row does not
  reflow. This is visible in the current tree but may be fixed by the HUD edit in progress.

F1's clamp logic and F2's z-order are in files that are **not** modified (`ui/settings/game_settings.gd`,
`ui/HUDRoot.gd`, `systems/interaction/InteractionRoot.gd`), so they are not caused by the
uncommitted HUD work. The other findings are in unmodified `systems/` files.

## Files written (all under `agent-runs/followups/FU5/`)

- Captures: `boot160000000044.png`, `boot128000000044.png` (1600x900 render),
  `scale_80.png`, `scale_100_1600.png`, `scale_100_1280.png`, `scale_100_2400.png`,
  `scale_150_1600.png` (driver, 143 %), `scale_150_2400.png` (driver, true 150 %),
  `probe_80.png`, `probe_100.png`, `probe_150.png` (the invalid probe output),
  `layout_boot.png`, `modal_district_overview.png`,
  `modal_scenario_picker.png`, `data_mode_boot.png`, `data_noise.png`, `data_land_value.png`,
  `flyout_community.png`, `flyout_build.png`, `flyout_data.png`, `flyout_settings.png`,
  `ghost_valid.png`, `ghost_invalid.png`, `citizen_card.png`, `economy_report.png`,
  `demo_boot.png`, `demo_scenario.png`, `demo_zoning.png`, `demo_utilities_data.png`,
  `demo_traffic.png`, `crowd_far000000*.png`, `crowd_close000000*.png`, and the `crop_*.png`
  close-ups (chip, utility strip, flyout, bottom bar, road, utility lines, economy, ghost,
  minimap, 150 % right edge).
- `fu5_driver.gd` — the windowed driver used for the captures (layout/scale/flyouts/ghost/citizen/
  economy/demo/chipmin; ignored by `agent-runs/.gdignore`).
- `logs/*.txt` — each run's stdout/stderr, including `chipmin.txt` (the chip-hidden bar measure).
- This report, and `FU5.done`.

Nothing outside `agent-runs/followups/FU5/` was created or edited. The temporary copy of the
driver and the crop helper in the system temp folder are deleted; `user://fu5_scale_tmp.cfg` is
deleted.
