# BC4.2 fix — net slab, foundation and per-piece roof billing

- Lane: B · assembly. Tree: `D:/projects/Blockscape-creator`, branch
  `codex/building-creator` at `1750f08` plus the uncommitted Wave 4 tree.
- Scope: the two quote defects in `BC4.assembly.review.md` (F1, F2) and the
  sanctioned `_downward_triangles()` correction (B1). No mesh, contract or sibling
  file was changed.
- Result: both money defects are fixed and covered by focused tests. Every gate
  in this lane passes, and the full shared suite now passes too.

## Files changed

| File | Change |
|---|---|
| `data/BuildingCosts.gd` | Net slab and foundation areas from the assembly record; legacy fallback unchanged; roof allowance stays on the drawn outline |
| `systems/building_editor/ExteriorAssembly.gd` | Stores `net_slab_areas_m2` per storey; per-piece roof reads `roof_surface_area_m2` and the piece profile |
| `tests/test_bc42_assembly.gd` | Net ring and parapet-over-flat money tests; save/`.tres`/reopen/placement agreement; net-area assertions on the courtyard fixture |
| `tests/test_building_math.gd` | `_downward_triangles()` now uses `Geom2D.face_normal_y`; the only edit outside the normal grant, as allowed |

No product mesh, material, signature or authoring schema shape was inverted. The
new authoring key is additive and primitive-only.

## What changed

### F1 — the quote prices the built slab, not the outline

`ExteriorAssembly.assemble()` now records `authoring["net_slab_areas_m2"]`, one
float per storey: `abs(signed_area(get_floor_slab(i)))` minus every courtyard loop
for that story whose first point lies inside the priced slab. This is the same
input `append_slab_with_holes()` emits, so the price and the mesh see one area.

`BuildingCosts.shell_cost()` uses that record for the slab line and for the
foundation base. The foundation rule is unchanged: net base area × storey count ×
8,500. A blueprint without the record (legacy, stock, hand-built) keeps the old
polygon estimate exactly.

`BuildingCosts.roof_area()` keeps the **footprint** basis. The legacy roof
generator draws that outline (`RoofGenerator.append_roof()` has no hole input), so
a net allowance would make the price and the drawn roof disagree. The resolved
roof is still counted once: the shell carries the single allowance, and the
feature line adds only a positive excess over it.

### F2 — per-piece roof reads the key the piece has

`_append_roof_group()` read `costable_area_m2` from each `piece_results[]` row,
but a piece row carries `roof_surface_area_m2`; `costable_area_m2` exists only on
the aggregate. Every piece priced at 0 and the code fell back to the flat rate.
The read is now `roof_surface_area_m2` with the piece's own profile. The fallback
remains only for a malformed result with no piece rows.

### B1 — winding helper

`tests/test_building_math.gd::_downward_triangles()` now counts a triangle when
`Geom2D.face_normal_y(a, b, c) < -0.001`. Godot renders the side opposite the
right-hand cross, so the face normal is the negated cross; a visible top face has
`cross.y < 0`. The product winding is untouched and the assertions are not
weakened: they still require zero down faces.

## Evidence

### The 10 × 14 ring with the 6 × 6 courtyard (F1)

The BC4.2 fixture: two linked storeys, 104 m² built per storey. Measured in
`test_courtyard_two_roofs_and_attachments_resolve` and the new net test:

- `stored_net_slab_areas()` = `[104.0, 104.0]`; the priced base is 104 m².
  `roof_area()` stays 140 / cos 30° because the legacy roof draws the outline.
- The same blueprint with the record erased is the old estimate. The shell delta
  is **1 697 400 cents**: two slabs 36 × 2 × 12 000 = 864 000 plus foundation
  36 × 2 × 8 500 = 612 000; 1 476 000 × 1.15, exactly.
- The saved price equals the preview (`calculate_base_cost()` = `estimated_cents`).

A second, one-storey 10 × 10 ring with a 6 × 4 hole (76 m² built) pins the same
rule without the roof-piece interaction: net 76 m², `roof_area()` 100 m², and a
legacy-minus-net delta of **565 800 cents** = (24 × 12 000 + 24 × 8 500) × 1.15,
exactly.

