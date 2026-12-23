# BM6.5 interface: links between paths, buildings and fences (CR-100)

Status: **settled**. Consumers: BM6.1 (B), BM6.2 (R), BM6.3 (I), BM6.4 (H). Contract v13.
Code: `core/build_mode/bm6_5_c/LinkedEdit.gd` (one command for path + building + fence) and `LinkRules.gd` (rows, matching, verbs). Both are core classes, so every lane may use them, `ui/` too. Both are in the tree; run `check.sh` once so the class names resolve.

## 0. How the interfaces fit (2nd version, after reading BM6.1, BM6.2 and BM6.3)
| Point | Decision | Who adapts |
|---|---|---|
| Path calls | **Corrected at the gate:** `RoadService` has no path calls. Reading, showing, preview and stage all use the two calls of section 3 on `&"path_surfaces"`: they take `change`, so the pending and the committed answer cannot differ | done by BM6.2 |
| Name of the pending path | in links always `source == "path:new"`. `path_id` `&"path:pending"` in BM6.2's own rows is fine, the layer translates | BM6.2 |
| Which ends | section 3 returns BM6.2's `kind` `open` and `wall`, not `street` and `path`. Extra keys `kind`, `building_id`. A house standing across a path: ports `&"in"` and `&"out"`. Cut ends: `&"start"` / `&"end"` by direction | BM6.2 |
| Which crossings | kinds `cross` and `end` (with `kind` in the row; port is then `&"start"` or `&"end"`), never `edge` | BM6.2; I decides whether an `end` opens the fence |
| `path_contacts_changed`, ribbons, `road_network_changed` | as a part of a `LinkedEdit` all of them wait for `publish_applied` / `publish_reverted`; after a failure none is sent | BM6.2 |
| Other sources | `building:<id>`, `part:<sid>`, `paving` (BM6.1) are fine. Resolve them in the same call as the paths, or their rows count as "source gone" | BM6.1 |
| Accept on a door offer over the player's own window | the offer row carries `blocked: true` and becomes `custom` | BM6.1 passes `blocked` |
| New key `&"fences"`, save section `fences` version 1 | approved (CR-101) | none |
| Gates are free, `charge_cents` 0 | fine; a fence command still has `property_part` | none |

## 1. The idea in five lines
1. A path is the only **cause**. Doors and gates are **links**: small rows stored in the building or in the fence they change.
2. A link is a **layer over** what the player or the generator made. The base is never rewritten, so dropping the row brings the original back. That is the "prior value".
3. A player's own choice always wins: rows in state `custom` or `locked` are never changed by a path.
4. Path, doors and gates of one stroke are **one** command: one charge, one undo step, all or nothing.
5. Links are worked out only in the three places of section 6. Never on load, never from a signal.

## 2. Source ids
| Source | Text | Notes |
|---|---|---|
| Path | `"path:" + path_id` | `RoadSegment.path_id`, never the piece id. Survives crossings, reshaping, new width or surface, save and undo |
| Path being drawn for the first time | `"path:new"` (`LinkRules.PENDING`) | only in previews, never stored. A path being reshaped has its real id already |

Build it with `LinkRules.source(&"path", path_id)`. It is a `String`. A path can touch one thing twice; its rows are then told apart by place, not by number (section 5).

## 3. Contacts (BM6.2 provides, on the service `&"path_surfaces"`)
```gdscript
func get_path_ends(change: Dictionary) -> Array[Dictionary]
func get_path_crossings(change: Dictionary, line: PackedVector2Array) -> Array[Dictionary]
```
`change` says which state of the paths is asked about. The same two calls serve the committed paths and the one being drawn:

| Key | Meaning |
|---|---|
| `area: Rect2` | where to look; for a changed path the old and the new place together |
| `paths: Array[StringName]` | the path ids this edit touches; empty = all in the area |
| `pending: bool` | true: answer as if the edit were already done |
| other keys | private to R (the plan). Pass the dictionary on as it is |

`{"area": rect}` alone means: the committed paths there. Use it when you place a fence or edit a building. **Rows contain every path in the area, not only the touched ones**, since two paths can share a gate.

Row, both calls (R may add keys, not change these):

| Key | Type | Meaning |
|---|---|---|
| `source` | String | section 2 |
| `port` | StringName | `&"start"`, `&"end"` or `&"cross"` |
| `point` | Vector3 | y = walking height there |
| `tangent` | Vector2 | unit. At an end: out of the path, towards what it leads to |
| `width_m` | float | full width of the path there |
| `surface`, `lot_id` | StringName | as in the ribbons |
| `at_m`, `from_m`, `to_m` | float | crossings only: middle and interval in metres along `line`, already widened for a slanting crossing |

