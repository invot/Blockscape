# Blockscape Community Planner

This is the product and implementation contract for the Community Planner. [SPEC.md](SPEC.md) is the
source specification. Where this file and SPEC.md disagree, this file wins: it adapts the spec to the
repository's frozen contracts (`skills/01`) and to the player decisions below. The repo's lane rules,
frozen signatures and contract-request process still apply.

## 1. Player decisions

- **Draw, pick, tweak, build.** The player draws an area, the planner fills it with streets and lots
  at once, the player adjusts anything, then commits. Generation is deterministic maths on the
  player's machine: no AI, no network, no randomness without a visible seed.
- **Interaction reference: Cities: Skylines II with the Placemaker mod.** Use it for flow only:
  area-first planning, automatic street and lot layout, live preview, grab-anything handles, and
  re-flow while you drag. Use Blockscape's pearl-glass HUD and original graphics, names and copy.
  Do not reproduce that game's or that mod's art, icons, names or screen layouts.
- **Lots always line up.** Along every street frontage, lots tile the buildable band edge to edge.
  No blank gaps appear unless the player makes one. Back-to-back lots share their rear line, or both
  back onto an alley.
- **Manual lots re-flow the rest.** The player can place a lot of a chosen width anywhere on a
  frontage, drag lot lines, merge and split lots, and draw a lot freehand. Everything around the
  edit redraws live. Manual edits are pinned and survive regeneration.
- **Gaps and alleys are deliberate.** The player can open a gap (green space, a walk-through, or an
  easement) between lots and add rear alleys to any block. A lot that backs onto an alley defaults to
  a garage facing the alley.
- **Nothing costs money until Commit.** The planner shows a running integer-cent quote. Commit
  applies one city command: one charge and one undo entry.
- **Committed communities stay editable.** Reopening one shows the same plan with all pins. A
  revision is charged for new work only and protects lots that already hold buildings.

## 2. Experience principles (acceptance criteria for "fun, natural, easy")

1. **Something good appears immediately.** Closing a boundary shows a complete street and lot
   layout in the same frame, or within 100 ms. With no road entry yet, the planner proposes one at
   the boundary point nearest an existing road, drawn as a ghost the player accepts with one click.
2. **Everything automatic can be grabbed.** Every street node, street, lot line, lot, gap, alley and
   zone shows a hover highlight and a handle. Dragging it re-flows its neighbours live.
3. **Nothing is lost.** Regeneration never discards a pinned edit. A pin glyph marks manual items.
   Each item has **Reset to automatic**, and the plan has a global reset with confirmation.
4. **Big knobs first.** Four pattern cards (Grid, Curving, Courts, Mixed) and four sliders (block
   length, lot width, lot depth, street curviness) cover most planning. Advanced controls collapse
   behind a disclosure. **Vary** reseeds curving layouts. The seed is visible and stable.
5. **Always say what happens.** The HUD shows the lot count, home capacity, street length and cost.
   Problems appear as chips with a one-click fix where one exists, such as "3 lots too narrow -
   Merge". Status never relies on colour alone.
6. **Gestures are forgiving.** Snapping is visible with guide lines and dimension labels. Shift
   suspends snapping. Esc cancels the gesture first, then the step, then offers to discard the plan.
   Planner undo and redo are local and ignored during an unfinished gesture.
7. **The world stays visible.** The plan draws as a translucent blueprint over terrain, existing
   roads and neighbours, with distinct fills per zone, hatching for gaps, a darker ribbon for alleys
   and a garage tick on each lot's garage side.

## 3. Flow and steps

The planner opens from Community mode (`1`) with a **Plan community** tile. Its proposed shortcut is
`P`, which is outside the frozen key map in `skills/11` §8. The CP0.1 gate confirms the key. It works
as one tool (`tool_id = &"community_planner"`) behind `ToolService`. A step rail shows six steps.
Players may jump between any steps once the boundary is closed.

