# BC5.2.fix — applied curb plans render in the district

**Verdict: PASS.** The applied driveway cut now appears in the real `RoadRoot`
render path. The coordinator's D3 gap and N2 signal gap are closed. A windowed
camera probe on the shipped sloped landscape records the mounted road mesh with
**0 sidewalk triangles inside a perpendicular cut** and **0 inside a 35° cut**,
where the baseline had 14 in the same 3.5 m interval. The apron wall now uses the
same draped ground as its top; both cut faces measure a **0.0000 m** gap on the
sloped fixture. Apply and restore replace one segment once, not twice. Restore,
save/load and the exposed `RoadService` signatures are unchanged.

- **Scope:** BC5.2 road grant plus `systems/roads/RoadRoot.gd` (the new grant for
  this fix). No Building-lane file, shared contract, Git operation or agent was
  touched.
- **Worktree:** `D:/projects/Blockscape-creator`. Engine pinned to
  `Godot_v4.8-beta3_win64_console.exe` (`4.8.beta3.official.c51ff06e8`). Every
  Godot run used a fresh `/tmp/bc52-fix-*` `APPDATA`.

## 1. Root causes and fixes

### D3 — applied plan invisible in RoadRoot

`RoadRoot._build_segment()` called `RoadMeshBuilder.build()` directly, so it never
received the curb cuts or the apron. It also connected neither
`RoadService.curb_plans_changed` nor `curb_mesh_dirty`. The coordinator measured
28 sidewalk triangles in the cut on the rendered mesh and 0 on the service mesh.

`RoadRoot` now:

- calls `RoadService.build_segment_mesh(segment.id, trim_start, trim_end, ground,
  raise_start, raise_end)` through a small `_segment_mesh()` seam. If the facade
  is not attached to this network it falls back to the old `RoadMeshBuilder.build()`
  (headless tool-only use), so ordinary behavior is preserved;
- keeps `_segment_instances` and `_aprons` / `_raises` from the full rebuild;
- connects both `curb_plans_changed` and `curb_mesh_dirty`. `curb_plans_changed`
  is used for a wholesale **signature diff**, not a blind rebuild, so an undo or
  rollback is caught even though `restore_curb_state()` previously emitted no
  dirty signal. `curb_mesh_dirty` marks one segment;
- feeds both into one `_curb_dirty` set and one deferred `_flush_curb_rebuild()`.
  The flush frees and rebuilds only the changed segment with the saved junction
  trims and raises.

On a terrain edit the full rebuild clears the curb dirty set, so a sculpt still
runs the existing single RoadRoot rebuild. No new full rebuild was added.

### N2 — restore emitted no dirty segment

`RoadService.restore_curb_state()` now collects the segment ids in the old and new
snapshot and emits `curb_mesh_dirty(segment_id)` for each after
`curb_plans_changed`. `clear_curb_plans()` does the same. A renderer that listens
only to the dirty signal now catches undo, rollback and a cleared save.

### Apron wall / ground seam on the sloped fixture

`DrivewayCurbPlan.build_apron_surface()` sampled the apron top with the `ground`
callable but `_add_side_wall()` re-sampled with `Callable()`. On a draped road the
wall was built on the raw node line while the top was lifted by the terrain, so
the cut face separated from the ramp by the drape height.

`_add_side_wall()` now accepts `ground` and passes it to `_sample_frame()`. The
wall and the top share the exact same frame at each cut boundary. The new
regression test `test_apron_side_walls_follow_a_draped_road` uses a 0.8 m raised
ground and asserts the wall spans `0.89..1.04 m`, not `0.06..0.21 m`.

## 2. Files changed

