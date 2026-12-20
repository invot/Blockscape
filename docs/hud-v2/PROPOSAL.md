# HUD v2: proposal after the Community Planner waves

Status: **built**, 2026-12-12 (HUD v2 Waves 0-4; open follow-ups in `agent-runs/hud-v2/wave-4/HV4.1.report.md`). Drafted 2026-12-11.

The aim: the game should feel like **Cities: Skylines** for scale and planning, and like **The Sims 4**
(with some Sims 2 touches) for catalog browsing and readable status. The current HUD works, but it
grew one drawer tab at a time. This proposal gives every tool one home, and gives each screen region
one job.

Sources: the Community Planner waves 0-6 (README, DESIGN, PLAYER-GUIDE, the wave screenshots in
`agent-runs/community-planner/wave-*/`), the current `ui/` code, the four Sims 4 screenshots, and
the *Sims 2 UI Design Study* PDF.

---

## 1. Screen map

Each region has one job:

```
┌───────────────────────────────┐   ┌──────────────────────────┐   ┌─────────────────────────────┐
│ VIEW (top left)               │   │ TOOL STRIP (top centre)  │   │ MONEY + TIME (top right)    │
│ District › Community › Lot    │   │ Select Sample Move       │   │ § 300,000   +2,150/mo       │
│ [Overlay ▾] legend chip       │   │ Bulldoze │ Undo Redo     │   │ Pending: § 70,558 (plan)    │
│ Camera: top · 3/4 · rotate    │   │ Grid 1 m                 │   │ Jan 1, Year 1 08:00 ‖ ▶ ▶▶  │
└───────────────────────────────┘   └──────────────────────────┘   └─────────────────────────────┘

                                     ( world )                           NOTIFICATIONS stack here,
                                                                         on the right, above STATUS
                                                                         (Sims 2 message cards)

┌────────┬────┬──────────────┬────┬─────────────────────────────────────────────┬──────────────────┐
│MINIMAP │MODE│ CATEGORY     │SUB │ THUMBNAILS  (search · filter)               │ STATUS           │
│        │ ▣  │ (Sims 4 house│ ▤  │ [▢][▢][▢][▢][▢][▢][▢][▢][▢][▢][▢][▢] ›      │  ▮  ▮  ▮  ▮  ▮   │
│        │ ▣  │  diagram, or │ ▤  │ [▢][▢][▢][▢][▢][▢][▢][▢][▢][▢][▢][▢]        │  ▮  ▮  ▯  ▮  ▯   │
│        │ ▣  │  an icon     │ ▤  │  each: picture, name, price                 │  ▮  ▯  ▯  ▮  ▯   │
│        │ ▣  │  grid)       │    │                                             │  ☺  ⛨  ✎  ❦  💧  │
└────────┴────┴──────────────┴────┴─────────────────────────────────────────────┴──────────────────┘
   map    Build                     ← choices narrow from left to right →         whole-map status
          Community
          Terrain
          Settings
```

- **Bottom left, the map.** A bigger minimap (about 140 px), round-cornered like the Sims 2 "puck".
- **Right of the map, the four modes**, stacked vertically: **Build, Community, Terrain,
  Settings**.
- **Moving right, the choices narrow:** mode → category → sub-category → thumbnails of the actual
  things to place or tools to use. This is exactly the Sims 4 build panel: icon column, house
  diagram, sub-category column, item grid.
- **Far right of the bottom panel, status.** The five vertical pip columns with their icons beneath,
  as they are today: Happy, Safety, School, Green and Water. They are scoped to **the whole map**,
  not to one community, and show no trend arrows. They just get a dedicated home.
- **Top right, money and time.** Balance, monthly net, the pending cost of whatever you are about
  to do, then the date, clock and game speed (pause, play, fast). Budget, the monthly report and
  taxes open from the money figure.
- **Top left, the view.** Where you are, the data overlay, and camera controls.
- **Top centre, the universal tools.** These work in every mode: Select, Sample, Move, Bulldoze,
  Undo, Redo and Grid. This is the Sims 4 top toolbar.

**No redundant layers, no repeated labels** (decision 2026-12-11). A column appears only when it
offers a real choice:

- A category with one group of items has **no sub-category column**. Its thumbnails or cards move
  left into that space. Settings › Game goes straight to Save, Load and Quit, with no second "Game".
