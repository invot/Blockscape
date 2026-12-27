# Controls

The key map is frozen in `skills/11-tools-and-input.md` §8. This page is the player-facing copy.
The in-game copy is **Settings > Controls**.

## Camera

| Input | Action |
|---|---|
| `W` `A` `S` `D` or the arrow keys | Pan across the ground. Pan speed scales with zoom. |
| Mouse at the screen edge | Pan. Turn this off in **Settings > Camera**. |
| `Q` / `E` | Turn left / right in 45° steps, smoothed |
| Middle mouse drag | Orbit around the centre of the view. Pitch stays between 25° and 80°. |
| Left mouse drag (no tool armed) | Grab the map and drag it the way the mouse moves. A click without a drag still selects. |
| Right mouse drag | Pan. The ground you grab stays under the pointer. The armed tool stays armed. |
| Mouse wheel | Zoom at the pointer. The camera height stays between 10 m and 350 m. |
| `F` | Frame the current selection |
| `Home` | Frame the working area: the open community plan, else all lots, else the whole district |

The camera stays inside the district plus 40 m and never goes below the terrain.

**Settings > Camera** sets edge pan on or off, pan speed (50 % to 200 %), zoom speed (50 % to 200 %)
and whether orbit is inverted. **Zoom** and **Orbit** in the Block Builder's left toolbar choose
between the pointer and the centre, for the builder and the district alike.

The Block Builder uses the same mouse buttons, wheel, `F` and `Home`.

## View and pictures

`F9`, or **View** in the view panel top left, shows the district or the builder in another light:
Live view, Morning, Midday, Golden hour, Evening or Night. It is for looking only. The clock, the
money and the save stay as they are, and closing puts the light and the camera back. While it is
open nothing can be built.

| Input | Action |
|---|---|
| `H` | Hide the interface. `H`, `Esc` or a left click brings it back |
| `F` / `Home` | Frame the selection / everything |
| `1` to `5` | Go to a saved view |
| `Ctrl+1` to `Ctrl+5` | Save the view there. Right click on its button removes it |
| Left click on the world | Choose what stays sharp when the focus slider is above 0 |
| `F12` | Take a picture |
| `Esc` or `F9` | Close and go back to the live view |

The camera moves as usual. Pictures are new files in `user://screenshots`, on Windows
`%APPDATA%/Godot/app_userdata/Blockscape/screenshots`; none is ever replaced.

## Modes

| Input | Action |
|---|---|
| `1` | Terrain mode: ground, open-land roads, plants and fences |
| `2` | Build mode: buildings, driveways and sidewalks |
| `3` | Community mode: plan a community, then draw its streets and lots |
| `4` | Settings |
| `Tab` | Cycle through Terrain, Build, Community, Settings |
| `B` | Build mode |

Data is no longer a mode: overlays open from the dropdown in the view panel, top left.

## The screen

| Where | What |
|---|---|
| Top left | The view: where you are (`District › <community>`), the overlay dropdown and its legend, and the camera buttons |
| Top left, below the view | In a new sandbox, the **Start here** checklist. In a scenario, the goals panel with **Brief** and **Scenarios** |
| Top centre | Tools that work in every mode: Select, Sample, Bulldoze, Undo, Redo and grid snap |
| Top right | Money and time: the balance, the monthly net, **Pending** while a plan is quoted, the date and clock, and pause / play / fast. Click the balance for the monthly report |
| Bottom left | The map and the four mode buttons. Click the active mode again to close the catalog |
| Bottom middle | The catalog. Choices narrow from left to right: category, then sub-category, then the things to place. A column only appears when it offers a real choice |
| Bottom right | Status for the whole map: Happy, Safety, School, Green and Water. Each shows its number; click one to open the overlay that explains it |
| Right edge | Notices, newest at the bottom, and the notice history button below them |

A greyed-out category says why and offers the step that unlocks it. In a new sandbox only
**Community > Plan** is live; Build waits for a community and then for a lot.

## Getting started

A new sandbox shows a **Start here** checklist in the top left. It has four steps:

1. Plan a community
2. Draw lots
3. Choose a lot design
4. Press play