| Step | Player does | Planner does |
|---|---|---|
| **Area** | Clicks points, closes the shape, drags vertices, inserts with the `+` ghost on an edge, deletes a vertex, drags each edge's arc handle | Snaps to grid, road edges, other communities' edges and vertices. Clamps arcs. Validates the shape live |
| **Access** | Accepts suggested entries, clicks the perimeter to add Road / Bike / Walk entries, drags them along the edge | Links each entry to the nearest external road or path, with a T or crossing preview |
| **Streets** | Picks a pattern card, sets sliders, drags nodes, draws extra streets, deletes spurs, changes a street's type | Generates collector, local streets, cul-de-sacs, paths and the greenway. Enforces angles and radii |
| **Lots** | Uses the lot brush, drags lot lines, merges, splits, draws freeform lots, pins or resets them | Tiles every frontage edge to edge. Re-flows unpinned lots around pins |
| **Gaps & Alleys** | Opens gaps between lots, toggles rear alleys per block or for all blocks, draws custom alleys | Carves alleys as real streets. Sets alley lots to rear garages |
| **Zones** | Draws or paints custom zones: residential, commercial, park, civic. Sets each zone's parameters | Carves zones from the subdivision. Lays out trails, pads, parking courts and drop-off loops |
| **Review** | Reads issues, quote and counts. Commits or discards | Runs the four gates and quotes the exact commit cost |

### Planner-local controls

Planner keys apply only while the planner tool is active. They never shadow the camera keys
(`W A S D Q E F`, middle and right drag, wheel) or the global map in `skills/11` §8.

| Input | Action |
|---|---|
| Left click | Place a point, an entry or a lot. Select the item under the cursor |
| Left drag on a handle | Move a vertex, node, lot line or entry. Bulge or slide an edge's arc handle |
| Left drag on empty plan ground (Streets step) | Draw a new street from the nearest node or street |
| Double-click, or click the first vertex | Close the boundary |
| `Backspace` | Remove the last point while drawing |
| `Del` | Delete the selected planner item (planner-local. The global demolish does not fire) |
| `Shift` held | Suspend snapping |
| `Ctrl` held | Constrain to 0, 45 or 90 degrees relative to the previous edge or the street |
| `[` / `]` | Lot brush narrower / wider by one snap step |
| `Ctrl+Z` / `Ctrl+Shift+Z` | Planner undo / redo while the planner is open |
| `Enter` | Go to Review. In Review, Commit with confirmation |
| `Esc` | Cancel the gesture, then leave the step, then offer to discard |
| Right click | Cancel the gesture. On an item, open its context menu (merge, split, pin, gap, reset) |

## 4. Repository adaptations of SPEC.md

| SPEC.md says | Build this instead | Why |
|---|---|---|
| `UUID.v4()` | `Ids.next(&"<kind>")` from `core/ids.gd` for committed entities. Deterministic plan keys for generated items (§6.3) | `skills/01` §8, stable ids across regeneration |
| `Geometry2D.is_polygon_clockwise()` | `Geom2D.signed_area` / `Geom2D.to_ccw`. Plan polygons are CCW in `(x, z)` | `skills/04` §2 |
| `UndoRedoManager` | `CommandStack`. One `EditorCommand` applies cost and world change in `execute()` | `skills/01` §4 |
| `EconomyManager.can_afford(C_total)` | Same name, with `int` cents. The quote and the commit use one function | `skills/01` §4, no float money |
| `res://data/community/` with `UUID`, `@tool` | `data/community/*.gd` typed Resources, no `@tool`, save through a provider dictionary | `skills/01` §5b. No Resource refs in saves |
| Quadratic Bezier "arc" in `sample_point` | True circular arc at `t = 0.5`. A tangent-continuous bi-arc otherwise (§5.1) | The spec's code does not produce arcs |
| `theta_max = min(pi/2, alpha_start, alpha_end)` | Side-aware limit plus a simplicity search (§5.2) | The spec's limit is wrong for outward bulges and ignores neighbour arcs |
| Async worker "ThreadPool" | Pure generator on `WorkerThreadPool` with a revision token. Synchronous path for tests (§7) | Deterministic tests, no scene access off-thread |
| Gate 3 "clamps" angles at commit | Angles are valid by construction. The street editor projects drags to the 45 degree envelope. Gate 3 verifies and blocks | `RoadNetwork` refuses joins under 45 degrees |
| Gate 4 merges slivers | Lot tiling never creates slivers. A short remainder re-flows into neighbours. Gate 4 verifies coverage | Lots always line up |
| Lot slicing by straight frontage quads | Wedge tiling along the frontage arc length (§6.4). Works on curves, corners and alleys | The spec's slicer leaves gaps on curves |
| Mixed ft and m | Metric internally. The display shows metric and imperial for lot sizes and setbacks. Only the display is rounded | `skills/01` §8 |

## 5. Boundary geometry

### 5.1 Arc edges