The mixed fixture from the review keeps its stepped-storey foundation question:
the rule is net base 104 × 2 = 208 m² against 144 m² built, so 64 m² (544 000
cents) remains. That is the existing per-storey rule applied to the net base, as
instructed; it is not a courtyard charge.

### The 100 m² parapet over a flat shell (F2)

`test_parapet_over_a_flat_shell_bills_only_its_excess()`:

- Piece 100 m² × PARAPET 11 000 = 1 100 000; flat allowance 100 × 9 000 = 900 000.
- Excess 200 000 × 1.15 = **230 000 cents** (previously 0).
- `authoring.feature_cents` = 230 000; `shell_cost + 230 000` = the estimate, so
  the resolved roof is counted once.

### Saved, placement and Studio quotes after reload

`test_saved_placement_and_reopened_quotes_agree()` on the parapet fixture:

- JSON round-trip: `calculate_base_cost()` = the preview estimate; the net areas
  and the 230 000 feature cents survive.
- `.tres` via `BlueprintLibrary.save_user()`/`load_blueprint()`: same price; the
  temporary file is deleted.
- The real `BuildingStudio.tscn` scene is added to the tree and opened on the
  saved shell: `get_cost_text()` equals `format_cents(estimate)`.
- `snapshot_from_blueprint()` → `assemble()`: same estimate and `roofs.cents` =
  230 000, not 460 000.
- `BuildingPlacer.compute()` (the placement quote path): `cost.base_cents` = the
  same estimate.

### Legacy estimates

The full `test_building_math` suite passes, including the hand-worked box at
**8 853 900** and the repaired/committed slab at **5 980 000**. A blueprint with
no `net_slab_areas_m2` takes the polygon path, so old saves price exactly as
before. The roof allowance falls back to `compute_footprint_polygon()`.

## Commands and results

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 317 scripts, 0 parse failures` | 0 |
| `bash scripts/test.sh bc42_assembly` | `142 assertions, 0 failures` | 0 |
| `bash scripts/test.sh test_building_math` | `403 assertions, 0 failures` | 0 |
| `bash scripts/test.sh architecture` | `576 assertions, 0 failures` | 0 |
| `bash scripts/test.sh` | `34 419 assertions, 0 failures` | 0 |

An earlier run of the full gate failed only on the sibling
`test_bc14_hud.gd::test_tool_states_come_from_the_snapshot_catalog` (catalog-less
HUD fallback, 376 assertions / 1 failure). The BC4.1/BC4.5 owner has since fixed
it: in the final run `test_bc14_hud.gd` reports `376 assertions, 0 failures` and
the full suite is green. The earlier B1 winding failures are also gone.

No windowed run was made: this change is value-only and does not alter a mesh or a
winding. The windowed evidence in `BC4.assembly.review.md` still applies. No
direct `context_from_stories` failure was seen.

## Remaining work / handoff

1. **Site work stays with BC5:** `site_work` is still inside
   `authoring.feature_cents`, and the placed shell still omits the site mesh group.
   The BC5 lot transaction keeps that split; this fix does not move it.
2. **Stepped storeys:** the foundation still charges the net base per storey, so
   an upper storey smaller than the base pays for its unbuilt share (544 000 in
   the mixed fixture). That is the instructed rule, not a new defect; the owner
   should decide it with the placement policy.
3. **Templates:** a variant that changes geometry without re-running `assemble()`
   can carry stale `net_slab_areas_m2`. The record is validated by floor count,
   type and finiteness, then falls back to the legacy polygon if it does not fit.
   BC4.3 should reassemble after a geometry variant.
4. **Legacy courtyard roof:** the legacy roof generator still draws the outline
   over a courtyard while the slab and foundation are net. The allowance follows
   the drawn outline, so the price and the drawn roof agree; a hole-aware legacy
   roof is a follow-up, not a regression from this fix.
5. **No contract request:** `net_slab_areas_m2` is authoring data between the
   assembly and the cost function, not a shared API change. The key is named in
   one const on each side (`NET_SLAB_AREAS_KEY`), with a keep-in-sync comment.
