# BC4.assembly.review — Wave 4: resolved blueprint, geometry and quote

- Reviewer: independent, read-only lane. Production code was not edited.
- Tree: `D:/projects/Blockscape-creator`, branch `codex/building-creator` at `1750f08` plus the
  uncommitted Wave 4 tree.
- Wrote: this file and `BC4.assembly.review.done` only. Temporary probes lived in
  `tests/_bc4_review_*` and `.review-probe/`; their `.gd` and `.uid` files were removed after the
  run. A pre-existing untracked `.review-probe/` scratch folder was empty when the probe was
  removed, and the folder went with it.
- **Verdict: NOT READY.** The geometry, material, ID and save seams hold. Two quote defects are
  real (F1, F2) and the shared gate is red (B1). F1 and F2 are decisions for the BC4.2 owner and
  the integrator, not cosmetic notes.

| Area | Result |
|---|---|
| Exterior normals / winding, visible side | **PASS** — 0 mismatches in 1 554 triangles |
| Courtyard hole, openings on straight and curved runs | **PASS** — hole open, curve cut follows the arc |
| Material slots and one surface per material | **PASS** — palette only, no null or unknown slot |
| Preview vs saved vs reopened geometry | **PASS** — identical per-material triangle counts |
| Deterministic values, signature and IDs | **PASS** — repeated draft and reopen agree with the draft's explicit `id` |
| Backwards compatibility, corrupt saved states | **PASS** — v1 shell loads; bad versions and paths refused |
| Integer cents, lines sum to the total, single charge (openings, open runs) | **PASS** |
| Quote correctness with a courtyard (F1) | **FAIL** — slab and foundation price the void |
| Quote correctness for feature roofs (F2) | **FAIL** — per-piece price reads a missing key; under-billed |
| Shared gate `scripts/test.sh` (B1) | **FAIL** — 2 stale-helper assertions |

## 1. How I checked it

I built a mixed draft and called the frozen seam
`ExteriorAssembly.assemble(draft, selection)`; then saved, reopened and re-assembled it:

- 10 × 14 m lower ring around a 6 × 6 m courtyard (four blocks), plus an upper storey that covers
  only the 10 × 4 m north wing, linked with `stack_id`.
- Three roof pieces at two base heights: a 32° gable over the north wing at 6.0 m, a 0.9 m parapet
  over the south wing at 3.0 m, and a flat over the west wing at 3.0 m.
- Openings: one 1.4 × 1.2 m window on the straight outer south face, one 1.2 × 1.1 m window on the
  straight outer north face, and one 1.0 × 1.2 m window on a free-standing 6 m curved garden wall
  (`bulge 0.3`, 2.6 m high).
- Named finishes: a `perimeter` `wall_field` paint (`stucco_fine`, base `render`) on the lower story.
- Split platform: a 3 × 4 m terrace at +0.4 m with a massing `stair` access; a details `stair` on
  the upper story and a porch.
- Site: a 4 m driveway apron, a site light and a bollard.

Checks were run with temporary `-s` probes that extend the same public API the Studio uses. The
probe files are deleted; every finding below has a short repro that needs no probe.

## 2. What holds (measured, not assumed)

- **Quote arithmetic.** Total 16 066 569 cents. Breakdown: construction 14 270 600,
  facade_finishes 144 206, curved_walls 438 700, details 522 463, site_work 443 000,
  massing 247 600. Every line is a positive `int`; the lines sum exactly to the total; the total
  equals `blueprint.calculate_base_cost()` and `shell_cost + open_runs + feature_cents`.
- **One charge, not two.** A 1.2 × 1.2 m window on a plain brick wall adds 32 200 cents, which
  is `OPENING_WINDOW 28 000 × 1.15` (the facade multiplier). No `facade_finishes` line appears.
  The envelope window is written into the `FloorData` wall, so the shell price and the mesh cut
  the same hole. A separate draft with an off-envelope full wall, a half wall and a fence bills
  exactly three lines — `open_walls` 383 000, `half_walls` 93 600, `fences` 153 200 — with no
  facade line; the four lines sum to 4 707 700, the quoted total. No double charge on either path.
- **Exterior normals.** `MeshSurfaceSet`'s rule (flip when the right-hand cross points along the
  wanted normal) gives a stored normal on the side Godot renders the front face. Checked on all
  1 554 triangles against the **average of the three corner normals**: 0 cases where the plane
  normal and that average disagree. 20 front-facing shell triangles sit near the south face (the
  holed 10 m wall plus the porch); no triangle centre falls inside the window rectangle. The
  curved window's glass sits at most 0.039 m from the arc polyline, so it follows the curve, not
  the chord.
