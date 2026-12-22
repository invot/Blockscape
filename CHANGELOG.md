# Changelog

One entry per wave. Waves 2 to 6 come from the wave reports in `agent-runs/`; waves 0 and 1 ran
before that folder existed, so they come from `docs/02-PROMPT-PACK.md` §4–5 and the git history.
The project follows waves 0 to 6, not semantic releases. The code in the tree is version 0.4 content
plus hardening.

## Block Builder — 2026-12-21

- A new build mode: place, drag and paint blocks while windows, doors, roofs, awnings, balconies
  and trim appear on their own. One-click templates with pictures, undo and redo, a small garden set.
- Every catalog building is now authored as blocks and can be reshaped in the builder, including
  buildings already standing on a lot (charged for added floor area, undoable).
- From a lot or a building, you build in place in the district, with a live price and a warning when
  the design no longer fits the lot.
- Stock designs have new footprints, openings and prices to match their block plans.
- The detailed Building Studio stays available as **Fine-tune**.

## Usability follow-up — 2026-12-20

- Building now levels the ground. Streets get smooth, drivable grades and are flat from side to side,
  lots get a level pad a driveway can reach from the road, and hand-drawn roads and lots do the same.
  Water, existing roads and neighbouring lots keep their height. Undo puts the ground back, keeping
  any sculpting you did afterwards.
- The community tint now lies on the ground instead of cutting across streets and lots.
- Drawing a community: corners and edges show as you place them, and the third corner makes a shape
  you can keep adding to. `Esc`, `Ctrl+Z` and right click take back one corner instead of the whole
  drawing. Finished areas have handles to reshape, curve, move and resize them, on Area and Review.
- Roads: street corners at intersections are rounded between the crosswalks.
- Neighbourhoods: streets are laid out to fit the drawn area, so lots fill it and match in size in
  every pattern. Dead ends get a turning head, every street is part of one network, and the
  entrance is built out to the road it faces. Bike and walk paths run between lots.
- Cul-de-sacs: turning heads stand back from the boundary and lots wrap round them. **Courts** is a
  layout of its own, with wedge lots fanned round each head. Slanted sites no longer lose lots to
  slivers. A community built before this keeps its old layout when you edit it.
- `Esc` clears the selection before it opens the game menu. The planner says **Build** throughout,
  and the price dialog no longer subtracts from an unlimited balance.
- Building a community no longer fails on small grids, on zones with paths, or after reopening a
  plan, and reopening one no longer treats its own streets as someone else's road.
- Turning on a rear alley keeps the garage choice on the lot it was made for.
- Planner: the steps work again after discarding a plan; each step says what to do next; Accept
  all sits at the top of Access; a problem found in many places is one row with **Show me**.
- Start here: it names the water and power sources still missing, then takes you to the building
  that needs connecting. Finished steps no longer offer **Show me**.
- Money: one-time grants no longer inflate the monthly figure.
- Saves made in the same minute are numbered; a removed prop or road closes its card; badges
  refresh after undo; the sandbox guide waits for the checklist; quitting pauses the clock while
  it asks; the review card fits windows that are not 16:9.
- Buildings in a community face the street inside it, also on lots that back onto a main road, and
  only that door gets a garden path. Buildings that grow by themselves follow the same rule. **Fit to
  lot** works on planned lots, so a click anywhere on one places the house properly.
- The bottom bar is one straight band, about a fifth shorter. Mode icons and names are left-aligned,
  and long category lists run in two columns that line up with them.
- Entrances: **Accept all** gives every entrance its own id (they shared one, which tangled the
  streets), suggestions along a road are evenly spaced, and an entrance too close to another is named.
- **Edit** and **Resume** on a community show the planner's steps again, and the price shown while
  editing a built community covers only what changed.

## Usability pack — 2026-12-20 — Waves 0 to 4

- UX0.1: the `notice_posted` seam and its plain toast, the eight PLAN §3.3 settings keys, named save
  slots with list/delete/next-free, the autosave timer, and the `open_game_menu`, `save_as` and
  `connect_utilities` action ids.