Each step ticks from the district itself, not from a click on the list. **Show me** switches to the
right mode, opens the right catalog page and arms the right tool for that step. **×** hides the list
for this session; **Hide for good** keeps it hidden on new sandboxes. **Settings > Accessibility >
Show tips again** brings it back. When every step is done the list says "You're set. Explore the
other tools any time." and fades away.

## Scenario brief and goals

Starting a scenario opens its brief: the scenario name, the story, the goals, the rules it enforces
and a **Start** button. Play waits until you press Start. After Start, the goals panel stays in the
top left: each goal shows its progress numbers and a bar, closest to done first, and the summary
reads "N / M goals complete". **Brief** reopens the brief card; **Scenarios** opens the scenario
list. A sandbox shows no brief.

## Minimap

The map in the bottom left shows the district: communities, lots in their zone colours, roads,
buildings and the camera footprint. Click or drag on it to move the view. Hover over the map to
open the larger map popover; it closes when the pointer leaves.

## Zone tints and colour palette

Lots are tinted by zone: residential, commercial, civic and park. **Settings > Accessibility >
Colour palette** offers Standard, Red-green, green weak, Red-green, red weak and Blue-yellow. The
palette changes the zone tints in the world, the minimap colours and the overlay colours and
legends, so the map stays readable for colour-blind players.

## Notices and history

Notices appear at the right edge, newest at the bottom. An info notice lasts 5 seconds, a warning
lasts 8 seconds, and an error stays until you dismiss it. Hover a notice to pause its timer.

| Control | Action |
|---|---|
| `×` | Dismiss the notice |
| **Undo** | Undo the action that posted the notice, when it can be undone |
| **Show me** | Frame the place on the map |
| History button (stack icon) | Open or close the notice history |

The history keeps the last 30 notices of the session, newest first, with the local time and the
severity icon. **Show me** works from the history; **Undo** does not, because the undo stack has
moved on.

## Saving and quitting

| Action | What it does |
|---|---|
| `Esc` with nothing armed or selected | Opens the game menu. `Esc` or **Resume** closes it |
| **Save** | Writes the current named slot, or the first free slot (`save-1`, `save-2`, …) for a new district |
| **Save as new** | Always writes the next free slot |
| **Load…** | Lists every save, newest first. Each row has **Load** and **Delete**; Delete asks first in the row |
| **Settings** | Closes the menu and opens Settings |
| **Quit to menu** / **Quit to desktop** | Leaves the district; asks first if there is unsaved work |

The game menu pauses the clock while it is open and resumes the previous speed when it closes.

- **Autosave** runs every 5 minutes by default while you play with unsaved changes. Change it in
  **Settings > Game > Autosave** (Off, 2, 5 or 10 minutes). An autosave posts "Autosaved" and keeps
  your work marked unsaved. The autosave is its own slot and **Save** never overwrites it.
- **Unsaved work:** Quit to menu, Quit to desktop, Load… and closing the window ask "Unsaved
  changes — You have unsaved changes. Save before you continue?" with **Save**, **Don't save** and
  **Cancel**. Cancel keeps you in the district.
- **Title screen:** **Continue** loads the newest save. **Load…** lists every save.
- Undo history is not saved, and loading clears it.

## Settings

Settings has eight pages: **Game** (Save and quit, Autosave), **Graphics**, **Sound**, **Music**,
**Difficulty**, **Controls**, **Camera** (Edge pan, Pan speed, Zoom speed, Invert orbit) and
**Accessibility** (Colour palette, Show tips, Show tips again). **Controls** is a read-only key
list grouped Camera, Modes, Editing, Planner and Studio.

## Editing

| Input | Action |
|---|---|
| Left mouse button | Use the active tool |
| Right mouse button | Cancel the live stroke; with no stroke, put the tool away. A right-drag pans the camera and keeps the tool |
| `Esc` | One step per press: end the drag in progress, cancel the open draft, put the tool away, close the grid-increment popover, clear the selection, open the game menu. It closes an open dialog first; it does not close the catalog |
| `Ctrl+Z` | Undo. Hold to repeat. It waits while a drag is in progress. |
| `Ctrl+Shift+Z` or `Ctrl+Y` | Redo. Hold to repeat. |
| `Del` | Demolish the selection at once. The notice offers **Undo**. |
| `G` | Toggle grid snap |
| `R` | Rotate the building ghost +45°. Building placement only. |
| `,` / `.` | Rotate the building ghost −15° / +15°. Building placement only. |
| `Space` | Pause or resume the game clock |
| `F9` | Open or close the View panel: light, framing, saved views and pictures |
| `F12` | Take a picture without the interface, at any time. A new PNG in `user://screenshots` |

