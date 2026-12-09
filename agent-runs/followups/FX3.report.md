# FX3 — world-space heatmaps: report

- Date: 2026-12-09
- Engine: Godot 4.8-beta3 (`4.8.beta3.official.c51ff06e8`), windowed Vulkan Forward+ for the captures.
- Lane: M (`systems/metrics/**`, plus new files under `systems/metrics/overlay/`) and `tests/test_metrics.gd`.
- Not touched: `ui/**` (including the uncommitted HUD work in progress), `tests/test_hud_chrome.gd`,
  `tests/test_mobility.gd` (modified by another agent in this checkout), `docs/CONTRACT-REQUESTS.md`,
  `project.godot`, `core/`, other lanes. No git command that changes files was run.

## Gate summary (real lines)

```
check: 242 scripts, 0 parse failures
check.sh: OK (project parse)
test_metrics.gd                 248 assertions, 0 failures
tests: 28063 assertions, 0 failures
test.sh: OK
```

`bash scripts/check.sh` exit 0, `bash scripts/test.sh` exit 0.

## Items

| id | result | where |
|---|---|---|
| F3 | **FIXED** | `systems/metrics/overlay/WorldHeatmapOverlay.gd:1`, `systems/metrics/overlay/world_heatmap.gdshader:1`, `systems/metrics/MetricsRoot.tscn:14`, `systems/metrics/MetricsRoot.gd:25`; tests `tests/test_metrics.gd:353` (`test_world_heatmap_draws_each_active_overlay_and_clears_when_off`), `:482` (`test_world_heatmap_draws_the_traffic_network_on_the_terrain`), `:738` (root integration) |
| F3b | **NOT FIXED** — lives in lane H's `ui/overlays/overlay_catalog.gd`, which this prompt does not let me write. Exact change below, and a proposed CR. | `ui/overlays/overlay_catalog.gd:21` |

## F3 — FIXED: a world-space heatmap renderer

### What was wrong

`OverlayService.get_heatmap()` had exactly two consumers, both in `ui/overlays/`: the picker's
availability probe and the legend chip's 14 px swatch. Nothing drew the image over the district, so
enabling Traffic, Noise, Land value (or any metric) changed only the swatch (FU5 F3).

### What I built

`WorldHeatmapOverlay` (a `MeshInstance3D`, `class_name WorldHeatmapOverlay`) is the one world-space
consumer of `OverlayService`:

- **Selection** (`_resolve_active_id`, line 192): reads `OverlayService.get_active()`, prefers the
  `&"info"` group, and skips a provider that implements `draw_overlay` (zoning draws its own 3D
  fills, so it needs no raster layer). No active heatmap overlay → `clear()`: mesh freed,
  `visible = false`, `set_process(false)`. **No renderer cost when nothing is on.**
- **Geometry** (`_build_geometry`, line 269): one ArrayMesh, one terrain-following quad per cell the
  provider left visible (100 x 100 cells of 4 m = 40,000 vertices, 40,000 UVs, 60,000 indices).
  Every corner samples `TerrainService.get_height_at` (or an injected `height_source`), plus 0.12 m;
  corners are cached until the terrain revision or the cell lattice changes. A transparent cell emits
  no quad, so traffic's empty ground stays empty (157 cells / 628 vertices for the demo network).
- **Colour** (`world_heatmap.gdshader`): the fragment shader samples the provider's own
  `ImageTexture` — the exact image the legend chip shows — at one UV per quad (the cell centre), so a
  cell is one flat ramp colour and no neighbour bleeds in. Alpha = texel alpha x 0.45, so the
  district stays readable.
- **Rate** (`poll_once`, line 166): the renderer polls at 0.5 s, the same rate as
  `OverlayCatalog.POLL_SECONDS`, and also reacts immediately to `EventBus.overlay_toggled`. A data
  refresh is a **shader-uniform swap** (`_apply`, line 215); the geometry is rebuilt only when the
  drawn-cell mask, the lattice or the terrain revision changes.