Ends are the open ends of the whole path, not of its pieces. An end on a street or another path is no end. Order: source, then `at_m` or port; the same whatever order the graph has.

## 4. What B and I provide
Register an object under `&"building_links"` (BM6.1) and `&"fence_links"` (BM6.3), unregister on exit. Consumers tolerate `null`.
```gdscript
func preview_links(change: Dictionary) -> Dictionary          # {"rows": [], "charge_cents": 0, "issues": []}
func stage_links(change: Dictionary) -> Array[EditorCommand]  # one command per building or fence that changes, else []
func get_links(target_id: StringName) -> Array[Dictionary]    # stored rows plus live offers, as view rows
func link_action(target_id: StringName, link_id: int, verb: StringName, value: Variant = null) -> bool
```
- `preview_links` and `stage_links` change **nothing**: no `CommandStack`, no `Ids.next`, no event, no notice. `preview_links` runs while the mouse moves: look only inside `area`.
- `stage_links` is called once, when the path already stands but nobody has been told. Same contacts, so the same result and the same cents as the preview (only `path:new` became the real id).
- A staged command follows the CR-094 part protocol, exactly as `ApplyLotEditCommand` does: `var property_part := false`. When true: take no money, do no price check, emit no `building_*` and no other bus event; publish in `publish_applied()` / `publish_reverted()`. `cost_cents` = minus its price. `execute()` false = nothing changed and one notice with the reason.
- `link_action` is the player's own click. On an open draft it is one local step, otherwise one commit.

**View row** (for H, from `preview_links` and `get_links`): the stored row plus

| Key | Meaning |
|---|---|
| `target`: StringName, `target_kind`: `&"building"` or `&"fence"` | whom to call |
| `position`: Vector3, `tangent`: Vector2, `height_m`: float | where to draw it, world |
| `change`: `&"added"`, `&"moved"`, `&"removed"`, `&"released"`, `&"kept"` | preview only, as in `resolve()["changes"]`; `released` = the player's own link stays, only its paths changed. Offers and untouched rows are `kept`. A preview with nothing but `kept` rows means: nothing to do, the path is committed alone |
| `variants`: Array of `{"id", "label"}` | empty: no Change variant button |
| `issue`: Dictionary | section 7, or `{}` |

## 5. Stored row and states
Buildings: `BuildingBlueprint.blocks["links"]` (an older game keeps the unknown key). Fences: `"links"` in the fence record. The key is written only when there are rows.

| Key | Type | Meaning |
|---|---|---|
| `id` | int | unique inside its building or fence, stays the same when the link moves |
| `kind` | String | `door`, `double`, `arch`, `gate`, ... yours to name |
| `sources` | Array[String] | sorted. Two paths may share one gate. A `custom` or `locked` link keeps the name of a path that moved elsewhere on the same building or fence. Empty: the path is gone |
| `track`, `at_m`, `width_m` | String, float, float | the wall or fence section it sits in, metres along it, width |
| `value` | Dictionary | what is shown there, yours to define |
| `prior` | any, optional | what stood there, only for the label "Window before". Not used to restore |
| `state` | String | below |

| State | On a path change | When the path is gone |
|---|---|---|
| `auto` | follows: place, width, value | removed, the original shows again |
| `custom` | stays exactly as it is | stays, `sources` empty |
| `locked` | as custom, and refuses the other verbs until unlocked | stays, `sources` empty |
| `off` | nothing is built for this path here; the row follows the path | removed |
| `offer` | **never stored**; only in view rows. Something the player may accept | gone |

