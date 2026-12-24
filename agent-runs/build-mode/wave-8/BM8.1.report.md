## BM8.1 — Building: trellises and growth surfaces

Revision: `304048b` plus the uncommitted Wave 8 tree.

- Files created: `systems/building_editor/build_mode/bm8_1_b/` (Trellises, WallMarks, TrellisLayout, TrellisMesher, GrowthSurfaces, PlantEdits), `bm7_1_b/BankLawn.gd`, `tests/test_bm8_1_b.gd`
- Files edited: `blocks/BlockPlan.gd`, `BlockSession.gd`, `BlockBuilder.gd`, `BlockLotSite.gd`, `BuildingRegistry.gd`, `BuildingMaterials.gd`, `bm7_1_b/` (PlatformEdits, Grade, Handles, Layout, Mesher, Site, Platforms, bank_lawn.gdshader), `bm3_1_b/VolumeEdits.gd`, `bm2_2_b/StyledEntrances.gd` (one function made public), `tests/test_bm7_1_b.gd` (15 presets are now 19)
- Interface: `BM8.1.interface.md` revision 3

### Result
- D8: cause was the community tint under the raised bank. Bank against lawn 1 to 5 of 255 levels apart.
- Hint: "Raise the floor" is only offered where the door allows it.
- Four trellis presets on walls, decks, porches and open ground, set along a fence when put beside one; every size, pattern and finish of the prompt; lost hosts are kept and reported.
- Plants are part of the building: tools, card data, pruning, copy, mirror, standing buildings, reload.
- `climber_cents` is written by `compile()`; quote, Apply and undo agree to the cent in the test; designs without plants get no new key and keep price and signature over save and undo.
- D9: a design with a porch that would open past the lot line is moved inside when there is room; otherwise the existing refusal stays. "Center" only frames the camera, so it was not changed.

### Commands and exit codes (scratch APPDATA)
- `scripts/check.sh`: 0 (766 scripts)
- `scripts/test.sh bm8_1_b`: 0 (589 assertions)
- `bm7_1_b`, `bm7_4`, `bm2_2`, `bm3_1`, `bm3_3`, `bm8_2_t`, `bm8_4`, `bm8_5_c`, `bm1_2`, `block`, `architecture`: 0
- `scripts/test.sh` (full, once): **1**. 114234 assertions, 1 failure: `tests/test_bm7_3_h.gd:305` expects 15 presets, there are 19 with the trellises. Lane H's file, not edited.
- `-- --dev`: ran 40 s without script or shader errors, then stopped by my timeout (exit 124).

### Visual check (windowed, real mouse and keys on the canvas, `BM8.1.evidence/probe/trellis.gd`, 0 faults)
Trellis clicked onto a porch and open ground; width, height and turn grips; clematis on the porch trellis, ivy on the wall; porch deepened, window taken out, one pruning stroke, smaller lattice, undo, Apply (paid = quote), save, load, builder again. Tools were armed and the porch, window and lattice changed through session actions, not through HUD buttons.

### NOT RUN / known gaps
- D8 at 2 % and at +8 % makes no bank, so there was nothing to compare; lots with planted gardens were not compared separately.
- D9, the fence alignment and mirror/copy: tests only, not looked at in the window.
- The window was taken out, not moved. No comparison against designs saved by an older revision, only against the same code.
- Cost of `surfaces()` on large buildings was not measured.
- Readout for BM8.4: for a trellis the second size is its height, the readout still says "Depth".
- Contract requests: none