- A label never repeats at two levels. "Zones › Zones", "Settings › Graphics › Graphics" and
  catch-alls like "All" or "Brushes" are not allowed. The renderer enforces this rather than each
  tab: when a level has exactly one child, it collapses that level.
- The same goes for titles. A panel title never repeats the label of the column item that opened
  it.

The bottom panel is one height (124 px since 2026-12-20, set by the four mode rows; 108 px map, square corners). **Closed**, only its two
ends show: the map and modes at the left, the status at the right, with open world between them.
**Open**, the category, sub-category and item columns fill the space between. Clicking the active
mode again closes it.

---

## 2. Where every current item goes

**Data stops being a mode.** Overlays move to the View panel. Budget and the monthly report move to
the Money panel. **Landscape becomes Terrain.**

Keep `GameState.Mode` append-only. `DATA` stays in the enum so old saves still load, and it drops
out of `MODE_ORDER` only. This is a `core/` change, so it needs a contract request (§6).

### The rule the modes follow: map ⊃ community ⊃ lot

The game already has a containment rule: **lots only go inside a community, and buildings only go
on a lot.** The three working modes follow that nesting, so the mode tells the player what scale
they are working at:

| Mode | Scale | Works on |
|---|---|---|
| **Terrain** | the whole map | ground, water, open-land roads and paths, plants, fences |
| **Community** | one community | planning, streets, lots, zones, rules |
| **Build** | one lot | buildings, driveways, sidewalks, props |

Roads live in **Community and Terrain, never in Build** (decision 2026-12-11). Both entries arm
the same road tool; only the scope differs. **Driveways and sidewalks** are lot-scale, so they are
in Build.

### Community first (decision 2026-12-11)

**Nothing inside a community can be done until its first two steps are done.** Every community
starts the same way:

1. **Draw the outline** with one of three shape tools (below), and close the boundary.
2. **Pick the entry points** where it meets roads and paths.
3. Then either **generate the interior** (streets and lots) and adjust it, or **build it from
   scratch** by drawing streets and lots by hand.

The outline and entry points stay editable afterwards: you can move entries and reshape the
boundary at any time.

**Outline tools** (decision 2026-12-11). All three make the same thing: a boundary of points that
can be dragged, and edges that can be bent from their centre handle. After it's drawn, nobody can
tell which tool made it.

| Tool | Gesture | Result |
|---|---|---|
| **Polygon** | click points; double-click or click the first point to close | one point per click, straight edges |
| **Rectangle** | drag corner to corner (`Ctrl` for a square) | 4 points, straight edges |
| **Circle** | drag from the centre out to the radius | 4 points at 90° with each edge bent to a quarter arc: an exact circle |

The circle needs no new geometry. The boundary kernel (planner DESIGN §5.1–5.2) already stores
each edge as a true arc. A quarter arc leaves its ends at 45°, well inside the 90° limit and the
corner rules. So a circle is 4 ordinary points whose edges have `curve_t = 0.5` and
`bulge_h = r·(1 − cos 45°)`. Today only the polygon tool exists (`PolygonDrawController`).
Rectangle and circle are new gestures in the area-editing module (lane P · area editing), and
both feed the same snapping and clamping. The same three tools would suit custom zones
(`ZoneShapeModule`) too. Until steps 1 and 2 are done for at least one community:

- In **Community**, only **Plan** is enabled. Communities, Streets, Lots, Zones, Services and Rules
  are shown but disabled.
- **Build** is disabled as a whole, because it works on lots and lots need a community.
- **Terrain** stays fully enabled. Shaping the ground, open-land roads, water, plants and fences
  never need a community.

A disabled item never just greys out silently. Its tooltip says why, and the empty space where its
thumbnails would be shows one line with a button: "Draw a community boundary and an entry first."
→ **Plan a community**. Build's line is "Build works on lots, and lots go inside a community." with
the same button while no community exists, then "Make a lot first" → Community › Lots once one does.

With more than one community, the community-scale tools act on the one named in the View panel's
breadcrumb. Picking a community in the world or in Community › Communities sets it.

### Build (lot scale)

| Category | Sub-categories | Thumbnails / tools | Comes from |
|---|---|---|---|
| **Buildings** | Residential · Commercial · Civic · My designs | rendered building thumbnails with price; "New design…" opens the Studio | Build › Buildings, Studio tile |
| **Access** | Driveways · Sidewalks · Walkways | lot-scale paving pieces (new; the garage-to-alley rule from CP4.3 picks the default driveway side) | new |
| **Props** | Furniture · Lighting | bench, bin, streetlamp… | Terrain › Props |

