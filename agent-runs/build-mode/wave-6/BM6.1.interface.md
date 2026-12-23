# BM6.1 interface: how a building reacts to paths, and window sets (settled, on top of BM6.5.interface.md)

**Built as written here.** Links, rows, states, verbs, view rows and issues are exactly those of [BM6.5.interface.md](BM6.5.interface.md); this file only adds what is mine: kinds, values, texts, and the builder's own actions.
Consumers: BM6.4 (presents), BM6.5 (commits).
Code: `systems/building_editor/build_mode/bm6_1_b/` (`BuildingLinks.gd` pure rules, `BuildingLinkService.gd` = `&"building_links"`, `WindowSets.gd`, `OpeningChoices.gd` the builder actions, `RoofDormers.gd`, `OpeningMesher.gd`, `SessionLinks.gd`, `LinkWorld.gd`).

## 1. Link kinds of a building
| `kind` | `sources` | Meaning | `variants` offered |
|---|---|---|---|
| `door` | path | single door where the path ends | the other shapes the wall has room for, and `steps`/`ramp`, never the present one |
| `double` | path | double door | same |
| `arch` | path | double door under an arch | same |
| `closed` | `building:<id>` or `part:<sid>` | automatic windows closed because another building stands right in front of them, or a lower roof runs up the wall | none |
| `clear` | `paving` | design decor left out because paving lies there now; the design keeps it | none |

`value` of a door: `{"from": "start|end|center", "off_m": float, "rise_m": float, "access": "level|steps|ramp"}`. `rise_m` = floor minus path height.
`track` = `"<sid>:<face>:<storey>"`, face 0 front, 1 right, 2 back, 3 left; `at_m` along that wall from its start.
Extra key in view rows: `text`, one finished sentence ("Follows the path."). `get_links` and `links` list doors and offers; `closed` and `clear` rows stay in the building data. Label for `prior`: a detail id (`window`, `blank`, `door` ...).
`variant` also takes `steps` or `ramp` when `rise_m` > 0.2.

## 2. Rules
- Path width -> door: under 2.0 m single, from 2.0 m double, from 3.0 m arch. Depends on the width now, not on the way there. Too little wall: the widest that fits, with an advisory.
- Order on one wall bay: the player's own choice in the builder > link > automatic.
- One automatic front door per wall: a path to that wall moves it there (its row is `added`, no second door). A path to another wall adds a door. Hand-made doors stay and simply serve the path (no row).
- Moving the building: automatic doors whose path is not at the new place go in the same step; custom and locked ones stay with empty `sources`.
- Over a wall bay the player chose himself (a window, a shopfront, closed): an **offer** (`blocked: true`, accepted as `custom`). Also an offer: a path that was there before the house knew links, or that this edit does not touch (`later: true`, accepted as `auto`).
- Opening, undo and redo never work anything out. `closed` and `clear` are brought up to date by a step in the builder, never by a path; what already stood that way when the building was opened is left alone.
- Height: up to 0.2 m the normal step, up to 1.5 m steps, a ramp on request up to 0.6 m. Higher, or a path above the floor: no door, advisory with the reason. Never blocking.

## 3. In the builder (`BlockSession`)
Snapshot, additive: `links: Array[Dictionary]` = view rows of the open draft on its lot (offers included), and `opening: Dictionary` for the selected wall bay:
`{link_id, state, set: 1..3 (windows joined), can: {join_2, join_3, split, lower, raise, dormer, undormer: String}}`; empty reason = on offer, `opening` is `{}` without a wall bay selected.
| Action | Payload | Does (one local undo step, or refused with `message_posted`) |
|---|---|---|
| `link` | `link_id, verb, value` | LinkRules verbs on the open draft. For `accept` the id of the offer is enough |
| `join_windows` | `count: 2 or 3` | joins the selected window with its neighbours |
| `split_windows` | | takes the set apart |
| `lower_opening` | | window or set down to the floor: a garden door, where somebody can step out |
| `raise_opening` | | back to a window |
| `add_dormer`, `remove_dormer` | | on the roof above the selected top-storey bay |
`choose` has a new field on a wall bay, `entry` ("Door shape": single, double, arch), listed in `choices` only for a door. On a door made by a path it makes that link `custom`; another `detail` over it switches the link `off`.
New detail id `garden_door` ("Garden door": glazed, never counts as the front door). Refused upstairs without a terrace or flat roof outside: "There is nothing to step out onto here. ..."
Outside the builder: `get_links(building_id)` and `link_action(...)` of `&"building_links"`.

## 4. Saved designs
Library copies and templates hold no links that a path made: they go through `LinkRules.strip()`; `custom` and `locked` doors stay as doors. `BlockSession.blueprint()` is that copy, `site_blueprint()` the building as it stands here.