| File | Change |
|---|---|
| `systems/roads/RoadRoot.gd` | Service mesh seam, both curb signals, coalesced per-segment rebuild, signature diff, terrain-edit dedupe. Existing materials, junction trim/raise, crosswalks and input untouched. |
| `systems/roads/RoadService.gd` | `restore_curb_state()` and `clear_curb_plans()` emit `curb_mesh_dirty` for every affected segment. All public signatures unchanged. |
| `systems/roads/DrivewayCurbPlan.gd` | `_add_side_wall(..., ground)` forwards the draped-frame sampler. |
| `tests/test_bc52_curb.gd` | New draped-wall test, new mounted RoadRoot perpendicular/restore/angled/reload test, dirty-segment assertions. 443 assertions. |
| `agent-runs/.../BC5.fix-evidence/` | Windowed camera probe, log, five PNGs (new evidence only). |

No other production or test file was edited. Pricing, rollback and the
`CurbSitePlanAdapter` still belong to the Building lane and were not touched.

## 3. Evidence from the mounted render path

Probe: `BC5.fix-evidence/render_probe.tscn` / `.gd`, run windowed on the pinned
engine with `APPDATA` isolated. It mounts the real `RoadRoot.tscn` under a
`SubViewport` with a `Camera3D`, a sun, and a real `TerrainCanvas` running
`generate_landscape(LANDSCAPE_SEED)`. A street runs along X at Z = 20.8; both
plans are on the +Z sidewalk. The camera sits on the lot side, as a player would.

Log: `BC5.fix-evidence/render_probe.log`. Renderer:
`Vulkan 1.4.359 - Forward+ - Using Device #0: AMD Radeon RX 9060 XT`.

| Observation | Mounted result |
|---|---|
| Baseline (no plan) | 3 surfaces, **14 sidewalk-top triangles** in the 3.5 m sample interval, 0 risers |
| Perpendicular 3.5 m | 4 surfaces, **0 top / 0 riser** in `33.25..36.75` (world X `23.25..26.75`), `apply_delta=1` |
| Angled 4.0 m at 35° | 4 surfaces, **0 top / 0 riser** in `31.16..37.44` (world X `21.16..27.44`), cut width **6.28 m**, `apply_delta=1` |
| Save/load in the probe | `save_has_one_curb=true`, `load_ok=true`, reload plans = 1 |
| Restore in the unit suite | exact earlier mounted mesh, one segment replacement |
| Sloped wall seam, cut start | `wall_y=4.456..4.606`, `top_y=4.456..4.606`, **gap 0.0000 m** |
| Sloped wall seam, cut end | `wall_y=4.175..4.325`, `top_y=4.175..4.325`, **gap 0.0000 m** |

`apply_delta=1` counts the segment-instance entries added by the apply. The unit
test also counts exactly one child for apply, one for restore and one for the
second apply; the flat `_curb_dirty` set is the reason both signals do not cause
two rebuilds.

### Visual observations (1280 × 720)

![Perpendicular cut](BC5.fix-evidence/BC5.fix.perpendicular.png)

- **Perpendicular:** a 3.5 m paved ramp replaces the raised sidewalk at the cut.
  The curb riser is absent for the full cut; the adjacent sidewalk continues at
  both ends. The asphalt edge line and the rest of the road are unchanged. No
  terrain shows through the apron.
- **Angled:**

![Angled cut](BC5.fix-evidence/BC5.fix.angled.png)

  The 35° plan widens the opening to 6.28 m. The ramp is visibly wider, both cut
  faces are present, and the sidewalk outside the cut stays at full height. No
  sidewalk top or curb riser remains inside the opening.

- **Seam close-up:**

![Seam close-up](BC5.fix-evidence/BC5.fix.seam-close.png)

![Seam zoom](BC5.fix-evidence/BC5.fix.seam-zoom.png)

  The apron side face meets the ramp and the full-height sidewalk along one edge.
  The zoom shows no green terrain between them. A thin dark line remains at the
  hard tile/normal edge under grazing light; it is a shading transition, not an
  opening: the wall and top vertices are coincident (0.0000 m). The full-height
  outer skirt continues past the cut.