Each boundary edge stores `start`, `end`, `curve_t` in `[0.15, 0.85]` and signed `bulge_h` in metres.
Positive `bulge_h` is outward, on the right of travel for a CCW polygon. The apex is
`lerp(start, end, curve_t) + outward_normal * bulge_h`.

- `|bulge_h| < 0.25 m` snaps to exactly `0.0` (straight).
- `curve_t == 0.5`: one circular arc through start, apex and end.
- `curve_t != 0.5`: a bi-arc. Arc 1 runs through start and apex, and arc 2 through apex and end.
  Both are tangent to the chord direction at the apex. This gives tangent (C1) continuity, with the
  apex as the extremum. Each arc is the unique circle through its outer endpoint that is tangent to
  the chord-parallel line at the apex.
- Sampling is arc-length uniform, at most 1 m between samples and at least 8 samples per curved edge.
  The boundary polygon is the concatenation of samples, CCW, with no duplicate points.

### 5.2 Clamping

For each edge, compute the departure angle at each end. For a symmetric arc,
`theta = 2 * atan(2|h| / L)`. Use the matching arc for each bi-arc half. The limit at a corner:

- **Inward bulge (concave):** `theta_end < alpha_interior - theta_neighbour_inward - 5 degrees`.
- **Outward bulge:** `theta_end < (2*pi - alpha_interior) - theta_neighbour_outward - 5 degrees`.
- **Always:** `theta <= 90 degrees`.

Clamp `h` analytically from those limits. Then confirm `Geom2D.is_simple` on the sampled boundary.
Check that it neither overlaps another community nor leaves the world bounds. If a check fails,
bisect `|h|` toward 0 for at most 12 iterations and return the largest passing value. The handle
stops at the limit and shows the reason, such as "Edge would fold into its neighbour".

### 5.3 Snapping and neighbours

Snap priority: an existing community vertex (1.5 m), then a community edge (collinear projection),
then a road edge's right-of-way line, then the `GridManager` increment. Snapping onto another
community's edge produces a shared edge: the vertices coincide exactly, and the two communities never
overlap. The final shape must not overlap existing parcels or another community (blocking). Existing
roads inside the shape become fixed **existing streets** in the plan. The planner adopts and connects
them, never charges for them and never deletes them.

## 6. Generation

All generators are **pure static functions** over plain data. They take no scene access, use no
singletons other than read-only constants, and are deterministic for equal input and seed. They return
plain Dictionaries in the schemas below.

### 6.1 Parameters (`PlanParams`)

| Key | Default | Range | Notes |
|---|---|---|---|
| `pattern` | `&"grid"` | `grid`, `curving`, `courts`, `mixed` | Cards in the Streets step |
| `seed` | `1` | int | **Vary** increments it |
| `grid_angle_deg` | auto | 0-180 | Auto aligns to the longest boundary chord. The rotation handle sets it |
| `block_length_m` | 120 | 60-240 | Along-street block length |
| `lot_width_m` | 15.2 (50 ft) | 9.1-36.5 | Residential target frontage |
| `lot_depth_m` | 33.5 (110 ft) | 15.2-60.9 | Target depth from the right-of-way line |
| `curviness` | 0.35 | 0-1 | Curving and mixed patterns only |
| `collector_profile` | `&"avenue"` | road profiles | Spine streets |
| `local_profile` | `&"street"` | road profiles | Local streets |
| `alley_profile` | `&"alley"` | road profiles | Added by CP2.3 |
| `rear_alleys` | `false` | bool | The default for new blocks. Each block can override it |
| `perimeter_street` | `false` | bool | A ring street inside the boundary |
| `setbacks_m` | `(7.6, 1.5, 6.1)` | front 6.1-9.1, side 1.5-3.0, rear 4.6-7.6 | `Vector3(front, side, rear)` |
| `garage` | `&"front"` | `front`, `rear_alley`, `side_turn` | `rear_alley` is forced on alley lots unless pinned |
| `greenway` | `true` | bool | Only used when there are two or more bike or walk entries |

### 6.2 Street synthesis

- **Vehicular entries, two or more:** connect road entries with a minimum spanning tree over entry
  points and the boundary centroid. Route each tree edge with A* on a 5 m grid inside the boundary
  inset by `setback + lot_depth`. Weight the route away from the boundary. Smooth it into chains of
  straight and bulged edges. Each chain is the **collector**.
