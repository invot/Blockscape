# Community Planner — player guide

One session: draw an area, pick a pattern, tweak anything, then commit once. Generation is
deterministic maths on your machine — no AI, no network, and the seed is always visible.

## Before you start

- Open **Community mode** (`2`), then **Plan**: pick **New > Polygon, Rectangle or Circle**, or a
  **Preset**. `P` also opens the planner. In a new sandbox Plan is the only live category; the
  others say what they are waiting for.
- While you plan, the catalog at the bottom becomes the planner: a **steps** column (**Area,
  Access, Streets, Lots, Gaps & Alleys, Zones, Review**), a **tools** column when a step has more
  than one tool, then the step's options. **Review** is the commit surface. A community starts with its outline and then its entries: **Access** opens
  when you close the outline, and every later step and **Review** open once you accept at least one
  entry point.
- First-run tips name the first three moves: draw an area, accept an entry, pick a pattern.
  **Skip tips** hides them for the session; they never block the map.
- **Nothing costs money until Commit.** The money panel, top right, shows the running total as
  **Pending**; Review shows it again with the balance after. `Esc` cancels the gesture, then leaves the step, then offers to
  discard. `Ctrl+Z` and `Ctrl+Shift+Z` undo and redo inside the planner only.

## Walkthrough 1 — First neighbourhood

1. In Community mode open **Plan > New > Polygon**. On **Area**, click five points with one curved
   edge beside an existing street, then click the first point to close the shape. (**Rectangle**
   is a drag corner to corner, `Ctrl` for a square; **Circle** is a drag from the centre out.) The planner snaps to the grid,
   roads and neighbouring community edges.
2. On **Access**, accept the suggested road entry (one click), or click the perimeter to add a
   Road / Bike / Walk entry.
3. On **Streets**, pick **Curving**. Press **Vary** twice to reseed, then go back to **Grid**.
4. On **Lots**, drag one street node, then place two 20 m lots by hand on a frontage. The
   neighbours re-flow around them with no gaps; a pin glyph marks the two you placed.
5. Press `Enter` for **Review**. The review card at the right edge shows the total, the balance
   after, anything that blocks, and the notes grouped by kind ("Lots below the minimum size ×3").
   **Show me** frames a group on the map; tick each group, then **Commit** and confirm. One charge, one undo entry.
6. Press `Ctrl+Z`: the treasury, roads and parcels all return exactly. `Ctrl+Shift+Z` re-applies it
   once. That is the whole loop — one gesture, one undo entry, no double charge.

## Walkthrough 2 — Alleys and garages

1. Open a plan with two blocks. On **Gaps & Alleys**, turn on **All blocks alleys**, then turn it
   off for one block so only the other gets one.
2. On **Lots**, open a 6 m **green** gap in the alley block, merge two lots, and split one.
3. Commit. In the district, every alley lot reports `garage = rear_alley`; a placed or grown house
   on one faces its garage to the alley. Split and merged lots keep their zone and setbacks.
4. Reopen the community (Community > Communities > **Edit**). All pins and the alley settings are
   still there; only new work would be charged.

## Walkthrough 3 — Zones and paths

1. On **Access**, add one **Bike** and one **Walk** entry. Two or more bike/walk entries let the
   planner build a greenway with spurs to the nearest streets.
2. On **Zones**, pick **Park** and draw a park; pick **Commercial** and draw a commercial zone.
   Set each zone's parameters — a park earns trails, a commercial zone a parking court.
3. On **Streets**, confirm no junction is under 45 degrees (the gate blocks it, and the issue chip
   says which street to adjust).
4. **Save** the game, then **Load**. The plan, quote and parcels come back identical — the seed and
   the pins are saved, generated geometry is regenerated and checked against the stored ids.

## Walkthrough 4 — Revise and neighbours

1. Draw a second community snapped to the first one's edge. Shared vertices coincide exactly and
   the two never overlap.
2. Reopen the first community with **Edit**. Drag a street away from the built lots, then try to
   reshape a lot that already holds a building: the planner refuses and names the building. Move or
   demolish it first — its lot's zone parameters can still change.
3. Commit the revision. Only new streets and lots are charged; removing infrastructure refunds
   nothing.
4. **Undo**: the first plan returns exactly as it was, including the roads it owned. Deleting a
   community whose lots hold buildings is refused with the same reason.

## Key places

- `CONTROLS.md` — every key, including the planner-local table.
- `docs/community-planner/DESIGN.md` §3 — the flow and the same key table.
- `docs/community-planner/DESIGN.md` §13 — the acceptance form of these four scenarios.