- UX1.1: the game menu on Esc with Resume, Save, Save as new, Load…, Settings, Quit to menu and Quit
  to desktop. Quit to menu, Quit to desktop, Load… and closing the window ask **Save / Don't save /
  Cancel** when there is unsaved work. Save writes the current or first free slot, Save as new adds
  a slot, Load lists every save with **Load** and **Delete**, and title **Continue** loads the
  newest save.
- UX1.2: right-drag pans and keeps the tool; right click cancels the live stroke, then puts the tool
  away; Esc opens the game menu when nothing is armed; Delete removes the selection in one press
  with an Undo notice; the camera listens to edge pan, pan speed, zoom speed and invert orbit.
- UX1.3: notices last 5 s (info), 8 s (warning) or until dismissed (error); hovering pauses the
  timer; a close ×, **Undo** and **Show me** buttons; a 30-notice history panel.
- UX1.4 and UX1.5: player-word messages across tools, roads, lots, buildings, props, scenarios and
  utilities; an unconnected building shows "Not connected" rows, a world badge and **Connect water
  and power**; a failed scenario load posts a warning instead of silently becoming a sandbox.
- UX2.1: the visible mode name is Terrain; tooltips name the button and its key from InputMap; the
  status meters show numbers and click to their overlay; the date and clock are larger.
- UX2.2: catalog names and one home each for roads and lots; Settings pages Game, Graphics, Sound,
  Music, Difficulty, Controls, Camera and Accessibility; the read-only Controls page lists the
  full key map in five groups.
- UX2.3: the planner Review card has no ticks — Commit is live once nothing blocks the plan — with
  grouped notes, **Show me** and whole-§ money; first tips match the outline tool, tips persist,
  **Skip tips** asks first, and **Show tips again** brings them back.
- UX2.4: the minimap draws communities, lots in palette colours, roads, buildings and the camera
  footprint; click or drag moves the view; hover opens the larger map.
- UX2.5: unfinished controls are hidden; overlay ramps and legends follow the colour palette with
  Low/High labels and pattern cues.
- UX3.1: a new sandbox shows the five-step **Start here** checklist that ticks from the district,
  with **Show me**, hide for the session, **Hide for good** and a finished sentence; a new sandbox
  opens in Community > Plan (or Build > Lots for a free-build sandbox).
- UX3.2: zone tints in the world follow the colour palette.
- UX3.3: a scenario opens on its brief (story, goals, rules, **Start**) and keeps a goals panel
  with progress bars and a **Brief** button.
- UX4.1: release invariants in `tests/test_ux41_release.gd`; `CONTROLS.md`, `README.md` and this
  changelog match the game; CR-078 to CR-081 are resolved and CR-082 to CR-086 filed; a removed
  building now closes its inspector card; a 1280×720 windowed walkthrough with 30 screenshots is in
  `agent-runs/usability/wave-4/`.

## HUD v2 Wave 4 — 2026-12-12 — Release

- HV4.1: `tests/test_hv41_release.gd` holds the release invariants. Across every mode and three
  contexts (an empty sandbox, one community with no lots, a populated district): no label repeats
  at two levels, no single-child level is drawn, every gated category says why and offers its
  step, and every region docks without overlap at 1280×720, 1920×1080 and 2560×1440.
- A windowed walkthrough at 1920×1080 drove the release path: new sandbox, Plan > New > Rectangle
  with an entry, generate and commit, a Circle snapped beside it, a building on a lot, a road
  between the two communities, a raised hill, then save and reload with identical communities,
  lots, roads and money.
- Fixed from the walkthrough:
  - The review card no longer blocks with "A community needs at least one road entry." after an
    entry is placed. The planner's commit gates were cached against the previous preview.
  - Starting the planner from Plan > New keeps the catalog open with the planner's columns.
  - The review card re-docks above the bottom panel when its groups arrive, and the hint strip
    stops short of it.
  - The lot tiler no longer raises out-of-bounds errors on an emptied residue.
