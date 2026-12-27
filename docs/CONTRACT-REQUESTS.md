# Contract Requests

The inbox for changes to frozen signatures in `skills/01-architecture-contracts.md`.

**An agent never edits a frozen file to satisfy its own lane.** It appends an entry here, implements a
local workaround, and continues. The integrator resolves open requests at the end of the wave, in one
serial commit, then bumps the contract version.

Status values: `open` · `accepted` · `rejected` · `superseded` · `resolved`.

Every entry sits under the section its status names: `## Open` holds `open` and `accepted` only,
`## Resolved` holds everything else. `tests/test_contract_requests.gd` fails the suite when the two
disagree.

---

## Format

```markdown
### CR-000 — <one-line title>
- **Requested by:** lane <key> (<prompt id>)
- **Status:** open
- **Why:** <the concrete problem, not "it would be nicer">
- **Proposed signature:** `func foo(bar: Baz) -> Qux`
- **Fallback used meanwhile:** <what the lane does today>
- **Blocks:** <nothing | prompt id | which feature>
- **Blast radius:** <which lanes must change call sites>
```

Rules for the integrator:

1. Resolve **all** open CRs in one commit; never let two half-applied signature changes coexist.
2. Update the contract skill (signature + version), every call site, and the CR status together.
3. A CR that would change more than two lanes is a design smell — prefer a new method over a changed
   one, and prefer a local workaround over both.
4. Rejected CRs stay in the file with a one-line reason. Deleted rejections get re-proposed.
5. Ids are unique and never reused: `CR-000` is the format example, not a request. Code that cites
   a request must use the id this file gives it — `tests/test_contract_requests.gd` fails the suite
   when an id is filed twice or a cited id has no entry.

---

## Open

### CR-008 — `GameState` has no vitals fields for the P0.4 pip meters
- **Requested by:** lane H (P0.4)
- **Status:** open
- **Why:** P0.4 item 4 binds five `PipMeter`s to "GameState stub values", but `core/GameState.gd`
  owns no vitals (happiness, safety, education, environment, water). `core/` belongs to the
  integrator and the HUD must not invent state there.
- **Proposed signature:** `GameState.vitals: Dictionary` (id -> float 0..1),
  `set_vital(id: StringName, value: float) -> void`, `get_vital(id: StringName) -> float`, plus a
  `vitals_changed` signal on EventBus. Keys: `happiness`, `safety`, `education`, `environment`,
  `water`.
- **Current state:** unimplemented — `core/GameState.gd:8-13` still holds mode, scenario, district
  and population only; `ui/vitals/vitals_module.gd:99` keeps the five stubs locally.
- **Blocks:** nothing; P4.3's parcel rollups feed the HUD numbers, not GameState.
- **Blast radius:** lane H (VitalsModule read path) when accepted; no other lane today.

### CR-011 — `ToolOption` has no `enabled` flag, so a dependent option cannot be disabled
- **Requested by:** lane R (P1.2)
- **Status:** open
- **Why:** skills/03 §7 says `median_width` is "disabled unless a median is selected", but
  `data/ToolOption.gd` has no field a bar can use to grey an option out. The tool clamps the value
  instead, so the number is inert rather than visually disabled.
- **Proposed signature:** additive `@export var enabled: bool = true` on `ToolOption`; the bar
  renders a disabled control when false and refuses `set_option` for it.
- **Current state:** unimplemented — `data/ToolOption.gd:8-17` has ten exports and no `enabled`;
  `RoadTool.set_option(&"median_width", …)` still clamps to 0 when the median is `None`.
- **Blocks:** nothing; a cosmetic gap in the options bar.
- **Blast radius:** lane I/H (`ToolOptionsBar`) when accepted; every existing `ToolOption` keeps
  working because the field would default to true.

### CR-013 — `RoadService` cannot name the profile library the HUD must offer
- **Requested by:** lane H (P1.5)
- **Status:** open
- **Why:** the road-profile sheet must offer every profile the tool can draw — the six built-ins
  plus anything under `user://profiles/` — labelled with the library's own `display_name`. The
  frozen facade exposes segments only, so the HUD walks from the network up to the road lane root
  and reads its `library` member. That is a scene-tree assumption in `ui/`.
- **Proposed signature:** `func get_profiles() -> Array[RoadProfile]`, or
  `func get_profile_library() -> RoadProfileLibrary` (`null` with no root).
- **Current state:** unimplemented — `systems/roads/RoadService.gd` has no profile accessor; only
  `RoadProfileLibrary.get_profiles()` (`systems/roads/RoadProfileLibrary.gd:62`) and the
  depth-bounded fallback in `ui/world_read.gd:130` serve the sheet.
- **Blocks:** nothing; the fallback is live and tested against the real `RoadRoot`.
- **Blast radius:** lane R adds one method; no existing call site moves.

### CR-014 — `query_edges_in_rect()` publishes one sidewalk width for both curbs
- **Requested by:** lane Z (P1.3)
- **Status:** open
- **Why:** CR-010 publishes `sidewalk_width` on every edge, but the producer computes it once per
  segment (`profile.get_sidewalk_width()` = `max(sidewalk_l, sidewalk_r)`) and puts the same number
  on the `+1` and `-1` curb edges. Now that the frontage setback *is* the published width, an
  asymmetric street sets every lot back on the no-sidewalk side too. A lane-less path publishes a
  value derived from the ribbon, so the setback lands on its centreline.
- **Proposed signature:** unchanged dictionary; the value becomes per-edge — the sidewalk width on
  *that* curb (`sidewalk_r` for `side +1`, `sidewalk_l` for `side -1`, 0 where the profile has no
  sidewalk on that side). For WALKWAY/BIKE publish 0 for setback purposes.
- **Current state:** one value per segment — `systems/roads/RoadNetwork.gd:136` computes
  `var sidewalk := segment.profile.get_sidewalk_width()` and writes it to both edges at `:157`.
- **Blocks:** nothing; the setback is correct on symmetric streets, which is every default profile.
- **Blast radius:** lane Z reads the number; no signature change.

### CR-019 — `OverlayService` cannot list its registered providers
- **Requested by:** lane H (P2.3)
- **Status:** open
- **Why:** the Data picker and the map legend must show every provider the service holds. The
  registry is private and `get_active()` names only what is switched on, so a provider registered
  under an id the HUD does not know cannot be shown or toggled, and no test can tell "no provider"
  from "provider the HUD cannot see".
- **Proposed signature:** `func get_provider_ids() -> Array[StringName]` — every currently valid
  provider id, sorted by id; `[]` when none are registered.
- **Current state:** `get_provider_ids()` is unimplemented; `core/OverlayService.gd:37-45` now
  publishes `has_provider()`, `get_provider()` and `get_group()`, and those three are frozen in
  contract §5c as of v2. `ui/overlays/overlay_catalog.gd` still probes a hard-coded catalogue.
- **Blocks:** nothing; every overlay id the HUD knows has a catalogue row.
- **Blast radius:** none (additive). When it lands, `OverlayCatalog.picker_ids()` becomes
  `get_provider_ids()` plus the mock labels, and the 2 Hz signature poll can go.

### CR-020 — `RoadSegment` does not implement the inspectable contract
- **Requested by:** lane I (P2.1)
- **Status:** open
- **Why:** skills/11 §3 makes a road the third tier of the one pick pipeline, and the HUD inspector
  renders whatever `SelectionService` stores. `SelectionService` stores only objects that answer
  `get_inspect_rows()` (contract §7), and `data/RoadSegment.gd` implements none of the four inspect
  methods, so a clicked road is rejected.
- **Proposed signature:** add `get_inspect_kind() -> StringName` (`&"road"`),
  `get_inspect_title() -> String`, `get_inspect_rows() -> Array[Dictionary]`,
  `get_inspect_actions() -> Array[Dictionary]` to `RoadSegment` (or a card factory on `RoadService`).
- **Current state:** `data/RoadSegment.gd` still has no inspect method; the road inspector works
  through lane I's wrapper `systems/interaction/RoadInspectTarget.gd:37`.
- **Blocks:** nothing; the wrapper carries the card today.
- **Blast radius:** lane R adds four methods; lane I can drop the wrapper afterwards.

### CR-021 — No lane-neutral quote for a lot's erase refund
- **Requested by:** lane I (P2.1)
- **Status:** open
- **Why:** skills/11 §7 wants a refund preview from `get_cost_preview()` that matches what the
  command refunds. `ParcelRoot` erases lots with `ZoneCommand.erase()`, whose refund comes from
  `ZoneCommand.quote_fee_cents`; lane I may not import lane Z's command, so the Demolish preview
  cannot show the number the erase will refund.
- **Proposed signature:** `func quote_erase_refund_cents(parcel: ZoneParcel) -> int` on
  `ParcelManager` (owner: lane Z), returning exactly `ZoneCommand.quote_fee_cents(zone, area)`.
- **Current state:** unimplemented — `systems/zoning/ParcelManager.gd` has no quote; the fee table
  lives at `systems/zoning/ZoneCommand.gd:27`, and lane I's preview row shows `cents = 0`.
- **Blocks:** nothing; only the number on the preview row is missing.
- **Blast radius:** lane Z adds one method; lane I reads it duck-typed once it exists.

### CR-022 — An eyedropper clip cannot arm another lane's tool
- **Requested by:** lane I (P2.1)
- **Status:** open
- **Why:** skills/11 §9 asks the Eyedropper to clone a profile, material or blueprint from the pick.
  The clone is produced by the owner's own copy API, but *using* it means arming `PlaceBuildingTool`
  or `RoadTool`, and lane I may not import or construct another lane's tool. No bus action carries a
  copied profile or blueprint into a lane's tool.
- **Proposed signature:** each owner handles `EventBus.action_requested(&"adopt_clip", clip)` where
  `clip` is `{kind, clone}` — lane B arms `PlaceBuildingTool`, lane R sets `RoadTool.draft`. No
  frozen signal changes.
- **Current state:** unimplemented — no file answers `adopt_clip`; `EyedropperTool` stores the clone,
  exposes `get_clip()` and adopts a prop clip into lane I's own `PropTool` only.
- **Blocks:** nothing; the clone and the copy are complete, only the hand-off is missing.
- **Blast radius:** lanes B and R add one action each; lane I's emit already exists.

### CR-023 — The Detailing tile opens a config sheet, not the Detailing tool
- **Requested by:** lane I (P2.1)
- **Status:** open
- **Why:** P2.1's product outcome is that the Detailing tab fills `PropRoot` with benches, bins,
  lamps and trees. The tool exists and arms from `EventBus.action_requested(&"tool:prop")`, but the
  only Detailing entry in the live UI opens the shared config sheet, whose `props`/`density`/
  `spacing` fields are not wired to any tool, so a player can never place a prop.
- **Proposed change:** one line in lane H: replace that `_tile(&"detailing", …, ConfigSchemas.detailing())`
  with `_tool_tile(&"detailing", "Detailing", &"ti-plant-2", &"prop", "Place street furniture and planting")`.
- **Current state:** unchanged — `ui/flyout/flyout_content.gd:118` still builds the config-sheet
  tile; the prop tool stays reachable only through the bus.
- **Blocks:** the playable path to requirement 7; everything else about props is done.
- **Blast radius:** lane H edits one tile; lane I needs no change.

### CR-025 — `ToolService.get_active_tool()` raises when its slot holds a freed tool
- **Requested by:** lane B (P2.4 fix)
- **Status:** open
- **Why:** a caller that frees an armed `ToolBase` without deactivating it leaves a freed object in
  `ToolService._active`. A freed object compares equal to `null` in GDScript, so both guards skip
  the slot. Returning it through the typed `-> ToolBase` raises "Trying to cast a freed object",
  nothing clears the slot, and every later `get_active_tool()` in the same process fails.
- **Proposed signature:** no signature change. Make both guards use `is_instance_valid()` alone
  (`if not is_instance_valid(_active): _active = null`), so `deactivate()` also clears a stale slot.
- **Current state:** unchanged — `core/ToolService.gd:28` still guards `deactivate()` with
  `if _active == null`, and `get_active_tool()` (`:46`) still tests `_active != null` first.
  `tests/test_building_math.gd` keeps its `Variant` workaround.
- **Blocks:** nothing in 0.1; the trap is in the shared test process, not in play.
- **Blast radius:** core only (two guards in one file); no call site moves.

### CR-029 — The Build sheet has no Utilities tile, so the utility tool has no pointer entry
- **Requested by:** lane U (P3.1)
- **Status:** open
- **Why:** P3.1's windowed acceptance is "place a substation, connect two parcels". The tool is
  complete and arms from `EventBus.action_requested(&"tool:utility")`
  (`UtilityRoot.TOOL_ACTION`), and the generic options bar renders its modes. But nothing under
  `ui/` emits that id, and `UtilityRoot`'s `U` fallback stands down when the `&"interaction"`
  service exists, so the layer is reachable only through `--demo-utilities`.
- **Proposed change:** one row in `tools_rows`:
  `_tool_tile(&"utilities", "Utilities", &"ti-bulb", &"utility", "Place sources and tie-ins, and connect lots to the grids")`.
  `HUDRoot` already forwards `tool:` ids, and lane U needs no edit.
- **Current state:** unchanged — `ui/flyout/flyout_content.gd:112-118` lists Roads, Buildings,
  Studio, Lots, Bulldoze, Lot rules and Detailing with no Utilities row.
- **Blocks:** the playable path to P3.1's windowed acceptance; nothing else.
- **Blast radius:** lane H only, one entry in one array.

### CR-039 — `CitizenCard` drops the citizen's declared inspect actions
- **Requested by:** lane H (P4.4 fix)
- **Status:** open
- **Why:** CR-037 mounted `ui/CitizenCard.tscn` for a `&"citizen"` selection, so the dedicated card
  is the surface a player gets. It renders its own Follow button and nothing else, while
  `systems/sim/tier_a/AgentInspector.get_inspect_actions()` declares `follow`, `locate_home` and
  `inspect_workplace`. Before the mount the generic card rendered all three.
