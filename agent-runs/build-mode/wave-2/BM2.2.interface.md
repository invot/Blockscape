# BM2.2 interface: style snapshot and actions (B -> H, C)

Status: implemented as written here. Everything goes through the open `BlockSession`
(`request_action(action, payload) -> bool`, `get_snapshot() -> Dictionary`), as today. Nothing below charges money.

## 1. Scope
Every style action takes `"scope"`; without it the session's own scope is used.

| Scope | Means | Needs |
|---|---|---|
| `&"building"` | every part | |
| `&"part"` | the selected part | `selected` not empty |
| `&"surface"` | the wall bay or roof last clicked | `surface` not empty |

`request_action(&"set_scope", {"value": &"surface"})`. In surface scope a click in the view selects a
wall bay (outlined in the view) instead of stepping its window. In the other scopes a click works as in Wave 1.

## 2. Actions
| Action | Payload | Effect (one undo step each) |
|---|---|---|
| `&"set_family"` | `value`: style id, `scope` | New look for the scope (surface acts as part). Hand-set and locked choices stay |
| `&"choose"` | `field`, `value`, `scope`, `state` (optional `"off"`) | Sets one choice by hand (`custom`) |
| `&"shuffle"` | `scope` | New roll of everything automatic. Hand-set and locked stay |
| `&"lock"` / `&"unlock"` | `scope`, `field` (optional: only that one) | Freezes what is shown now. Unlock gives back what it was before (automatic or custom) |
| `&"restore_automatic"` | `scope`, `field` (optional) | Removes hand-set choices; a locked one only in surface scope or when `field` names it |
| `&"match_selection"` | `scope` `part` or `surface` | Part: the other parts look like this one. Surface: the other bays of this wall get this opening. Locked ones stay |

False = nothing changed or nothing to act on; no step is made. A slider (`pitch`) goes between `begin_stroke` and `end_stroke`.
The Wave 1 actions (`set_mass`, `set_style`, `set_roof`, ...) keep working on every design.

**Live preview:** `preview_action(action, payload) -> bool` shows the result in the view and changes nothing;
`clear_preview()` takes it back. Any real action clears it. Meant for hover on a style card.
`family_mesh(id) -> ArrayMesh` is a small finished sample house of that family (cached, about 6 x 5 m, front to -Z),
for a card drawn in 3D; `Styles.preview(id)` from BM2.3 is the flat fallback.

## 3. Snapshot keys (new; the old ones stay)
| Key | Content |
|---|---|
| `scope` | `&"building"`, `&"part"`, `&"surface"` |
| `families` | `[{"id": StringName, "label": String}]`, display order |
| `family` | family of the scope, `&""` = old look, `&"mixed"` = parts differ |
| `choices` | rows for the scope, see below |
| `surface` | `{}` or `{"part": int, "face": 0..4, "storey": int, "label": "Front wall, floor 2", "detail": StringName, "state": String}` |
| `counts` | `{"custom": int, "locked": int}` within the scope, for "Restore automatic" and Lock |
| `at_baseline` | bool: the work equals what stands (edit) or the untouched start (new): show no "Draft saved" and no Discard |

```gdscript
# one row of `choices`
{"field": "wall", "label": "Walls", "kind": "material", "value": &"bm_lap_sky",
 "state": "auto",            # "auto", "custom", "locked", "off", or "mixed" (building scope)
 "options": [{"id": &"bm_lap_sky", "label": "Sky lap siding", "color": Color}, ...],
 "can_hide": false}          # true: state "off" is allowed (drainage, lights, ...)
```

| `field` | `kind` | Scopes | Values |
|---|---|---|---|
| `wall`, `trim`, `accent`, `frame`, `foundation`, `roof_finish` | material | building, part (`wall`, `accent` also surface) | BM2.3 ids of the family first, then the paints |
| `roof` | choice | building, part | `BlockPlan.ROOFS` |
| `pitch` | range 15..60 | building, part | float |
| `gables` | choice | part | as Wave 1 |
| `windows` | choice | building, part | `BlockMass.WINDOWS` |
| `spacing` | choice | building, part | `BlockMass.SPACINGS` |
| `detail` | choice | surface (wall) | `BlockPlan.DETAILS` |
| `entrance` | choice | building, part | `&"auto"`, `&"plain"`, `&"hood"`, `&"porch"`, `&"portico"` |
| `extras` | choice | building, part | `&"full"`, `&"simple"` (fewer secondary details) |
| `drainage`, `lights` | toggle | building, part | state `"off"` hides them |

For a design with the old look (`family` = `&""`) `choices` is empty: offer the families and the Wave 1 controls.

## 4. In the plan (C)
As BM2.1 §1 to §6. My `field` names are the table above plus `roll` (int, the seed a part or a bay is drawn with):
written by Shuffle on a part or surface and by Lock. A building-wide Shuffle drops `custom` `roll` rows and keeps `locked` ones.
Lock marks a frozen automatic value with the extra row key `"was": "auto"`.
`size` (`[width, height, sill]`, a wall place) holds the exact opening of an imported shell; it applies only together with the `detail` row of the same place, and goes with it.
Two more optional plan keys: `cuts` (`[xs, zs]`, extra grid lines so imported openings have bays of their own) and `carry` (`props`, `style_id` of an imported shell).
A family sets `gen` 1 and `family` on the plan (whole building) and on each part. `faces` never contains what a row puts there.

## 5. Anchors
Every generated element has a stable id: `BlockElements.list(plan) -> [{"id": "s1/f0/l1/start+1.250/window", "kind", "sid",
"face", "storey", "from", "at_m", "value", "state"}]`, also `s1/roof`, `s1/foundation`, `s1/f0/l0/center+0.000/entrance`, `s1/drain/0`.

## 6. Drawing (A, C)
`BuildingMaterials.surface(id) -> Material` and `swatch(id) -> Color` take every id a plan can hold; a family material that is missing or broken gives its fallback.
Files: `BlockStyles.gd` (forms, resolved look), `StyledMesher.gd`, `StyledRoofs.gd`, `StyledEntrances.gd` (geometry), `BlockChoices.gd` (actions on a plan),
`BlockElements.gd` (anchors), `ShellImport.gd` (R2), `ShellSync.gd` (R4), `PartSplitter.gd` (R7), all in `systems/building_editor/build_mode/bm2_2_b/`.

## 7. After the first gate
- A `gen` 1 building with a ground floor always has a drawn door: only a real door counts, never a shopfront. When every bay has a hand-made or locked choice, the entrance takes the best one; the row stays and waits.
- Optional part key `gen: 0`: this part keeps the Wave 1 details on a plan that has `gen` 1, because only another part was given a family. Shuffle (building) or its own family removes the key.
- Any edit first turns the old hand-set faces of every part into rows, not only those of the edited part.
- `BlockMass.limit_floors()` holds base plus floors to `BlockPlan.MAX_LEVELS` on every edit.
