# FX5 — pollution in the HUD catalogue: report

- Date: 2026-12-09
- Lane: H. Wrote only `ui/overlays/**` and `tests/test_hud_binding.gd`.
- Not touched: `ui/chrome/**`, `ui/theme/tokens.gd`, `ui/vitals/**`, `ui/minimap/**`,
  `ui/flyout/flyout_content.gd` (the user's uncommitted work), `tests/test_hud_chrome.gd`,
  `docs/CONTRACT-REQUESTS.md` (run override), `project.godot`, `core/`, other lanes' files.
  No git command that changes files was run.

## Gate summary (real lines)

```
check: 242 scripts, 0 parse failures
check.sh: OK (project parse)
tests: 28098 assertions, 0 failures
test.sh: OK
```

`bash scripts/check.sh` exit 0, `bash scripts/test.sh` exit 0.

## Item

| id | result | where |
|---|---|---|
| FX5 / F3b | **FIXED** for the Data picker, Data flyout, legend and world heatmap. Top strip **not** changed — see "Top strip" below. | `ui/overlays/overlay_catalog.gd:28` (row), `:11` (header), `:34` (`TOOLBAR_IDS` note); test `tests/test_hud_binding.gd:386` |

## What was wrong

`MetricConfig.overlay_specs()` (`data/MetricConfig.gd:154`) has registered a `&"pollution"`
provider since P3.2, and FX3's world renderer draws it. But the only HUD-side id list,
`OverlayCatalog.SPECS`, had no row, so `picker_ids()` never offered it: no Data picker chip, no
Data flyout tile, and no path for a player to switch it on.

## The change (exactly F3b)

```gdscript
	{"id": &"land_value", "label": "Land value", "icon": &"ti-cash", "group": GROUP_INFO},
	{"id": &"pollution", "label": "Pollution", "icon": &"ti-leaf", "group": GROUP_INFO},
	{"id": &"grids", "label": "Grids", "icon": &"ti-square", "group": GROUP_GRIDS},
```

- `ui/overlays/overlay_catalog.gd:28` — the row, in the info group, after land value.
- `ui/overlays/overlay_catalog.gd:11` — header comment: seven ids / six Wave-3 fields became
  eight ids / six metric overlays, plus grids and zoning.
- `ti-leaf` exists (`assets/icons/tabler/ti-leaf.svg`), so the chip renders a real glyph;
  `ti-cloud` does not, and `Icons.get_icon()` would have silently fallen back to `circle-dot`.
- The Data flyout and the legend needed no edit: `FlyoutContent.overlay_states()` reads
  `OverlayCatalog.states()` (`ui/flyout/flyout_content.gd:100`) and `OverlayLegendChip` reads
  the same catalogue.

## Test

`tests/test_hud_binding.gd:386`
`test_the_data_picker_switches_pollution_on_the_world_heatmap()`, plus the local fixtures
`_clear_overlays()` at `:1822` and `_release_metrics_root()` at `:1830`.

It walks the path a click takes:

- `OverlayCatalog.spec(&"pollution")` has label `Pollution`, icon `ti-leaf` (and
  `assets/icons/tabler/ti-leaf.svg` exists), group `info`; `picker_ids()` contains the id;
- the real `systems/metrics/MetricsRoot.tscn` is mounted, so the real `MetricOverlayProvider`
  registers under `&"pollution"` and FX3's `WorldHeatmapOverlay` is the scene's own layer (the
  same lane-root pattern this suite already uses for `RoadRoot.tscn`);
- in Data mode the shipped HUD's picker has a `pollution` chip, enabled by the live provider,
  labelled `Pollution`; at 1280 x 720 the taller panel still stops above the bottom bar;
- pressing the chip activates the overlay, and the world layer **follows it in the same frame**
  (`EventBus.overlay_toggled`): `get_active_id() == &"pollution"`, the shader's texture equals
  `OverlayService.get_heatmap(&"pollution")`, the mesh exists, one cell per heatmap texel, the
  middle cell is drawn at the layer's 0.45 alpha;
- the minimap legend names `Pollution`, the Data sheet has a `pollution` tile with
  `overlay:pollution` and the leaf icon, enabled while the provider is live;
- pressing the Data tile (the HUD's real `overlay:` route, `ui/HUDRoot.gd:800`) switches it off
  again and the world layer clears.

Mutation check (the test would have caught F3b): with the SPECS row removed, the focused suite
reported `537 assertions, 6 failures`, including
`the catalogue has a pollution row` and `the panel has a pollution chip`; the row was restored
(`cmp` clean) and the suite returned to 556 assertions / 0 failures.

## Top strip — not changed, and why

The prompt asks for pollution "in the Data picker and the top strip". The strip is
`UtilityBar`, built only from `OverlayCatalog.TOOLBAR_IDS` (`ui/chrome/utility_bar.gd:125`), so the
only in-lane way to add a button is to add the id to `TOOLBAR_IDS`. That was **not** done, for three
reasons that all sit outside this lane's write list:

1. **Two other lanes' tests fix the strip at six.** `tests/test_inspector.gd:558` asserts
   `get_overlay_buttons().size() == 6`. `tests/test_metrics.gd:279` asserts the bar offers five
   metric ids plus grids, and `:296` asserts four of this lane's providers match the bar. With
   pollution in `TOOLBAR_IDS` those become 7, 6 and 5, so `scripts/test.sh` would exit 1. Neither
   file is in lane H's write list, and both are another lane's guard.
2. **F3b itself forbids it**: "Do not add it to `TOOLBAR_IDS`: the top strip is six toggles by
   design, and FU5 F1 already reports the bottom bar/legend width as tight."
3. **The bar is the user's uncommitted work** (`ui/chrome/**`), which this run must not edit, and
   `tests/test_hud_chrome.gd` checks that it clears the status chip at several viewport sizes. A
   seventh 28 px toggle plus separation is a layout risk I cannot measure in that file's tests
   without editing them.

So pollution is selectable from the Data picker, the Data flyout and the legend, which is the
player path F3b names, and the strip keeps its six toggles. If the strip is wanted after all, the
change is `&"pollution"` in `OverlayCatalog.TOOLBAR_IDS` (`ui/overlays/overlay_catalog.gd:34`),
`tests/test_inspector.gd:558` 6 -> 7, `tests/test_metrics.gd:279` 5 -> 6 and `:296` 4 -> 5, then one
windowed look at 1280. That needs lane H *and* lane M, so it is not this prompt's single-lane fix.

## Audit pass (freebuff-auditor, this run)

Applied inside the write list:

- the lane-root test now saves and restores the `&"metrics"` registration
  (`_release_metrics_root`, `tests/test_hud_binding.gd:1830`) on every exit path, so a fixture
  registered by an earlier suite is not replaced or lost;
- the cell count is compared with the heatmap's own width x height instead of a hard-coded
  10,000, which removed the HUD suite's dependency on lane M's field size; the middle cell comes
  from the texture too;
- one assertion that the picker's new seventh row still clears the bottom bar at 1280 x 720;
- the report's `tests/test_metrics.gd` citations now name the real guards (`:279`, `:296`).

Not changed, with reason: the test still mounts the real `MetricsRoot.tscn` and calls
`get_heatmap_overlay()` instead of using a fake provider. That is the point of the test — the bug
was "the real provider has no player path" — and this suite already mounts `RoadRoot.tscn` the
same way. `_clear_overlays()` reproduces five lines from `tests/test_inspector.gd:1088` because
each test file is self-contained by design (`tests/TestCase.gd`).

## Contract requests

None. No frozen signature changed: the edit adds a const-array entry and the test uses only
`OverlayService`, `OverlayCatalog`, `HUDRoot`, `FlyoutContent`, `MetricsRoot` and
`WorldHeatmapOverlay` public members. (The run override also forbids editing
`docs/CONTRACT-REQUESTS.md`.)

## Known gaps

1. The top strip has no pollution button (see above). This is the one item of the prompt not
   delivered as written, and it needs a decision: F3b says six toggles by design, FX5 asks for a
   strip button. I kept the six-toggle design because its two guards are outside this lane.
2. The test uses the real `MetricsService` field, whose values before a recompute are the neutral
   defaults, so it proves the row/chip/layer path and not the pollution *model* — lane M's
   `tests/test_metrics.gd` owns the value and colour proof, and its F3 test already compares every
   pollution pixel.
3. Headless has no rendering device, so the test asserts the provider texture, the mesh and the
   per-cell alpha, not screen pixels, and the picker's fit is an assertion, not a look. FX3's
   windowed captures cover the shader; nobody has viewed Data mode with the new row.

## Commands run

```bash
bash scripts/check.sh                                  # 0, 242 scripts, 0 parse failures
bash scripts/test.sh hud_binding                       # 0, 556 assertions
bash scripts/test.sh inspector                         # 0, 312 assertions
bash scripts/test.sh metrics                           # 0, 248 assertions
bash scripts/test.sh                                   # 0, 28098 assertions
# mutation: SPECS row removed -> hud_binding 537 assertions, 6 failures; row restored (cmp clean)
#           -> hud_binding 556 assertions, 0 failures
```