- **One road entry:** run a trunk toward the centroid. If the area is at least 15,000 m², end it in
  a loop. Otherwise end it in a cul-de-sac bulb with `R_bulb >= 12.5 m`.
- **Fill patterns:** `grid` uses oriented lines at `2*lot_depth + ROW` across and `block_length`
  along. `curving` uses inward offsets of the boundary (`Geometry2D.offset_polygon`) at block-depth
  spacing as loop streets, with connectors every `block_length`, then warps with `curviness`.
  `courts` uses spine-branching courts with bulbs. `mixed` uses a grid core with curving rings near
  the edge.
- **Cleanup:** clip to the inset boundary. Remove stubs shorter than `lot_width`. Merge nodes closer
  than 8 m. Keep intersections at least 30 m apart along a street.
- **Angles:** aim for 90 degrees. Accept 60 degrees and above for oblique branches. Never go below
  45 degrees, the `RoadNetwork.MIN_JOIN_ANGLE_DEG` limit. Local streets have a centreline radius of
  at least 25 m, and collectors 60 m.
- **Paths:** one bike or walk entry gets the shortest collision-free path to the nearest street
  sidewalk. Two or more get a continuous greenway through park zones or along rear lot lines, with
  spurs to the nearest street every 60-100 m.
- Every street edge must be expressible as one `RoadNetwork` segment: straight, or curved with the
  road system's single `bulge` (`RoadNetwork._build_draft` semantics, made public by CP2.3 as
  `RoadNetwork.sample_draft_2d`). Long curves are chains of edges joined by `bend` nodes.

### 6.3 Street graph schema (shared)

```
{
  "version": 1,
  "nodes": [ { "key": StringName, "pos": Vector2, "kind": StringName,   # junction|entry|end|bulb|bend
               "entry_id": StringName, "external_node_id": StringName, "pinned": bool } ],
  "edges": [ { "key": StringName, "a": StringName, "b": StringName,
               "class": StringName,                                    # collector|local|alley|bike|walk|existing
               "profile_id": StringName, "is_curve": bool, "bulge": float,
               "points": PackedVector2Array,                           # centreline samples, <= 2 m apart
               "half_width": float,                                    # right-of-way half width
               "source": StringName,                                   # generated|manual|existing
               "existing_segment_id": StringName } ],
  "issues": Array[Dictionary]
}
```

Generated keys are deterministic and structural, such as `&"g:grid:r3:c2"` or `&"g:collector:e1-e2:4"`.
The same parameters and seed always give the same key. Manual items use plan-counter keys such as
`&"m:17"`. Overrides are stored by key (§6.6). Committed road and parcel ids come from `Ids.next()`.
The plan records the key-to-id map for revisions.

### 6.4 Blocks and lot tiling

1. **Blocks.** Subtract every street's right-of-way band (`points` buffered by `half_width`, with
   junction discs) from the boundary polygon. Subtract custom zones. Each remaining polygon is a
   block, CCW, holding any holes it has.
2. **Alleys.** A block with `rear_alley` is split along its spine, the medial line between opposing
   frontages, by an alley band. The alley ends connect to streets at 45 degrees or more. A block
   too short for a valid alley refuses the alley and reports why.
3. **Frontage ring.** For each block, the perimeter is one closed loop parameterised by arc length
   `s`. Each perimeter stretch is tagged by what it faces: `street`, `alley`, `boundary`, `zone` or
   `gap`. Depth `D = clamp(distance to the block's rear line, 0.5*min_depth, max_depth)`. The rear
   line is the block spine or the alley edge. If a core remains deeper than `max_depth`, the
   generator either inserts a cross street (preferred) or turns the core into an explicit
   **commons** item, never an unassigned gap.
4. **Stations and wedges.** Lot lines are **stations**: a perimeter position `s` plus an inward
   divider ray. The ray follows the local inward normal on straight and curved frontage, and the
   angle bisector within 4 m of a corner. Between consecutive stations, a **wedge** is the
   perimeter chain from `s_i` to `s_i+1`, closed by the two rays and the rear line. Consecutive
   wedges share a ray, so the wedges tile the ring exactly, with no gaps or overlaps by
   construction. Rays must not cross inside the ring: clamp the station spacing and blend rays
   toward parallel.
