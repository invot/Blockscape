# BM3.4 interface: property lot policy (CR-094, lane Z)

Status: settled. Consumers: BM3.1 (registry, builder), BM3.3 (reasons), BM3.5 (Apply, inverse, copy, move).
Pure rules: `systems/zoning/build_mode/bm3_4_z/PropertyLotRules.gd`. Nothing here writes, charges or keeps state.
`BuildingLotPolicy.evaluate()`, `evaluate_for_growth()`, `evaluate_boundary()` and their codes are unchanged.

## 1. Who is who
| Role | How it is recorded | Effect |
|---|---|---|
| Primary | `primary_id == &""` | Exactly one per lot. The only one that is occupied. |
| Accessory (garage, shed, studio) | `primary_id` = id of the primary **on the same lot** | Dependent: no household, no lot of its own |
| Separately occupied | a second row with empty `primary_id`, or an accessory row with `occupied: true` | Refused: needs its own lot |

An accessory of an accessory, or of a building on another lot, is refused. A wing joined to the house is part of the house, not a row.
Pass `structures` as a typed `Array[Dictionary]`.
`primary_id` is the only stored fact. `ZoneParcel.building_ids` lists every building of the lot, **primary first** (`BuildingRoot` opens `building_ids[0]`): assign the primary before its accessories, on undo too.

## 2. Calls
Live facade, `ServiceLocator` key `&"parcels"` (use this for previews and Apply):
```gdscript
func get_property(parcel_id: StringName) -> Dictionary          # {primary_id, accessory_ids, orphan_ids, structures}
func evaluate_property(parcel_id: StringName, structures: Array[Dictionary], request: Dictionary = {}) -> Dictionary
```
It fills in neighbours, roads, live revisions and, in a community district, strict containment. It never reads the draft: pass **every** structure the lot will hold after Apply.

Pure, also on key `&"lot_policy"`:
```gdscript
static func evaluate_property(structures: Array[Dictionary], site_polygon: PackedVector2Array, parcel: ZoneParcel, request: Dictionary = {}) -> Dictionary
static func check_ownership(structures: Array[Dictionary]) -> Array[Dictionary]                # the CR-094 rule alone; [] = valid
static func removal_group(structures: Array[Dictionary], id: StringName) -> Array[StringName]
```
- `BuildingLotPolicy.is_accessory(instance: Object) -> bool`: true for a placed building with a `primary_id`. Metrics and scenario goals use it to count homes and shops.
- `check_ownership` is for `accepts_instance` and `district_load_problem`; it needs only `id` and `primary_id`.
- `removal_group`: an accessory alone; for the primary its accessories, then the primary. Remove in this order, restore in reverse.

### A structure row
| Key | Needed | Meaning |
|---|---|---|
| `id` | yes | Building id. A new one uses any unique temporary id |
| `primary_id` | accessory | see section 1 |
| `polygons` | for fit | `Array[PackedVector2Array]`, world space, already rotated. Several pieces are allowed |
| `holes` | courtyard | `Array[PackedVector2Array]`: open ground inside the pieces |
| `use_tag`, `height_m` | no | as in `evaluate()` |
| `label` | no | the word in reasons: "garage", "shed". Default "outbuilding" |
| `occupied` | no | `true` on an accessory = lived in or let separately |
| `parcel_id` | no | the lot it **will** belong to. Rewrite or drop it when moving a group |
| `garage_dir` | no | world direction of the garage door, for the lot's garage rule |
| `expected_revision` | Apply | `BuildingInstance.revision` when the draft was opened |

### Request keys
All keys of `evaluate()` (`rules`, `roads`, `neighbors`, `driveway`, `acknowledged`, `ignore_ids`, `expected_parcel_revision`), plus:
| Key | Meaning |
|---|---|
| `site_polygon` | facade only: ground work of the whole lot |
| `removing` | ids that Apply demolishes. A live building that is in neither list makes the proposal stale |
| `strict_containment` | any building outside the lot blocks. The facade sets it from `enforce_communities` |

### Result
The `evaluate()` result (`ok`, `can_apply`, `strict_eligible`, `issues`, `blocking`, `advisory`, `unacknowledged`, `codes`, `target`) plus `primary_id`, `accessory_ids`, `occupied_ids` (at most the primary when `ok`).
Every issue has one more key, `structure`: the building to highlight, or `&""` for the lot as a whole.
An empty `structures` is valid: the lot becomes vacant.

## 3. Rules and reasons
| Code | Severity | When | Reason |
|---|---|---|---|
| `needs_own_lot` | blocking | second primary; `occupied` accessory | "A lot has one main building. A separate home or business needs its own lot." |
| `missing_primary` | blocking | accessories left without their primary | "The garage needs a main building on this lot. Remove it too, or keep the main building." |
| `other_lot` | blocking | row's `parcel_id` is another lot | "The garage belongs to another lot." |
| `overlaps_own_building` | blocking | two structures share ground (touching walls are fine; a courtyard hole is free ground) | "The shed overlaps the main building. Move it apart, or join it as a wing." |
| `invalid_property` | blocking | missing or repeated id | "A building on this lot has no usable id." |
| `stale_target` | blocking | lot or building revision moved, building gone, or a live building left out | names which |
| `outside_parcel` | blocking for accessories, and for all with `strict_containment`; else advisory as today | building leaves the lot | "The garage is outside the lot." |
| `overlaps_neighbor_parcel`, `overlaps_neighbor_building`, `overlaps_road`, `outside_district`, `invalid_geometry` | blocking | per structure, as today | as today |
| `setback_overhang`, `zone_mismatch`, `height_limit`, `garage_access` | advisory | per structure, as today | as today |
| `accessory_too_large` | advisory | accessory covers more ground than the primary | "The garage is larger than the main building." |
| `accessory_use` | advisory | accessory `use_tag` differs from the primary's | "The shed has a different use from the main building." |
| `no_site_access`, `site_outside_parcel`, `driveway_unreachable` | as today | once, for the lot | as today |

`rules` may add `accessory_setback_m` and `accessory_max_height_m`. Without them accessories follow `setback_m` and `max_height_m`.

## 4. Examples
```gdscript
var house := {"id": &"bld_1", "primary_id": &"", "polygons": [a], "use_tag": &"residential", "height_m": 6.0, "expected_revision": 3}
var garage := {"id": &"new_1", "primary_id": &"bld_1", "polygons": [b], "label": "garage", "use_tag": &"residential", "height_m": 3.0}
parcels.evaluate_property(&"parcel_4", [house, garage], {"expected_parcel_revision": 12})  # ok, occupied_ids [bld_1]
parcels.evaluate_property(&"parcel_4", [house], {"removing": [&"bld_9"]})                  # demolish one accessory
parcels.evaluate_property(&"parcel_4", [], {"removing": group})                           # demolish the property
```

## 5. Requests to the consumers
- **BM3.1:** pass closed courtyards as `holes` (or the wings as separate `polygons`); `get_footprint_world()` gives only the outer line. Give a new accessory its primary's `use_tag`.
- **BM3.5:** one Apply = one `evaluate_property` with both revisions, before the charge. Copying a lone accessory needs a new `primary_id` on the destination lot.
- Growth is unchanged: any id in `building_ids` still makes a lot occupied, so assign accessories like other hand-placed buildings (`protect = true`).
- One `evaluate_property` call costs about 0.3 ms (3 structures, 300 lots, headless), so a drag may ask on every motion.