### Community (community scale)

| Category | Sub-categories | Thumbnails / tools | Comes from |
|---|---|---|---|
| **Plan** | New · Presets · Drafts | New: Polygon, Rectangle and Circle outline tools; one thumbnail per starter preset; draft cards | Communities tab |
| **Communities** | — | one card per committed community: Revise, Delete, fly there | Communities tab |
| **Streets** | Streets · Alleys · Paths | one picture per type and width (cross-section thumbs already exist), inside a community | Terrain › Roads |
| **Lots** | Draw · Rules | Draw lot, Erase lot, Lot rules card (inside a community only) | Build › Tools |
| **Zones** | — | Residential, Commercial, Park, Civic paint tools | Zones tab |
| **Services** | — | Water, Power: the utility tool (it seems to have **no HUD entry point today**) | `UtilityTool` |
| **Rules** | Laws · HOA · Allowed pool | Local laws, HOA rules, Allowed building pool | District tab |

### Terrain (map scale)

| Category | Sub-categories | Thumbnails / tools |
|---|---|---|
| **Shape** | — | Raise, Lower, Smooth, Flatten, Level to point as thumbnails; brush size is a tool option |
| **Roads** | Roads · Avenues · Paths · Trails | the road tool on open land: links between communities and to the map edge |
| **Water** | *to be designed* | ponds, streams and lakes. Only the slot is reserved now (see below) |
| **Plants** | Trees · Shrubs | the tree prop moves here |
| **Fences** | — | picket, post and rail, stone wall, hedge; drawn as runs, like walls in the Studio. All fences come from here, including fences along a lot's edge |
| **Paint** *(later)* | — | ground textures |

**Water is a placeholder** (decision 2026-12-11). The category is reserved in Terrain so the menu
shape will not change later, but its tools need their own design pass first. Questions for that
pass: does water follow the terrain height or get carved by its own brush? Can a lot or road
border it, and how do bridges work? Does it affect the Green and Water status meters? Until then,
the Water category shows one line ("Water is coming in a later update"), or stays hidden.

### Settings

Categories are **Game** (save, load, quit), **Graphics**, **Sound**, **Music**, **Difficulty**
and **Controls** (a read-only key map). None of them has sub-categories, so the setting cards sit
directly right of the category column.

In the tables above, a category with one group (Communities, Shape, Zones, Services) also skips the
sub-category column: its items sit directly right of the category.

### Removed duplicates

- **Bulldoze** is a tile in both Build and Terrain. It becomes one tool in the top strip.
- **Select / Sample / Demolish / Point**, the floating left toolbar in Build, folds into the top
  strip.
- **Undo, Redo and grid snap** leave the top-right utility bar and join the top strip.
- **"Street network N segments"** and similar stat rows leave the drawers. They belong in the
  status or a tooltip, not between tools.
- **"Zone community"** becomes the planner's **Rectangle** outline tool. The drag-a-square gesture
  stays, but the result is an editable outline that continues to the entry-point step, like every
  other community.
- **The Sandbox / Scenario card** shows in the View panel only while a scenario is running.

---

## 3. The Community Planner inside this layout

Today the planner puts its parts in four places: the step rail floats on the left, the quote and
counts float at top centre, the review sheet is full-width at the bottom, and labels sit in the
world. In the new layout it reuses the column structure:

| Column | Planner content |
|---|---|
| Category | the six steps as a vertical list with check marks: Area, Access, Streets, Lots, Gaps & Alleys, Zones, then **Review** |
| Sub-category | the step's tools. Area: Polygon, Rectangle, Circle. Streets: Grid, Curving, Courts, Mixed, Draw. Lots: Brush, Line, Merge, Split, Freeform |
| Thumbnails | presets and patterns, drawn from the `preview polyline` the snapshot already carries, plus the four big sliders as cards |
| Money (top right) | **Pending: § 70,558** with **balance after**. This is the same quote, in the place the player already watches for money |
| Thumbnail column header | while planning: lots, homes, street m, alley m and area, from the `counts` the snapshot already has. The status block stays whole-map and is not taken over |

**Review** becomes a right-side card (issues and Commit), not a full-width sheet. Commit stays one
charge and one undo entry. Nothing in the planner's data contract changes: this is a re-layout of
`ui/community/*` against the existing `get_planner_snapshot()`.