5. **Wedge kinds.** Each wedge is a `lot`, `gap` (green / walk / easement), `path` or `commons`.
6. **Re-flow.** Pinned stations are fixed. The unpinned stations between two pins are spaced evenly
   at the width nearest `lot_width_m`, within `[min_width, max_width]`. A remainder narrower than
   `min_width` is absorbed by widening the unpinned neighbours. With no unpinned neighbour, the
   nearest pin's lot absorbs it and the pin's width updates. **Re-flow never leaves an untyped
   interval.**
7. **Corner lots** span a corner and have two street frontages. **Frontage** is the longest street
   stretch, or the stretch the entry faces. **Access** is the alley stretch if there is one,
   otherwise the frontage.
8. **Garage orientation.** It is `rear_alley` when access is an alley. It is `side_turn` on corner
   lots when the parameter asks for it, using a 7.5 m apron per `docs/building-creator/DESIGN.md`.
   Otherwise it is `front`. Pinned lots keep their chosen orientation.

**Coverage invariant.** For every block, `area(block) = sum(lots) + sum(gaps) + sum(paths) +
sum(commons)` within 0.5 %, and no two items overlap by more than 0.05 m². Every test fixture asserts
it.

### 6.5 Lot schema (shared)

```
{ "key": StringName, "block_key": StringName, "kind": StringName,       # lot|gap|path|commons
  "polygon": PackedVector2Array,                                         # CCW
  "s0": float, "s1": float,                                              # stations on the block loop
  "frontage_m": float, "depth_m": float, "area_m2": float,
  "frontage_edge": StringName, "access_edge": StringName,                # street-graph edge keys
  "garage": StringName, "setbacks_m": Vector3, "zone": int,              # ZoneParcel.Zone value
  "pinned": bool, "issues": Array[Dictionary] }
```

### 6.6 Manual edits and overrides

Edits are stored as a list of typed records in the plan, never as baked geometry. This is the
complete list of override kinds. A module that needs another kind names it in its report, and the
integrator adds it to `PlanRecords` at the gate.

| Group | Kinds |
|---|---|
| Streets | `move_node(key, pos)`, `delete_edge(key)`, `add_edge(key, a, b, class, profile_id, is_curve, bulge)`, `set_edge_profile(key, class, profile_id)`, `set_edge_curve(key, bulge)` |
| Stations | `pin_station(block_key, edge_key, t, kind_after)`, `unpin_station(...)`, `move_station(block_key, index, edge_key, t)`, `place_lot(block_key, edge_key, t_center, width)`, `freeform_lot(block_key, polygon)`, `merge_lots(block_key, lot_a, lot_b)`, `split_lot(block_key, lot_key, parts)` |
| Gaps and alleys | `add_gap(block_key, edge_key, t0, t1, kind)`, `remove_gap(block_key, gap_key)`, `set_block_alley(block_key, on)` |
| Lots | `set_lot_garage(lot_key, garage)`, `set_block_depth(block_key, depth_m)` |
| Plan | `set_edges`, `set_entries`, `set_zone`, `remove_zone`, `set_param`, `set_name` (these change the plan directly and are not stored as overrides) |

The pipeline is `generate -> apply overrides in order -> tile -> validate`.

When an override's target key no longer exists, the override is kept but marked **orphaned**. It is
listed in Review with **Re-attach** / **Drop**. Stations are anchored to `(frontage_edge key, t along
that edge's frontage)` so they survive street moves.

### 6.7 Custom zones

A zone is a closed arc-edged polygon inside the community with a `category` and parameters from
SPEC.md §5. It is converted to metric with the spec's ranges. `Geometry2D.clip_polygons` carves it
from blocks before tiling. Its exterior buffer pushes residential lot rear lines back.

- **Residential:** its own lot width, depth, setbacks, pattern and garage settings.
- **Commercial:** one or more pads with a parking court or perimeter lot, an optional rear service
  alley, and at most two drive-through markers.
- **Park:** loop trails at the chosen density, a perimeter sidewalk toggle, a canopy percentage for
  the detailing lane, and amenity pads.
- **Civic:** one institutional lot with a drop-off loop or bus bay, plus a reserved expansion pad.

Each category maps to a `ZoneParcel.Zone` value.

## 7. Live preview pipeline

- Edits raise dirty flags: `BOUNDARY`, `ENTRIES`, `STREETS`, `LOTS`, `ZONES`, `PARAMS`.
- The session snapshots the plan into a plain Dictionary with no Objects. It adds three context keys
  gathered on the main thread: `profile_table` (from `&"road_batch"`, or defaults), `terrain_grid`
  (`{rect, step: 2.0, heights}` from `TerrainService.sample_height_grid` over the plan bounds plus
  20 m, refreshed when the terrain revision or the bounds change) and `world` (`WorldSnapshot`). It
  increments `revision` and submits the snapshot to `WorkerThreadPool`. A result whose revision is not the latest is
  discarded. Only the main thread touches meshes and the HUD.
