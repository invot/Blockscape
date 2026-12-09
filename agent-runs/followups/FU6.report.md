# FU6 — integrator bookkeeping: report

- Agent: Buffy (integrator bookkeeping), this checkout, 2026-12-09.
- Written: `docs/CONTRACT-REQUESTS.md`, `skills/01-architecture-contracts.md`,
  `tests/test_contract_requests.gd`, this report and the done file. No other file was edited.
  `systems/utilities/UtilityService.gd` needed no edit (see §4). Nothing under `ui/**` was touched
  (the uncommitted `ui/**` edits belong to another agent). No git command that changes files ran.
- Read first: `skills/10-agent-lanes-and-handoffs.md`, `skills/01-architecture-contracts.md`,
  `docs/CONTRACT-REQUESTS.md`, then the code each open CR names.

## 1. The inbox, reconciled

48 entries plus the `CR-000` format example. The file is now split so the section and the status
always agree: `## Open` holds only `open`/`accepted`, `## Resolved` holds everything else. Bodies of
resolved entries are compressed to the resolution with a `file:line` citation; the history that
still matters (what was asked, why) is kept in one line.

### Open — 15

| CR | Final status | Current state (file:line) |
|---|---|---|
| CR-008 | open | No `GameState.vitals`; `core/GameState.gd:8-13` holds mode/scenario/district/population only. HUD keeps stubs in `ui/vitals/vitals_module.gd:99`. |
| CR-011 | open | `data/ToolOption.gd:8-17` has no `enabled`; `RoadTool` still clamps `median_width`. |
| CR-013 | open | `RoadService` has no `get_profiles`/`get_profile_library`; `RoadProfileLibrary.gd:62` and `ui/world_read.gd:130` serve the sheet. |
| CR-014 | open | `systems/roads/RoadNetwork.gd:136` computes one sidewalk width per segment and writes it to both curbs (`:157`). |
| CR-019 | open | `get_provider_ids()` unimplemented; `OverlayService.gd:37-45` now has `has_provider`/`get_provider`/`get_group` (frozen in §5c). HUD catalogue still hard-coded. |
| CR-020 | open | `data/RoadSegment.gd` has no inspect method; wrapper `systems/interaction/RoadInspectTarget.gd:37`. |
| CR-021 | open | `ParcelManager` has no `quote_erase_refund_cents`; fee table at `systems/zoning/ZoneCommand.gd:27`. |
| CR-022 | open | No file answers `adopt_clip`; `EyedropperTool` only adopts props into `PropTool`. |
| CR-023 | open | `ui/flyout/flyout_content.gd:118` still opens `ConfigSchemas.detailing()`. |
| CR-025 | open | `core/ToolService.gd:28` guards `deactivate()` with `_active == null`; `get_active_tool()` at `:46` tests `_active != null` first. |
| CR-029 | open | No Utilities row in `tools_rows` (`ui/flyout/flyout_content.gd:112-118`). |
| CR-039 | open | `CitizenCard.show_target()` (`systems/sim/sentiment/CitizenCard.gd:60`) never reads `get_inspect_actions()`. |
| CR-043 | open | `EconomyService.get_service_level()` (`:296`) has no consumer. |
| CR-045 | open | `TerrainService` has no `apply_heightmap`; the preset still uses `get_canvas()` + `set_height_region()`. |
| CR-050 | open (new, from FU2) | Default save slot is still fixed (`core/SaveService.gd:33`, `core/save/SaveSlots.gd:11`). |

### Resolved — 33