---

## 4. Usability problems found in the wave screenshots

In priority order. Items 1-3 are worth fixing even if the rest of this proposal waits.

1. **The commit dialog cannot really be used.** `CP4.1.commit-confirm.png` shows 30 advisories,
   each with its own checkbox, an "Acknowledge all" checkbox, and internal ids
   (`'block_03c58f51/lot_12'`). Fix: group advisories by kind with a count ("7 lots below the
   minimum size"). Give each group one action (**Merge into neighbours**, **Keep**, **Show me**)
   and make each item clickable so the camera flies to it. Never show internal ids.
2. **Lots of 1 m², 5 m² or 34 m² should never reach the player as advisories.** The tiling kernel
   should merge slivers under a threshold into their neighbour automatically. Only borderline lots
   should be advisories. This is a kernel change (P · lots, CP1.4/CP3.3 area), not a HUD change.
3. **"Advisory: Pruned a branch under 45°" repeats many times.** This is generator housekeeping, not
   a decision for the player. Show it once as an info line, or not at all.
4. **World labels collide and clip.** `CP5.2.area.png` and `CP5.2.street.png` show "160.0 m · R
   404 m" printed over the lot grid, and the edge label cut off at the top. Labels need a backing
   pill, screen-space collision avoidance, and must stay inside the viewport.
5. **The lot preview reads as noise.** Translucent lot fills let the dark grass texture show through
   as blotches. Use flat zone-tinted fills, a crisp lot outline and one small frontage tick.
6. **Check `CP5.1.committed.png`.** The committed result is a starburst of overlapping cul-de-sac
   bulbs. It may be a deliberate stress fixture. If it came from a normal preset, the commit gates
   should have rejected overlapping street surfaces.
7. **The status meters are crowded** against the treasury and date in the bar. They keep their
   current form (vertical pip columns, icons beneath, whole-map, no trends). They only move to their
   own block at the right end of the bottom panel, once the money leaves for the top right.
8. **The minimap is too small to use.** At 68 px it shows an empty grid. It should double in size
   and show zone colours.
9. **Toasts stack at top centre** (three at once in `04-tower-city.png`), right where the top tool
   strip belongs. Move notifications to a right-side stack with dismiss and click-to-locate, like
   the Sims 2 message cards.
10. **The money display shows cents** (`§ 18,226,649.13`) in the bar. Show whole § in the HUD and
    keep cents for the report.

---

## 5. Gameplay ideas (Cities: Skylines × Sims)

- **Click a status meter to open its overlay.** Low Safety? Click it, and the Safety overlay comes
  on in the View panel. This one link makes the status column and the overlays a single system.
- **Price at the cursor.** Every placing tool shows its running cost next to the pointer, as in
  Cities: Skylines, and as "Pending" in the Money panel. Unaffordable thumbnails get a red tint, as
  in Sims 4.
- **Demand** for Residential, Commercial, Civic and Park, shown in Community › Zones beside the
  zone tools, not in the status block. It tells the player what to plan next. This is the Cities:
  Skylines RCI meter in Blockscape's own terms.
- **Community cards** like a Sims household panel. Select a community in the world to see its
  name, population, lots built of lots planned, and its own readings. This is the per-community
  view, since the status block is whole-map.
- **Message cards** for events ("Maple Court is short of water"), each with a community thumbnail.
  Clicking one flies the camera there. These are the Sims 2 notification cards on the right.
- **Hover cards on thumbnails:** price, footprint, upkeep, and what it improves.
- **Breadcrumb in the View panel** (District › Community › Lot): click a level to frame it. It also
  shows which community a new tool will act on.

---

## 6. How it would be built (repo rules)

- **Lanes.** Almost all of this is lane **H** (`ui/**`). Exceptions:
  - The mode list changes (`MODE_ORDER`, the Landscape → Terrain label), and the key map changes:
    `1`-`4` become Build, Community, Terrain and Settings, in that order, and `5` is freed. Today
    `1` is Community, so this changes muscle memory and the player docs. `GameState` is `core/` and the key map is frozen in
    `skills/11` §8, so both go to `docs/CONTRACT-REQUESTS.md`. The integrator handles them.
  - Sliver-lot merging and advisory grouping (§4 items 1-3) are lane P (lots and commit).
  - The rectangle and circle outline gestures (§2) are lane P (area editing).
  - Demand bars need a data source from the sim or metrics lane.
- **Data-driven drawer.** `flyout_content.gd` already describes tabs as data. The new tree is the
  same idea one level deeper: mode → category → sub-category → rows. The renderer must still never
  need editing to add a tool (`skills/07` §6).
- **Sequencing.** Wave 6 (CP6.1) is still uncommitted in the working tree. Land it first, then:
  1. Contract requests for modes, keys and the top strip's actions.
  2. Shell: regions, the column panel, and moving Data into View and Money.
  3. Re-home every tile per §2, and remove the duplicates.
  4. Planner re-layout (§3) and the commit dialog fix (§4.1), with lane P's sliver merge alongside.
  5. Status block moved right with click-to-overlay, the notification stack, and price at cursor.
- **Verify** with `scripts/check.sh`, `scripts/test.sh`, `scripts/test.sh hud` and windowed shots
  at 1280×720, 1920×1080 and 2560×1440, as `skills/07` §9 already requires.

---

## 7. Decisions and open questions

Decided 2026-12-11:

1. **The modes** are a vertical column directly right of the minimap, at the bottom left.
2. **Roads** are in Community (streets inside a community) and Terrain (open-land roads), never
   in Build. Driveways and sidewalks are in Build. Modes follow map ⊃ community ⊃ lot (§2).
3. **Status** is the five vertical pip columns with icons, as before. It sits at the right end of
   the bottom panel, is scoped to the whole map, and shows no trends.
4. **Look:** keep pearl glass and borrow the Sims 2 and Sims 4 *structure* only.
5. **No redundant layers or repeated labels** (§1).
6. **Terrain**, not Terraform, is the mode name. It holds fences and water too. Water is a
   reserved slot until it gets its own design pass (§2).

7. **Clock and game speed** sit at the top right, with the money.
8. **Mode order** is Build, Community, Terrain, Settings, so key `1` is Build.
9. **Fences** all come from Terrain, including fences along lot edges.
10. **Lots and Services** sit in Community. A community always starts with its outline and then
    its entry points; after that you generate the interior or build it by hand. Until those two
    steps are done, everything in Community except Plan, and all of Build, is disabled (§2).

Nothing is open right now. Water gets its own design pass later.

---

## 8. Build contract (seams for the HV prompt pack)

This section is the contract the HV prompts build against. Names here are frozen for the pack. A
prompt that needs a change records a contract request instead of changing them.

### 8.1 Modes and keys (HV0.1, core and lanes)

- `GameState.Mode` is unchanged: `{ COMMUNITY, BUILD, DATA, SETTINGS, LANDSCAPE }`. Internal mode
  names stay `&"community"`, `&"build"`, `&"data"`, `&"settings"`, `&"landscape"`. The player
  label for `landscape` is **Terrain**. Labels are a HUD concern.
- `GameState.MODE_ORDER = [BUILD, COMMUNITY, LANDSCAPE, SETTINGS]`. `DATA` is not in the order.
  `set_mode(DATA)`, including from a loaded save, lands on `COMMUNITY`.
- `GameState.is_authoring_mode(m)` is true for `BUILD`, `COMMUNITY` and `LANDSCAPE`.
- InputMap: `mode_build` = `1`, `mode_community` = `2`, `mode_landscape` = `3`,
  `mode_settings` = `4`. `mode_data` keeps its action and has no events. `Tab` cycles
  `MODE_ORDER`. `B` stays Build.
- `P` in Community mode opens the planner **unless the active tool is `&"road"`**; then `P` is the
  road tool's profile cycle.
- The lot tool (`ParcelRoot` lot tool, `L`) is a Community-mode tool. The old zoning
  `CommunityTool` (`tool_id &"community"`) is no longer offered by the HUD; its code stays.
- Planner steps: `area` is always enabled; `access` once the boundary is closed; every later step
  and `review` once the boundary is closed **and** at least one entry is accepted. Refusal text:
  "Pick at least one entry point first."
- `CommunityPlannerSession.get_preset_catalog() -> Array[Dictionary]`: `{id, label, description,
  preview: PackedVector2Array}` from `PresetLibrary`, in library order.

### 8.2 HUD regions (HV1.1)

- `HUDRoot` lays out: `ViewPanel` (top left), `ToolStrip` (top centre), `MoneyPanel` (top right),
  `ToastStack` (right edge, stacking upward from just above the bottom panel), and the bottom
  panel: `MiniMapModule` (140 px map only) · `ModeSwitcherModule` (vertical column) · catalog
  area · `VitalsModule` (meters only, right end).
- `MoneyPanel`: `set_pending(cents: int, label: String) -> void`, `clear_pending() -> void`,
  `get_pending_text() -> String`. It owns the treasury (whole §), monthly net, date, time, play/pause
  and speed. Clicking the treasury sends `launch:economy_report`.
- `ToolStrip`: Select, Sample, Bulldoze send `tool:select`, `tool:eyedropper`, `tool:demolish` on
  `EventBus.action_requested`; Undo, Redo, grid toggle and the grid-increment popover. It replaces
  `UtilityBar`.
- `ViewPanel`: breadcrumb (`District` › selected community name, when one is selected), the overlay
  dropdown (opens the existing `OverlayPicker` under it), the legend chip, and the camera buttons
  that used to sit on the minimap. The scenario card shows only while a scenario is running.
- `HUDRoot.get_catalog_rect() -> Rect2`: where the catalog area sits. `HUDRoot.get_money_panel()`,
  `get_tool_strip()`, `get_view_panel()` accessors.
- `HUDRoot.get_tool_bar_anchor() -> Rect2`: the rect the tool options bar docks above (the catalog
  area's top edge when the panel is open, the bottom panel's top edge when collapsed).

### 8.3 Catalog (HV1.2)

- `FlyoutDrawer` keeps its class name, signals (`config_requested`, `action_requested`,
  `setting_changed`) and `open_with(mode)`, `close()`, `is_open()`. New:
  `set_panel_rect(rect: Rect2) -> void` (HUDRoot calls it with `get_catalog_rect()`),
  `set_override(content: Control) -> void`, `clear_override() -> void`, `has_override() -> bool`.
  While an override is set, the catalog area shows only that control.
- Content is a tree: `FlyoutContent.tree_for(mode: StringName, context: Dictionary) -> Array` of
  categories `{id, label, icon, enabled, disabled_reason, cta, subs: Array, items: Array}`. A
  category has `subs` (each `{id, label, items}`) **or** `items`, never both.
- **Collapse rule, enforced by the renderer:** a level with exactly one child is not drawn; its
  children move up. No label may equal its parent's label. A category with no items and no
  placeholder is not drawn.
- **Gating:** `context.community_count <= 0` disables every Community category except Plan and the
  whole of Build, with the reasons and CTA from §2 (CTA action `catalog:goto:community/plan`).
  Terrain is never gated.
- Planner actions sent by catalog items: `planner:new:polygon`, `planner:new:rectangle`,
  `planner:new:circle`, `planner:preset:<id>`, `planner:open:<community_id>`.
- `CatalogColumn` (`ui/flyout/catalog_column.gd`) is the shared column widget the planner HUD reuses
  in Wave 2.

### 8.4 Outline tools (HV1.3)

- The area module publishes a step option `area_shape` with values `polygon`, `rectangle`,
  `circle` (default `polygon`). It rides the existing step-option path, so the session needs no new
  intent.
- `CommunityRoot` answers `planner:new:<shape>` (open the planner on a fresh draft with that shape
  armed), `planner:preset:<id>` (fresh draft, preset applied once the boundary closes) and
  `planner:open:<community_id>` (the existing revise entry).
- Rectangle: drag corner to corner, `Ctrl` for a square. Circle: drag centre to radius; four
  vertices at 0°, 90°, 180° and 270°, each edge `curve_t = 0.5`, `bulge_h = r·(1 − cos 45°)`
  outward. Both go through the same snapping and clamping as the polygon and produce one history
  entry.

### 8.5 Commit quality (HV1.4)

- Sliver lots: after tiling and every re-flow, a non-pinned lot under the zone's minimum area or
  width merges into its frontage neighbour. Manual or pinned lots are never merged; they stay
  advisories.
- Issues gain `group: StringName`, `group_label: String` and `focus: Vector2` (plan space). No
  issue `reason` contains an internal id (`block_…`, `lot_…`).
- Housekeeping notes such as "Pruned a branch under 45°" are emitted once per evaluation with a
  count, as severity `info`, not `advisory`.
- `commit_confirm.advisory_groups` is a new list of groups `{group, label, count, focus:
  Array[Vector2]}`, sorted by count. The old flat `advisories` key stays for compatibility.
  Notes never hold up Commit: the Review card has no ticks (UX2.3), and the session does not check
  acknowledgement.