- **Incremental work:** a lot-only edit re-tiles only the affected blocks. A street edit regenerates
  blocks but reuses unchanged blocks by a geometry hash.
- **Budgets:** a 150 x 150 m plan with about 120 lots finishes synchronously in at most 33 ms, and
  a full 400 x 400 m plan with about 600 lots in at most 250 ms off-thread. During a drag, the
  preview updates at least 10 times per second, and the dragged item follows the cursor every frame.
- **Rendering:** a translucent overlay at `terrain + 0.08 m`, one `ArrayMesh` per layer (streets,
  lots, lines, handles). Never one node per lot. Use `Geom2D.ensure_upward` on every surface.
- **Quote (int cents):** roads use `RoadProfile.get_cost_cents(length)`. Paths use the same. Add
  `BASE_LOT_SURVEY_CENTS` per lot, a junction fee per new junction and trenching per street metre
  from a `CommunityCosts` config, plus grading. Grading is
  `TerrainService.sample_height_grid` cut and fill under streets times `EARTHWORK_CENTS_PER_M3`.
  Existing streets cost 0. The quote function is the commit function's cost.

## 8. Commit, revise, undo

- **Commit** (`CommunityCommitCommand`, one `EditorCommand`):
  1. Run the four gates (§9) against current world state. A stale or blocking result refuses with a
     toast.
  2. Check `EconomyManager.can_afford(quote)`.
  3. Bake streets through the road lane's batch API (CP2.3).
  4. Register lots as `ZoneParcel`s through the zoning lane's batch API (CP2.4).
  5. Store the committed plan in `CommunityRegistry`.
  6. Deduct the quote.

  Any failure rolls back every earlier step before returning `false`. `undo()` restores the roads,
  parcels, registry and treasury exactly. `redo()` re-applies the saved result and rejects stale
  world state before any mutation. Never nest a `CommandStack.commit`.
- **Revise** (`CommunityReviseCommand`): diff the new plan against the committed one by key and id.
  Only changed streets and lots are touched. The charge is the cost of new streets, paths and lots
  only. Removing infrastructure refunds nothing. A lot that holds a building cannot change shape or
  be removed. It shows a blocking issue naming the building, and the player must move or demolish
  that building first. Its zone parameters can change.
- **Delete community**: one command, refused while any of its lots holds a building.
- Lots carry `community_id`. The Lots tool (`ParcelTool`) refuses to reshape a community lot and
  offers **Edit in planner** instead.

## 9. Validation gates

| Gate | Blocking | Advisory |
|---|---|---|
| 1 Topology | Not simple. Area < 2,500 m². Out of bounds. Overlaps a community or parcel | Very thin areas: inradius < `lot_depth` |
| 2 Access | No Road entry | An entry with no external link ("connects when a road reaches it") |
| 3 Angles | Any junction under 45 degrees. A street radius below its class minimum | Branches between 45 and 60 degrees |
| 4 Parcels | Coverage invariant fails. A lot under `min_width` or `0.4 * width * depth` area | A lot facing only an alley. An orphaned override |

Each issue is `{code: StringName, severity: &"blocking"|&"advisory", reason: String,
target_key: StringName}`, the same shape `BuildingLotPolicy` uses. Advisories never block commit.

## 10. Lanes, paths and seams

New lane **P (Planner)**. Sublanes are split by path, one owner per file per wave.

| Path | Owner |
|---|---|
| `data/community/**` | P - plan data (CP1.1, later the P prompts named in their grants) |
| `systems/community/geometry/**` | P - geometry |
| `systems/community/generation/**` | P - streets, lots, zones (file-level grants) |
| `systems/community/editing/**` | P - editing modules (one file set per Wave 3 prompt) |
| `systems/community/*.gd`, `CommunityRoot.tscn` | P - session (CP2.1) |
| `systems/community/pipeline/**`, `systems/community/preview/**` | P - preview (CP2.2, later CP5.2 / CP5.3) |
| `systems/community/site/**` | P - site (CP4.2) |
| `systems/community/commit/**` | P - commit (CP4.1, CP5.1) |
| `ui/community/**` | H |
| `systems/roads/**` additions | R (CP2.3) |
| `data/ZoneParcel.gd`, `systems/zoning/**` additions | Z (CP2.4, CP4.4) |

