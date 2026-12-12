# Controls

The key map is frozen in `skills/11-tools-and-input.md` §8. This page is the player-facing copy.

## Camera

| Input | Action |
|---|---|
| `W` `A` `S` `D` or the arrow keys | Pan across the ground. Pan speed scales with zoom. |
| Mouse at the screen edge | Pan. You can switch this off in settings later. |
| `Q` / `E` | Turn left / right in 45° steps, smoothed |
| Middle mouse drag | Orbit. Pitch stays between 25° and 80°. |
| Left mouse drag (no tool armed) | Grab the map and drag it the way the mouse moves. A click without a drag still selects. |
| Right mouse drag | Pan, as an alternative to `WASD` |
| Mouse wheel | Zoom. The camera height stays between 10 m and 350 m. |
| `F` | Frame the current selection |

The camera stays inside the district plus 40 m and never goes below the terrain.

## Modes

| Input | Action |
|---|---|
| `1` | Build mode: buildings, driveways and sidewalks |
| `2` | Community mode: plan a community, then draw its streets and lots |
| `3` | Terrain mode: ground, open-land roads, plants and fences |
| `4` | Settings |
| `Tab` | Cycle through Build, Community, Terrain, Settings |
| `B` | Build mode |

Data is no longer a mode: overlays open from the dropdown in the view panel, top left.

## The screen

| Where | What |
|---|---|
| Top left | The view: where you are (`District › <community>`), the overlay dropdown and its legend, and the camera buttons |
| Top centre | Tools that work in every mode: Select, Sample, Bulldoze, Undo, Redo and grid snap |
| Top right | Money and time: the balance, the monthly net, **Pending** while a plan is quoted, the date and clock, and pause / play / fast. Click the balance for the monthly report |
| Bottom left | The map and the four mode buttons. Click the active mode again to close the catalog |
| Bottom middle | The catalog. Choices narrow from left to right: category, then sub-category, then the things to place. A column only appears when it offers a real choice |
| Bottom right | Status for the whole map: Happy, Safety, School, Green and Water |

A greyed-out category says why and offers the step that unlocks it. In a new sandbox only
**Community > Plan** is live; Build waits for a community and then for a lot.

## Editing

| Input | Action |
|---|---|
| Left mouse button | Use the active tool |
| Right mouse button | Cancel the stroke, then put the tool away |
| `Esc` | Cancel the stroke, then put the tool away. It also closes an open modal or the grid-increment popover; it does not close the flyout. |
| `Ctrl+Z` | Undo |
| `Ctrl+Shift+Z` or `Ctrl+Y` | Redo |
| `Del` | Demolish the selection. Press it again within 2.5 s to confirm. |
| `G` | Toggle grid snap |
| `R` | Rotate the building ghost +45°. Building placement only. |
| `,` / `.` | Rotate the building ghost −15° / +15°. Building placement only. |
| `Space` | Pause or resume the game clock |
| `F12` | Save a screenshot to `user://shots/` (developer builds only) |

## Building Studio

The district stops taking input while the Studio is open, so none of the keys above reach it
until you close the Studio.

| Input | Action |
|---|---|
| Left mouse drag | Draw with the active tool: a block rectangle, or a wall, half wall or fence run |
| Left mouse drag on a block's edge or corner | Resize the block, even when it is not selected |
| Left mouse drag in a block's middle | Move the block |
| Select tool, left mouse drag on a run | Move the run. Drag one of its ends to reshape it. |
| Drawing a run | The run locks to the nearest of 0°, 45° or 90° when it is close, and its end stays on the snap grid |
| Middle mouse drag | Orbit |
| Right mouse drag | Pan |
| Mouse wheel | Zoom |
| `F` | Frame the building, or the lot when it is empty |
| `T` | Top view |
| `O` | 3/4 view |
| `Del` or `Backspace` | Delete the selected block or run |
| `Ctrl+Z` | Undo. A whole slider drag undoes as one step. |
| `Ctrl+Shift+Z` or `Ctrl+Y` | Redo |
| `Esc` | Cancel the drag in progress. With no drag, close the Studio (it asks first if there are unsaved changes). |