- **Courtyard mesh.** `append_slab_with_holes()` emits 104 m² of upward concrete for the lower
  ring; no triangle centre lies inside the 6 × 6 m void. The courtyard wall face is real and the
  opening rows resolve against it.
- **Materials.** No surface resolved to a null or unknown material; ids are a subset of
  `BuildingMaterials.IDS`.
  Shell `{brick, concrete, render}`, roofs `{roof, trim}`, facade `{glass, render, trim}`,
  details `{concrete, glass, render, timber, trim}`, site `{concrete, trim}`, massing `{concrete}`.
  One surface per material in every group.
- **Preview vs runtime.** The preview group mesh has 1 554 triangles; the site group is 46. The
  building mesh from `BuildingShellBuilder.build_mesh(blueprint)` has 1 508 triangles and the
  per-material counts match the preview minus site exactly
  (`{brick 108, concrete 272, glass 354, render 348, roof 10, timber 12, trim 404}`). Curves,
  stairs, platform, details and roofs survive the reload.
- **Save / reopen.** `to_json()` is 16 995 characters; `from_json()` reloads; the price, the
  per-material triangles and the ID are unchanged. `BlueprintLibrary.save_user()` writes the
  `.tres`, `load_blueprint()` reads it back with the same price and mesh. The reopened draft keeps
  `options.id`, `story_lower` / `story_upper`, and re-assembling it gives the same 16 066 569
  cents, the same signature and the same triangle count.