- **Proposed change:** in `CitizenCard.show_target()`, render the target's `get_inspect_actions()`
  (deduplicated by id, Follow's behaviour kept) instead of the hard-coded Follow only.
- **Current state:** unchanged — `systems/sim/sentiment/CitizenCard.gd:60` renders rows and chips
  and never reads `get_inspect_actions()`.
- **Blocks:** nothing; both missing ids have no handler today.
- **Blast radius:** lane S3 only (the card's script and scene).

### CR-043 — Nothing consumes `EconomyService.get_service_level()`
- **Requested by:** lane C (P5.2 fix)
- **Status:** open
- **Why:** the soft fail publishes 1.0 normally and 0.6 while insolvent, but no system multiplies
  its output by it. The P5.2 fix removed the "services degrade" claim from the card and the toast;
  the number stays published for the consumer this request assigns.
- **Proposed change:** while insolvent, `UtilityService` capacity/output, `MetricsService` field
  samples and `SimService` throughput multiply by
  `ServiceLocator.get_service(&"economy").get_service_level()` (duck-typed, `1.0` with no service).
- **Current state:** unimplemented — `systems/economy/EconomyService.gd:296` publishes the number;
  no reader outside the report calls it.
- **Blocks:** the behaviour half of deliverable 3 (the soft fail is a message plus a loan offer, not
  a change in service output).
- **Blast radius:** lanes U, M and S1 read one number each; the economy lane needs no edit.

### CR-045 — `TerrainService` has no heightmap write, so a scenario preset writes the canvas
- **Requested by:** lane C/S (P5.1)
- **Status:** open
- **Why:** `ScenarioDef.terrain_preset` must generate a reproducible district start, but the frozen
  facade exposes height reads only. The service reaches the registered `TerrainCanvas` through
  `TerrainService.get_canvas()` and calls `set_height_region()`. That works, but it is a facade
  bypass and the next lane that needs a preset would copy it.
- **Proposed signature:** `func apply_heightmap(values: PackedFloat32Array, resolution: int) -> bool`:
  validates the array size against the canvas resolution, writes one full-map region, and returns
  false when there is no canvas.
- **Current state:** unimplemented — `systems/terrain/TerrainService.gd` has no `apply_heightmap`;
  the preset path in `systems/scenarios/ScenarioService.gd` still uses `get_canvas()` +
  `set_height_region()`.
- **Blocks:** nothing; the preset already applies in a windowed build.
- **Blast radius:** lane T only (`systems/terrain/TerrainService.gd`); no call site changes.

### CR-050 — Tests need a per-session save root so two processes can share one checkout
- **Requested by:** tests lane (FU2), follow-up of the P6.2 report's gap 6
- **Status:** open
- **Why:** two Godot suites on one checkout both write `user://saves/autosave.res` and every
  `SaveSlots.DEFAULT_SLOT` slot. A save test in one process can delete the probe slot of another,
  which is the one flake P6.2 saw (`test_contract`: "the probe save is removed: got 7"). `TestCase`
  now has `session_dir()`/`session_slot()` for fixtures, but the default save path is core
  (`core/SaveService.gd:33` `DEFAULT_PATH`, `core/save/SaveSlots.gd:11` `DEFAULT_SLOT`).
- **Proposed signature:** `SaveSlots.set_session_tag(tag: String) -> void` (empty = off), making
  the save dir `user://saves/<tag>` and `path_for()` follow it; `SaveService.DEFAULT_PATH` becomes a
  function `default_path() -> String`. Alternatively `SaveSlots.SAVE_DIR` becomes a `static var` the
  runner assigns once at startup.
- **Current state:** unimplemented; the tests lane uses per-process fixture folders and slot names
  for the files it owns. Every other suite shares the default slot, so run the gate alone.
- **Blocks:** nothing in 0.1; it is the only way to make two suites on one checkout safe.
- **Blast radius:** core (`SaveSlots`, `SaveService` defaults) plus `scripts/test.sh`; no test
  assertion changes.

---

### CR-057 — Append-only road curb planning interface
- **Requested by:** Building Creator Wave 5 integrator for BC5.2.
- **Status:** accepted (Building Creator Wave 5).
- **Why:** District transactions need to stage, apply and reverse curb changes alongside lot edits.
- **Approved scope:** Lane R may add a public preparation method on RoadService and supply a reversible result with serializable data and stale-target detection. Existing signatures and road topology stay stable. BC5.1 consumes an optional caller-supplied plan through the existing lane seam, with a test double during parallel implementation. Record the concrete adapter signature in the BC5.2 report.

### CR-060 — District Terraform entry
- **Requested by:** BC6.1.
- **Status:** open (deferred from Building Creator Wave 6).
- **Why:** The district Terraform tile opens its configuration sheet. The request proposes routing to the existing terrain brush instead.
- **Fallback:** The configuration route and the existing terrain and Studio tool actions remain available. This change is independent of the live-lot transaction and the Allowed Pool route.

### CR-061 — District growth placement handoff
- **Requested by:** Building Creator Wave 6 integration for BC7.1.
- **Status:** accepted (Building Creator Wave 7).
- **Proposed change:** Mount the existing `building_library` and `building_placement` interfaces consumed by `DistrictBuildingGrowth`. The facade uses `request.placement_transform`, rechecks roads and strict lot fit, and saves both directions of the building and lot association.
- **Fallback:** Growth skips cycles when either service is absent. The manual lot edit and template library remain available.

## Resolved

### CR-105 — Light looks, photo views, bookmarks and build feedback
- **Requested by:** BM10.5 for BM10.1 to BM10.4.
- **Status:** implemented 2026-12-24, contract v17 (build-mode Wave 10; additive).
- **Why:** A preview of evening light or a photo must not move the clock, the money, the camera or a save, and one change must give one sound, whichever lane made it.
- **Signatures:** ServiceLocator key `&"presentation"` (`PresentationService`, core, created by `ServiceLocator`): looks (`show_look`, `add_stage`), hosts of the camera (`enter_host`, `leave_host` and seven methods of the host), a view that puts everything back (`begin_view`, `end_view`, `capture`), bookmarks in `user://view_bookmarks.cfg`, and `post(event)` / `feedback_posted`. Core classes `BuildFeedback` and `LightLooks`. `GameState.load_state()` ends an open view. The sky shader has `land_light` and `stars`. Details: `agent-runs/build-mode/wave-10/BM10.5.interface.md`.
- **Fallback:** without the service the city has its daylight, commands their general sound, and there is no view panel.
- **Blocks:** nothing.
- **Blast radius:** none. Saves are unchanged.

### CR-104 — Small details: generated, kept, detached and added
- **Requested by:** BM9.4 for BM9.1 and BM9.3.
- **Status:** implemented 2026-12-24, contract v16 (build-mode Wave 9; additive).
- **Why:** The pots, lamps, window boxes and signs generated for a building must come out the same after every load, and what the player kept, moved, removed or added must outlive shuffling, resizing and copying.
- **Signatures:** core classes `DetailRules` (slots, states, draws, copies, price) and `FinishShelf` (recent and favourite finishes and items, palettes; `user://build_shelf.cfg`, never in a save). Optional keys `detail_rules`, `details` and `detail_cents` in `BuildingBlueprint.blocks`, each written only when needed; `BuildingCosts.feature_cost()` adds `detail_cents`. Issue code `detail_lost` (advisory). `ClimberRules.GEN` is 2: plants of `gen` 1 or without the key read 60 % coverage and density, new ones 80 %; `ClimberRules.gen_of(row)`. Details: `agent-runs/build-mode/wave-9/BM9.4.interface.md` and `BM9.1.interface.md`.
- **Also, used between lanes:** ServiceLocator key `lot_gardens` (`LotGardens`, lane Z) with `get_plants(area: Rect2) -> PackedVector3Array` (x, z and radius of the generated plants) and signal `garden_changed(areas: Array[Rect2])`, read by `building_details` (lane B). `building_details.get_details(building_id)` gives what stands at a building in the city. `BlockPlan.look_round(...)` tells a plan its place; without it `BlockPlan.details()` answers for open land, not for the lot. Blocking issue code `detail_past_lot` for an item of the player's past the lot line; `detail_on_path` is told and blocks nothing.
- **Fallback:** saves and plans without the keys look and cost as before. An older game keeps the plan keys, but neither draws nor prices them, and does not draw climbers of `gen` 2. A row whose item is missing is kept at its price and not drawn.
- **Blast radius:** none.

### CR-103 — Climbing plants: rows, hosts and saving
- **Requested by:** BM8.5 for BM8.1, BM8.2 and BM8.4.
- **Status:** implemented 2026-12-24, contract v15 (build-mode Wave 8; additive).
- **Why:** A climbing plant needs a stable place on a wall, trellis or fence, has to look the same after a reload, and must outlive the support it grows on.
- **Signatures:** core classes `ClimberRules` (rows, hosts, places, pruning, price), `ClimberStore` and `ClimberCommand`. Optional keys `climbers` and `climber_cents` in `BuildingBlueprint.blocks`, written only when there are plants; `BuildingCosts.feature_cost()` adds `climber_cents`. Save section and ServiceLocator key `climbers` (plants on fences, version 1), ServiceLocator key `climber_view` (lane T). `SaveService.is_restoring() -> bool`. `AttachmentRules.renamed()`. `FenceField.get_climb_surfaces()`, `get_climb_surfaces_near()` and signal `supports_changed`. Issue code `climber_lost` (advisory). Details: `agent-runs/build-mode/wave-8/BM8.5.interface.md`.
- **Fallback:** saves and plans without the keys look and cost as before. An older game keeps the plan keys and ignores the section. Without `climber_view` plants are kept and not drawn.
- **Blast radius:** none.

### CR-102 — Attachments: decks, porches and balconies in the block plan
- **Requested by:** BM7.4 for BM7.1 and BM7.3.
- **Status:** implemented 2026-12-23, contract v14 (build-mode Wave 7; additive).
- **Why:** What the player puts on a building needs a stable place, its own finishes and one price, and must outlive the wall it stands on.
- **Signatures:** core class `AttachmentRules`. Optional keys `attachments`, `attachment_cents`, `attachment_ground` and `attachment_cut` (the ground before and after levelling under the floors, so that it can come back) in `BuildingBlueprint.blocks`, written only when there are attachments. `BuildingCosts.feature_cost()` adds `attachment_cents`. Issue codes `attachment_lost` (advisory, builder only) `attachment_fit` and `ground_cut` (blocking). Details: `agent-runs/build-mode/wave-7/BM7.4.interface.md`.
- **Fallback:** plans without the keys look and cost as before. An older game keeps the keys, but neither draws nor prices them.
- **Blast radius:** none.

### CR-101 — Fences as a saved service
- **Requested by:** BM6.3 for BM6.1, BM6.4 and `LotGardens`.
- **Status:** implemented 2026-12-23, contract v13 (build-mode Wave 6; additive).
- **Why:** Fences and garden walls drawn by the player need one owner that stores them, draws them and answers where they stand.
- **Signatures:** ServiceLocator key `&"fences"` (`FenceField`, lane I) and save section `fences`, version 1. Details: `agent-runs/build-mode/wave-6/BM6.3.interface.md`.
- **Fallback:** without the service there are no player fences. A save without the section opens without fences; an older game ignores it.
- **Blast radius:** none.

### CR-100 — Links: doors and gates that follow a path, in one edit
- **Requested by:** BM6.5 for BM6.1, BM6.2, BM6.3 and BM6.4.
- **Status:** implemented 2026-12-23, contract v13 (build-mode Wave 6; additive).
- **Why:** A path, the door it leads to and the gate it needs have to change together, with one price and one undo, and must never write over the player's own choice.
- **Signatures:** core classes `LinkedEdit` (`wrap(command)`, `preview(change)`) and `LinkRules` (rows, matching, verbs). ServiceLocator keys `&"building_links"` (lane B) and `&"fence_links"` (lane I) with `preview_links`, `stage_links`, `get_links`, `link_action`. Optional key `links` in `BuildingBlueprint.blocks`, written only when it has rows. `RoadCommand` and `RemoveRoadCommand` follow the CR-094 part protocol and offer `get_link_change()`. `&"path_surfaces"` gains `get_path_ends(change)` and `get_path_crossings(change, line)`. Details: `agent-runs/build-mode/wave-6/BM6.5.interface.md`.
- **Also:** `CommandStack` refuses `commit()`, `undo()` and `redo()` from a listener of its own signals, as it already did from inside `execute()`.
- **Fallback:** without the services a path is committed alone, as before. Buildings without `links` look as before.
- **Blast radius:** none.

### CR-099 — Path identity, surfaces and private paths
- **Requested by:** BM5.5 for BM5.1, BM5.2, BM5.3 and BM5.4.
- **Status:** implemented 2026-12-23 (build-mode Wave 5; additive; contract v12).
- **Why:** Ground, planting, meshes, walkers and the menu need one identity for a drawn path, one table of heights and prices, and a rule for paths on a lot.
- **Signatures:** core class `PathSurfaces` (constants and `has`, `row`, `label`, `rank`, `is_drawn_by_terrain`, `edge_or_default`, `cost_cents`, `cross_weight`, `covers`). `RoadProfile.surface`, `RoadProfile.edge`, `RoadProfile.is_surfaced()`. `RoadSegment.path_id`, `lot_id`, `widths: PackedFloat32Array` (full width per control point), `handles: PackedInt32Array` (control points a player can grab), `is_private()`. Each field is saved only when it differs from its default. `RoadService.query_edges_in_rect()` leaves out private paths; public paths are still in it. `RoadNetwork.nearest_street(xz, max_distance)` is `nearest_segment` without surfaced and private paths. Details: `agent-runs/build-mode/wave-5/BM5.5.interface.md` and `BM5.1.interface.md`.
- **Fallback:** a path without these keys looks, stands and costs as before. An unknown surface is kept and shown as an old path.
- **Blast radius:** none.

### CR-096 — Path ribbons published as a service
- **Requested by:** lane T (BM0.3), entered by BM0.1.
- **Status:** implemented 2026-12-23 (build-mode Wave 5; additive; contract v12).
- **Why:** Ground offset, planting clearance and walker height all need the same path outline, and lane T cannot read road internals.
- **Signatures:** ServiceLocator key `&"path_surfaces"` (`PathRibbons`, lane R, registered by `RoadRoot`): `get_ribbons(area: Rect2) -> Array[Dictionary]`, `get_revision() -> int`, `surface_height_at(point: Vector2) -> float` (top of a street, sidewalk, junction or road bridge; NAN where none lies), signal `surfaces_changed(area: Rect2)`. Row keys: `path_id`, `piece_id`, `lot_id`, `surface`, `edge`, `points`, `half_widths`, `offsets` (from the grade), `level_y` (decks and bridges only), `area`, `closed_start`, `closed_end`, `meets`, `bridge`, `print`, `revision`. A row is replaced, never altered. Nothing is saved.
- **Fallback:** without the service there are no paths to shape, plant or walk on.
- **Blast radius:** none.

### CR-095 — Heights of the drawn ground and of the walked surface
- **Requested by:** lane T (BM0.3), entered by BM0.1.
- **Status:** implemented 2026-12-23 (build-mode Wave 5; additive; contract v12).
- **Why:** The drawn triangles differ from `get_height_at` by up to 22 mm, more than a gravel path's whole offset. Walkers use terrain height while a path surface sits up to 60 cm above it. Cover edits change no revision.
- **Signatures:** `TerrainService.get_drawn_height_at(x: float, z: float) -> float`, `TerrainService.get_surface_height_at(x: float, z: float) -> float`, `TerrainService.get_cover_revision() -> int`; on the canvas also `TerrainCanvas.get_grade_at(x: float, z: float) -> float`, the ground without any path. `get_height_at` is unchanged.
- **Blast radius:** none.

### CR-098 — Shared wind, vegetation quality and reduced motion
- **Requested by:** BM4.5 for BM4.1, BM4.2, BM4.3 and BM4.4.
- **Status:** implemented 2026-12-23 (build-mode Wave 4; additive; contract v11).
- **Why:** Grass, trees, lawns and previews have to move in one gust that crosses tile borders and goes on while the district is paused, and one switch has to calm them all.
- **Signatures:** ServiceLocator key `&"environment"` (`EnvironmentService`, created by `ServiceLocator`): `bind(material: ShaderMaterial)`, `gust_at(plan: Vector2) -> float`, `get_level() -> Dictionary`, `get_quality() / set_quality(value: StringName)`, `is_reduced_motion() / set_reduced_motion(value: bool)`, signal `settings_changed`. Shader include `core/build_mode/bm4_5_c/wind.gdshaderinc`; mesh weights in `CUSTOM0`.
- **Also:** key `&"ground_cover"` (`GroundCover`, lane T, created by `LandscapePlants`): `set_clearance`, `set_paths`, `set_lawns`, `set_lifted` and their `clear_` counterparts, each per owner. Details: `agent-runs/build-mode/wave-4/BM4.1.interface.md`. `RoadService.get_network()` keeps its signature and now returns null for a freed network.
- **Fallback:** without the service a plant material stands still and the default level applies.
- **Saves:** none. Both choices are kept in `settings.cfg`, section `[nature]`.
- **Blast radius:** none.

### CR-097 — One Apply for a property of several buildings
- **Requested by:** BM3.5 for BM3.1, BM3.2 and BM3.4.
- **Status:** implemented 2026-12-23 (build-mode Wave 3; additive).
- **Why:** A house with its garage has to be one charge, one undo entry and all or nothing.
- **Signatures:** `PropertyTransaction.create(p_label: String, approved: Dictionary, requote: Callable, stages: Array[Callable]) -> PropertyTransaction`; a part command has `property_part: bool`, `publish_applied()` and `publish_reverted()`. `BuildingRegistry.get_primary(id)`, `get_accessories(id)`, `get_property(id)`. `ParcelManager.get_property(parcel_id)`, `evaluate_property(...)`; `BuildingLotPolicy.check_ownership(structures)`, `removal_group(structures, id)`. Callers use `BuildingProperty.quote / command / demolish / copy_request`.
- **Also:** `CommandStack` puts a group back together when one member refuses its undo. The redo guard of `ApplyLotEditCommand` compares content, not edit counters.
- **Blast radius:** none for a single building, which still uses `ApplyLotEditCommand`.

### CR-094 — Detached buildings that belong to a lot's primary building
- **Requested by:** lane B (BM0.2 finding R10), entered by BM0.1.
- **Status:** implemented 2026-12-23 (build-mode Wave 3; additive).
- **Why:** `BuildingRegistry` and load validation refuse a second building on a lot, so a detached garage cannot exist.
- **Proposed signature:** `BuildingInstance.primary_id: StringName`, empty for a primary building and saved only when set. The lot rule becomes one primary building per lot; an outbuilding needs a primary on the same lot. Demolish and relocate treat the group as one transaction.
- **Fallback:** one building per lot, garages attached.
- **First affected task:** BM3.1, then BM3.4 and BM3.5.
- **Blast radius:** lanes B and Z. An older build refuses a save that contains an outbuilding.
- **Resolved (BM3.1, BM3.4, BM3.5):** as proposed. An accessory is refused without a primary on the same lot, at an Apply and at a load; the refused file stays as it was. Moving, copying or demolishing the primary takes the accessories along; demolishing an accessory removes only that one. Accessories do not count as homes, shops, workers or towards goals; they pay property tax by floor area. A second primary on a lot is refused. Rules: `agent-runs/build-mode/wave-3/BM3.5.interface.md` section 4.

### CR-093 — Optional `blocks` keys for stable part ids and window overrides
- **Requested by:** lane B (BM0.2 findings R5, R8, R9), entered by BM0.1.
- **Status:** implemented 2026-12-22 (build-mode Wave 2; additive).
- **Why:** Face overrides are keyed by bay index and absolute storey, so an edited window moves when the grid moves. Section ids are reused after a deletion. `BlockPlan.from_dict` refuses any version but 1 and drops unknown keys.
- **Proposed signature:** optional keys `next_id: int` and `overrides: Array` in `BuildingBlueprint.blocks`. `VERSION` stays 1. Unknown keys are kept and written back.
- **Fallback:** the current `"dir:level:bay"` faces, which stay readable for good.
- **First affected task:** BM2.1 (exact row shape), then BM2.2.
- **Blast radius:** lane B. An older build that saves the design again drops the new keys.
- **Resolved (BM2.1, BM2.2):** also optional `gen`, `family`, `cuts` and `carry` on the plan and `family` and `gen` on a part (`gen: 0` keeps the Wave 1 details of a part when only another part was given a family). Row shape, seeds and versions: `BuildDetail` (`core/build_mode/bm2_1_c/`) and `agent-runs/build-mode/wave-2/BM2.1.interface.md`; field names: `BM2.2.interface.md`. Plans without the keys keep their look, price and `to_dict()` until the player shuffles or picks a family. Covered by `tests/test_bm2_1_c.gd` and `tests/test_bm2_2_b.gd`.

### CR-090 — The Block Builder must not replace a shell it did not author
- **Requested by:** lane B (BM0.2 findings R1–R3), entered by BM0.1.
- **Status:** implemented 2026-12-22 (build-mode Wave 1; behaviour only, no signature change).
- **Why:** Opening `linked_tower_v2` and pressing Apply without an edit removes its `authoring` record, free and without a message (`agent-runs/build-mode/wave-0/BM0.2.evidence/probe_district.log`, repeated by BM0.1).
- **Decision:** An Apply with no edit since opening is a no-op. A shell with `authoring` is never overwritten from the Block Builder, in the district or in the library: Save writes a copy under a new id and Fine-tune opens the Studio. A plain shell without `blocks` needs a second press after a warning that openings will be rebuilt.
- **Fallback:** Apply disabled for any shell that has `authoring` or has no `blocks`.
- **First affected task:** BM1.2.
- **Blast radius:** lane B; lane H shows the message.
- **Resolved (BM1.2):** as decided. Also, Build and Apply never overwrite a design in My designs; only Save does.

### CR-091 — Build drafts that survive closing, a restart and a lost subject
- **Requested by:** BM0.1 for BM1.1 and BM1.2.
- **Status:** implemented 2026-12-22 (build-mode Wave 1; additive).
- **Why:** The new-building draft is memory only (`BuildingRoot._draft`) and is lost on restart. `GameState.district_name` is "Blockscape" for most districts, so it cannot say which district a draft belongs to.
- **Proposed signature:** `GameState.district_uid: String` (optional key in its save section), and ServiceLocator key `&"build_drafts"` with `put(kind: StringName, subject: String, payload: Dictionary, base_digest: String) -> bool`, `fetch(kind: StringName, subject: String) -> Dictionary`, `list() -> Array[Dictionary]`, `discard(kind: StringName, subject: String) -> bool`.
- **Decision:** Drafts are Resources under `user://drafts/<district_uid>/`, outside the district save. A legacy save without the key gets an id hashed from its authored sections. Core owns storage and lifetime, lane B owns the payload.
- **Provided (BM1.1, 2026-12-22):** `core/build_mode/bm1_1_c/BuildDraftStore.gd`. Every method also takes an optional trailing `scope: String`, empty for the open district and `"library"` for the title screen's builder. `digest(value: Variant) -> String` is static. A new run (`GameState.set_scenario`) gets a new id.
- **Fallback:** The memory-only draft when the service is absent.
- **First affected task:** BM1.1, then BM1.2.
- **Blast radius:** none; every old save and call keeps working.
- **Resolved (BM1.1, BM1.2):** the store also has `note_saved(save_path, district_uid)` (called by `SaveService`) and `rescue_abandoned() -> int` (called by the title screen), which moves the drafts of districts no save file holds to the `"library"` scope as `design:kept-…`.

### CR-092 — One way to cancel a held pointer gesture
- **Requested by:** lane I (BM0.4 findings 1–3), entered by BM0.1.
- **Status:** implemented 2026-12-22 (build-mode Wave 1; additive).
- **Why:** After focus loss, or a modal opening mid-drag, the controller, camera and builder keep their held flags, because the release never arrives.
- **Proposed signature:** `InteractionController.cancel_gesture(reason: StringName) -> void`, `RTSCamera3D.release_capture() -> void`, `BlockBuilder.cancel_gesture(reason: StringName) -> void`.
- **Fallback:** Each surface clears its own flags on `NOTIFICATION_APPLICATION_FOCUS_OUT`.
- **First affected task:** BM1.3 (controller, camera) and BM1.2 (builder).
- **Blast radius:** none.
- **Resolved (BM1.3, BM1.2):** as proposed, plus `has_held_gesture() -> bool` and `signal gesture_cancelled(reason: StringName)` on the controller and the builder, and `RTSCamera3D.is_capturing() -> bool`.

### CR-082 — `docs/hud-v2/PROPOSAL.md` still names Landscape and tick-to-acknowledge Review
- **Requested by:** integrator (UX4.1 release walkthrough; docs outside the UX4.1 write grant)
- **Status:** resolved (usability follow-up, 2026-12-20)
- **Resolution:** `docs/hud-v2/PROPOSAL.md` names Terrain and describes the Review card without ticks.

### CR-083 — Settings > Accessibility wide cards clip "Show tips again" at 1280×720
- **Requested by:** integrator (UX4.1 release walkthrough, `agent-runs/usability/wave-4/UX4.1.24-settings-palette.png`)
- **Status:** resolved (usability follow-up, 2026-12-20)
- **Resolution:** the button is part of the **Show tips** card (`ui/flyout/flyout_content.gd`). That alone still
  clipped the row, so one or two cards wider than the band now stack as compact cards when that makes them
  fit (`FlyoutDrawer._fit_cards()`, `SettingCard.set_compact()`, `ScrollRow.set_stacked()`). The full cards and
  their widths are unchanged at 1920 and 2560 logical. Covered by `tests/test_ux22_catalog_settings.gd`.

### CR-084 — Removing a prop or a road leaves its inspector card on screen
- **Requested by:** integrator (UX4.1; UX1.2 report noted the prop case)
- **Status:** resolved (usability follow-up, 2026-12-20)
- **Resolution:** `PropField.remove_prop()` and `HUDRoot._on_roads_changed_selection()` clear a selection that no longer exists.

### CR-085 — `Convex decomposing failed!` prints to stderr during a normal planner bind
- **Requested by:** integrator (UX4.1 release walkthrough log and nested HV4.1 suite)
- **Status:** resolved (usability follow-up, 2026-12-20)
- **Resolution:** `LotTiler._convex_parts()` triangulates first and takes its fallback when a ring cannot be decomposed, so the engine call never fails.

### CR-086 — A new sandbox shows two different first moves at once
- **Requested by:** integrator (UX4.1 release walkthrough, `agent-runs/usability/wave-4/UX4.1.03-sandbox-start.png`)
- **Status:** resolved (usability follow-up, 2026-12-20)
- **Resolution:** `HUDRoot` hides the sandbox guide while the **Start here** checklist is on screen (`ScenarioHud.set_guide_allowed()`). Covered by `tests/test_ux31_onboarding.gd`.

### CR-087 — Additive seams for fitted neighbourhoods
- **Requested by:** integrator (usability follow-up)
- **Status:** resolved (2026-12-20)
- **Resolution:** additive only, every old call and save keeps working. `RoadNode.turnaround_m`
  (default 0, saved as `turnaround` only when set) and the batch row keys `a_turnaround` /
  `b_turnaround` carry a turning head. `WorldSnapshot.build(rect, own_plan = null)` leaves a
  revised plan's own streets out of the roads it adopts. `PlanEvaluator` adds `source: &"link"`
  edges (`g:link:<entry>`) that join an entrance to the road outside. A lot record carries
  `front_s`, the middle of its street front.

### CR-001 — One cents formatter in `core` for P0.1
- **Requested by:** lane C (P0.1)
- **Status:** resolved (lane C, P0.1)
- **Resolution:** `EconomyManager.format_cents()` is the single formatter
  (`core/EconomyManager.gd:190`); `ui/format.gd:7` delegates to it, so one grouping rule exists.

### CR-002 — `RoadService` stub cannot name `RoadSegment`/`RoadNode` before P1.2
- **Requested by:** lane C (P0.1)
- **Status:** resolved (lane R, P1.2)
- **Resolution:** every name is unchanged and the types are tightened: `get_segments()` returns
  `Array[RoadSegment]`, `get_nodes()` `Array[RoadNode]`, `get_segment()` `RoadSegment`
  (`systems/roads/RoadService.gd:39-58`). No caller moved.

### CR-003 — Additive helper methods used by later skills
- **Requested by:** lane C (P0.1)
- **Status:** resolved (lane C, P0.1 + P2.2 fix)
- **Resolution:** all additive helpers ship and are tested: `CommandStack.can_undo/can_redo/
  get_undo_count/get_redo_count/clear` (`core/CommandStack.gd:182-200`), `GridManager.snap_position`,
  `ToolBase.is_armed`, `EconomyManager.get_balance_cents`, `GameClock.advance`, `Ids.snapshot`,
  `ServiceLocator.unregister(key, service = null)` (`core/ServiceLocator.gd`). No frozen signature
  was renamed, and the `ServiceLocator` argument is optional, so one-argument calls stay valid.

### CR-004 — `Geom2D.ensure_upward()` cannot mutate a by-value index array
- **Requested by:** lane C (P0.1)
- **Status:** resolved (lane C, P0.1)
- **Resolution:** the void form writes back to `mesh_arrays[Mesh.ARRAY_INDEX]`
  (`core/Geom2D.gd:108`), and `upward_indices()` (`core/Geom2D.gd:127`) serves callers without a
  mesh-array container. `tests/test_contract.gd` asserts both.

### CR-005 — `SaveService.SAVE_VERSION` lives on the facade in P0.1
- **Requested by:** lane C (P0.1)
- **Status:** resolved (lane C, P2.2)
- **Resolution:** `data/SaveGame.gd:21` owns `CURRENT_SAVE_VERSION = 2` and
  `core/SaveService.gd:30` reads `SaveGame.CURRENT_SAVE_VERSION`, so the two cannot drift.
  `core/save/SaveMigration.gd:14` upgrades a v1 file in memory on load.

### CR-006 — World shell needs a stable accessor, optional-root seam and camera control surface
- **Requested by:** lane C/I (P0.2)
- **Status:** resolved (lane C/I, P0.2)
- **Resolution:** `scenes/WorldRefs.gd` is the accessor (`WorldRefs.current`, `get_layer_root()` at
  `scenes/WorldRefs.gd:31`), `Main.install_lane_root()` installs optional roots, and `RTSCamera3D`
  exposes `set_view`, `frame`, `zoom_by`, `clamp_focus` etc. Covered by `tests/test_scene.gd`.

### CR-007 — Camera XZ clamp applies to the pan target, not the derived eye
- **Requested by:** lane C/I (P0.2)
- **Status:** resolved (lane C/I, P0.2)
- **Resolution:** no signature change. `RTSCamera3D.clamp_focus()` (`systems/interaction/RTSCamera3D.gd:248`)
  clamps the pan target to ±240 m and the derived eye is only height-clamped; `tests/test_scene.gd`
  asserts the focus bounds, the elevation band, the pitch band and terrain clearance.

### CR-009 — "Faces up" was the right-hand normal; Godot's front face is the opposite
- **Requested by:** integrator (Wave 0 audit)
- **Status:** resolved (lane C, Wave 0)
- **Resolution:** `triangulate`/`ensure_upward`/`upward_indices` produce Godot-up triangles, and
  `Geom2D.faces_up()` (`core/Geom2D.gd:25`) plus `face_normal_y()` are the single winding test.
  `tests/test_contract.gd::test_geom2d_faces_up_matches_engine` anchors the sign to `PlaneMesh` and
  `SurfaceTool.generate_normals()`.

### CR-010 — Frontage needs the road edge's half-width and sidewalk width
- **Requested by:** lane Z (P1.3)
- **Status:** resolved (lane R, P1.2)
- **Resolution:** `query_edges_in_rect()` publishes `half_width` and `sidewalk_width` on every edge
  (`systems/roads/RoadNetwork.gd:156-157`); `side` keeps its meaning (`+1` = left of `a → b`).
  `ParcelTool` reads both (`systems/zoning/ParcelTool.gd:460,531`), and
  `tests/test_road_math.gd:774` pins the keys.

### CR-012 — `TerrainService` has no grading hooks for placed buildings
- **Requested by:** lane B (P1.4)
- **Status:** resolved (lane T, 2026-12-08)
- **Resolution:** `apply_grading()` / `undo_grading()` ship with an exact byte-snapshot undo
  (`systems/terrain/TerrainService.gd:203`). `PlaceBuildingCommand` levels the pad on execute and
  restores it on undo with no call-site change; billed and moved volumes agree on the billed
  lattice (`tests/test_grading_billed_and_moved_volumes_agree`).

### CR-015 — The HUD had no way to activate a lane tool (Lots was reachable only by a raw key)
- **Requested by:** lane Z (P1.3)
- **Status:** resolved (lane Z tile, lane H forwarding; P2.1 rail)
- **Resolution:** the Build sheet carries a Lots tile that derives `tool:parcel` from
  `FlyoutContent.tool_action_id()` (`ui/flyout/flyout_content.gd:115`), `FlyoutDrawer` emits a
  tile's action when it has no schema, `HUDRoot` forwards every `tool:` id, and `ParcelRoot` arms
  through `ParcelRoot.TOOL_ACTION` (`systems/zoning/ParcelRoot.gd:26`). The P2.1 cursor toolbar
  exists (`systems/interaction/CursorToolbar.gd:16`) and lists Select, Sample, Demolish and a
  disabled Paint; Lots stays on the sheet tile rather than the rail.

### CR-016 — Settings > Game cards should reach SaveService by signal, not by autoload call
- **Requested by:** lane C (P2.2)
- **Status:** resolved (lane H)
- **Resolution:** `HUDRoot._forward_game_action()` forwards `save`, `load`, `quit_menu` and
  `quit_desktop` on `EventBus.action_requested`, and SaveService answers them through
  `request_game_action()`. `tests/test_hud_binding.gd:392` pins the four ids; the quit cards still
  answer with a toast until the P5.x menu scene lands.

### CR-024 — One Bulldoze gesture is one undo entry only for props
- **Requested by:** lane I (P2.1 fix)
- **Status:** resolved (FU3) — option (a), an additive group API in lane C
- **Resolution:** `CommandStack` can group commits. Every `commit()` between `begin_group()` and
  `end_group()` is ONE undo entry, including a command another lane's owner commits while answering
  `EventBus.action_requested` (the signal is synchronous, so the owner's command lands in the open
  group). New additive functions: `begin_group(label: StringName)` (`core/CommandStack.gd:111`),
  `end_group()` (`:123`), `is_group_open()` (`:137`). `end_group()` pushes the group as one entry;
  `undo()` reverses the members newest first and `redo()` re-applies them in commit order; the stack
  emits `command_committed` / `stack_changed` once for the group and members emit neither; a nested
  `begin_group()` is refused with `push_error`; an empty group adds nothing; a member whose
  `execute()` fails rolls the earlier members back under `is_executing` and leaves the group open
  but empty; `undo()`/`redo()` return false while a group is open; `clear()` drops it; a group never
  merges into the previous entry. `DemolishTool` opens the group on press and closes it on release
  and around `demolish_in_polygon()` (`systems/interaction/DemolishTool.gd:164-176`), so one drag or
  marquee over props, roads, buildings and lots is one undo entry. Lanes R, B and Z needed no edit.
  Pinned by `tests/test_command_stack.gd:292` and
  `tests/test_interaction.gd:1130,1206,1309`. `DemolishGestureCommand` remains the group-less path
  for a direct `demolish()` call. The group API is frozen in contract §4 rule 9 as of v2.

### CR-026 — Wave 3 lanes had no lane root in `Main.LANE_ROOTS`
- **Raised by:** integrator, before Wave 3
- **Status:** resolved (integrator)
- **Resolution:** `scenes/Main.gd:23-25` installs `UtilityRoot.tscn`, `MetricsRoot.tscn` and
  `MobilityRoot.tscn`; each lane registers `&"utilities"`, `&"metrics"` and `&"mobility"` from its
  root. `tests/test_scene.gd` and contract §10 list them.

### CR-027 — `ToolBase.get_cost_preview()` does not define `valid` / `reason`
- **Requested by:** lane I (P2.1 fix)
- **Status:** resolved (integrator, v2 documentation)
- **Resolution:** the two optional keys are documented on the frozen
  `get_cost_preview()` in contract §6: `"valid": bool` (default true when absent) and
  `"reason": String` (empty when valid). No name changes; a tool that sets neither behaves as
  before. `ToolOptionsBar` tints the total red on `valid == false` and prints `reason`
  (`systems/interaction/ToolOptionsBar.gd`); `PropTool` (`systems/interaction/props/PropTool.gd:224`),
  `DemolishTool` and `UtilityTool` (`systems/utilities/UtilityTool.gd:103`) already set both.
  Lanes R, Z and B may set them where their preview can be invalid; that is optional follow-up,
  not a signature change.

### CR-028 — `MetricsService` has no way to receive traffic congestion
- **Requested by:** lane V (P3.3)
- **Status:** resolved (lane M, P3.2 fix)
- **Resolution:** `MetricsService.set_congestion(segment_id, saturation)`
  (`systems/metrics/MetricsService.gd:185`) stores a segment's saturation, marks that segment's
  neighbourhood dirty and skips a republish within 0.002. `MetricModels` uses the live value for the
  pollution road term when it has one. `MobilityRoot._publish_metrics()` calls it when present, so
  the feed is live. Frozen in contract §5c as of v2.

### CR-030 — `SaveService.unregister_provider()` could erase a newer provider's section
- **Requested by:** lane C (P3.4 fix)
- **Status:** resolved (lane C, P3.4 fix; lane U adopted)
- **Resolution:** additive optional owner —
  `unregister_provider(id: StringName, owner: Node = null)` (`core/SaveService.gd:86`). With
  `owner`, the id is erased only while it still points at that provider. `UtilityService` passes
  `self` (`systems/utilities/UtilityService.gd:55`), so the guard is in use; every one-argument
  caller keeps its behaviour. Pinned by
  `tests/test_save.gd::test_unregister_provider_only_removes_its_own_registration`, and frozen in
  contract §5b as of v2.

### CR-031 — id retired in the lane U / lane V renumber
- **Requested by:** nobody; this id was claimed twice during the P3.1/P3.3 fix pass
- **Status:** superseded
- **Why:** two parallel fix passes reached for `CR-031` at the same moment. They took `CR-033` and
  `CR-032` respectively and the shared id was left without an entry, while a comment in
  `tests/test_mobility.gd:501` still cites it.
- **Resolution:** the id is retired, never reused. This tombstone keeps the citation resolvable so
  a future lane cannot take `CR-031` for a third request.

### CR-032 — Two owners register the `&"traffic"` overlay id
- **Requested by:** lane V (P3.3 fix, B4)
- **Status:** resolved (lane M, P3.2 fix)
- **Resolution:** lane M dropped the id — `MetricConfig.overlay_specs()` lists five fields and no
  traffic (`data/MetricConfig.gd:147`), so only lane V registers `&"traffic"`. The metric field and
  `MetricsService.get_field(&"traffic")` stay. `MobilityRoot._claim_overlay_id()` is redundant but
  harmless.

### CR-033 — `EconomyManager` can only overwrite the hourly cash-flow figure
- **Requested by:** lane U (P3.1 fix)
- **Status:** resolved (lane C, P5.2)
- **Resolution:** the additive surface shipped in `core/EconomyManager.gd`: `add_hourly_cashflow(delta)`
  (`:38`), `set_hourly_cashflow_source(id, cents)`, `get_hourly_cashflow_source(id)` and
  `clear_hourly_cashflow_sources()`. The published `hourly_cashflow_cents` is the sum of the named
  sources plus one unattributed term that `set_hourly_cashflow()`/`add_hourly_cashflow()` write into;
  `set_hourly_cashflow()` keeps its exact old behaviour when no source exists. Two additive save
  keys (`cashflow_unattributed_cents`, `cashflow_sources`) keep a v1 section loading as one
  unattributed term. The municipal accrual entry point also shipped:
  `apply_budget_delta(delta_cents, reason)` (`:78`) — signed, one transaction and one
  `funds_changed` per call, and a negative delta may take the balance below zero. Frozen in
  contract §2 as of v2. Lane U needs no edit.

### CR-034 — `ScenarioDef` does not exist yet, so the agent budget has no owner
- **Requested by:** lane S1 (P4.1)
- **Status:** resolved (lane C/S, P5.1)
- **Resolution:** `data/scenarios/ScenarioDef.gd:32` owns `target_agents` (a
  `{visible, statistical}` Dictionary) and every shipped scenario sets it. S1 consumes it duck-typed
  in `SimService.configure_from_scenario()` (`systems/sim/SimService.gd:119`), which reads the field
  at `:122` and falls back to the ADR-007 suburb defaults when the object has no usable value.

### CR-035 — `SimService.get_table()` publishes the mutable `AgentTable` to Tier B
- **Requested by:** lane S1 (P4.1)
- **Status:** resolved (lane S1, P4.1)
- **Resolution:** `SimService.get_table() -> AgentTable` (`systems/sim/SimService.gd:185`) is the
  system-to-system seam, with the frozen rule that only a service reached through `ServiceLocator`
  may call it. The HUD keeps using `get_agent_row()`, `get_inspectable()` and the per-parcel
  aggregates; no widget under `ui/` calls `get_table()`.

### CR-036 — `ServiceLocator` needs a `&"sentiment"` key for the subjective layer
- **Requested by:** lane S3 (P4.3)
- **Status:** resolved (lane S3, P4.3)
- **Resolution:** `&"sentiment"` is owned by `systems/sim/sentiment/SentimentService.gd`, which
  declares `SERVICE_KEY := &"sentiment"` (`:26`), registers it in `_ready()` (`:95`) and unregisters
  in `_exit_tree()`. Every caller tolerates `null`. The key is in contract §9 as of v2.

### CR-037 — The HUD mounts `ui/CitizenCard.tscn` for a `&"citizen"` selection
- **Requested by:** lane S3 (P4.3)
- **Status:** resolved (lane H, P4.4 fix)
- **Resolution:** `HUDRoot._on_selection_changed()` mounts the scene on the first `&"citizen"`
  selection, caches the one instance, drives it duck-typed (`show_target` / `hide_card` /
  `layout_near`) and hides the generic `InspectorCard` (`ui/HUDRoot.gd:353-380`). Every other kind
  keeps `InspectorCard`, and a missing scene falls back to it behind a `ResourceLoader.exists()`
  guard. Covered by `tests/test_inspector.gd` (mount, both swap directions, fallback, resize). The
  card's action surface is narrower than the generic card's; CR-039 files the rest for lane S3.

### CR-038 — two writers publish the 1 Hz parcel sentiment rollup
- **Requested by:** lane S3 (P4.3)
- **Status:** resolved (lane S1, P4.1 fix; lane S3 half in P4.3 fix)
- **Resolution:** one writer — `SentimentService.publish_rollups()`
  (`systems/sim/sentiment/SentimentService.gd:485`). `SimService._publish_rollups()`, its counter
  and its `TICKS_PER_ROLLUP` constant are gone. `tests/test_sim_tier_a.gd` pins that two rollup
  intervals of `sim_tick` leave `MetricsService` untouched, and `tests/test_sentiment.gd` pins the
  mean and count lane S3 publishes.

### CR-040 — Wave 5 lanes had no lane root in `Main.LANE_ROOTS`
- **Raised by:** integrator, before Wave 5
- **Status:** resolved (integrator)
- **Resolution:** `scenes/Main.gd:27-28` adds `res://systems/scenarios/ScenarioRoot.tscn` and
  `res://systems/economy/EconomyRoot.tscn`; `tests/test_scene.gd` and contract §10 list them.

### CR-041 — `EconomyService` needs the `&"economy"` key and a frozen report shape
- **Requested by:** lane C (P5.2)
- **Status:** resolved (lane C, P5.2)
- **Resolution:** the service registers `&"economy"` in `_ready()`
  (`systems/economy/EconomyService.gd:75`, `SERVICE_KEY` at `:40`) and publishes the report the HUD
  renders (`:218`). The read surface is `report_ready`, `insolvency_started`, `get_last_report()`,
  `get_current_report()`, `is_insolvent()`, `get_deficit_days()`, `get_service_level()`,
  `take_loan(index)` and `get_loan_options()`; the report keys are `title`, `month`, `year`,
  `label`, `revenue_lines`, `expense_lines`, `revenue_cents`, `expense_cents`, `net_cents`,
  `opening_balance_cents`, `closing_balance_cents`, `deficit_days`, `insolvent`, `partial`, `hours`
  and `service_level`, with one line as `{"id": StringName, "label": String, "cents": int}`. The
  budget's save section is `&"budget"`, deliberately not `&"economy"`, because `&"economy"` is the
  core treasury's section id in `SaveService.CORE_PROVIDER_PATHS`. Frozen in contract §5c and §9 as
  of v2; `tests/test_economy_balance.gd` pins the shape.

### CR-042 — Nothing under `ui/` mounts `ui/economy/MonthlyReportCard.tscn`
- **Requested by:** lane C (P5.2)
- **Status:** resolved (lane H, P5.4)
- **Resolution:** `HUDRoot._build_economy_card()` (`ui/HUDRoot.gd:479`) mounts the scene behind a
  `ResourceLoader.exists()` guard and below the modal shade. The card opens and centres itself on
  the HUD's rect, connects to `EconomyService.insolvency_started` and answers
  `EventBus.action_requested(&"economy_report")`. The player path is Data > Budget > Monthly report
  (`FlyoutContent.budget_rows()`), which sends `launch:economy_report`. Pinned by
  `tests/test_hud_binding.gd::test_economy_report_is_reachable_from_the_data_sheet` and
  `::test_wave_five_lane_surfaces_mount_and_missing_scenes_fall_back`.

### CR-044 — The HUD does not mount the scenario panel or add scenario lines to the overview
- **Requested by:** lane C/S (P5.1)
- **Status:** resolved (lane H, P5.4)
- **Resolution:** `HUDRoot._build_scenario_hud()` (`ui/HUDRoot.gd:466`) mounts
  `res://ui/scenario/ScenarioHud.tscn` behind the `ResourceLoader.exists()` guard, below the modal
  shade; the scene is full rect with `mouse_filter = IGNORE` and hides its panel while `&"scenarios"`
  is absent. `_on_overview_requested()` appends
  `ScenarioHud.build_overview_lines(ServiceLocator.get_service(&"scenarios"))` and answers
  `Scenario: sandbox` when no service registers. Pinned by `tests/test_hud_chrome.gd` (both paths)
  and `tests/test_hud_binding.gd` (mount, picker, missing-scene guard).

### CR-046 — `ServiceLocator` needs a `&"scenarios"` key for the scenario service
- **Requested by:** lane C/S (P5.1)
- **Status:** resolved (lane C/S, P5.1)
- **Resolution:** `systems/scenarios/ScenarioService.gd` declares `SERVICE_KEY := &"scenarios"`
  (`:27`), registers it in `_ready()` (`:78`) and unregisters in `_exit_tree()`. The read surface
  is `get_active_def()`, `get_objective_rows()`, `get_objective_count()`, `get_completed_count()`,
  `is_scenario_complete()`, `get_catalog()`, `start_scenario()`, `start_sandbox()` and
  `get_summary_lines()`; every UI read is duck-typed and tolerates null. The key is in contract §9
  as of v2.

### CR-047 — Lane H accepts ownership of the P5.3 HUD hooks
- **Requested by:** lane H (P5.4 fix), reviewing lane C/A (P5.3)
- **Status:** resolved (lane H, P5.4)
- **Resolution:** no signature change. Lane H owns `HUDRoot._build_settings()`, `_build_audio()`,
  `get_settings()`, `get_audio_hooks()` and `_on_config_applied()`, plus the `display` key of
  `FlyoutContent.current_context()` and the `config` rows in `_game_rows()`.
  `tests/test_perf.gd` exercises the hooks through the public accessors.

### CR-048 — `UtilityService.get_nodes()` is not in contract §5c
- **Requested by:** lane C (P5.2 fix)
- **Status:** resolved (integrator, v2 documentation)
- **Resolution:** `get_nodes(service_id: StringName) -> Array[UtilityNode]` is frozen in contract
  §5c; it ships in `systems/utilities/UtilityService.gd:99` (insertion order, `[]` for an unknown
  service). `EconomyService._utility_node_count()` prices upkeep from it, and P5.2's fixture test
  pins a non-empty node set, so a rename in lane U now fails a test instead of silently deleting
  the upkeep line.

### CR-049 — Freeze the reason of the hourly import-bill transaction
- **Requested by:** lane C (P5.2 fix)
- **Status:** resolved (integrator, v2 documentation)
- **Resolution:** `IMPORT_REASON := "Utility imports"` is a public constant on `UtilityService`
  (`systems/utilities/UtilityService.gd:38`) and is frozen next to the `&"utilities"` entry in
  contract §5c. The hourly bill stays one `EconomyManager.deduct()` per in-game hour
  (`_bill_imports()`), and `EconomyService._tariff_reason()` reads the constant off the registered
  service without importing the lane.

### CR-051 — Building Creator HUD needs its own service key and a session surface
- **Requested by:** lane H (BC1.4)
- **Status:** resolved (lane H BC1.4, lane B BC2.1; frozen in contract §9 and §13 at v3)
- **Resolution:** `BuildingCreatorHudHost` owns `SERVICE_KEY := &"building_creator_hud"`, registers
  itself in `_ready()` and unregisters with the owner argument in `_exit_tree()`
  (`ui/building_creator/building_creator_hud_host.gd:22,67,78`). The session surface is
  `get_editor_snapshot() -> Dictionary`, `request_editor_action(action: StringName, payload:
  Dictionary = {}) -> bool` and `signal editor_state_changed()`
  (`systems/building_editor/BuildingStudio.gd:237,259,69`). `HUDRoot` mounts the host outside the
  district CanvasLayer and exposes `get_building_creator_host()`, `open_building_creator(session:
  Object) -> bool` and `owns_history_shortcuts() -> bool` (`ui/HUDRoot.gd:266,272,281`), and the
  district undo/redo handler stands down while a session is bound. No UI file imports a systems
  script; the two sides meet at the key. Pinned by `tests/test_bc14_hud.gd` and
  `tests/test_bc21_studio.gd`.

### CR-052 — The creator needs a lane-neutral lot-policy call
- **Requested by:** lane Z (BC1.5), consumer lane B (BC4.4, BC5.1)
- **Status:** resolved (integrator, Wave 3 to Wave 4 reconciliation)
- **Resolution:** ServiceLocator key `&"lot_policy"`. `systems/zoning/ParcelRoot.gd` declares
  `const LOT_POLICY_KEY := &"lot_policy"`, registers one stateless
  `BuildingLotPolicy.LotPolicyService` from `_register_lot_policy()` in `_ready()`, and unregisters it
  with the owner argument in `_exit_tree()`, so a departing root cannot erase a newer registration.
  The facade delegates `evaluate()`, `evaluate_for_growth()`, `zone_allows_use()` and `make_issue()`;
  the pure statics stay directly callable and every reader tolerates a missing key.
  `tests/test_bc15_policy.gd::test_the_zoning_root_registers_and_releases_lot_policy` loads the real
  `ParcelRoot.tscn` and pins the registration, the release and the owner guard (237 to 245
  assertions in that file). The key is in contract §9 as of v3.

### CR-053 — The HUD snapshot has no `settings` row, so the Studio card cannot retire
- **Requested by:** lane B (BC2.1), consumer lane H (BC4.5)
- **Status:** resolved (Building Creator Wave 4)
- **Why:** BC2.1 routes `set_property` for the authoring settings but publishes no `settings` array,
  so the only surface for snap, wall thickness, roof, facade, cutaway, isolate and the story
  operations is the Studio's own docked card. BC4.5's write grant is `ui/building_creator/**`
  only, so it cannot add the publisher; two chrome owners stay until one snapshot row exists.
- **Proposed signature:** one additive snapshot key, no signal change.
  `snapshot["settings"] = [{id: StringName, label: String, value: Variant, options: Array, control: StringName}]`
  where `control` is `toggle`, `select`, `stepper` or `button`. The intent already exists:
  `request_editor_action(&"set_property", {"property": StringName, "value": Variant})`.
- **State when filed:** unimplemented. `StudioSession.get_editor_snapshot()`
  (`systems/building_editor/BuildingStudio.gd:237`) publishes `session_mode`, `tool_id`, `catalog`,
  `issues`, `estimated_cents`, `apply_quote`, `can_apply`, `stories`, `selection`, `lot`,
  `snap_step`, `isolated`, `can_save`, `legacy_locked`, `legacy_reason` plus the history keys
  `can_undo`/`can_redo`/`dirty`; there is no `settings`. `_apply_setting_intent()` (`:572`) already
  accepts `roof`, `facade`, `wall_thickness`/`thickness` and `lot`/`lot_id`, and
  `ExteriorDraftHistory.bind_settings()` records each as one undoable entry.
- **Owner:** BC4.1 publishes the rows (`BuildingStudio.gd` is in its grant); BC4.5 renders them.
  Neither lane may add the key to the other lane's file.
- **Blocks:** BC4.5's live property values and the retirement of the Studio settings card. BC4.5 can
  still render fixtures for its own controls, but a live row has no source until this lands.
- **Blast radius:** lane B adds one key, lane H reads it; no frozen name moves.
- **Resolution:** Studio publishes settings, live feature controls, contextual actions, and the combined catalog in the existing snapshot. The session handles their intents through the existing dispatch method. HUD bindings render the controls and keep the legacy Studio surface available as a fallback.

### CR-054 — No draft-side history record for authored feature buckets
- **Requested by:** lane B (BC3.2 §6.1, BC3.5 F3); integrator, Wave 3 to Wave 4 reconciliation
- **Status:** resolved (Building Creator Wave 4)
- **Why:** every Wave 3 module returns feature rows and edit envelopes, but the draft has no public
  writer for one story's bucket. `ExteriorDraft.DRAFT_FEATURE_IDS` is `["site"]`,
  `get_draft_features()` returns a copy, and there is no `set_story_feature()`. The only writers are
  a whole-document `capture()`/`restore()`, which replaces the document per edit. So a curve, a pad,
  an access row, a link, a detach or an inserted story cannot be one reversible draft edit inside a
  single `begin_gesture`/`end_gesture`.
- **Proposed signature:** additive, two files.
  `func set_story_feature(story_id: StringName, bucket: StringName, rows: Array) -> bool` on
  `ExteriorDraft` (sanitises through the same primitive filter as `to_dict()`, marks the draft dirty
  once), plus `MassingHistory` as the plan-side record for the massing edits that emit no draft
  intent.
- **State when filed:** unimplemented. `systems/building_editor/ExteriorDraft.gd` has no setter;
  `ExteriorDraftHistory.apply_intent()` carries story, property and tool intents only. The plan-side
  record already exists: `MassingHistory` restores `before`/`plan` envelopes exactly (depth 100).
- **Owner:** none in Wave 4. BC4.1's grant lists `BuildingStudio.gd`, `BuildingStudio.tscn`,
  `StudioStructureTool.gd`, `StudioSelection.gd`, `StudioFeatureTools.gd` and
  `tests/test_bc41_tools.gd`; `ExteriorDraft.gd` and `ExteriorDraftHistory.gd` have no granted
  writer this wave. Integrator decision before launch: extend BC4.1's grant to those two files, or
  accept the capture/restore fallback (one whole-document restore per feature edit).
- **Blocks:** BC4.1's "one gesture, one undo entry" acceptance for feature edits and the
  node-editing half of BC4.5's inspector. BC4.2 merges the feature rows either way.
- **Blast radius:** lane B only; no frozen name moves.
- **Resolution:** Studio uses the existing draft capture/restore and gesture history to commit a feature edit as one reversible action. Linked height edits and feature workflows are covered by the BC4.1 suite.

### CR-055 — `MeshSurfaceSet` stores the opposite winding to Godot's front face (CR-009 context)
- **Requested by:** lane B (BC3.1 §6, BC3.2 §6.2, BC3.4, BC3.roof-detail review); integrator,
  Wave 3 to Wave 4 reconciliation
- **Status:** resolved (Building Creator Wave 4)
- **Why:** `MeshSurfaceSet.add_triangle()` and `add_quad()` align the right-hand cross WITH the
  requested normal (flip while `cross.dot(normal) < 0`). CR-009 established that Godot's front face
  is the NEGATED right-hand cross, so a face added with its visible normal is stored facing the other
  way: every generated shell and roof from `RoofGenerator.append_roof`,
  `WallMeshBuilder.append_wall` and `ExteriorAssembly`'s story mesh is inside-out. Three Wave 3
  modules shipped local winding-correct builders rather than edit a shared file outside their
  grants: `RoofSurfaceSet` (BC3.1), `SitePreview._Builder` (BC3.4) and `DetailSurfaceSet`
  (BC3.roof-detail fix).
- **Proposed change:** no signature change. Flip the test to `if cross.dot(normal) > 0.0` in both
  functions, or add an explicit winding mode that defaults to the corrected rule. Then retire the
  three local builders' duplicated rule and correct the stale header comment ("a reversed order is
  corrected").
- **State when filed:** unchanged. `systems/building_editor/MeshSurfaceSet.gd:24-25` and `:36-39` still
  flip on `< 0`. `BC3.5.report.md` records the sign as having moved to `> 0`; the source says
  otherwise, so that report is the stale side of the drift. Measured on this checkout with a
  headless probe that adds one quad with `Vector3.UP` and reads the committed triangle back through
  `Geom2D.faces_up()`: `PROBE quad_requested_up faces_up=false cross_y=1.0` — the stored front face
  points down.
- **Owner:** BC4.2 — `MeshSurfaceSet.gd` is in its write grant, and its acceptance (valid ArrayMeshes,
  no unnecessary overlap, matching material slots) needs the shared helper. The flip changes the
  visible side of every existing shell, so BC4.2 must re-run `test_building_math`,
  `test_bc21_studio`, `test_bc31_roofs`, `test_bc33_details`, `test_bc34_site` and both Studio
  acceptance scripts with it.
- **Blocks:** BC4.2's merge of roof, facade and detail surfaces into one assembly; nothing in BC4.1.
- **Blast radius:** lane B files only; the three local builders can drop their duplicated rule after
  the fix.
- **Resolution:** The shared accumulator uses Godot's front-face winding. Roof tests use that same convention. The independent assembly review inspected the upper roof surfaces in the windowed renderer.

### CR-056 — Parcel boundary transaction handoff
- **Requested by:** Building Creator Wave 4 integrator for BC5.1 and BC5.3.
- **Status:** resolved (Building Creator Wave 4).
- **Resolution:** Use the mounted lot_policy and ParcelBoundaryEdit for boundary operations. Staging is pure. A composite may refresh the fit before quoting and must handle the apply-time live fit check. The outer command owns the history entry and rollback. Warning acknowledgements identify the targets the player saw, and strict growth accepts no manual overrides. See the Wave 4 boundary repair report and tests.

### CR-058 — Creator lot commit notifications and road site-plan handoff
- **Requested by:** BC5.1, consumed by BC6.1 and BC6.4.
- **Status:** resolved (Building Creator Wave 5).
- **Resolution:** `ParcelManager.begin_batch()`, `end_batch(commit)`, `is_batching()`, and `get_parcel_revision(parcel_id)` are additive. Composite commands defer parcel publication until commit and restore parcel state before discarding a failed batch. Existing calls outside a batch keep their behavior.
- **Resolution:** `CurbSitePlanAdapter.prepare(road_service, request)` provides the pure quote and the `is_stale()`, `get_quote()`, `apply()`, and `revert()` seam over existing CR-057 methods. Undo reverses the owned plan only. `get_reason()` and `get_code()` expose specific refusals. `LiveLotQuote` publishes `site_stale`, `site_code`, `site_reason`, and `lot_revision` without changing existing keys.
- **Verification:** `test_bc51_transactions`, `test_bc51_curb_delta`, and `test_bc52_curb`. The mixed-use stock tower is admitted by the Commercial zone through the existing shared use table.

### CR-059 — Live-lot stale quote review
- **Requested by:** BC6.1, with the BC6.3 HUD consumer.
- **Status:** resolved (Building Creator Wave 6).
- **Resolution:** A target-lot change publishes a stale quote and labels a recoverable proposal `reviewable`. The existing Apply intent first refreshes the proposal without charging, then applies the displayed revision from the confirmation control. A stale site plan or unavailable target remains a hard block.
- **Verification:** `test_bc61_workflows`, `test_bc63_hud_workflows`, and the windowed player replay.

### CR-062 — Landscape mode, title screen and zoned communities (UX fix pass)
- **Requested by:** the user's UX bug list of 2026-12-10, applied by the integrator.
- **Status:** resolved (integrator, additive).
- **Resolution:** `GameState.Mode.LANDSCAPE` is appended (value 4), so saved and tested mode numbers keep their meaning; `GameState.MODE_ORDER` holds the bar and Tab order and `GameState.is_authoring_mode()` replaces the BUILD-only tool gates. Input action `mode_landscape` (key 5) is added. `Main.tscn` stays the main scene: a windowed start with no launch request redirects to `scenes/TitleScreen.tscn`, and `LaunchOptions` carries the choice back; tests and probes that instantiate Main see no change. `ParcelManager` gains zoned communities (optional `communities` save key, `communities_changed` signal, `enforce_communities`, which Main turns on for played districts). `RoadService.get_picker_variants()` publishes the road thumbnail rows; `road_pick:<id>` and `prop_pick:<id>` are new action ids. `RoadTool.get_option_specs()` now lists only mode, snap and angle (the test is updated); `set_option()` still accepts every cross-section id.

### CR-063 — Community Planner lane root in `Main.LANE_ROOTS`
- **Requested by:** integrator (CP0.1, Community Planner Wave 0)
- **Status:** resolved (integrator, CP0.1)
- **Why:** the planner session needs a lane root like every other system, and `Main` is the one writer of the fixed list.
- **Proposed signature:** `const LANE_ROOTS := [..., "res://systems/community/CommunityRoot.tscn"]`
- **Resolution:** the path is appended after the two Wave 5 roots (CP2.1 creates the scene). `Main.install_lane_root()` already skips a missing file quietly: `_instantiate_optional()` tests `ResourceLoader.exists()` before loading and returns `null` without a warning. No code change was needed for the skip.
- **Fallback used meanwhile:** none needed; the entry is inert until CP2.1.
- **Blocks:** CP2.1 mounts the session and HUD on this root.
- **Blast radius:** `scenes/Main.gd` and the lane-root expectation in `tests/test_scene.gd`.

### CR-064 — ServiceLocator keys for the Community Planner
- **Requested by:** integrator (CP0.1)
- **Status:** resolved (integrator, CP0.1)
- **Why:** five parallel lanes need the shared names fixed before any planner code exists.
- **Proposed signature:** `ServiceLocator.register(&"communities", registry)`, `register(&"community_planner", session)`, `register(&"community_planner_hud", host)`, `register(&"road_batch", batch)`
- **Resolution:** contract §9 reserves `&"communities"` (`CommunityRegistry`), `&"community_planner"` (the planner session), `&"community_planner_hud"` (the HUD host) and `&"road_batch"` (lane R's batch planner, registered by `RoadRoot`). All four are absent at boot in CP0.1 and are registered by their owners; `ServiceLocator.get_service()` already tolerates a missing key.
- **Blocks:** CP1.5, CP2.1, CP2.3.
- **Blast radius:** none in code; documentation names only.

### CR-065 — Lane P ownership and the Community Planner path table
- **Requested by:** integrator (CP0.1)
- **Status:** resolved (integrator, CP0.1)
- **Why:** Waves 1–5 run five-wide and need exactly one owner per path.
- **Resolution:** skills/10 §1 gains lane P with the DESIGN.md §10 path table: `data/community/**`, `systems/community/geometry/**`, `generation/**`, `editing/**`, `pipeline/**`, `preview/**`, `site/**`, `commit/**`, the session files and `CommunityRoot.tscn`. `ui/community/**` belongs to lane H, not P. Additions under `systems/roads/**` stay with R and under `systems/zoning/**` with Z. The operating manual is `skills/12-community-planner.md`.
- **Blocks:** every planner wave.
- **Blast radius:** documentation only; no existing lane loses a path.

### CR-066 — `P` opens the Community Planner in Community mode
- **Requested by:** integrator (CP0.1)
- **Status:** resolved (integrator, CP0.1)
- **Why:** the planner needs a keyboard entry and `P` is outside the frozen map.
- **Resolution:** `tool_id &"community_planner"` is reserved in skills/11 §9. `P` is added to the skills/11 §8 map and CONTROLS.md as a Community-mode-only binding handled inside `CommunityRoot`, like `ParcelRoot`'s `L`, so `project.godot` does not change. No InputMap action binds `P`, and `KEY_P` appears in no other script. `RoadTool.KEY_PROFILE` keeps `P` for profile cycling but is reachable only through `RoadRoot`'s input gate, which requires the road tool to be active **and** `GameState.is_authoring_mode()`; Community mode is not an authoring mode, so the two meanings cannot fire in the same mode. Any mode change that leaves an authoring mode also deactivates the active tool (`InteractionController._on_ui_mode_changed()`), so a road tool armed with `P` cannot survive into Community mode; `RoadRoot`'s no-controller fallback refuses the same input on the same condition. No production input change was needed for this reservation.
- **Verification:** `tests/test_cp01_baseline.gd` asserts no InputMap action uses `P`, `KEY_P` appears only in the road tool (and later `CommunityRoot`), and Community is not an authoring mode.
- **Blocks:** CP2.1 (the handler), CP2.2.

### CR-067 — Pre-approved additive Community Planner Wave 2 seams
- **Requested by:** integrator (CP0.1)
- **Status:** resolved (integrator, pre-approved for Waves 2–5)
- **Why:** a five-wide wave must not stop for a mid-wave contract request.
- **Resolution:** the additions below are approved exactly as `docs/community-planner/DESIGN.md` §10 and §12 state them. They are additive, no existing signature changes, and each owner keeps its lane (contract §14).
  - Lane R: the `&"road_batch"` surface `profile_table()`, `sample_draft_2d(a, b, is_curve, bulge)`, `plan(edges)`, `apply(edges)`, `revert(before_state)`, `reapply(after_state)`, plus the `&"alley"` road profile.
  - Lane Z: additive `ZoneParcel` fields `community_id`, `lot_key`, `frontage_dir`, `access_dir`, `garage`, `setbacks_m`, `pinned`; `ParcelManager.register_batch(parcels)`, `remove_batch(ids)`, `community_parcels(community_id)`, the first two atomic.
  - Save provider id `&"communities"` (`CommunityRegistry`). Zoning communities keep their home: `ParcelManager` continues to save them in its own `&"parcels"` provider under the optional `communities` key (CR-062); no existing API or save key moves.
  - `EventBus.action_requested` ids `tool:community_planner`, `edit_community`, `delete_community`.
- **Fallback used meanwhile:** readers tolerate a missing key and a null service.
- **Blocks:** CP2.1, CP2.3, CP2.4.
- **Blast radius:** lanes R and Z additions only; the `EventBus` signal itself is unchanged.

### CR-068 — Contract v4, additive only
- **Requested by:** integrator (CP0.1)
- **Status:** resolved (integrator, CP0.1)
- **Why:** the contract was already v3 when CP0.1 ran, and the names above need a version marker.
- **Resolution:** skills/01 is now v4. Every change since v3 is an addition: four ServiceLocator keys, the `CommunityRoot.tscn` lane root and §14's planner seam. No frozen name, parameter or return type was renamed or removed.
- **Blocks:** nothing.

### CR-069 — Planner session: step options, context routing, step keys and pending sections
- **Requested by:** lane P (CP3.6 integration)
- **Status:** resolved (integrator, CP3.6)
- **Why:** the six steps' controls are module options, not plan parameters, so the HUD's
  `set_param` ids (`brush_width_m`, `gap_width_m`, `gap_kind`, `access_mode`, `zone_category`,
  `zone_<category>_<param>`, `accept_suggestions`) were refused as unknown plan parameters;
  `context_action` had no route; `CommunityRoot` forwarded no keyboard events, so Del and `[`/`]`
  could not reach a step; and a pending `set_edges`/`set_entries`/`set_zone`/`remove_zone` was
  appended to the override list, which is not what those records mean.
- **Proposed signature:** no frozen signature changes; additions only:
  `CommunityPlannerSession.handle_key(event) -> bool`,
  `CommunityPlannerSession.replace_overrides(rows, label) -> bool`,
  `PlanEditModule.owns_option(id)`, `get_option_value(id)`, `get_context_actions(key)`,
  `handle_context_action(action, key)`, `handle_key(event)`,
  `PlanEvaluator.pending_snapshot(snapshot) -> Dictionary`, and the additive snapshot keys
  `step_options`, `access_suggestions`, `context_actions`.
- **Resolution:** implemented in this wave with no frozen signature change; every default keeps a
  module or caller written against v4 working unchanged. Evidence: `tests/test_cp36_integration.gd`
  (real session + real modules, one undo per gesture, stepped `set_param`/context/keys), the full
  suite (44,688 assertions, 0 failures) and `ui/community/dev/cp36_probe.gd` (`PROBE PASS`, two
  1600×900 captures under `agent-runs/community-planner/wave-3/evidence/`, panels and footer
  asserted above the district bar, resolved quote and counts after async delivery). skills/01 is
  v5 (§14.2, §14.4) and skills/12 §4/§5 document the additions.
- **Blocks:** nothing. Lane H may adopt `step_options`/`context_actions`/`access_suggestions` to
  stop hard-coding control ids; the HUD's current ids already work through the alias table.
- **Blast radius:** lane P (session, root, evaluator, editing modules) only; no other lane's call
  site changes, and every existing record, snapshot key and method keeps its meaning.

### CR-070 — Planner evaluator: optional cancellation token and incremental report
- **Requested by:** lane P (CP5.3)
- **Status:** resolved (integrator, Wave 5 documentation integration)
- **Why:** a preview worker superseded mid-pass had no channel from the main thread other than a
  new top-level result key (which `test_cp22_preview` compares) or a second shared registry; and
  the incremental path's counters had no stable public reader for tests/reports.
- **Proposed signature:** `static func evaluate(snapshot: Dictionary, previous: Dictionary = {},
  job: RefCounted = null) -> Dictionary`, where `job` exposes only `is_stale(revision: int) -> bool`
  (implemented by `PlanJob`); plus `static func incremental_report(result: Dictionary) -> Dictionary`.
- **Resolution:** documented in skills/01 v6 §14.5. `job == null` keeps the exact v5 behaviour and
  every existing 2-argument caller is unchanged. A cancelled pass returns the normal top-level key
  set with `cancelled: true`, empty collections, `ok: false` and `quote.total_cents = 0`; **normal
  results do not carry `cancelled`**, so consumers read `bool(result.get("cancelled", false))`.
  `RESULT_VERSION` stays 1. `incremental_report()` reads `timings_usec` only; `PlanGolden` and
  `test_cp22_preview` keep ignoring that bag, so cold and warm passes still compare equal. Evidence:
  `tests/test_cp53_perf.gd`, `tests/test_cp22_preview.gd`, the full suite on the settled tree.
- **Blocks:** nothing. `PlanJob.gd` stays inside the planner pipeline path.
- **Blast radius:** lane P (pipeline, preview) only; no frozen name, parameter or return type changes.

### CR-071 — Planner snapshot: first-run milestones
- **Requested by:** lane H (CP5.4; closes the proposed CR-5.4-A)
- **Status:** resolved (integrator, Wave 5 documentation integration)
- **Why:** onboarding tips inferred progress from `steps[].done`, counts and step order; a player
  who jumps steps could be shown a completed tip, and only the Area step ever reports `done`.
- **Proposed signature:** no signature change; three additive `get_planner_snapshot()` booleans.
- **Resolution:** `area_closed` = `plan.is_closed()`; `entry_accepted` = the plan has at least one
  entry; `pattern_chosen` = an explicit pick (a fresh plan starts `false`, a loaded or revision plan
  counts as authored, and undo/redo recompute it). `PlannerTips` reads them explicit-first and still
  falls back to the old keys when absent. Documented in skills/01 v6 §14.2 and skills/12 §4. CR-5.4-A
  is closed by this entry; no `tips` sub-dictionary is promised. Evidence:
  `tests/test_cp54_hud_polish.gd` (real session + fake snapshots).
- **Blocks:** nothing.
- **Blast radius:** lane H (HUD tips) reads optional keys; every existing snapshot consumer unchanged.

### CR-072 — Planner snapshot: site metadata and generator handoff
- **Requested by:** lane P (CP4.2/CP5.1)
- **Status:** resolved (integrator, Wave 5 documentation integration)
- **Why:** neighbour snapping, external-link resolution, road adoption and entry pairing had no
  published surface, so the HUD and the generator would each have rebuilt the world query.
- **Proposed signature:** `CommunityPlannerSession.get_site_metadata() -> Dictionary`; an optional
  `site` key in `get_planner_snapshot()` and in the generator snapshot; `params.adopted_edges` and
  `entries[].pair_id` on the generator snapshot.
- **Resolution:** documented in skills/01 v6 §14.2/§14.5 and skills/12 §4. `site` carries
  `boundary`, `neighbours`, `adoption`, `links`, `pairs`, `entries`, `ok`, `issues` as plain data and
  is deterministic for an equal plan/world. It is published only when there is something to say (a
  snapped neighbour, an adopted road or a linked/unlinked entry), so a plan with no neighbour, road
  or entry keeps its old byte-identical snapshot. Pairing is published on the site rows and, since
  CR-074, also persisted on `EntryNode.pair_id` (an old save loads it empty). Evidence:
  `tests/test_cp51_revise.gd`, `tests/test_cp42_site.gd`, `tests/test_cp61_release.gd`.
- **Blocks:** nothing. Pair persistence was closed by CR-074.
- **Blast radius:** lane P (session/site) and lane H (HUD may read `site`); existing callers unchanged.

### CR-073 — Planner revision surface and commands
- **Requested by:** lane P (CP5.1)
- **Status:** resolved (integrator, Wave 5 documentation integration)
- **Why:** revising a committed community needs to open the committed plan as a duplicate, keep the
  committed original as the diff base, and know which adopted road segments to keep; no frozen
  method expressed that, and `commit` had to route to a revise command instead of a new commit.
- **Proposed signature:** additive session methods `open_revision(source: CommunityPlan) -> bool`,
  `is_revision() -> bool`, `get_revision_base() -> CommunityPlan`,
  `adopted_segment_ids(source: CommunityPlan) -> Array[StringName]`; public classes
  `CommunityReviseCommand`, `DeleteCommunityCommand`, `CommunityRoadEdit`, `PlanDiff`, `PlanGolden`.
- **Resolution:** documented in skills/01 v6 §14.2/§14.5 and skills/12 §4. `open_revision()` marks the
  duplicate `is_committed = true` and keeps the committed original as `get_revision_base()`;
  `commit` routes to `CommunityReviseCommand` when `is_revision()`. No frozen name, parameter or
  return type is renamed or removed, and `CommunityTransaction`'s prepare contract is unchanged.
  Evidence: `tests/test_cp51_revise.gd` (254/0), `tests/test_cp41_commit.gd`.
- **Blocks:** nothing.
- **Blast radius:** lane P (session, commit commands); lane H uses the existing
  `request_planner_action`/snapshot surface only.

### CR-074 — Entry pair persistence and the zoning community row
- **Requested by:** integrator (CP6.1)
- **Status:** resolved (integrator, CP6.1)
- **Why:** a paired entry across a shared community edge lost its `pair_id` on save/load, so the
  generator re-paired from geometry after a reload. Separately, a commit registered community
  parcels but never created the zoning community row, so `ParcelManager`'s optional `communities`
  section (the second save provider, CR-062) stayed empty for a committed plan.
- **Proposed signature:** additive `EntryNode.pair_id: StringName` (serialised as `pair_id` in the
  entry row; old saves default to `&""`), and the commit/revision/delete commands call the existing
  `ParcelManager.add_community/remove_community/insert_community` with the plan's own id. No frozen
  signature is renamed or removed.
- **Resolution:** `CommunityPlannerSession._apply_pair_ids()` writes the derived pairing onto the
  plan entries when site metadata is rebuilt, so it survives a save. `CommunityTransaction` upserts
  `{id: plan.id, name, polygon}` before registering lots (and restores it on rollback/undo/redo);
  `CommunityReviseCommand` and `DeleteCommunityCommand` do the same. Evidence:
  `tests/test_cp61_release.gd` (pair round trip, two-provider save, ids, duplicates, empty save).
- **Blocks:** nothing.
- **Blast radius:** planner data/session and the planner commands; lane Z's manager methods are
  called as already published, not changed.

### CR-075 — Modes, keys and the community-first step gate (HUD v2 §8.1)
- **Requested by:** integrator (HV0.1)
- **Status:** resolved (integrator, HUD v2 Wave 0)
- **Why:** HUD v2 makes Build the first mode and Community an authoring mode; Data stops being a
  mode, `1`-`4` become Build/Community/Terrain/Settings, the lot tool becomes a Community tool, and
  the planner may not reach Streets (or any later step) before an entry is accepted. `GameState`,
  the input map and the planner session are frozen, so the change comes through this file.
- **Proposed signature:** `GameState.MODE_ORDER = [BUILD, COMMUNITY, LANDSCAPE, SETTINGS]`;
  `set_mode(DATA)` and a loaded `mode == DATA` land on COMMUNITY; `is_authoring_mode()` is true for
  BUILD, COMMUNITY and LANDSCAPE; InputMap `mode_build` = `1`, `mode_community` = `2`,
  `mode_landscape` = `3`, `mode_settings` = `4`, and `mode_data` keeps its action with no events;
  an additive `CommunityPlannerSession.get_preset_catalog() -> Array[Dictionary]` returning
  `{id, label, description, preview: PackedVector2Array}` in `PresetLibrary` order.
- **Resolution:** implemented in `core/GameState.gd`, `project.godot` [input],
  `systems/interaction/InteractionController.gd`, `systems/community/CommunityRoot.gd`,
  `systems/zoning/ParcelRoot.gd`, `systems/community/CommunityPlannerSession.gd` and
  `ui/flyout/flyout_content.gd`. Player and agent documentation: `skills/11` §8, `skills/12` §3,
  `CONTROLS.md`, `docs/community-planner/PLAYER-GUIDE.md`. `GameState.Mode` keeps its numbers, so a
  save written before HUD v2 still loads. Evidence: `tests/test_hv01_modes.gd`. The `skills/01`
  contract version bump lands with the wave-end integration commit, because that file is outside
  this prompt's write grant.
- **Blocks:** nothing.
- **Blast radius:** `core/` and `project.godot` (integrator); lane I (interaction shortcuts), lane Z
  (lot tool mode), lane P (P rule, step gate, preset catalog), lane H (the flyout tile in Wave 0;
  the full HUD rewrite follows in Wave 1).

### CR-076 — Build > Buildings items arm the placement tool (HUD v2)
- **Requested by:** integrator (HV4.1 walkthrough; owning prompt HV2.1, lanes H and B)
- **Status:** resolved (HUD v2; fix 2068f9f, reviewer check HV4.1.check.md)
- **Fixed on main** (2026-12-13): `building:<type>` now sends `tool:place_building:<blueprint_id>`
  and `BuildingRoot` arms `PlaceBuildingTool`; reviewer check passed (HV4.1.check.md).
- **Why:** a Build > Buildings item (`building:<type>`) carries a `ConfigSchemas.buildings` sheet,
  so pressing it opens a settings modal whose Apply reaches nothing (`HUDRoot._on_config_applied`
  only handles the display and audio sheets). No catalog path arms `PlaceBuildingTool`; the
  windowed walkthrough had to call `BuildingRoot.activate_place_tool()` directly
  (`agent-runs/hud-v2/wave-4/HV4.1.walkthrough.log`, step 4).
- **Proposed signature:** the item sends `tool:place_building:<blueprint_id>` (the existing
  `FlyoutContent.TOOL_ACTION_PREFIX` path, so ui/ still imports no system); `BuildingRoot` answers
  it off `EventBus.action_requested` with `activate_place_tool(StockBlueprints.find(id))`, falling
  back to `default_blueprint()`. Catalog rows come from the blueprint library (id, name, footprint)
  through the existing `building_types` context key.
- **Fallback:** My designs > New design opens the Studio, whose Place hands off to the same tool.
- **Blocks:** nothing.
- **Blast radius:** `ui/flyout/flyout_content.gd` (item action), `systems/building_editor/BuildingRoot.gd`
  (bus listener). No frozen signature changes.
- **Reviewer check:** passed 2026-12-13 (HV4.1.check.md): the tile sends the action and opens no
  sheet, a real BuildingRoot arms the tool with the row's design, and 282 + 1,166 + 239
  assertions pass.

### CR-077 — Lots tools Line, Merge and Split as step tools (HUD v2 §3)
- **Requested by:** integrator (HV3.1; owning lane P)
- **Status:** resolved (HUD v2; `tests/test_cp33_lot_edit.gd`, `tests/test_hv31_planner_columns.gd`)
- **Why:** PROPOSAL §3 lists Brush, Line, Merge, Split and Freeform in the planner's tools column
  for Lots. `LotEditModule` published only `mode` = brush | freeform; merge and split existed as
  context actions on a lot, and there was no line tool. The tools column therefore showed two
  tools.
- **Resolution:** `LotEditModule.MODES` adds `line`, `merge` and `split`. Line targets and drags
  one lot line; Merge takes two clicked adjacent lots through the existing `merge` context
  action; Split cuts the clicked lot into `split_parts`. `CommunityPlannerHud.TOOL_ICONS` gains
  the three icons, and its tools column leaves the resting `select` mode out, so the Lots column
  reads Brush, Line, Merge, Split, Freeform (PROPOSAL §3). Right-click Merge and Split still work.
- **Blocks:** nothing.
- **Blast radius:** `systems/community/editing/LotEditModule.gd`, `ui/community/community_planner_hud.gd`
  (three icons and the `select` filter), plus the two test suites.

### CR-078 — `SaveService` bus handler still acts on player save ids while the district HUD owns them
- **Requested by:** lane H (UX1.1 report, skills/01 §11)
- **Status:** resolved (UX4.1, 2026-12-20)
- **Resolution:** `core/SaveService.gd` gains `player_actions_owned_by_hud: bool = false` (`core/SaveService.gd:645`). `_on_action_requested()` returns early for `save_as`, `save`, `load`, `quit_menu` and `quit_desktop` while the flag is true (`core/SaveService.gd:649`); direct callers of `request_game_action()` and core-only tests keep the old behaviour. `ui/HUDRoot.gd` sets the flag true in `_enter_tree()` (`ui/HUDRoot.gd:169`) and false in `_exit_tree()` (`ui/HUDRoot.gd:646`). The detach/reconnect bridge (`_detached_save_callables`, `_detach_save_service_listener`, `_reconnect_save_service_listener`) is removed. Covered by `tests/test_ux11_game_menu.gd` and `tests/test_ux41_release.gd`.

### CR-079 — Utility lot hookup charges §250 per missing service (accepted interpretation)
- **Requested by:** lane U (UX1.5 report; UX1.5.check.md §7)
- **Status:** resolved (wave 1; accepted interpretation, confirmed at UX4.1 close-out)
- **Resolution:** `UtilityConfig.CONNECT_FEE_CENTS = 25_000` (`data/UtilityConfig.gd:127`) is charged once per missing service (maximum §750 for power, water and sewage) inside the undoable `ConnectUtilityCommand` group and refunded on undo or a failed command. The manual Utility tool still passes cost 0, so hand-laid lines stay free. `tests/test_ux15_utility_status.gd` covers the fee, the undo refund and the failed-connect refund. No code change was needed at UX4.1; the entry moves here from Open.

### CR-080 — `FlyoutContent` has no `GOTO_SERVICES` constant for Community > Services
- **Requested by:** lane H (UX3.1)
- **Status:** resolved (UX4.1, 2026-12-20)
- **Resolution:** `const GOTO_SERVICES: StringName = &"catalog:goto:community/services"` is added beside the other `GOTO_*` constants (`ui/flyout/flyout_content.gd:715`) and `StartChecklist.STEPS[3]["goto"]` uses it (`ui/onboarding/start_checklist.gd:93`). Covered by `tests/test_ux31_onboarding.gd` and `tests/test_ux41_release.gd`.

### CR-081 — `GameState.population` has no in-game writer
- **Requested by:** lane H (UX3.1)
- **Status:** resolved (UX4.1, 2026-12-20)
- **Resolution:** `SimService._sync_population()` calls `GameState.set_population(get_agent_count())` (`systems/sim/SimService.gd:100-101`). `SimService` connects its own `agents_changed` signal to it in `_ready()` (`systems/sim/SimService.gd:73-74`) and disconnects it in `_exit_tree()` (`systems/sim/SimService.gd:86-87`). Covered by `tests/test_ux41_release.gd`; the UX4.1 windowed walkthrough saw `sim agents=2 GameState.population=2`.

### CR-088 — Community ownership, lot designs and retirement of utility gameplay

- **Requested by** the player, superseding the utility flow in CR-080 and the open-land sandbox behavior.
- **Status:** resolved (2026-12-20). Implemented with existing public method signatures. The historical utility provider stays available to isolated compatibility tests. Main no longer mounts it.
- **Rule** [Community before lot, lot before building](COMMUNITY-FIRST.md). The district cannot accept a free-standing building. The template studio creates designs only. Street frontage defaults to internal streets exclusively whenever any exist.
- **Persistence** Configured plans carry optional `land_use` and `auto_grow` parameters. Existing unconfigured snapshots retain their original keys. Save loading checks ownership before replacing the district.

### CR-089 — Block Builder: one service key, one bus action, one blueprint field, one quote key

- **Requested by** the player (build mode in the manner of Townscaper and Tiny Glade, with every template editable in it).
- **Status:** implemented (2026-12-21). All additive; no frozen signature changed.
- **ServiceLocator key** `&"block_builder_hud"`: `ui/block_builder/block_builder_hud.gd` registers it; `BlockBuilder` binds its session to it by shape (`bind_session`, `unbind_session`).
- **Bus action** `&"block_templates"` opens the builder with the template shelf. `&"edit_shell"` now opens the Block Builder; `&"edit_live_lot"` still opens the Studio.
- **Data** `BuildingBlueprint.blocks: Dictionary`, empty for Studio designs and older saves; written to `to_dict()` only when non-empty.
- **LiveLotQuote** optional request key `anchor_transform` for `KIND_REVISION`: where the new outline is centred, so unchanged walls do not move.
- **BuildingRegistry** `set_hidden(id, hidden)`: rendering only; the builder hides a standing building while it draws the blocks in its place.

### CR-200 — Road plan lifecycle and data (C, R, I, T, H)

- **Status:** resolved (additive v13). ToolService coordinates road drafts for map input, controls, terrain and one district command. Existing tools without begin_road_plan continue unchanged. Outside Roads the snapshot is empty and intents return false. Missing providers block affected operations. No save fields change. See agent-runs/road-building/wave-2/WAVE-HANDOFF.md and tests/test_rb2_*.gd.

### CR-201 — Road plan tool intents and authored curve data (C, R, I, H)

- **Requested by:** lane R (RB3.2).
- **Status:** resolved (additive v14, road-building Wave 3).
- **Why:** H needs buttons and a keyboard path for Curve, Straighten, Finish and Cancel without importing systems; I needs curve intents and published authored-curve data for anchors and snap sources.
- **Signatures:** additive `ToolService.road_plan_tool_intent(action: StringName) -> bool` forwarding to the active tool's `curve_intent()`; `RoadSegment` optional `curve_version`, `curve_knots`, `curve_corners`, `curve_tangents`; additive trailing `curve: Dictionary = {}` on `RoadNetwork.plan_placement`; snapshot keys `guides`, `free`, `snap_source`, `curve`, `can_straighten`, `can_finish`, `bend_grip`, `grips`. Existing signatures and legacy saves unchanged.
- **Fallback:** none needed; implemented by C and R in this wave. Details: agent-runs/road-building/wave-3/RB3.2.interface.md and tests/test_rb3_*.gd.

### CR-202 — One-way profiles, lane interval data and lane-edit session (R, C, V, I, H)

- **Requested by:** lane R (RB4.2) with C, V, I and H.
- **Status:** resolved (additive v15, road-building Wave 4).
- **Why:** the outside plus adds, tapers, branches and merges a lane beside an existing road; traffic needs directed lane successors and the HUD needs a public preview snapshot.
- **Additive data:** `RoadProfile.one_way` (`0` two-way legacy default, `+1` forward, `-1` backward; written only when nonzero; legacy rows load two-way). `RoadSegment.lane_edits: Array[Dictionary]` (empty by default; rows carry stable `lane_id`, role, segment, side, arrival, host stations, widths and predecessor/successor IDs; saved only when non-empty and remapped across a split).
- **Additive facade:** `ToolService.road_lane_active()`, `road_lane_snapshot()`, `road_lane_begin(host_id, params)`, `road_lane_update(params)`, `road_lane_intent(action)` (continue, merge, toggle_arrival, flip, left, right, accept, cancel/remove) and `road_lane_commit()`. Outside a lane session the snapshot is empty and intents return false. `LaneEditCommand` is one reversible `EditorCommand` charging exact cents once; `RoadLaneEdit.plan/validate_plan/apply_plan/remap_for_split` is the pure model; `LaneGraph` adds `get_lane_ids()`, `get_lane_links()`, `get_lane_capacity()`, `get_lane_role()`, `get_lane_segment()`, `get_lane_movement_count()`, `get_allowed_movements()` and `find_lane_route()` while keeping aggregate edge queries compatible. `RoadLaneInput` exposes handle collection, 32 logical px hit testing, signed displacement, mode hysteresis and gesture state.
- **Fallback:** none needed; implemented by R, C, V, I and H in this wave. Details: agent-runs/road-building/wave-4/RB4.*.interface.md and tests/test_rb4_*.gd.

### CR-203 — Live lane input, parking approval, automatic site blocking and traffic lane links (C, R, Z, B, P, V, I, H)

- **Requested by:** lane C (RB5.1) with R, Z, B, P, V, I and H, closing the Wave 4 gaps accepted by Jared.
- **Status:** resolved (additive v16, road-building Wave 5).
- **Why:** lane widening must disclose and convert parking with consent, must block occupied, protected, community and entrance conflicts automatically, must run from the live 3D controller and HUD overlay, and traffic must consume lane successors.
- **Additive facade:** `ToolService.road_lane_intent` accepts `approve_parking`/`use_parking`; snapshot adds `parking_loss`, `parking_lost`, `parking_approval_required`, `parking_conversion`, `affected_sites`; `RoadLaneEdit.plan` accepts `accept_parking_loss`, `entrances` and `community_owned`, screens `ParcelManager` locked/community/occupied lots and `BuildingRegistry` overlaps, and blocks with named reasons. `ToolService.road_lane_handles(project, selected_id)` and `road_lane_changed_serial()` publish live handles and refresh ticks for `RoadLaneOverlay`. `InteractionController` renders/uses live lane handles from the 3D camera and starts/cancels lane gestures; `HUDRoot` mounts `RoadLaneOverlay`. `TrafficSim` consumes lane links via `sync_lane_strips`, `add_lane_trip(from, to, vph)`, `get_lane_flow`, `get_lane_saturation`, `get_lane_links`, `get_lane_delay_s` and `get_lane_trip_count`.
- **Fallback:** none needed; no frozen signature changed.

### CR-204 — Junction upgrades, phases, crossings and node record (C, R, V, I, H)

- **Requested by:** lane C (RB6.1) with R, V, I and H, road-building Wave 6.
- **Status:** resolved (additive v17, road-building Wave 6).
- **Why:** players upgrade a crossing in place (priority, signals, turns, stop line, compact roundabout) as one reversible edit while preserving manual movements and occupied sites.
- **Additive data:** `RoadNode.junction: Dictionary` (empty by default; saved only when non-empty and restored by `RoadNetwork.capture_state/apply_state`). Record holds version, preset, priority arm, manual turns, phases, crossings, stop line, ring radius, roundabout flag, arm IDs and movement IDs.
- **Additive facade:** `RoadJunctionEdit.plan(network, node_id, params)`, `validate_plan(network, plan)`, `apply_plan(network, plan)`, `remap_for_topology(node)`; `JunctionEditCommand` is one reversible `EditorCommand` charging exact cents once; `ToolService.road_junction_active()`, `road_junction_snapshot()`, `road_junction_changed_serial()`, `road_junction_begin(node_id, params)`, `road_junction_update(params)`, `road_junction_intent(action, value = null)` and `road_junction_commit()`. `JunctionOverlay` reads only the snapshot and sends intents; `HUDRoot.get_junction_overlay()` mounts it.
- **Fallback:** none needed; no frozen signature changed.

### CR-205 — Isolated traffic trials, schedules, queue measurement and display samples (C, V, R, H, C/S)

- **Requested by:** lane C (RB7.1) with V, R, H and C/S, road-building Wave 7.
- **Status:** resolved (additive v18, road-building Wave 7).
- **Why:** the player must replay a repeatable traffic test against the current layout and a draft without touching live district state, compare queues and spillback, preview lane changes at 1x or fast speed, and restore the session best.
- **Additive facade:** `TrafficTrial.make_schedule(network, params, live_trips)`, `validate_schedule(state, schedule)`, `simulate(state, schedule, ticks)`, `display_samples(state, schedule, progress_s, speed)` and `state_hash(state)`; `TrafficSim.get_trip_samples()` and `set_junction_records(records)`; `JunctionEditCommand` and `LaneEditCommand` unchanged. `ToolService.road_trial_active()`, `road_trial_snapshot()`, `road_trial_changed_serial()`, `road_trial_begin(params)`, `road_trial_update(params)`, `road_trial_intent(action)` (replay, fast, restore_best, apply, cancel/exit) and `road_trial_display_samples(progress_s, speed = -1.0)`; `road_junction_handles(project, selected_id)` and `road_junction_diagram(project, selected_id)` publish world-space diagram data. `JunctionOverlay.set_world_projection(project)`, `begin_stop_line_drag`, `drag_stop_line`, `end_stop_line_drag`, `get_diagram()`; `TrafficTrialOverlay` reads trial snapshots and samples only; `HUDRoot.get_traffic_trial_overlay()` mounts it. `RoadIntersectionBuilder.plan` reads the roundabout junction record for its pavement radius.
- **Fallback:** none needed; no frozen signature changed.

### CR-206 — Road workshop, three traffic challenges, automatic site discovery and community lookup (C, C/S, V, H)

- **Requested by:** lane C (RB8.1/RB8.2) with C/S, V and H, road-building Wave 8.
- **Status:** resolved (additive v19, road-building Wave 8).
- **Why:** the player needs a free road workshop and repeatable traffic challenges reachable without zoning gates, plus automatic driveway/entrance discovery and community street protection.
- **Additive data:** four new scenario files `road_workshop.json`, `market_street_turn.json`, `mill_gate.json`, `two_schools_one_hill.json`; the original six files keep their ids, types and checks. Objectives use existing `metric`, `budget`, `count`, `preserve` kinds with traffic metrics.
- **Additive facade:** `RoadLaneEdit.plan` adds `auto_entrances` (default true), `auto_entrances` result rows and automatic community parcel blocking with a revise-the-community reason; `RoadJunctionEdit.plan` names community parcels automatically; `ScenarioService.is_workshop_id(id)`, `is_workshop()`, `WORKSHOP_IDS` and traffic metric reads `traffic_delay` / `traffic_saturation` from live mobility data.
- **Fallback:** none needed; no frozen signature changed.
- **Wave 8 completion (v19):** `ScenarioDef` adds `content_version` and `challenge` (traffic fixture: ticks, seed, delay cap, minimum completion, route pairs, budget). `ScenarioService` adds `get_content_version`, `get_challenge`, `resolve_challenge_pairs`, `save_challenge_draft`, `get_challenge_draft`, `publish_challenge_result`, `get_challenge_record`, `retry_active`, `continue_in_free_build`, `get_last_workshop_source`; its save provider version is 2 and `migrate_state` passes version 1 sections through. Records and drafts are isolated per challenge id and content version; wrong-version entries are discarded on load. `ScenarioHud` adds a Road Workshop button, Retry button, picker labels ("Road workshop —", "Traffic challenge —"), optional dismissible/replayable hint control, and Retry / Edit again / Keep in free build completion actions, all through the scenario owner. Starting roads reuse an existing road node within 0.5 m so multi-road challenge layouts form real junctions.

### CR-207 — Road-building release gate (C, R, V, I, H)

- **Requested by:** release gate Wave 9.
- **Status:** resolved (release verification, no new frozen signature, v20).
- **Scope:** no production facade changes. Wave 9 adds release tests `tests/test_rb9_1_c.gd`, `tests/test_rb9_2_r.gd`, `tests/test_rb9_3_v.gd`, `tests/test_rb9_4_i.gd`, `tests/test_rb9_5_h.gd` and windowed board `tests/acceptance/road_building/rb9/`, plus `agent-runs/road-building/RELEASE.md` and Wave 9 reports.
- **Coverage:** catalog compatibility and six passing traces through real `ScenarioService`; 400-segment geometry rebuild (median 4.27 ms, p95 5.21 ms in this run), curved split upstream samples and full undo; traffic volume conservation, deterministic repeat scores, dynamic reroute, unserved route visibility and trial exit restoration; default Continue beside versus explicit Merge into lane, fresh-branch isolation, ring upgrade and exact undo; first-use wording for entry, hint, win actions and free build.
- **Fallback:** none needed. Known gaps stay recorded in RELEASE.md and WAVE-GATE.md.

### CR-208 — The way people really take (V)

- **Requested by:** lane V (BM11.5), build-mode Wave 11.
- **Status:** resolved (additive v21).
- **Why:** `get_sidewalk_path()` measures along the street network and cannot say whether a door, porch, fence or gate shuts somebody in.
- **Signatures:** `MobilityService.get_walk_route(from_xz: Vector2, to_xz: Vector2) -> Dictionary` with `reachable`, `blocked` (`&""`, `&"start"`, `&"destination"`, `&"no_way"`), `points` and `metres`.
- **Fallback:** none needed; `get_sidewalk_path()` and the simulation are unchanged. Details: agent-runs/build-mode/wave-11/BM11.5.interface.md.

### CR-209 — Bulldozer kinds, marks and reasons; planner hover and Delete (I, H, C)

- **Requested by:** lane I (BM11.7), build-mode Wave 11.
- **Status:** resolved (additive v21).
- **Why:** what is marked must be what goes, each kind must be choosable alone, and an access point needs its own card and Delete.
- **Signatures:** optional last parameter `without := {}` of `RoadClearance.removal_problem()`; `GhostPreview.show_removal(targets)` / `get_removal()`; `RemovalHighlight`, `RemovalRules.problem()` / `sort_out()`, `RemovableCommunity`; `DemolishTool` kind `communities`, `get_removal_targets()`; optional tool hooks `get_chip_options()` and `get_pointer_note()`; `InteractionController.get_note_anchor()`; `CommunityPlannerSession.is_drag_live() -> bool`; `CommunityRoot.resting_hover(hover)`; selection keys `kind_label` and action `hint`.
- **Fallback:** none needed. A back street within 6 m of a lot counts as its street, as before. Details: agent-runs/build-mode/wave-11/BM11.7.interface.md.

### CR-210 — Moving joined road nodes, in the road plan and in the planner (R, C, I, H)

- **Requested by:** lane R (BM11.6), build-mode Wave 11.
- **Status:** resolved (additive v21).
- **Why:** a player moves an end or a junction with a live picture of the road, at clean angles, as part of the draft.
- **Signatures:** `RoadPreview.view()`, `show_plan(graph, changed, ground, lift := 0.0)`; `RoadAngles` (`OPTIONS`, `STEPS`, `chosen`, `snap()`); `RoadNodeMove` (`locked()`, `is_loose()`, `anchors()`, `plan()`, `is_needed()`, `problem()`, `apply()`, `outlines()`, `lane_problem()`); `MoveNodeCommand`; `RoadMoveMeshes`; plan key `rows`; `road_plan_snapshot()` key `moves_nodes`; `RoadTool.get_view_key()`, `offers_lanes()`, `lanes_are_drawn` (false: lane handles are switched off); `RoadLaneInput.shown`; `RoadLaneOverlay.set_projection()` in place of `bind_camera()`, which had no caller; `StreetEditModule.get_shape_view()` keys `streets`, `guides`, handle kind `fixed`.
- **Fallback:** none needed; other plans run as before. Details: agent-runs/build-mode/wave-11/BM11.6.interface.md.

### CR-211 — Cheaper previews, the earlier road look, one drawer rebuild (B, R, T, V, H)

- **Requested by:** lanes B (BM11.2), R (BM11.8) and C (BM11.1), build-mode Wave 11.
- **Status:** resolved (additive v21).
- **Why:** drags must stay fluent, and the user chose the look the roads had before the road pack.
- **Signatures:** `BlockPlan.compile_preview()` (price and outline only, never saved or placed); optional `book` of `BlockMeshBuilder.build_on_ground()` (`PieceBook`); `RoadMeshBuilder.parking_slots()`, `parking_runs()`, `goes_on()`, `BAY_LENGTH_M` in place of `BAY_M`, optional `floors` of `drape()`; `SlabJoin.ease_ends()`, `keep_line()`, `on_street()`; optional `network` of `StreetHeights.joint_raise()`. The mesh surface "markings" is only the strip beside parked cars. `HUDRoot` rebuilds the drawer once per change, at the start of the next frame.
- **Fallback:** none needed; the save format is unchanged. Details: agent-runs/build-mode/wave-11/BM11.2.interface.md and BM11.8.interface.md.

### CR-212 — Added lanes, junction upgrades and traffic trials a player can open (B, R, H, V)

- **Requested by:** road-pack player-readiness task (build-mode Wave 11 follow-up).
- **Status:** resolved (additive v21).
- **Why:** added lanes were charged and used by traffic but never drawn; no player action opened the junction upgrade panel or traffic trials; visible labels printed raw ids and a bare decimal price.
- **Signatures:** additive `lane_plan` step accepted by `RoadDraft.stage()` (skipped by `RoadDraftCommand.validate()` clearance) and `RoadTool.stage_lane_plan(lane_plan)`; `ToolService.road_lane_commit()` stages that step while a road plan is open (outside a plan the immediate `LaneEditCommand` path is unchanged); `MeshSurface.vertex_colors`, `add_quad_colored()` and `add_triangle_colored()`; `RoadMeshBuilder.lane_metrics()` and `has_lane_edits()`, lane-aware `parking_slots()`, `build_street()` dispatching to the laned builder; `road_surface.gdshader` uniforms `lane_edits`, `zebra_width`, `edge_solid_left`, `edge_solid_right`; `RoadIntersectionBuilder.SURFACE_UPGRADE` and `_add_upgrade()` drawing signal heads, stop bars, yield triangles, the priority diamond, the roundabout ring line and the painted central island (kerb ring and grass centre); `JunctionOverlay.begin_pick()`, `cancel_pick()`, `is_picking()`, `get_pick_markers()`, `pick_junction()`, `arm_label()`; `TrafficTrialOverlay.open_panel()`, `close_panel()`, `is_panel_open()` and its Start, Stop, Compare, Fast, Replay, Apply draft and Close controls; Landscape > Roads tiles `launch:road_junction` and `launch:road_trial`; `HUDRoot._on_action_requested` answers both actions; `RoadRefresh._facts_of_node()` hashes `node.junction`; `RoadTool.lanes_are_drawn` defaults to `true`. The saved state shape is unchanged: `lane_edits` and `node.junction` were already serialized.
- **Fallback:** none needed; automatic junctions and streets without lane edits build the same mesh as before. Details: tests/test_cr212_player_ready.gd.

### CR-213 — Bulldozer removes Zone community areas (I, Z, H)

- **Requested by:** follow-up after build-mode Wave 11 (Jared's bulldozer task; the open item of BM11.7).
- **Status:** resolved (additive v21).
- **Why:** a zoned area made with the Zone community tool (`CommunityTool`, tool `&"community"`) could only be removed by that tool's own Erase mode. The bulldozer now marks it, says why it stays, and removes it with the same command.
- **Signatures:** additive `RemovableCommunity.zoned: bool`, `RemovableCommunity.of_zone(area: Dictionary)`, `RemovableCommunity.zone_at(xz: Vector2)`, `RemovableCommunity.ZONE_DELETE_ACTION := "delete_zone_community:%s"`; `CommunityCommand.delete_problem(p_manager, community_id) -> String` and `CommunityCommand.holds_lots(p_manager, community) -> bool` (one refusal rule for the command and the pointer); `EventBus.action_requested` id `delete_zone_community:<id>` answered by `ParcelRoot`, which commits `CommunityCommand.erase()`. `DemolishTool` kind `communities` picks a zoned area only when no planned community covers the point; kind chips are unchanged. No existing signature changes meaning and the save format is unchanged. Also fixes `CommunityTool.handle_pointer`: a mouse release now reads the drawn square before it clears `_dragging`, so the Zones > Paint zones tile commits the area on drag.
- **Fallback:** none needed. Details: agent-runs/build-mode/wave-11/BM11.7.interface.md.