The top bar repeats `F`, `T` and `O` as buttons. The selected block shows its resize handles,
and a selected run shows its two ends.

## Roads (Terrain > Roads)

Pick a thumbnail (road type and width), then press on the map, drag, and release to lay the
segment. A click, move, click also works. The ends snap to existing roads: onto a junction
node, or onto any point of a road you release over, which makes a T junction.

## Communities

Lots and buildings may only go inside a community. Start one in **Community > Plan > New**
(Polygon, Rectangle or Circle) or from a **Preset**; committed ones are listed under
**Community > Communities** with Edit and Delete. Lots are drawn and erased in **Community > Lots**.
Roads and paths can go anywhere. A community that still holds lots cannot be removed.

| Input | Action |
|---|---|
| `P` | Open the Community Planner on the area you want to plan. Community mode only. While the Road tool is active, `P` cycles the road profile instead. |

## Community Planner

Open the planner from **Community > Plan** (pick an outline shape or a preset), or press `P` in
Community mode. While it is open the catalog becomes the planner: a **steps** column (Area, Access,
Streets, Lots, Gaps & Alleys, Zones, Review), a **tools** column when the step has more than one
tool, then the step's options. **Area** is always open, **Access** opens when you close the
outline, and every later step and **Review** open once you accept at least one entry point; a
locked step says which of the two it is waiting for. The running quote shows as **Pending** in the
money panel.

Outline tools (Area step):

| Tool | Gesture |
|---|---|
| Polygon | Click points; double-click or click the first point to close |
| Rectangle | Drag corner to corner. Hold `Ctrl` for a square |
| Circle | Drag from the centre out to the radius |

All three snap like the polygon (grid, roads and neighbouring community edges) and are one undo
step.

Planner keys apply only while the planner tool is active. They never shadow the camera keys
(`W A S D Q E F`, middle and right drag, wheel) or the global map above.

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
| `Esc` | Cancel the gesture (including a rectangle or circle drag), then leave the step, then offer to discard; the next `Esc` closes the planner and keeps a draft |
| Right click | Cancel the gesture. On an item, open its context menu (merge, split, pin, gap, reset) |

**Review** opens a card at the right edge: the total, the balance after, anything that blocks the
commit, and the notes grouped by kind ("Lots below the minimum size ×3"). **Show me** frames a group's
places on the map. Tick each group to acknowledge it; **Commit** is live once nothing blocks and
every group is ticked.

First-run tips name the first three moves: draw an area, accept an entry, pick a pattern. They
never block the map, and **Skip tips** hides them for the session.

## Building Studio grid and paint

- Solid lines are whole metres; dashed lines are half metres. The half-metre lines, and
  snapping to them, appear only when you zoom in close.
- With a finish selected, a click paints the one wall face under the pointer. Hold `Shift`
  while clicking to paint every touching wall on that floor.

## Notes

- `R`, `,` and `.` rotate the building ghost only while the building tool is active. Other tools,
  including the planner, ignore them; the planner constrains angles with `Ctrl` instead.
- `Esc` never puts the planner tool away: it walks the cascade above, and the last rung closes the
  planner (a modified plan stays a draft).
- `P` opens the Community Planner in Community mode. While the Road tool is active there or in
  Terrain mode, `P` cycles the road profile instead.
- `Ctrl+Z` does nothing while a drag is live. Undoing mid-stroke would corrupt the command's
  before/after snapshot.
- `Esc` during a drag leaves nothing half-built and charges nothing.
- The tool options bar shows the active tool's options and cost preview. It docks above the
  catalog when the catalog is open, and above the bottom panel when it is closed.
- A road, parcel or building can be inspected with a left click when no tool is active. A walking
  citizen cannot be clicked yet.