| CR | Final status | Citation |
|---|---|---|
| CR-001 | resolved (lane C, P0.1) | `core/EconomyManager.gd:190`; `ui/format.gd:7` delegates. |
| CR-002 | resolved (lane R, P1.2) | Types tightened in `systems/roads/RoadService.gd:39-58`. |
| CR-003 | resolved (lane C, P0.1/P2.2) | `core/CommandStack.gd:182-200`, optional `ServiceLocator.unregister(key, service)`. |
| CR-004 | resolved (lane C, P0.1) | `core/Geom2D.gd:108` write-back, `:127` `upward_indices`. |
| CR-005 | resolved (lane C, P2.2) | `data/SaveGame.gd:21`, `core/SaveService.gd:30`, `core/save/SaveMigration.gd:14`. |
| CR-006 | resolved (lane C/I, P0.2) | `scenes/WorldRefs.gd:31`; `Main.install_lane_root()`; `tests/test_scene.gd`. |
| CR-007 | resolved (lane C/I, P0.2) | `systems/interaction/RTSCamera3D.gd:248`; `tests/test_scene.gd`. |
| CR-009 | resolved (lane C, Wave 0) | `core/Geom2D.gd:25`; engine cross-check in `tests/test_contract.gd`. |
| CR-010 | resolved (lane R, P1.2) | `systems/roads/RoadNetwork.gd:156-157`; read at `systems/zoning/ParcelTool.gd:460,531`. |
| CR-012 | resolved (lane T, 2026-12-08) | `systems/terrain/TerrainService.gd:203`. |
| CR-015 | resolved (lane Z + H, P2.1) | `ui/flyout/flyout_content.gd:115`, `systems/zoning/ParcelRoot.gd:26`; rail `CursorToolbar.gd:16` (Lots stays on the sheet tile). |
| CR-016 | resolved (lane H) | `HUDRoot._forward_game_action()`; `tests/test_hud_binding.gd:392`. |
| CR-024 | resolved (FU3) | `core/CommandStack.gd:111,123,137`; `DemolishTool.gd:164-176`; tests `test_command_stack.gd:292`, `test_interaction.gd:1130,1206,1309`. |
| CR-026 | resolved (integrator) | `scenes/Main.gd:23-25`. |
| CR-027 | resolved (documentation, v2) | Keys documented in §6; `UtilityTool.gd:103`, `PropTool.gd:224` set them. |
| CR-028 | resolved (lane M, P3.2 fix) | `systems/metrics/MetricsService.gd:185`; fed by `MobilityRoot._publish_metrics()`. |
| CR-030 | resolved (lane C, P3.4 fix) | `core/SaveService.gd:86`; adopted at `systems/utilities/UtilityService.gd:55`. |
| CR-031 | superseded | Tombstone kept so the stale citation in `tests/test_mobility.gd:501` resolves. |
| CR-032 | resolved (lane M, P3.2 fix) | `data/MetricConfig.gd:147` no longer lists `traffic`. |
| CR-033 | resolved (lane C, P5.2) | `core/EconomyManager.gd:38` cash-flow sources, `:78` `apply_budget_delta`. |
| CR-034 | resolved (lane C/S, P5.1) | `data/scenarios/ScenarioDef.gd:32`; read at `systems/sim/SimService.gd:119`. |
| CR-035 | resolved (lane S1, P4.1) | `systems/sim/SimService.gd:185`; rule documented on the method. |
| CR-036 | resolved (lane S3, P4.3) | `systems/sim/sentiment/SentimentService.gd:26,95`. |
| CR-037 | resolved (lane H, P4.4 fix) | `ui/HUDRoot.gd:353-380`. |
| CR-038 | resolved (lane S1, P4.1 fix) | `systems/sim/sentiment/SentimentService.gd:485` is the only writer. |
| CR-040 | resolved (integrator) | `scenes/Main.gd:27-28`. |
| CR-041 | resolved (lane C, P5.2) | `systems/economy/EconomyService.gd:40,75,218`. |
| CR-042 | resolved (lane H, P5.4) | `ui/HUDRoot.gd:479`. |
| CR-044 | resolved (lane H, P5.4) | `ui/HUDRoot.gd:466`. |
| CR-046 | resolved (lane C/S, P5.1) | `systems/scenarios/ScenarioService.gd:27,78`. |
| CR-047 | resolved (lane H, P5.4) | HUD hooks owned; `tests/test_perf.gd` uses them. |
| CR-048 | resolved (documentation, v2) | `systems/utilities/UtilityService.gd:99`. |
| CR-049 | resolved (documentation, v2) | `systems/utilities/UtilityService.gd:38`. |

### Folded in from the follow-up reports

- **FU2** — proposed `CR-050` (per-session save root). Filed verbatim under `## Open` with the
  next free id, 050. It was the only id free; FU1, FU4 and P6.2.fix proposed none.
- **FU3** — the CR-024 resolution pasted into the existing entry and marked `resolved (FU3)`; the
  entry moved to `## Resolved`. Its three new functions are now frozen in contract §4 rule 9.
- **FU1**, **FU4**, **P6.2.fix** — "Proposed CRs: none" in each report; nothing to fold in.

## 2. `skills/01-architecture-contracts.md` (v1 -> v2, additive only)

1. Header bumped to `(v2, FROZEN)` with a note that v2 adds names only; nothing renamed or removed.
2. §2 — new `EconomyManager` block: `add_hourly_cashflow()`, `set_hourly_cashflow_source()`,
   `get_hourly_cashflow_source()`, `get_hourly_cashflow_sources()`,
   `clear_hourly_cashflow_sources()`, `apply_budget_delta()` (CR-033), with the signed-delta and
   one-transaction-per-call rules.
3. §4 — new rule 9: the `CommandStack` group API `begin_group()` / `end_group()` /
   `is_group_open()` (CR-024), with the one-entry, ordering, rollback and refusal rules.
4. §5b — `unregister_provider(id, self)` and the optional owner (CR-030).
5. §5c — `OverlayService` gains `has_provider()`, `get_provider()`, `get_group()`; `MetricsService`
   gains `set_congestion()` (CR-028); `UtilityService` gains `get_nodes()` (CR-048) and
   `IMPORT_REASON` (CR-049); new `EconomyService` subsection with the `&"economy"` read surface
   (CR-041). The frozen `get_cost_preview()` (§6) now documents the optional `valid`/`reason`
   keys (CR-027).
6. §9 — the key table gains `&"sentiment"` (Wave 4), `&"scenarios"` and `&"economy"` (Wave 5).
7. §10 — the lane-root list is named as `Main.LANE_ROOTS`, 11 paths, verified against
   `scenes/Main.gd`.