## 4. Gates (real exits)

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 339 scripts, 0 parse failures` · `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh bc52_curb` | `test_bc52_curb.gd 443 assertions, 0 failures` · `test.sh: OK` | 0 |
| `bash scripts/test.sh` | `tests: 36533 assertions, 0 failures` · `test.sh: OK` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 608 assertions, 0 failures` · `test.sh: OK` | 0 |
| Windowed camera probe | `BC5FIX SUMMARY failures=0` · 5 PNGs saved, exit 0 | 0 |

The full suite includes the parallel Building-lane tests
(`test_bc51_curb_delta.gd` 42, `test_bc51_transactions.gd` 333), the road math and
scene suites, mobility, terrain, save and the BC5.2 suite. All pass. The headless
perf suite still skips V-sync because it has no window; the camera probe supplied
the windowed render check.

## 5. Preserved behavior

- **Ordinary roads:** with no plans, `RoadService.build_segment_mesh()` is the
  same `build_with_curb_cuts(..., [])` path as `RoadMeshBuilder.build()`. Existing
  mesh equality tests and `test_road_math` (373 assertions), `test_scene` (99) and
  `test_mobility` (326) pass.
- **Terrain and junctions:** junction trims/raises and crosswalk bands are still
  computed by RoadRoot and passed through. A terrain edit still runs the existing
  single full rebuild; the curb dirty set is dropped in that case.
- **Exact restore:** the mounted restore compares equal to the pre-plan mounted
  mesh, including the dead-end trims and drape. `restore_curb_state()` still
  returns the same `Error` and still accepts the same snapshot.
- **Save/load:** rules unchanged; the road section still carries
  `"curbs": {"version": 1, "plans": [...]}` only when plans exist. The mounted
  test saves, loads into the same live network, and asserts the same road section,
  4 surfaces and 0 cut triangles. The service probe loads into a fresh network and
  keeps one plan.
- **Exposed RoadService signatures:** `prepare_driveway_connection`,
  `apply_curb_plan`, `remove_curb_plan`, `get_curb_plans`, `capture_curb_state`,
  `restore_curb_state`, `clear_curb_plans`, `build_segment_mesh` and both signals
  are unchanged. This fix adds no public API.
- **Building lane:** pricing, rollback, quotes, the site-plan adapter and the
  command stack were not edited. The applied plan now becomes visible; the
  adapter/pricing work remains theirs.

## 6. Remaining gaps

- The camera evidence uses a straight street on the shipped sloped landscape. A
  tight crest and a curved road are covered by the draped-frame unit test, not by
  a camera frame. The wave gate can repeat the probe on a curved arm.
- The probe is evidence under `agent-runs`, not a shipped scene or a CI visual
  test. It is reproducible with the command below.
- The hard-edge dark line at the apron/sidewalk tile junction is shading, not a
  mesh gap; a later material pass can soften it.
- A live load rebuilds the graph once and then one segment for the restored curb.
  That is two phases by construction (graph then metadata), not two responses to
  one apply; apply and restore are one segment rebuild each.
- Multiple live `RoadRoot` instances remain unsupported (one facade network), as
  before.

## 7. Reproduce

```bash
cd /d/projects/Blockscape-creator
export APPDATA="$(mktemp -d /tmp/bc52-fix-render.XXXXXX)"
"$(bash scripts/godot.sh)" --path . \
  res://agent-runs/building-creator/wave-5/BC5.fix-evidence/render_probe.tscn
# BC5FIX SUMMARY failures=0
```

The probe overwrites the five PNGs and `render_probe.log` in
`BC5.fix-evidence/`. It exits non-zero if a cut keeps a road sidewalk triangle,
an apron surface is missing, the apply adds more than one segment, a save loses
the curb, or a cut face separates from its top.

## 8. Lane discipline

No Git command, commit, tag or shared-contract edit was made. No agent was
spawned. Only the three road scripts, the BC5.2 test and the new evidence/report
files were written in this worktree.