If the window loses focus or a dialog opens during a drag, the drag is undone and nothing is built
or charged. Roads and outlines drawn click by click keep their points.

Delete removes the selected building, road, lot or prop in one press and posts a notice with
**Undo**. The inspector card closes for a removed building.

## Block Builder

**Build > Build your own > New building** (or **Templates**) opens the builder. So does **Edit
Shell in Builder** on a selected lot or building, and the title screen's **Build**. You shape
parts and put the windows and doors on yourself; nothing builds itself. A building made in the detailed Studio is not
changed here: **Fine-tune** opens it, and **Save** keeps a block copy.

Opened from a lot or a standing building, you build right there in the district, with the street
and neighbours around you. The price on the top bar is what building will charge, and the line
above the tools says whether it fits the lot.

| Input | Action |
|---|---|
| Window tool: left click / drag on a wall | Place a window / draw one to size. Down to the floor it is a door. |
| Click a window or door | Select it: yellow dots resize, drag moves, the green dot repeats it into an array that never overlaps |
| Window tool on a tower | Click a face; click again for the next width; `Shift` click fills the storey |
| Eraser: left click | Remove what is under the pointer, smallest thing first |
| Roof dot: drag up / sideways / click | Raise the roof / lean the ridge / next roof shape |
| Lift dot | Raise the building on posts with steps |
| Left click on a part | Select it. Older buildings with automatic windows: click its wall or roof again to change it. |
| Left drag on a dot | Resize the part, or raise it by storeys. Hold `Shift` to snap to 0.25 m instead of 0.5 m. |
| Left drag on a part | Move it |
| Left click or drag with a shape tool | Drop a part on the ground or on a roof |
| Garden: left click / right click | Plant / remove |
| Right click on the selected part's window | Step that window back |
| Middle drag | Orbit |
| Right drag, `W` `A` `S` `D` or arrows | Pan |
| Mouse wheel / `Q` `E` | Zoom at the pointer / turn |
| `F` / `Home` | Frame the selected part / the whole building |
| `V` `B` `L` `U` `O` `G` `N` `E` | Select, House, L-shape, U-shape, Tower, Garden, Window, Eraser |
| `Ctrl+E` | Export a 3D-printable STL to `user://exports` |
| `1` to `9`, `0` | Paint the selected part |
| `R` | Next roof shape; in Garden, turn the item |
| `X` | Shuffle the automatic details |
| `T` | Template shelf |
| `Del` or `Backspace` | Remove the selected part |
| `Ctrl+D` | Copy the selected part |
| `Ctrl+Z` / `Ctrl+Shift+Z` or `Ctrl+Y` | Undo / redo. One drag is one step. Hold to repeat. |
| `Ctrl+S` | Save to My designs |
| `Enter` | **Build here** (on a lot), **Build it** (place a new design) or **Apply changes** (reshape a standing one) |
| `Esc` | One step per press: close the shelf, end the drag, put the shape tool away, clear the selection, close the builder |

**Unfinished work is kept.** Closing the builder, quitting or restarting never applies or loses it.
Open the same building or lot again to go on; **Discard draft** throws it away. Nothing is charged
until **Apply** or **Build**. If the building or lot changed or is gone, the work waits under
**Templates > Unfinished** as a design of its own. Work from a district you never saved, or whose
save was replaced or deleted, moves to the title screen's **Build**, which shows how many designs
are waiting.

**Fine-tune** opens the same design in the Building Studio for rooms, fixtures and exact walls.
A design changed there is no longer made of blocks.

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

Pick a thumbnail (road type and width). The view turns into a map and the **Road plan** panel
opens. Click where the road starts (a marker shows the spot), click again for each bend, `Enter`
finishes. The ends snap to existing roads: onto a junction, or onto any point of a road, which
makes a T junction. All of it is a draft: **Apply plan** builds and charges it as one step,
**Discard plan** drops it.

