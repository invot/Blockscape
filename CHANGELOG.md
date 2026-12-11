# Changelog

One entry per wave. Waves 2 to 6 come from the wave reports in `agent-runs/`; waves 0 and 1 ran
before that folder existed, so they come from `docs/02-PROMPT-PACK.md` §4–5 and the git history.
The project follows waves 0 to 6, not semantic releases. The code in the tree is version 0.4 content
plus hardening.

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
