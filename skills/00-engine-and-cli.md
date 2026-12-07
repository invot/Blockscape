# 00 — Engine, CLI & GDScript Conventions

Verified on this machine **2026-12-07** against `Godot_v4.8-beta3_win64_console.exe`
(`4.8.beta3.official.c51ff06e8`). Re-run the **Verify** block at the bottom after any engine change.

## 1. The pin

| Item | Value |
|---|---|
| Engine | Godot **4.8-beta3**, standard build (no C#) |
| Binary (console, for logs + `-s`) | `C:\Program Files\Godot\Godot_v4.8-beta3_win64_console.exe` |
| Binary (windowed, same engine) | `C:\Program Files\Godot\Godot_v4.8-beta3_win64.exe` |
| Resolver script | `scripts/godot.sh` — always use it, never hardcode a path in code |
| Fallback installed | `Godot_v4.7-stable_win64.exe` (only if a beta regression blocks a wave) |
| Renderer | `forward_plus` (project default, confirmed) |
| Language | **GDScript only**, strongly typed |

**Why beta3 and not "RC 2":** the design doc calls for 4.8 RC 2, but the installed build is beta3
and there is no `.NET` editor build on this machine (only .NET SDK 8.0, while the Godot .NET
build needs 10+). Betas churn, so: pin the binary, never the doc.

**No C#. No GDExtension.** There is no Mono build and no matching GDExtension binaries. Anything
that requires a native plugin (Terrain3D, RoadGenerator as a binary) is out of scope; their
*architecture* is reference material only (see `docs/04-DECISIONS-AND-RISKS.md`, ADR-003).

## 2. Commands

All run from the project root.

```bash
# parse gate — first thing after an edit, must exit 0
scripts/check.sh

# parse gate for one file
scripts/check.sh res://systems/roads/RoadMeshBuilder.gd

# full headless suite (exit code = failure count, clamped)
scripts/test.sh

# subset
scripts/test.sh road_math

# run the game with a console attached (debug logs visible)
"$("$(pwd)/scripts/godot.sh")" --path . -- --dev

# windowed capture of N frames — visual smoke, no screenshots in headless mode
"$("$(pwd)/scripts/godot.sh")" --path . --write-movie shots/frame.png --quit-after 90

# export (presets are added in P5.3)
"$("$(pwd)/scripts/godot.sh")" --headless --path . --export-release "Windows Desktop" build/blockscape.exe
```

### Verified CLI behaviour (do not re-litigate)

| Behaviour | Result |
|---|---|
| `-s res://script.gd` with `--path .` | works; script must `extends SceneTree` |
| `quit(n)` exit code | propagates to the shell (`quit(2)` -> shell sees 2) |
| `--check-only -s x.gd` | parses without executing; **exit 1** and prints `SCRIPT ERROR: Parse Error:` on bad code |
| runtime parse error | also exits 1; the script does not run |
| `--headless` file IO | **works** — `Image.save_png()`, `ResourceSaver.save()`, `FileAccess` all fine |
| `--headless` rendering | dummy renderer — **no screenshots**, no `--write-movie` output |
| `JSON.parse_string()` | **all numbers come back as `float`** — never round-trip money or ids through JSON |
| creating nodes in a `-s` script and not freeing them | `RID allocations ... were leaked` + `ObjectDB instances were leaked` at exit |

Consequences baked into the architecture:

- **Money is `int` cents.** Never a float, never JSON-round-tripped.
- **Save games are `.tres`/`.res` Resources** (`ResourceSaver`), not JSON. JSON is for *content*
  (scenarios, tuning tables) and every int read from it is explicitly `int()`-cast and range-checked.
- **Tests free what they create.** The runner adds nodes under a container, frees it, then quits.
  Leak spam is not cosmetic: it hides the real error line.
- **Visual checks are windowed.** Headless verifies *logic*; a human or `--write-movie` verifies *pixels*.

## 3. GDScript conventions (non-negotiable in this repo)

```gdscript
class_name RoadMeshBuilder
extends RefCounted
## Short docstring: what this owns, in one line.

signal segment_built(segment_id: StringName)

const MAX_SEGMENTS := 4096

@export var surface_material: Material
@export_range(0.1, 4.0, 0.1) var tiling_scale := 1.0

var _cache: Dictionary = {}

func build(segment: RoadSegment) -> ArrayMesh:
	return ArrayMesh.new()
```

Rules:

1. **Every file has `class_name`** unless it is an autoload or a `@tool` script attached inline.
2. **Every parameter, return and member is typed.** `Variant` only at a real boundary (JSON, signals
   carrying `Object`). Static typing catches most of what an agent gets wrong; use it.
3. **`StringName` (`&"road"`) for ids**, hashed once, compared fast. `String` only for display text.
4. **No deep `get_node("../../..")`.** Use `@onready var x: Label = %UniqueName` (scene unique names)
   or an exported `NodePath`. A renamed node must break at parse time, not at runtime.
5. **Signals are past tense, typed, ≤3 args.** Bigger payloads go through a Resource.
6. **`snake_case` files and functions, `PascalCase` classes, `SCREAMING_SNAKE` constants.**
7. **No `assert()` for user-reachable states** — `push_error()` + return a failure code; asserts are
   stripped from release builds. `assert()` is fine in tests.
8. **No `await` in a loop that runs per-agent.** Use timers and ticks.
9. **`Packed*Array` in hot loops**, not `Array[T]`. `PackedVector3Array.append_array()` beats
   appending in a GDScript loop.
10. **Mutating the scene tree from input handling** goes through `call_deferred`.
11. **One `_process` per system, not per object.** Systems iterate arrays.
12. **`@tool` is allowed only on editor-only helpers** and must guard with `if Engine.is_editor_hint()`.

## 4. Performance habits that matter at 400 m / thousands of agents

- Bake geometry once (`ArrayMesh`), never rebuild meshes per frame.
- `MultiMesh` for anything repeated >100×; `MultiMeshInstance3D.visibility_range_*` for LOD culling.
- `WorkerThreadPool.add_task()` for terrain/nav bakes; join on the next tick, never block `_process`.
- Allocation in `_process` is the usual frame-time killer: reuse arrays, avoid `[]` literals in loops.
- `Node` count is the second killer. Parcels and agents are **data**, not nodes.
- Physics bodies only for the camera and selection raycasts. Agents do not use physics.

## 5. Anti-patterns that will be rejected in review

| Do not | Do instead |
|---|---|
| `CSGPolygon3D` for roads or buildings | `ArrayMesh` via `SurfaceTool` |
| `CharacterBody3D` per citizen | data + `MultiMesh` transform updates |
| `get_tree().get_nodes_in_group()` every frame | a service that owns the list |
| `float` money | `int` cents |
| `JSON` save games | `.tres` / `.res` Resources |
| `print()` left in shipping paths | `EventBus.toast.emit()` or `push_warning()` behind `--dev` |
| per-frame `queue_redraw()` on 60 controls | redraw only when the value changed |

## 6. Verify

```bash
scripts/check.sh                       # must exit 0
scripts/test.sh                        # must exit 0
"$(bash scripts/godot.sh)" --version   # must print 4.8.beta3...
```

Quick engine probe (expected: `4.8-beta3`, `forward_plus`, and the static/IO checks passing):

```bash
cat > /tmp/probe.gd <<'EOF'
extends SceneTree
func _init() -> void:
	print(Engine.get_version_info()["string"])
	print(ProjectSettings.get_setting("rendering/renderer/rendering_method"))
	print(JSON.stringify({"n": 1}))                      # prints {"n":1}
	print(Geometry2D.triangulate_polygon(PackedVector2Array(
		[Vector2(0,0), Vector2(1,0), Vector2(1,1), Vector2(0,1)])).size())  # prints 6
	quit(0)
EOF
"$(bash scripts/godot.sh)" --headless --path . -s /tmp/probe.gd
```
