# BM7.4 interface: attachments (CR-102)

Status: **settled**, revision 1. Consumers: BM7.1 (B), BM7.3 (H); BM7.2 only supplies keys. Contract becomes v14 at the gate.
Code: `core/build_mode/bm7_4_c/AttachmentRules.gd`, class `AttachmentRules`: pure functions over plain data, usable from every lane.

## 1. The idea
1. An **attachment** is a deck, patio, porch, balcony, pergola, awning and so on that the player put on a building or beside it. It is one row in the block plan: `BuildingBlueprint.blocks["attachments"]`, written only when there are rows. An older game keeps the unknown key.
2. A row holds the player's **wish**: host, size, choices, finishes. What fits today is worked out from it (`fit_on`) and never written back. A wall that shrinks and grows again gives the same porch back.
3. A lost host never deletes a row. It is not drawn and costs nothing, but stays in the plan and is reported until the player moves or removes it. Undo or a wall that comes back revives it.
4. What the generator makes (a style's own porch, a `balcony` opening) stays what it is. Nothing is turned into a row unasked. Where an attachment covers a door, the generated porch, hood and steps of that door are not drawn; without the attachment they are back.
5. Doors and links (CR-100) are never changed by an attachment. A door row stays as stored; B only draws its steps at the edge of the platform instead of at the wall.

## 2. Row
| Key | Type | Meaning |
|---|---|---|
| `id` | int | from the **same counter as parts and cut-outs** (`BuildDetail.next_part_id`), so it never collides and is never used again. B adds `AttachmentRules.ids(rows)` to `BlockPlan._part_ids()` and always writes `next_id` while there are rows |
| `type` | String | id in `DetailsCatalog` (`deck`, `porch`, `balcony`, ...) |
| `host` | Dictionary | section 3 |
| `width_m`, `depth_m`, `lift_m` | float | (0 = the catalog's default) along the host, away from it, floor of the platform above the host's floor (0 = level) |
| `params` | Dictionary | catalog controls by id, primitives only |
| `finishes` | Dictionary | component to material key, only what the player chose. Components are those of BM7.2 (`floor underside trim post bracket skirt infill rail stair roof`); keys as in BM7.2, or a palette id |

Unknown keys are kept. Resize, move and a new host touch only their own keys, never `finishes` or `params`.

## 3. Host reference
| `kind` | Keys | Used for |
|---|---|---|
| `wall` | `sid` part or cut-out, `face` 0 to 3, `storey`, `from`, `at_m` | the middle of the attachment on the wall, measured from the end it follows, exactly as an `overrides` row (CR-093). Optional `wrap_start_m`, `wrap_end_m`: how far it runs on round the start and the end of the wall |
| `roof` | `sid`, `face` 4, `storey`, `from`, `at_m`, `across_m` | rooftop deck |
| `ground` | `x_m`, `z_m` middle in plan metres, `turn` 0 to 3 | patio or freestanding deck |
| `attachment` | `sid` = id of the other attachment, `face` 0 to 3, `from`, `at_m` | a second step of a stepped deck, a pergola on a deck |

Make them with `wall_host`, `roof_host`, `ground_host`, `attachment_host`. When the whole plan is shifted (`_keep_spot`), use `shifted(rows, by)`.

## 4. Calls
```gdscript
make(id, type, host, width_m, depth_m, lift_m = 0.0, params = {}, finishes = {}) -> Dictionary
is_usable(row) -> bool            # damaged rows: keep, skip
find(rows, id) -> Dictionary;  ids(rows) -> Array[int];  with_row(rows, row) / without(rows, id) -> Array (copies)
fit_on(row, length_m, least_m, usual_m = 0.0) -> {"status", "at_m", "width_m"}   # OK, MOVED (pushed in or narrower), LOST
hosted_by(rows, sid) -> Array[int]                # what stands on a part or attachment, also indirectly
copied(rows, sids: {old: new}, first_id) -> Array # attachments of a duplicated part, new ids
lost_issue(row, label) -> Dictionary              # section 6
fit_issues(outlines, lot, labels = {}) -> Array[Dictionary]
make_ground(area, sample: Callable, step = 0.5) -> Dictionary;  ground_at(ground, point) -> float
from_details(records, walls, first_id) -> {"rows", "lost"}        # section 7
price_of(blocks) -> int
```

## 5. Ground, price, rollback
- **Ground is part of the plan**, like `rise_m` of a door: `blocks["attachment_ground"]`, a small height grid relative to the ground floor, made by B with `make_ground` around everything that reaches the ground. Preview, applied, baked and restored buildings then have the same posts and steps without asking the terrain. Pass `{"terrain": {"height_at": func(p): return AttachmentRules.ground_at(grid, p)}}` to the solver. Missing: flat at 0.
- **Levelled ground** (added in the repair): `blocks["attachment_cut"]` keeps the heights before and after the cut under the floors. Only `PlatformGrade.write()`/`unwrite()` use it; removal, move, bulldozing and undo bring the old ground back. A design in the library has none. Issue `ground_cut` (blocking): the cut would pass the lot line, a street, a path or a neighbour.
- Sample it again when a draft opens or moves on its lot, and wherever a design becomes a building on another spot (place, relocate). A design in the library is stored without it.
- **One price.** `compile()` writes `blocks["attachment_cents"]` (integer cents: the solver's sum for all rows that can be drawn). `BuildingCosts.feature_cost()` adds it, so the builder, the ghost, the quote and the commands agree. I have done that line. Nobody else adds it.
- While dragging, the shown price is the ordinary quote of the trial plan. Existing rule: a revision costs `max(0, new - old)`; moving a porch to where its posts are longer costs the difference, moving it back is free and refunds nothing, undo refunds exactly what was paid. No recurring cost: buildings have none in this game.
- One gesture = one local step of `BlockSession`; Apply = the one existing command. No new command, no event, nothing for `CommandStack` to learn. A refused trial leaves plan, money and `Ids` alone.

## 6. Bounds and refusals (existing policy, applied to attachments)
Issue: `{"code", "severity", "reason", "remedy", "target": attachment id, "past_m"?}`; the reason is what the player reads.

| Rule | Severity |
|---|---|
| Everything, posts and steps included, lies inside the lot: `attachment_fit`, from `fit_issues`. "The balcony reaches 0.8 m past the lot line." Nothing is changed or charged | blocking |
| Setback: only walls are measured against it (`setback_overhang`), projections may stand in it | none |
| Supports: the limits of `DetailsSolver` (longest span, `support_required`, headroom). With "auto" posts the solver adds them; if the player switched them off, refuse with the remedy | blocking |
| Access: the platform must not close a door, a garage door or its driveway; a way up needs room inside the lot | blocking if it would close one, otherwise advisory |
| Lost host: `attachment_lost`, shown in the builder with "Move" and "Remove". Apply stays possible | advisory, not part of the lot quote |

`fit_issues` takes world outlines `{id: PackedVector2Array}` and the lot's outline. B calls it in one helper of its own, from `LiveLotQuote.compute()` and from `BuildingPlacer.gate_footprint()`. Do not put attachments into the site polygon: `combined_site_polygon()` keeps only the largest of separate pieces.

## 7. Older data
- Block plans without the key: nothing changes, not one byte. No migration on load.
- Studio designs keep `features.details` and are drawn as before. Only when such a design becomes a **block copy**, its porches, decks, balconies and so on are carried over with `from_details`: nearest wall of the same storey, sizes, choices and slots kept (`deck` becomes `floor`, `columns` `post`, `brackets` `bracket`). A record without a wall within 1.5 m comes along as lost and is reported.
- `walls`: Array of `{sid, face, storey, level, a: Vector2, b: Vector2}` in the records' own plan metres, `a` the start; `storey` within the part, `level` from the ground (this one is matched). Records: `[{storey: int, record: Dictionary}]`.

## 8. Extra paths for this wave
| Task | Path | Limit |
|---|---|---|
| BM7.1 | `systems/building_editor/BuildingPlacer.gd`, `PlaceBuildingCommand.gd`, `RelocateBuildingCommand.gd`, `BuildingRoot.gd`, `BuildingMaterials.gd` | lot fit, ground at the new spot, `bx_` keys |
| BM7.1 | `build_mode/bm1_2_b` to `bm6_1_b` | rule 21 |
| BM7.3 | as in the manager's notes | |
| BM7.4 | `data/BuildingCosts.gd` | the one line of section 5 |

## 9. Fixture (revision 1)
House: part 1, 8 x 6 m, floors 3 m, front wall z = 0 facing -z. Porch: `make(2, "porch", wall_host(1, 0, 0, 8.0, 4.0), 4.0, 1.8, 0.0, {"rail_sides": "outer"}, {"post": "bx_board_painted:turn:ffffff"})`. Ground falls 0.1 m per metre towards -z.

## 10. For H
You read and change attachments only through `BlockSession` (snapshot, `request_action`); BM7.1 publishes the names. Shared words: the component names above, `attachment_lost`, `attachment_fit`. Show `reason` as it is.

Questions: in your own interface or progress file under "For BM7.4".