- Open: none from this release. Build > Buildings placement (CR-076) and the Lots tools Line,
  Merge and Split (CR-077) are resolved.

## HUD v2 Wave 3 — 2026-12-12 — The planner inside the catalog

- HV3.1: while the Community Planner is open the catalog shows it as columns: steps (a tick on a
  finished step, and a plain reason on a locked one), tools (Area: Polygon, Rectangle, Circle;
  Streets: the patterns plus Draw; hidden when a step has one tool), then the step's options. The
  old step rail, quote pill and footer are gone. The running quote is **Pending** in the money panel.
- Review is a card at the right edge: total, balance after, blocking issues, and advisories grouped
  by kind with a count, a tick and **Show me** (frames the group on the map). Commit waits for
  every tick; the confirm dialog shares the ticks and asks for one per group.
- Every advisory group has a readable label, and rear-alley refusals read as sentences ("A rear
  alley does not fit one block: an end of the alley would miss the street."). A refused Commit
  shows the session's own reason.

## HUD v2 Wave 2 — 2026-12-11 — The column catalog

- HV2.1: the catalog draws category, sub-category and item columns, Sims 4 style. A level with one
  child is not drawn and no label repeats its parent's, for any data. Build, Community, Terrain and
  Settings follow the proposal's map; Settings goes straight to its cards.
- Community-first gating: in an empty sandbox only Community > Plan is live; the rest say why and
  offer **Plan a community**. Build then waits for a lot (**Draw lots**).

## HUD v2 Wave 1 — 2026-12-11 — Regions, outline tools and commit quality

- HV1.1: the screen has one job per region: view top left, tools top centre, money and time top
  right, map and modes bottom left, catalog bottom middle, status bottom right. Toasts rise up the
  right edge.
- HV1.2: Polygon, Rectangle and Circle outline tools, opened from Plan > New or a preset.
- HV1.3: advisories in plain language, grouped with focus points; one counted note for pruned
  branches; sliver lots merge into their neighbour.
- HV1.4: the cursor toolbar is retired; tool options dock above the catalog.
- HV1.5: dimension labels on pearl pills that stay on screen and never overlap; zone-tinted lots.

## HUD v2 Wave 0 — 2026-12-11 — Modes, keys and the community-first gate

- HV0.1: the modes are Build, Community, Terrain and Settings (`1`-`4`, `Tab`). Data leaves the
  mode order, and a save that stored it opens in Community. The lot tool and the Lots tile move to
  Community > Communities. `P` belongs to the road tool while it is active, and the planner opens
  Access after the outline and every later step after the first entry point.

## Wave 6 — 2026-12-09 — Hardening and documentation

- Added the documentation set: this README, `CONTROLS.md`, `CHANGELOG.md`, and the asset credit
  gate `tests/test_assets_credits.gd`.
- Every file under `assets/` now needs a credit row in `assets/CREDITS.md` or
  `assets/audio/CREDITS.md`; a missing row fails the suite.
- Added `assets/CREDITS.md` rows for the font licence text and the audio pack.
- Added `agent-runs/.gdignore`, so Godot stops importing prompts, reports and probe scripts.
- P6.1 adds test hardening in the same wave; its report and results land in `agent-runs/wave6/`.
- CP6.1 ships the Community Planner through its normal entry points: park trails now reach the
  preview/quote (`polyline`), a commit/revision/delete keeps the zoning community row so both save
  providers are populated, and `EntryNode.pair_id` survives save/load. Added
  `tests/test_cp61_release.gd`: four release scenarios through the real root/HUD, two-provider
  save/load/save with stable ids and no duplicates, the empty-save case, and the neighbour/draft
  actions. Contract v7 (CR-074).

## Wave 5 — 2026-12-09 — Scenarios, economy, polish

- Added six scenario definitions and the objective tracker, scenario HUD, seeded terrain presets
  and sandbox mode.
- Added the municipal budget: property tax, sales tax, road and utility upkeep, import tariffs,
  milestone grants, a monthly report card, emergency loans and an insolvency state.
- Added settings that apply: UI scale, shadows, anti-aliasing, draw distance, V-sync, master and
  SFX volume, saved to `user://settings.cfg`.
- Added generated audio cues and a looping ambience, wired to existing signals.
- Added Windows and Linux export presets. No export binary could be built because the 4.8-beta3
  export templates are not installed.
- Measured performance on an empty district and a synthetic reference block: 1.8 ms per frame with
  V-sync off, 260 draw calls, no regression from the settings and audio nodes.
- Fixed the tool options bar overlap, mounted the economy card and the scenario panel in the HUD,
  and added the Data > Budget row.

## Wave 4 — 2026-12-08 — Citizens

- Added the statistical agent tier: struct-of-arrays `AgentTable`, households, schedules with a
  seeded jitter, 2 Hz worker-thread stepping, demand and move-out rules, and `SimService`.
- Added the visible crowd: MultiMesh bodies, three LODs, billboard far LOD, a walk cycle from
  `INSTANCE_CUSTOM`, and 5,000-recycle stability.
- Added sentiment: six clamped curves, seeded traits, top-two causes, 1 Hz parcel rollups and the
  citizen card. Fixed four defects found in review.
- Mounted the citizen card in the HUD for a citizen selection, with a fallback to the generic
  inspector.

## Wave 3 — 2026-12-08 — Utilities, metrics, mobility

- Added power, water and sewage networks with sources, import tie-ins, capacity, outages and an
  hourly import fee.
- Added five metric fields on a 4 m grid: noise, pollution, safety, education and land value, with
  dirty-rect recompute, a worker-thread path and six overlay providers.
- Added the sidewalk graph, the lane graph, a 10 Hz macroscopic traffic model and the traffic
  overlay. Route lengths and commute index are null-safe.
- Measured an 8.1 ms rebuild for a connected 60-segment grid, under the 16 ms ceiling.

## Wave 2 — 2026-12-08 — Interaction, save, inspection

- Added the interaction controller: pointer pipeline, 30 Hz hover pick, marquee, drag state machine,
  ghost preview, the generic tool options bar and the cursor toolbar.
- Added select, eyedropper, demolish and prop tools, with one command per placement or removal.
- Added save and load: `.res` saves, provider registry, absent sections, version refusal and a
  v1 to v2 migration chain. A full district save measured about 2.1 MB.
- Added the inspector card, overlay picker, legend chip, minimap layers and hover sync.
- Fixed the options bar size. The bar still overlapped the flyout at some sizes; wave 5 fixed that. Filed the remaining cross-lane requests.

## Wave 1 — 2026-12-08 — Five verticals

- Added terrain: chunked heightmap, 8x8 chunks, five brushes, water plane, site prep costing and
  a byte-exact undo.
- Added roads: profiles, `Curve3D` arc-length meshes, 2D union junctions with a disc fallback,
  automatic splits, and the road tool.
- Added zoning: parcels, frontage fill, overlap clipping, overlays and rezone undo.
- Added the building editor: walls with openings, roofs with the documented concave fallback,
  blueprint library with JSON import, placement and the isolated studio.
- Bound the HUD to live systems: flyout content, vitals, minimap, inspector skeleton and the one
  configuration sheet.

## Wave 0 — 2026-12-08 — Spine

- Pinned Godot 4.8-beta3 behind `scripts/godot.sh`, with the 13 autoloads in contract order.
- Added the command pattern with undo/redo, merge and a 100-deep stack, and integer-cent money.
- Added the facades (`TerrainService`, `RoadService`) as stubs behind frozen signatures.
- Added the world shell with the SubViewport topology and the damped RTS camera.
- Added the pearl-glass design system: tokens, code-built theme, glass shader with a flat
  fallback, blur chain, widgets and 69 official Tabler icons.
- Added the HUD chrome: district chip, utility bar, bottom bar, flyout, modal host and toasts.
- Added the headless harness, the architecture test and the parse gate.