- **Determinism.** The same draft twice: same cents, same signature (2 634 699 888), same triangle
  counts. A changed roof profile changes the signature (BC4.2's own test covers the same seam).
  IDs: with the draft's `options.id` and through save/reopen the blueprint id, story ids and
  block/component ids are stable. `assemble()` without `options.id` calls `ensure_id()` and mints
  a fresh `bp` id, by design; the Studio stores the id assigned on save (`BuildingStudio.gd:780`).
- **Backwards compatibility.** A `save_version 1` shell with no `authoring` loads, has no feature
  cost, prices as shell only (14 270 600) and meshes. An authoring record with an unknown feature
  bucket is ignored and re-assembles to the same price.
- **Corrupt states.** `authoring.version = 99` is refused whole; bad and empty JSON return `null`;
  an ID that could escape `user://blueprints` returns an error and writes nothing. No half-loaded
  state was produced in any case.

## 3. Findings

### F1 — HIGH: the slab and foundation quote charge the courtyard void

**Expected:** the shell price uses the area that is built. With a 6 × 6 m courtyard the lower slab
is 104 m², and the total built slab is 144 m² (104 + the 40 m² north wing).

**Actual:** `BuildingCosts.shell_cost()` prices `blueprint.get_floor_slab(i)` (`data/BuildingCosts.gd:63`
and `:71-72`). Floor 0's slab is the outer 10 × 14 m polygon = **140 m²**, not the 104 m² ring;
`FloorData.rebuild_slab()` keeps the largest loop, and the courtyard hole exists only in the
authoring kernel, not in `FloorData.slab_polygon`.

- Slab line: priced 180 m², built 144 m² → 36 m² extra × 12 000 = **432 000 cents**.
- Foundation line: priced `140 × 2 storeys = 280 m²`, built 144 m² → 136 m² extra × 8 500 =
  **1 156 000 cents**. The clean split is by storey layer: **306 000** for floor 0's 36 m² of
  courtyard (140 charged, 104 built) and **850 000** for floor 1 (140 charged, 40 built — the
  stepped storey leaves 100 m² unbuilt). The upper storey has no courtyard of its own; it is
  simply charged the full footprint.
- Total: 1 588 000 cents before the 1.15 brick multiplier, **1 826 200 cents after** (about 11.4 %
  of the 16 066 569-cent quote). The shell rounding to 100 cents can move this by ±100.

The BC4.2 suite stays green because `test_courtyard_two_roofs_and_attachments_resolve` measures the
mesh (`208 m²` of upward concrete) and never compares the **priced** slab area. The same mistake
inflates the legacy roof allowance: it is computed from the 140 m² footprint, courtyard included.

**Repro:**

```gdscript
var result := ExteriorAssembly.assemble(ring_draft)   # 10x14 ring, 6x6 courtyard
var bp: BuildingBlueprint = result["blueprint"]
print(absf(BuildingCosts.polygon_area(bp.get_floor_slab(0))))   # 140.0, the ring is 104.0
```

**Suggested fix:** make the priced slab area the net area. `BuildingCosts` is in `data/` and cannot
call the shape kernel, so the assembly must hand it a value: for example store the net area per
storey in `authoring` (or add a holes field to `FloorData`) and subtract it in `shell_cost()`.
Decide the foundation basis at the same time (F1's 850 000 stepped-storey figure is the same
policy question).

### F2 — HIGH: feature roof pieces read a key that per-piece quantities do not have

**Expected:** the feature roof line bills the positive excess of the pieces over the shell's
one-roof allowance, per piece profile.

**Actual:** `ExteriorAssembly.gd:1698` reads
`piece_quantities.get("costable_area_m2", 0.0)` from each `piece_results[]` row. A piece's
quantities carry `roof_surface_area_m2`, not `costable_area_m2`; `costable_area_m2` is added only
to the final totals (`RoofPiecePlanner.gd:336`). So every `piece_area` is 0, `piece_cents` stays 0,
and the fallback at `:1690` prices the whole set once with `result["profile"]`. For `build_many()`
that profile is `"flat"`, so every gable, hip, mansard or parapet piece is priced at 9 000/m²,
then usually zeroed by the allowance.

Measured with a 10 × 10 m block, `options.roof = "FLAT"`, and one `parapet` piece
(overhang 0.2, parapet 0.9):

| Value | Cents |
|---|---|
| Piece area 100 m² × PARAPET 11 000 | 1 100 000 |
| Shell allowance 100 m² × FLAT 9 000 | 900 000 |
| Correct excess (pre-multiplier) | 200 000 |
| Correct line after 1.15 | **230 000** |
| Billed `features.roofs.cents` | **0** |

The mixed fixture shows the same root cause with three profiles: 117.47 m², per-piece
`costable_area_m2` sum 0, correct per-profile sum 1 452 129, flat fallback 1 057 229, shell
allowance 2 263 213, billed 0. Asymmetric roofs are therefore free, and a parapet is under-billed
even when the excess would be positive. This contradicts BC4.2 report §3 ("Roof cost is summed per
piece profile").

**Repro:** the case above; print `result.features.roofs.cents`. Expected 230 000, actual 0.

**Suggested fix:** read `piece["quantities"]["roof_surface_area_m2"]` and use
`piece["profile"]` (the per-piece row has it) for the rate. One line plus the mapping already in
`_roof_type_for_profile()`. Then decide the allowance basis (F1's roof line is priced on 140 m²).

### B1 — BLOCKER (shared gate): `scripts/test.sh` exits 1

- `scripts/check.sh`: `check: 316 scripts, 0 parse failures`, exit 0.
- `scripts/test.sh bc42_assembly`: `109 assertions, 0 failures`, exit 0.
- `scripts/test.sh`: `tests: 33934 assertions, 2 failures`, exit 1.
  `test_building_math.gd: test_hip_and_mansard_build_without_downward_faces :: no hip triangle
  faces down: got 4, want 0` and `no mansard triangle faces down: got 14, want 0`.

The helper `_downward_triangles()` (`tests/test_building_math.gd:1640`) counts a right-hand
`cross.y < -0.001` as "down". An independent probe on this build (4.8-beta3) shows a 10 × 10
`PlaneMesh`, drawn from above, has right-hand `cross.y = -100` and plane normal `+100`. So a
visible top face has right-hand `cross.y < 0`; the helper measures the old convention. By that
rule the 4 hip and 14 mansard triangles are front faces seen from above, not down faces, and the
BC4.2 CR-055 rule is right.

This is A1 in the BC4.2 report and is outside BC4.2's write grant. The repo rule "`scripts/test.sh`
must exit 0 before anything is called done" is not met until the integrator flips that comparison
(or replaces it with `not Geom2D.faces_up`).

### O1 — LOW: block-side numbering in `FacadeRuns` does not match the kernel

`systems/building_editor/features/facade/facade_runs.gd:11` documents block sides as
`(south, east, north, west)`, and `SIDE_NAMES` maps `"south" -> 0`. The kernel
(`ExteriorShapeKernel._append_block_edges`) builds side 0 from `(x0, y0) -> (x1, y0)` (min z, north)
and side 2 from `(x1, y1) -> (x0, y1)` (max z, south). Actual order: **north, east, south, west**.

The anchor resolver trusts the side over the recorded witness. A row with `side: 0` and a witness on
z = +7 lands on the z = +3 courtyard wall and reports `status: "placed"`, not a refusal. BC4.2's own
fixture uses `side: 2` with z = +7 and is correct; my first fixture followed the documented order
and put both straight windows on courtyard walls. Studio tools use the run's own side, so they stay
consistent; hand-authored or hand-edited rows can move silently. Fix the doc and `SIDE_NAMES`, or
refuse when the side and the witness disagree.

### O2 — LOW / decision: site work is money on the building, mesh in the lot

`site_work` 443 000 cents (3 items, 30.1 m²) is inside `authoring.feature_cents`, so it travels
with the building quote. `BuildingShellBuilder` intentionally omits the site group, so a placed
building has no apron mesh. This is the known A3 decision, not a new bug, but the split means the
quote and the placed mesh no longer describe the same object. The BC5 lot layer must own it or the
placed building will be charged for an invisible apron.

## 4. Coverage gaps in the BC4.2 suite

- No assertion compares the **priced** slab or foundation area to the built mesh (F1 stays green).
- `features.roofs.cents` is never read, and no case forces a positive roof excess (F2 stays green).
- One symmetric two-storey ring cannot expose the stepped-storey foundation (F1).
- Curves, split platforms, stairs and multiple roof base heights are absent. BC4.2 §7 admits the
  curve gap; the mixed fixture above is the first end-to-end cover for the other three.

## 5. Windowed evidence

Run windowed on the real project renderer (Forward+, Vulkan, 1600 × 900, 4.8-beta3):

```
cd /d/projects/Blockscape-creator
"$(bash scripts/godot.sh)" --path . \
  --write-movie "C:/Users/invot/AppData/Local/Temp/bc4-review/view_south.png" \
  --quit-after 12 -s res://tests/_bc4_review_view_entry.gd -- south
"$(bash scripts/godot.sh)" --path . \
  --write-movie "C:/Users/invot/AppData/Local/Temp/bc4-review/view_top.png" \
  --quit-after 6 -s res://tests/_bc4_review_view_entry.gd -- top
```
The view entry drew the mixed fixture's merged `groups.mesh` with a directional light, a grey
floor and a camera; it is not the game scene. The entry is removed with the other probes, so the
command is a record, not a rerun.

- **Oblique south-east (`view_south00000011.png`):** the gable roof over the brick north wing, the
  dark parapet over the south wing, the flat west roof, the cream painted south facade with a
  real window, the porch rails, the upper stair and the curved garden wall with a visible window
  slot. No black or inside-out surface is visible from outside; the roof and walls read correctly
  from the camera side.
- **Top (`view_top00000005.png`):** the 6 × 6 m courtyard is open to the ground (no slab at
  either level), the three roof pieces sit at 6.0 m / 3.0 m / 3.0 m, and the curve and site items
  are separate from the ring. The east wing has no roof piece in this fixture by design, so its
  strip is open.

Stills: `C:/Users/invot/AppData/Local/Temp/bc4-review/view_south00000011.png` and
`view_top00000005.png` (temporary; the numbers above are the durable evidence).

## 6. Gate record

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 316 scripts, 0 parse failures` · OK | 0 |
| `bash scripts/test.sh bc42_assembly` | `109 assertions, 0 failures` · OK | 0 |
| `bash scripts/test.sh` | `tests: 33934 assertions, 2 failures` (`test_building_math`) | 1 |

## 7. Integrator actions

1. **B1:** apply A1 (`tests/test_building_math.gd:1640`, flip the comparison or use `Geom2D.faces_up`)
   and re-run `scripts/test.sh`. Do not tag the wave with a red gate.
2. **F2:** fix the per-piece roof read and rate (`ExteriorAssembly.gd:1698`); add a test that a
   parapet over a FLAT shell bills 230 000 cents. This is the cheapest real value fix.
3. **F1:** decide the net slab/foundation basis and make `shell_cost()` use it; add an assertion
   that the priced slab area equals the built up-facing concrete area. Include the stepped-storey
   question (850 000 cents of the 1 156 000) in the same decision.
4. **O1:** align `FacadeRuns`' side documentation and `SIDE_NAMES` with the kernel, or refuse a
   side/witness disagreement. No geometry change is needed.
5. **O2 / A3:** keep `site_work` out of the placed building quote once BC5 owns the lot, or accept
   the split explicitly in the wave report.
