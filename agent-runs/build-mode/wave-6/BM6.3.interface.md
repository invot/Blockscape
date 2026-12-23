# BM6.3 interface: fences, garden walls, their gates, and the scoped eraser

Follows BM6.5.interface.md (settled): gates are **links** stored in the fence record. Path crossings: BM6.2, in the shape of BM6.5 section 3.
Code: `systems/interaction/build_mode/bm6_3_i/`. Class `FenceField`, registered as `&"fence_links"` (BM6.5 section 4) and `&"fences"` (reads below). Save provider `&"fences"` version 1; an older save has no such section and opens without fences.

## 1. Record
`{id: &"fence_3", kind, height_m, points: PackedVector2Array (district metres; first == last: closed), lot_id, links: Array[Dictionary]}`. Kinds: `picket cedar iron stone brick` (`stone`, `brick` are walls).
The line the player drew is never rewritten by a path, an eraser or a gate: these are rows in `links`, so dropping one shows the original section again.

Link row (BM6.5 section 5): `track` = `"line"`, `at_m` along the fence, `value.variant` = `gate` · `arch` · `gap` (what `LinkRules.act(..., VARIANT, "arch")` writes). A gate the player placed and a section the player erased are rows with `sources: []`, `state: "custom"`. Gates cost nothing, the metres of the fence pay for them; `charge_cents` is always 0.

## 2. Reads
```gdscript
signal fences_changed(area: Rect2, fence_ids: Array)
signal stroke_accepted(info: Dictionary)                 # Wave 10, section 5
func get_revision() -> int
func get_fences(area := Rect2()) -> Array[Dictionary]    # copies; empty area = all
func get_fence(fence_id: StringName) -> Dictionary
func covered_spans(a: Vector2, b: Vector2, reach := 0.4) -> Array[Vector2]  # stretches of a line a fence runs along
func covers(point: Vector2, reach := 0.3) -> bool        # a player fence, gate or gap of one is here
```

## 3. Selection (BM6.4)
A click picks a `FenceHandle`: `get_inspect_kind()` = `&"fence"` or `&"gate"`, `fence_id`, `link_id` (-1 for the fence itself). Buttons: `get_links(fence_id)` and `link_action(fence_id, link_id, verb, value)`. `variants` = Gate, Arch, Open. A locked gate refuses with a notice that carries `focus`.

## 4. Arming the tools (`EventBus.action_requested`)
| Id | Effect |
|---|---|
| `fence_pick:<kind>` | draw that fence |
| `fence_gate`, `fence_change` | the fence tool in Gate or Change mode (style and height) |
| `erase_pick:<what>` | the Bulldoze tool limited to `all plants props fences paths roads buildings lots` |

The drawer tiles send the same ids behind `prop_pick:` (`prop_pick:fence_pick:picket`), because that prefix keeps the drawer open. Both forms work.

`tool_id == &"fence"`. Bulldoze has the extra option `what`. While it is limited, or any tool holds a draft, Delete never bulldozes the selection.

## 5. Wave 10
`stroke_accepted({fence_id, kind, material, height_m, points: PackedVector2Array, posts: PackedVector3Array})` once per accepted stroke, not on redo or load.

## 6. Example, BM6.5 fixture
```gdscript
{"id": 1, "kind": "gate", "sources": ["path:path_4"], "track": "line", "at_m": 6.0, "width_m": 1.9, "value": {"variant": "gate"}, "state": "auto"}
```