| Input | Action |
|---|---|
| **Move**, then drag a white dot | Move a road's end or a junction; its roads follow. Clicking the dot, moving and clicking again does the same |
| `Esc` or right click while moving | Drop it, nothing changes |
| **Angle** in the panel | Turn in steps of 45° or 90°, or Free. `Shift` frees it while held |
| `Ctrl+Z` / `Ctrl+Shift+Z` | One step back / forward in the plan; after Apply, the whole plan at once |

Moved dots stay part of the draft until **Apply plan**.

## Bulldoze

Choose what it takes in the bar above the catalog: **Everything**, Plants, Props, Fences, Paths,
Roads, Buildings, Zoned lots or Communities. What goes is marked in red before you click, with its
refund. **Marquee** takes all of that kind in a rectangle. A whole community, or a zoned area made
with **Community > Zones > Paint zones**, needs a second click and sits under **Communities**. A zoned
area that still holds lots stays. A street stays while a building would lose its only access; the bar says so.

## Communities

Lots and buildings may only go inside a community. Start one in **Community > Plan > New**
(Polygon, Rectangle or Circle) or from a **Preset**; committed ones are listed under
**Community > Communities** with Edit and Delete. Lots are drawn and erased in **Community > Lots**.
Zoned areas (the Zone community tool) are dragged in **Community > Zones > Paint zones**.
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
| Polygon | Click corners. Three make a shape; keep clicking to add more. Click the first corner (or press `Enter`) to finish |
| Rectangle | Drag corner to corner. Hold `Ctrl` for a square |
| Circle | Drag from the centre out to the radius |

All three snap like the polygon (grid, roads and neighbouring community edges) and are one undo
step.

Once the outline is finished, on Area and on Review, it carries handles that stay the same size at
every zoom:

| Handle | Gesture |
|---|---|
| Round corner | Drag to reshape. Click it, then `Del` removes it |
| Diamond on an edge | Drag to curve the edge |
| Anywhere else on an edge | Click to add a corner, or drag it straight into place |
| Arrows in the middle | Drag to move the whole shape |
| Square off the corner | Drag to resize the whole shape |

Planner keys apply only while the planner tool is active. They never shadow the camera keys
(`W A S D Q E F`, middle and right drag, wheel) or the global map above.

| Input | Action |
|---|---|
| Left click | Place a point, an entry or a lot. Select the item under the cursor |
| Left drag on a handle | Move a vertex, node, lot line or entry. Bulge or slide an edge's arc handle |
| Click a street node, move, click (Streets step) | Move it without holding the button. `Esc` or right click drops it. It uses the Angle chosen in Roads |
| Left drag on empty plan ground (Streets step) | Draw a new street from the nearest node or street |
| Double-click, `Enter`, or click the first corner | Finish the boundary |
| `Backspace`, `Esc`, `Ctrl+Z` or right click | Remove the last corner while drawing |
| `Del` | Delete the selected planner item, an access point for example; its card has a **Delete** button too (planner-local. The global demolish does not fire) |
| `Shift` held | Suspend snapping |
| `Ctrl` held | Constrain to 0, 45 or 90 degrees relative to the previous edge or the street |
| `[` / `]` | Lot brush narrower / wider by one snap step |
| `Ctrl+Z` / `Ctrl+Shift+Z` | Planner undo / redo while the planner is open |
| `Enter` | Go to Review. In Review, Commit with confirmation |
| `Esc` | Cancel the gesture (including a rectangle or circle drag), then leave the step, then offer to discard; the next `Esc` closes the planner and keeps a draft |
| Right click | Cancel the gesture. On an item, open its context menu (merge, split, pin, gap, reset) |

**Review** opens a card at the right edge: the total, the balance after, anything that blocks the
commit, and the notes grouped by kind ("Lots below the minimum size ×3"). **Show me** frames a
group's places on the map. Notes are information only: **Commit** is live once nothing blocks the
plan, and asks for one confirmation.

First-run tips name the first three moves: draw an area, accept an entry, pick a pattern. They
never block the map. **Skip tips** asks first ("Hide all tips? You can turn them back on in
Settings > Accessibility.") and hides every tip only after you pick **Hide**. **Settings >
Accessibility > Show tips again** brings them back.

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