- **Installation**: a `HeatmapOverlay` node in `MetricsRoot.tscn` (the lane-M root `Main` already
  installs), with `MetricsRoot.get_heatmap_overlay()` (line 25) for tests and scripted checks. It
  reads `OverlayService`, so lane V's traffic provider draws through the same layer. No `Main.tscn`,
  `project.godot` or `ui/` edit.

### Why the shader does its own depth test

A first version sat at terrain + 0.30/0.55 m. The FU5 capture showed a traffic overlay hidden under
the asphalt: a road is a smooth ribbon between node heights, so on rolling ground its surface stands
up to **1.5 m** above the terrain mid-span (`HEIGHT at (-20.0, 0.0) terrain=2.322 highest=3.881
(seg_1)`), and a junction slab is raised to the highest ground under its pavement. A fixed height
either sinks under the road or floats the layer like a sheet.

So the material uses `depth_test_disabled` and discards a fragment only where the scene depth is more
than `depth_tolerance` (1.8 m) in front of it. The layer hugs the terrain (0.12 m), paints the road
and the curb, and is still hidden by a wall, a tree or an agent. Measured gaps
(`HEIGHT at (0.0, 0.0) ... gap=0.420`, `at (0.0, 20.0) ... gap=0.031`) are all inside the tolerance.

View space is `-Z` forward, so a surface in front of the layer has a **greater** `z`:
`if (scene_view.z > VERTEX.z + depth_tolerance) discard;` (`world_heatmap.gdshader:39`). The first
version had the comparison the other way round: the layer then painted over every building and
dropped out where the visible ground was far behind it. `close_heatmap_traffic.png` now carries a 9 m
opaque block at world (24, 1, 6) (`--block` in the driver): the block keeps its own pink, and the
roads around it stay green — the occlusion rule works.

### Tests (all headless, in `tests/test_metrics.gd`)

`test_world_heatmap_draws_each_active_overlay_and_clears_when_off` (line 353):

- with no overlay active: `mesh == null`, `is_processing() == false`, `get_cell_count() == 0`;
- for **each** provider this lane registers (noise, pollution, safety, education, land value):
  activating sets `get_active_id()`, builds a mesh, keeps the poll alive, covers 100 x 100 cells, and
  every mesh colour **equals that provider's own image pixel** (r, g, b within 0.01) at the layer's
  0.45 alpha — i.e. the legend ramp reaches the world;
- deactivating clears the mesh, the active id, the per-frame work and every colour;
- geometry: 4 vertices / 6 indices per cell, a vertex on the terrain (`height + 0.12`), every
  triangle facing up (`Geom2D.faces_up`), UV = the cell centre (50.5/100, 40.5/100);
- every active overlay's material samples that provider's own texture (`surface_get_material(0)` is a
  `ShaderMaterial` whose `heatmap` parameter **equals** `provider.get_heatmap()`);
- a data revision change is applied by `poll_once()` (`get_apply_count()` +1) **without** a geometry
  rebuild (`get_build_count()` unchanged), an unchanged revision does nothing at all, and the 0.5 s
  `_process` timer — not just the test seam — waits out an early tick and then applies the change;
- a self-drawn provider (a fake with `draw_overlay`) leaves the layer empty and the process off.

`test_world_heatmap_draws_the_traffic_network_on_the_terrain` (line 482): lane V's provider drives the
same renderer; only road cells get a quad; a free-flowing road is green; the layer follows an injected
6 m shelf under the road (`y = 6.12`); a jam rebuild swaps the texture (`apply_count` +1, no geometry
rebuild) and the road turns red; switching off clears it.

`test_metrics_root_registers_the_service_and_five_overlays` (line 738): the real `MetricsRoot.tscn`
installs the layer, `get_heatmap_overlay()` returns the scene's node, nothing is drawn before an
overlay is on, activating Noise paints the district (10,000 cells), switching it off clears it.

### Measured cost (windowed 1600x900, AMD RX 9060 XT)

