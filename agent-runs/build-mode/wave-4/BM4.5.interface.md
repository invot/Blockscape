# BM4.5 interface: shared wind, vegetation quality, reduced motion (CR-098)

Status: settled, implemented and seen working in a window. Consumers: BM4.1 (T), BM4.2 (A), BM4.3 (B), BM4.4 (H).
Files: `core/build_mode/bm4_5_c/EnvironmentService.gd`, `core/build_mode/bm4_5_c/wind.gdshaderinc`.

## 1. The service
`ServiceLocator` creates it at start-up under `&"environment"`; it is there for title, district and previews.
```gdscript
var environment := ServiceLocator.get_service(&"environment") as EnvironmentService   # may be null
func bind(material: ShaderMaterial) -> void       # once per material; a duplicate needs its own bind
func get_level() -> Dictionary                    # numbers of the current quality, section 4
func get_quality() -> StringName                  # &"low", &"medium" (default since the final gate), &"high"
func set_quality(value: StringName) -> void       # saves itself
func is_reduced_motion() -> bool                  # default false
func set_reduced_motion(value: bool) -> void      # saves itself
signal settings_changed                           # either choice changed
func gust_at(plan: Vector2) -> float              # 0..1, same as the shader; for tests and CPU use
```
- It runs on frame time, not on `GameClock`. Pausing the district does not stop the wind. Nothing goes into a save.
- The pattern depends only on world x and z and the shared phases, so it crosses tile borders without a seam. It travels at 7 m/s towards (0.93, 0.37), the clouds' direction. Never use `TIME`, a tile key or a seed for wind.
- Previews: the builder on a lot stands in the district's own coordinates and matches it by itself. The free studio stage has its own world and samples its own coordinates; there is nothing to match there.
- The service keeps weak references. A static mesh cache may hold bound materials.

## 2. The shader
```glsl
#include "res://core/build_mode/bm4_5_c/wind.gdshaderinc"
void vertex() {
	VERTEX = wind_vertex(VERTEX, MODEL_MATRIX, CUSTOM0, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
}
```
It works with MultiMesh, turned and evenly scaled instances. The gust is read at the plant's origin, so a plant moves as one.

| Uniform | Set by | Meaning |
|---|---|---|
| `wind_beat` int 1 to 4 | A | sway speed: 1 trees, 2 shrubs and tall grass, 3 short grass |
| `wind_phase`, `wind_flow`, `wind_detail` | the service only | do not set |

Surfaces without blades (terrain, studio lawn): `float s = wind_sheen(world.xz);` then `ALBEDO *= 1.0 + 0.06 * s;`. That is what makes a gust readable from district height. Bind that material too. Use the same factor in both lawns.

## 3. Mesh weights (A writes, everyone reads)
`CUSTOM0`, format `ARRAY_CUSTOM_RGBA_HALF`, exactly as BM4.2's interface has it. Not `COLOR`: a MultiMesh colour would multiply it.

| Channel | Meaning, for the unscaled plant in a full gust at strength 1 |
|---|---|
| x | stem: metres the plant leans here; curved, about (y / height) squared |
| y | branch: metres of slow limb sway |
| z | leaf: metres of fast flutter |
| w | phase 0 to 1, one value per stem, blade or limb |

Starting tip values (stem, branch, leaf): short grass 0.05, 0, 0.005; meadow grass 0.22, 0, 0.02; shrub 0.05, 0.03, 0.02; tree 0.18, 0.12, 0.04. A tunes them.
**A:** `plant_wind.gdshaderinc` can include this file and call `wind_vertex`. Direction, gust, strength and a clock-free time are all inside.

A mesh without `CUSTOM0` reads as weight 0 and stands still. The origin is at ground level. Weights are 0 at and below y = 0. A shadow follows the plant by itself.

## 4. Quality: what is drawn, never what is planted
| `get_level()` key | low | medium | high | Meaning |
|---|---|---|---|---|
| `cover_density` | 0.35 | 0.65 | 1.0 | share of ground plants drawn |
| `cover_range_m` | 35 | 60 | 90 | small ground cover has faded out here |
| `detail_range_m` | 90 | 150 | 210 | full tree gives way to the simple one |
| `cover_shadows` | false | false | true | small plants cast shadows |
| `wind_range_m`, `flutter` | | | | the shader has these already |

- Give each plant a fixed rank from its seed and draw those with rank < `cover_density`. Instances sorted by rank need only `visible_instance_count`: a quality change then rebuilds nothing, and low shows a subset of high.
- Authored cover, density and pattern are the same at every level. Preview (B) and district (T) read the same row.
- Want other numbers? Put them with your measurement in your report. I change them.

## 5. Reduced motion
Movement eases to 12 % in 0.6 s; flutter, gust and sheen with it. The plants keep their average lean, so nothing jumps, and the game runs on. T, A and B do nothing for it: the shader has it.
H shows one switch for it, apart from planting controls, and calls the setter. The service stores both choices in `settings.cfg`, section `[nature]`; H must not store them a second time.

## 6. Without the service
Material unbound: strength 0, plants stand still, nothing breaks. In code:
```gdscript
var level: Dictionary = environment.get_level() if environment != null else EnvironmentService.LEVELS[EnvironmentService.DEFAULT_QUALITY]
```
In tests make your own `EnvironmentService.new()`, set `settings_path` to a test file, call `advance(delta)`, and free it. Put the shared one back as you found it.