| Seam | Producer | Contract |
|---|---|---|
| Plan resources | CP1.1 | `CommunityPlan.to_snapshot() -> Dictionary` (plain data only) and `CommunityPlan.from_snapshot(d) -> CommunityPlan`. Save provider dictionaries are versioned (`version: 1`) |
| Arc kernel | CP1.2 | `ArcEdgeMath.sample_edge(start, end, curve_t, bulge_h, max_step) -> PackedVector2Array`, `clamp_bulge(polygon_edges: Array, index: int, requested_h: float, context: Dictionary) -> Dictionary {h, limited, reason}`, `boundary_polygon(edges: Array) -> PackedVector2Array`, `distance_to_edge(...)`, `snap_point(point, context) -> Dictionary` |
| Street synth | CP1.3 | `StreetSynth.generate(boundary: PackedVector2Array, entries: Array[Dictionary], params: Dictionary, existing: Array[Dictionary]) -> Dictionary` (schema §6.3) |
| Lot tiling | CP1.4 | `BlockExtractor.extract(boundary, street_graph, zones, params) -> Array[Dictionary]` and `LotTiler.tile(block: Dictionary, params: Dictionary, overrides: Array) -> Array[Dictionary]` (schema §6.5), `LotTiler.check_coverage(block, lots) -> Dictionary` |
| Zone layouts | CP2.5 | `ZoneCarver.carve(blocks, zones) -> Array[Dictionary]`, `ZoneLayouts.layout(zone: Dictionary, street_graph: Dictionary) -> Dictionary {lots, paths, pads, parking, issues}` |
| Session and HUD | CP1.5, CP2.1 | ServiceLocator `&"community_planner"` (the session) and `&"community_planner_hud"` (the HUD host). Session: `get_planner_snapshot() -> Dictionary`, `request_planner_action(action: StringName, payload: Dictionary) -> bool`, `signal planner_state_changed`. HUD host: `bind_session(session: Object) -> bool`, `unbind_session()` |
| Edit modules | CP2.1 then Wave 3 | `PlanEditModule` interface (§11). The session loads `EDIT_MODULE_PATHS`, skipping missing files, so Wave 3 needs no session edits |
| Preview pipeline | CP2.2 | `PreviewPipeline`: `submit(snapshot: Dictionary) -> int` (revision), `evaluate_now(snapshot) -> Dictionary`, `get_latest() -> Dictionary`, `signal result_ready(revision: int, result: Dictionary)`. Result keys: `street_graph`, `blocks`, `lots`, `zones`, `paths`, `counts`, `quote`, `issues`, `revision`. `PlanEvaluator.evaluate(snapshot, previous: Dictionary = {}) -> Dictionary` is the pure core. The session loads the pipeline by path and tests inject a fake |
| Road batch | CP2.3 | ServiceLocator `&"road_batch"`, registered by `RoadRoot`, so the planner never imports `systems/roads`. Methods: `profile_table() -> Dictionary` (`{id: {label, kind, half_width, cost_cents_per_100m}}`), `sample_draft_2d(a: Vector2, b: Vector2, is_curve: bool, bulge: float) -> PackedVector2Array`, `plan(edges: Array[Dictionary]) -> Dictionary {ok, reason, failed_key, charge_cents, per_edge_cents}` (dry run on a scratch copy, consumes no ids), `apply(edges) -> Dictionary {ok, reason, before_state, after_state, key_to_segment_ids, key_to_node_ids}`, `revert(before_state) -> bool`, `reapply(after_state) -> bool`. Plus profile `&"alley"` |
| Parcel queries | CP2.4 | The `&"parcels"` service gains the batch methods in the next row. The planner reaches it only through ServiceLocator |
| Parcel batch | CP2.4 | Additive `ZoneParcel` fields (§12). `ParcelManager.register_batch(parcels: Array[ZoneParcel]) -> bool`, `remove_batch(ids: Array[StringName]) -> Array[ZoneParcel]`, both atomic, plus `community_parcels(community_id) -> Array[ZoneParcel]` |
| Registry | CP2.1 | ServiceLocator `&"communities"`, save provider `&"communities"`. `get_communities()`, `get_community(id)`, `community_at(xz)`, `add/remove/replace` used only by commit commands |