```
HEATMAP noise   verts=40000 cells=10000 builds=1 applies=1 build_us=12516
HEATMAP land    verts=40000 cells=10000 builds=2 applies=2 build_us=3012    # heights cached
HEATMAP traffic verts=628   cells=10000 builds=3 applies=4 build_us=474
HEATMAP off_after visible=false surfaces=0 builds=3 applies=4
```

The first build includes 10,201 terrain samples; every later geometry build is ~3 ms, and a data
refresh costs no mesh work at all (the per-poll work is a 10,000-byte mask scan, ~0.3 ms). The build
budget is 16 ms, the same ceiling `MobilityRoot` allows a road rebuild; it never fires.

### Visual evidence (windowed, `--demo-roads`)

- `heatmap_off.png` → `heatmap_noise.png`: district pixel (600,500) `(97,121,78)` → `(168,180,115)`;
  the noise field shows as green edges with an amber halo around the Y-junction.
- → `heatmap_land_value.png`: (600,500) `(166,182,124)`, a different ramp.
- → `heatmap_traffic.png`: junction pixel (800,450) `(61,61,61)` → `(90,143,108)`; the whole road
  network reads green at the 350 m default camera (`heatmap_traffic.png`) and at 120 m
  (`close_heatmap_traffic.png`).
- → `heatmap_off_after.png` is pixel-identical to `heatmap_off.png` at every sampled point; the
  traffic frame differs from it in 35,042 pixels, 35,350 in the world crop, and 11,219 in the same
  crop before the depth tolerance was added.
- `crop_grid_small.png` is the 2 x 2 comparison (off / traffic / noise / land value) used to judge
  it; `close_heatmap_traffic.png` from the `--block` run is the occlusion proof (see above).

## F3b — NOT FIXED: pollution has no HUD row

`MetricConfig.overlay_specs()` registers a `&"pollution"` provider
(`systems/metrics/MetricsRoot.gd:18`), and the renderer draws it today — the F3 test activates it and
compares its pixels. But the only HUD catalogue is `ui/overlays/overlay_catalog.gd` (lane H), and
`SPECS` has no `pollution` entry, so `picker_ids()` and the Data flyout never offer it. That file is
not one of the user's modified files, but it is outside this prompt's write list, so I did not edit
it. The exact change:

```gdscript
 const SPECS := [
 	{"id": &"noise", "label": "Noise", "icon": &"ti-wave-sine", "group": GROUP_INFO},
 	{"id": &"traffic", "label": "Traffic", "icon": &"ti-road", "group": GROUP_INFO},
 	{"id": &"safety", "label": "Safety", "icon": &"ti-shield-check", "group": GROUP_INFO},
 	{"id": &"education", "label": "Education", "icon": &"ti-school", "group": GROUP_INFO},
 	{"id": &"land_value", "label": "Land value", "icon": &"ti-cash", "group": GROUP_INFO},
+	{"id": &"pollution", "label": "Pollution", "icon": &"ti-leaf", "group": GROUP_INFO},
 	{"id": &"grids", "label": "Grids", "icon": &"ti-square", "group": GROUP_GRIDS},
 	{"id": &"zoning", "label": "Zoning", "icon": &"ti-map-pin", "group": GROUP_INFO},
 ]
```

- `ti-leaf` is the closest existing glyph: `assets/icons/tabler/ti-cloud.svg` does **not** exist, so
  `Icons.get_icon(&"ti-cloud")` would return a null texture and leave a blank tile.
- Also update the file's header comment at `ui/overlays/overlay_catalog.gd:10`: "The seven ids are the
  six Wave-3 metric fields plus zoning" becomes eight ids / seven fields.
- Do **not** add it to `TOOLBAR_IDS`: the top strip is six toggles by design, and FU5 F1 already
  reports the bottom bar/legend width as tight.
- After the row lands, `test_metrics.gd:353` already proves the world layer draws pollution. The picker
  test derives its count from `OverlayCatalog.picker_ids().size()` (`tests/test_inspector.gd:498`), so
  it needs no edit; only the header comment moves.

