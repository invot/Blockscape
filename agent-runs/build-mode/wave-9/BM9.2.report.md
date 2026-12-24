## BM9.2 (lane A): contextual decoration collections

Revision: working tree on `2b1ea78` with the siblings' files in flight. Nothing committed. Downloads: none.
Local models and `claude`/`codex` were not used.

### Files
- `assets/build-mode/decoration/`: `decor_library.gd` (API), `decor_shapes.gd`, `decor_mesher.gd`, `decor_layout.gd`, `decor.gdshader`, with UID sidecars.
- `assets/build_mode/bm9_2_a/render_decor.gd` (viewer; `district --dev` puts three fronts into the running game).
- `tests/test_bm9_2_a.gd` (new); `assets/CREDITS.md` (two rows).
- `wave-9/BM9.2.interface.md`, `.progress.md`, `.evidence/`.

### What is in it
40 items in the families pot, planter, shutter, light, mailbox, number, seating, table, menu, display, sign, canopy, vent and service;
six collections (cottage, apartment, shop, cafe, office, industrial). Each item has a footprint, origin, one or two tint regions,
a price, a generation version and two levels (at most 600 / 150 triangles). Geometry only, so no textures or mipmaps.
Climber flower and leaf meshes are reused. `arrange()` gives a small and a large example front for every collection.

### Interface
```gdscript
const Decor := preload("res://assets/build-mode/decoration/decor_library.gd")
Decor.mesh(&"pot_round", 0) ; Decor.material(&"pot_round", {&"pot": Color.RED})
Decor.instanced_material() ; Decor.tints(id, colours)   # [0] -> instance colour, [1] -> instance custom data
```
Full table and frames: `BM9.2.interface.md`.

### Commands (each with a scratch APPDATA)
| Command | Result |
|---|---|
| `bash scripts/check.sh` | exit 0, 778 scripts, 0 parse failures |
| `bash scripts/test.sh bm9_2_a` | exit 0, 4442 assertions, 0 failures |
| `bash scripts/test.sh assets_credits` | exit 0 |
| `bash scripts/test.sh architecture` | exit 0 earlier; **now fails**, see below |
| Full suite, first run in one process | exit 1, 8 failures: 7 in `test_bm9_3_h.gd`, 1 contract log |
| Full suite, rerun in 4 parallel parts (by first letter, 181 files) | 120072 assertions, **2 failures**, no new SCRIPT ERROR |

Failures of the rerun, both outside my files and left alone:
1. `test_architecture.gd`: `systems/building_editor/build_mode/bm9_1_b/DetailLayout.gd` reads the private `Platform._r` (BM9.1).
2. `test_contract_requests.gd`: the pending v16 entry for this wave is not in the contract log yet (BM9.4).

### Observed (windowed, scripted)
- Items near and far, all collections on 5 m and 12 m fronts: walk to the door, doors and windows stay free.
- One MultiMesh with `instanced_material()` next to single nodes with `material()`: same colours.
- In the running game: cottage, cafe and shop fronts on a level slab I added. Colours as in the viewer, no white glow.
  The fronts are plain boxes, not real buildings.

### Not run
- The integrated check (furnished cottage, detach, duplicate, repaint, shuffle, resize, reload): NOT RUN. It needs the finished
  drawing and session of BM9.1 and the HUD of BM9.3; BM9.4 owns it.
- `--dev` driven by hand: NOT RUN, nobody at the computer. The `district --dev` run stands in for it.
- Frame time and draw calls with many items in real buildings: not measured (BM9.1 draws them).

### Contract requests
None.

### Open risks
- `ground` and `roof` origins are the footprint centre, not the back edge as BM9.4's section 10 words it; told in the interface.
- `info` has no `roles`, `uses` or per-slot finish lists; BM9.1 keeps the roles.
- Industrial pallets and drums take the collection's paint colour (blue by default).
- Lamps glow faintly by day; there is no day and night cycle to switch them.