The serial gate approves new keys, the lane-root entry and the lane-table row through
`docs/CONTRACT-REQUESTS.md` (CP0.1 drafts them).

## 11. HUD snapshot and intents

**Snapshot keys:** `active`, `step`, `steps` (id, label, enabled, done), `tool_mode`, `selection`
(kind, key, label, rows), `params`, `param_specs` (ToolOption-shaped dictionaries), `patterns`
(id, label, preview polyline for a thumbnail), `counts` (lots, homes, gaps, alley_m, street_m,
path_m, area_m2), `quote` (items, total_cents, revision), `issues`, `hint`, `can_undo`, `can_redo`,
`can_commit`, `dirty`, `is_revision`, `seed`, `name`, `presets` (id, label, description, thumbnail
polylines), and `commit_confirm` (shown before Commit: quote items, balance after, advisories to
acknowledge, `quote_revision`).

**Intents:** `select_step`, `set_param`, `select_pattern`, `vary_seed`, `undo`, `redo`, `commit`,
`discard`, `request_close`, `context_action` (with `{action, key}`: merge, split, pin, unpin,
reset, make_gap, remove_gap, toggle_alley, set_garage, delete), `fix_issue` (with `{code,
target_key}`), `reset_all`, `focus_item`, `set_name`, `apply_preset`, `confirm_commit` (with
`{quote_revision}`), `keep_draft`. District actions on `EventBus.action_requested`:
`tool:community_planner`, `edit_community` and `delete_community` (payload `{community_id}`).
Unknown actions or malformed payloads are a clean refusal
that returns `false`.

**`PlanEditModule`** (`systems/community/editing/PlanEditModule.gd`, written by CP2.1):

```gdscript
func get_module_id() -> StringName
func get_step() -> StringName
func activate(ctx: Object) -> void
func deactivate() -> void
func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool
func get_hover() -> Dictionary          # {key, kind, handle, cursor_hint, guides: Array}
func get_option_specs() -> Array[ToolOption]
func set_option(id: StringName, value: Variant) -> void
func cancel() -> void
```

`ctx` is the session. Modules read it with `get_plan_snapshot()` and `get_preview_result()`. They
change the plan only through `ctx.apply_edit(record: Dictionary, label: String) -> bool` (one
planner-history entry per completed gesture) and `ctx.preview_edit(record) -> void` (live drag
preview with no history).

## 12. Persistence

- `CommunityRegistry` saves committed plans as plain dictionaries: boundary edges, entries, params,
  seed, overrides, zones, and the key-to-id maps. Generated geometry is not saved. It regenerates
  from the plan and verifies against the stored parcel and road ids. Version 1. Missing keys load
  as defaults.
- An uncommitted plan is session state. Closing the planner with changes prompts **Keep draft /
  Discard**. A kept draft lives in the registry's `drafts` list and survives save and load.
- Additive `ZoneParcel` fields: `community_id: StringName`, `lot_key: StringName`,
  `frontage_dir: Vector2`, `access_dir: Vector2`, `garage: StringName` (`&""` = unspecified),
  `setbacks_m: Vector3`, `pinned: bool`. Old saves load them as defaults.

## 13. Release scenarios

1. **First neighbourhood.** In Community mode, open the planner. Draw a five-point area with one
   curved edge beside an existing street. Accept the suggested road entry. Pick Curving, press Vary
   twice, then go back to Grid. Drag one street node, then place two 20 m lots by hand on a
   frontage, and confirm the neighbours re-flow with no gaps. Commit. Undo and redo exactly once.
   Check the treasury, roads and parcels each time.
2. **Alleys and garages.** Turn on rear alleys for two blocks. Open a 6 m green gap. Merge two lots
   and split one. Commit. Every alley lot reports `garage = rear_alley`, and a grown or placed house
   on one faces its garage to the alley.
3. **Zones and paths.** Add a bike entry and a walk entry. Carve a park and a commercial zone. Get a
   greenway with spurs, park trails and a parking court. Gate 3 holds: no junction under 45 degrees.
   Save, reload, and get the identical plan, quote and parcels.
4. **Revise and neighbours.** Draw a second community snapped to the first one's edge, with no
   overlap and shared vertices. Reopen the first, move a street away from built lots and try to
   reshape a built lot (blocked with a reason). Commit the revision. Undo restores the first plan
   exactly. Deleting a community with buildings is refused.