## Proposed CRs

Do not add these to `docs/CONTRACT-REQUESTS.md` for this run (the prompt forbids editing it); the
integrator can paste them.

```markdown
### CR-0xx — HUD catalogue needs the pollution overlay id
- Requested by: lane M (FX3 / F3b)
- Why: MetricConfig.overlay_specs() registers a `&"pollution"` provider and the world heatmap draws
  it, but `OverlayCatalog.SPECS` has no row, so the Data picker and the flyout cannot switch it on.
- Proposed change: add `{"id": &"pollution", "label": "Pollution", "icon": &"ti-leaf", "group": GROUP_INFO}`
  to `OverlayCatalog.SPECS` (not to `TOOLBAR_IDS`). No signature changes.
- Fallback used meanwhile: none is possible from lane M; `OverlayService.set_overlay(&"pollution", true)`
  works but has no UI.
- Blocks: nothing (F3's renderer is provider-agnostic and already draws it).
```

No frozen signature was changed. No new cross-lane contract is needed: the renderer consumes only
`OverlayService` (autoload, contract §5c) and `TerrainService` (contract §5).

## Known gaps

1. The shader's colour output cannot be asserted headless (no rendering device), so pixel proof is the
   windowed captures, not a test. The headless tests assert the provider texture, its texels, the UV
   mapping and the geometry; the shader maps one texel to one quad by construction.
2. `depth_tolerance = 1.8 m` is a heuristic: a road raised more than 1.8 m above the terrain (a
   flyover) hides the layer there, and geometry within 1.8 m of the ground (kerbs, low walls, agent
   legs) can be tinted. Chosen over a fixed layer height, which was measurably wrong (see above).
   The depth texture is the opaque prepass, so a transparent surface (the water plane) is both unseen
   by the rule and drawn before the layer (priority 1): the field tints a lake. Water cells carry a
   metric value, so that reads as intended, but it is a known behaviour, not a designed one.
3. Pollution still has no HUD row (F3b) until lane H adds it.
4. A provider that draws itself (`draw_overlay`, e.g. zoning) keeps this layer idle by design, so
   Zoning mode shows its own fills and no heatmap.
5. The first ever build of a district mesh costs ~12 ms because it samples 10,201 terrain heights;
   later overlay switches are ~3 ms and data refreshes are free. Under the 16 ms rebuild ceiling the
   project already uses for `MobilityRoot`, but it is a one-frame hitch on a click.

## Files

- Created: `systems/metrics/overlay/WorldHeatmapOverlay.gd`,
  `systems/metrics/overlay/world_heatmap.gdshader`
- Edited: `systems/metrics/MetricsRoot.gd` (accessor + note), `systems/metrics/MetricsRoot.tscn`
  (the `HeatmapOverlay` node), `tests/test_metrics.gd` (two tests + root assertions)
- Evidence (not project code, under `agent-runs/.gdignore`): `agent-runs/followups/FX3/*.png`,
  `fx3_driver.gd`, `logs/*.txt`

## Commands run

```bash
bash scripts/check.sh
bash scripts/test.sh
bash scripts/test.sh metrics
"$(bash scripts/godot.sh)" --headless --path . -s res://agent-runs/followups/FX3/fx3_driver.gd -- --demo-roads --probe
"$(bash scripts/godot.sh)" --headless --path . -s res://agent-runs/followups/FX3/fx3_driver.gd -- --demo-roads --heightprobe
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 -s res://agent-runs/followups/FX3/fx3_driver.gd -- --demo-roads
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 -s res://agent-runs/followups/FX3/fx3_driver.gd -- --demo-roads --closeup
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 -s res://agent-runs/followups/FX3/fx3_driver.gd -- --demo-roads --closeup --block
```

Per-run stdout is in `agent-runs/followups/FX3/logs/`; no run printed a `SCRIPT ERROR`, a shader
compile error or a `PERF` warning.