`LinkRules` does the work, so B and I behave alike:
- `merge_wanted(wanted, gap_m)`: contacts closer than `gap_m` become one, with both sources.
- `resolve(rows, wanted, reach_m) -> {"rows", "changes", "offers", "issues", "changed"}`. `wanted` = Array of `{kind, sources, track, at_m, width_m, value, prior, essential}`. Repeating it changes nothing (`changed` false: stage no command). Rows of the same source are matched by nearest place.
- If a path moves away from its `custom` or `locked` link: the link stays, and the new place gets an `auto` link when `essential` (a gate: a path may not run into a closed fence), otherwise an **offer** (a door: no second door unasked).
- Leave out of `wanted` whatever already has a suitable door, gap or hand-made gate. Over a locked or hand-made part, pass `blocked: true`: it becomes an offer, never a link.
- Offers come back in `offers` with `state` `offer` and `id` -1, -2, ... Accept: `link_action(target, offer["id"], &"accept", offer)`.
- `verbs_for(row)`: the buttons that make sense, in order. `noun(row)`: "gate" or "entrance" (a `kind` containing "gate" is a gate).
- `act(rows, link_id, verb, value) -> {"ok", "rows", "reason"}`. Verbs: `accept`, `customize` (a Dictionary; `track`, `at_m`, `width_m`, `kind` move or resize the link, any other key goes into `value`), `variant` (its id, stored as `value["variant"]`), `lock`, `unlock`, `disable`, `restore`. `accept` takes the offer row as `value`. After `restore`, resolve again.
- `strip(rows)`: for a saved design, template or copy: keeps `custom` and `locked` without sources, drops the rest.

## 6. Who changes what, when
| Player does | Who commits | What |
|---|---|---|
| draws, reshapes, widens, resurfaces, erases a path | R: `CommandStack.commit(LinkedEdit.wrap(cmd))` | path + doors + gates |
| draws or edits a fence | I, its own command | the fence with its gates, from `{"area": rect}` |
| edits a building, or applies a draft | B, its own command or local step | the building with its links, from `{"area": rect}` |
| clicks a link button | owner of the target, through `link_action` | that one target |

**R:** `RoadCommand` and `RemoveRoadCommand` get the part protocol of section 4: `property_part`, held `road_network_changed` (sent once in `publish_applied` / `publish_reverted`; nothing sent at all after a failure), `Ids` untouched after a refusal, and `get_link_change() -> Dictionary`: the pending change before `execute()`, the committed one after. `wrap(cmd)` returns **the same command** when nothing is linked, so a plain path stays a plain `RoadCommand`. While drawing: put `LinkedEdit.preview(change)` into the plan as `plan["links"]` once per new plan, add its `charge_cents` to the shown price only. The command's own `charge_cents` stays the path's.
Extra path for BM6.2: the demolish line in `systems/roads/RoadRoot.gd` (`_on_action_requested`, the `CommandStack.commit(RemoveRoadCommand...)` call), nothing near the user's lines; and `PathRibbons.gd` for section 3.

**H:** during a stroke read `plan["links"]` through the tool (BM6.2 names the call); for a selection call `get_links` / `link_action`. Read again after `stack_changed` or the draft's own change signal.

## 7. Issues
`{"severity": &"advisory" | &"blocking", "text", "remedy", "focus": Vector3, "target", "link_id"}`. `text` says what is wrong and where, `remedy` what to do ("Unlock the entrance to change it.").
- **Advisory** never stops anything: link locked or custom and now narrower than the path, link without its path, offer over a hand-made part.
- **Blocking** refuses the whole edit before anything changes, with one notice and the focus. Use it only if the result would be impossible. A locked door alone is never a reason to refuse a path.

## 8. Order, charge, rollback
1. `wrap` previews the links and fixes the price: path + links. A blocking issue refuses here.
2. `execute()`: enough money? Then path (silent), then `building_links`, then `fence_links`, each staged and carried out. Prices must add up to the fixed price.
3. Money is taken once. Then the parts are announced in the same order. Each event fires once.
4. Anything fails: parts are undone in reverse order (fences, buildings, path), id and edit counters go back, no money, no event except the notice with the reason, nothing on the stack.
5. Undo runs in reverse order, refunds once, announces once. Redo gives the same ids and rows.
6. No commit from inside a part, a stage or a preview: `CommandStack` refuses it. In a listener of a bus event: do not commit either.

A demolish drag keeps its open group (`begin_group` / `end_group`): each `LinkedEdit` is one member of it.

## 9. Fixture (revision 1)
Path `path:new`, brick, 1.6 m wide, from (0, 0, 8) to (0, 0, 0), ground at 0. Fence line from (-6, 5) to (6, 5). House front wall on z = 0, facing +z.
Crossing: `{source "path:new", port &"cross", at_m 6.0, from_m 5.2, to_m 6.8, width_m 1.6, point (0, 0.04, 5), tangent (0, -1)}`. End: `{source "path:new", port &"end", width_m 1.6, point (0, 0.04, 0), tangent (0, -1)}`.

## 10. Questions
Write them in your own interface file under "For BM6.5"; I read those files.