No signature was renamed, re-signed or removed. The `[autoload]` block is untouched, so
`tests/test_architecture.gd::_contract_autoloads()` still reads the same 13 names.

## 3. Inbox guard — `tests/test_contract_requests.gd`

Added `test_section_and_status_agree()` plus two helpers (`_sectioned_entries`, `_status_word`).
It parses every `### CR-nnn` entry with its section and the first word of its `- **Status:**` line
and asserts:

- every entry has a status line;
- an entry under `## Open` says `open` or `accepted`;
- an entry under `## Resolved` does not say `open`;
- the parse really found entries (at least 40 parsed, at least 10 under each heading), so a parser
  break cannot pass the test vacuously.

Added `test_every_citation_points_inside_its_file()`: it extracts every `path.gd:line` (or
`path.gd:first-last`) citation from the inbox and asserts the file exists and the line or range is
inside it. A deliberately broken range (`data/ToolOption.gd:8-19` in a 17-line file) made it fail
with 1 failure, then the file was restored; the guard is not vacuous.

The file went from 55 to 158 assertions; all pass. The id-uniqueness and citation scans are
unchanged and still pass.

## 4. `UtilityService._exit_tree()` — already compliant, no edit

`systems/utilities/UtilityService.gd:54-55` already calls
`ServiceLocator.unregister(SERVICE_KEY, self)` and `SaveService.unregister_provider(SERVICE_KEY, self)`.
The owner-aware save guard is therefore in use, and the P3.4 fix report's "Still to adopt" note is
stale. (The prompt calls it an "overlay guard"; `UtilityService` registers no overlay provider —
`UtilityRoot.gd:44,57` owns the `&"utilities"` overlay, and `OverlayService.unregister_provider()`
takes no owner.) No change was needed and none was made, per the "only one change" limit.

## 5. Gates (real output, this checkout, final run)

```
$ bash scripts/check.sh
check: 241 scripts, 0 parse failures
check.sh: OK (project parse)
CHECK_EXIT=0

$ bash scripts/test.sh contract_requests
test_contract_requests.gd       158 assertions, 0 failures
tests: 158 assertions, 0 failures
test.sh: OK
CR_EXIT=0

$ bash scripts/test.sh architecture
test_architecture.gd            455 assertions, 0 failures
tests: 455 assertions, 0 failures
test.sh: OK
ARCH_EXIT=0

$ bash scripts/test.sh
...
tests: 27835 assertions, 0 failures
test.sh: OK
FULL_EXIT=0
```

No `test_hud_chrome.gd` / `test_perf.gd` layout assertion failed, although `ui/**` carries another
agent's uncommitted edits: `test_hud_chrome.gd` 457 and `test_perf.gd` 206 assertions, 0 failures.
The suite's stderr carries only the warnings the tests expect (malformed JSON fixtures, the
reentrancy `push_error`s, a duplicate lot id).

## 6. Known gaps (honest)

1. **`README.md` now states a stale count.** P6.2's fix wrote "31 entries under Open, 35 whose status
   says open"; after this pass it is 15 under Open (plus the `accepted`-free set) and 15 status-open
   entries. `README.md` is outside this run's write list, so it was not edited.
2. **Compressed history.** Resolved entries keep a one-line "why" and the resolution, not their
   original fallback discussion. That is deliberate for readability; the git history still has the
   full text.
3. **CR-027 is resolved as documentation only.** Lanes R, Z and B may still set `valid`/`reason` in
   their previews; that is optional follow-up, not a signature change.
4. **No windowed check.** This pass changes three text files and one test; there is no UI change and
   nothing visual to look at.
5. **The checkout is shared.** `git status` shows other agents' edits under `ui/**`, `systems/**`
   and `tests/**`; none were touched. The script count (241) is lower than recent reports (245-248)
   because other agents' scratch files came and went — not this run's doing.

## 7. Audit pass (after the first green run)

The auditor found seven wrong `file:line` citations and two contract nits. All were fixed and the
new citation test now guards the class:

- CR-015 `ui/flyout/flyout_content.gd:117` -> `:115` (the Lots tool tile, not Lot rules).
- CR-026 `scenes/Main.gd:24-30` -> `:23-25`; CR-040 `:31-33` -> `:27-28`.
- CR-034 `data/scenarios/ScenarioDef.gd:22` -> `:32` (`target_agents`).
- CR-024 `tests/test_interaction.gd:1304` -> `:1309`.
- CR-008 `ui/chrome/vitals_module.gd` -> `ui/vitals/vitals_module.gd:99`, and
  `core/GameState.gd:7-13` -> `:8-13`.
- CR-011 `data/ToolOption.gd:10-19` -> `:8-17`; CR-029 `ui/flyout/flyout_content.gd:114-118` ->
  `:112-118`.
- Contract §5c `get_loan_options()` now says `Array[Dictionary]`, matching
  `systems/economy/EconomyService.gd:302`.
- Contract §5 `query_edges_in_rect()` now lists the resolved CR-010 keys `half_width` and
  `sidewalk_width`.
