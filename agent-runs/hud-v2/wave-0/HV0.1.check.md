# HV0.1 reviewer check

2026-12-13. Read-only verification on `main`, HEAD `cd6a18a`. No product code and no test was
changed by this check; the one fix below is a line in the task's own report. Read:
`docs/hud-v2/prompts/HV0.1.prompt.txt`, `agent-runs/hud-v2/wave-0/HV0.1.report.md`,
`agent-runs/hud-v2/wave-0/HV0.1.check.prompt.txt`, `docs/hud-v2/PROPOSAL.md` §8.1, and the code and
docs named in the table. Logs (untracked): `agent-runs/hud-v2/audit/checks-hv01-hv31-2026-12-13.log`
(first pass) and `agent-runs/hud-v2/audit/checks-hv01-hv31-2026-12-13-after-fix.log` (second pass).

## Verdict

**PASS**, after one FAIL on the record. The first pass found every deliverable present and tested,
but the report's out-of-grant list was incomplete: the wave-0 commit changes one file outside the
grant that the report did not name. The report now names it, the four commands were re-run, and all
pass. Both passes are below.

## First pass — FAIL (before the fix)

- Cause: `git show --stat e0f17e5` lists `systems/zoning/ParcelManager.gd` — 13 changed lines, all in
  `load_state()`, which keeps a saved community ring when `add_community()` returns an empty id.
  The prompt's grant for zoning is `systems/zoning/ParcelRoot.gd (mode checks only)`, so ParcelManager
  is outside it. The commit message names the change ("keeps long arc rings … on reload"), but the
  report's "Files edited — outside the grant, on purpose" section names only
  `CommunityTransaction.gd`, so the task's own record was incomplete.
- Fix (paperwork only, same day): the report's out-of-grant section gained the
  `systems/zoning/ParcelManager.gd` bullet. No code and no test changed.
- Re-check: the four commands below, re-run after the fix, all exit 0 with the same counts.

## Deliverables

| # | Requirement (task prompt) | Status | Evidence |
|---|---|---|---|
| 1 | `MODE_ORDER = [BUILD, COMMUNITY, LANDSCAPE, SETTINGS]`; the enum keeps DATA | DONE | `core/GameState.gd:12`; enum at `:6` keeps `DATA = 2` |
| 2 | `set_mode(DATA)` and a loaded DATA save land on COMMUNITY; a save never stores DATA | DONE | `GameState.gd:24-36` (the clamp and the DATA map at `:28`), `:94-109` (load, `:98`); the suite asserts `save_state()["mode"]` is COMMUNITY |
| 3 | `is_authoring_mode` true for BUILD, COMMUNITY, LANDSCAPE | DONE | `GameState.gd:46-47`; five-mode test |
| 4 | `cycle_mode()` cycles MODE_ORDER only | DONE | `GameState.gd:38-40`; Tab test walks Build→Community→Landscape→Settings→Build |
| 5 | `[input]`: 1/2/3/4 = build/community/landscape/settings; `mode_data` eventless; B and Tab kept | DONE | `project.godot:119-146`: physical keys 49, 50, 51, 52; `mode_data` `events: []`; Tab 4194306; B 66 |
| 6 | The controller's shortcuts work with the new keys and a keyless action cannot error | DONE | `systems/interaction/InteractionController.gd:205-236`; `has_action` guards at `:217`, `:225`; the suite pushes real `InputEventKey`s and key 5 leaves Settings |
| 7 | P in Community opens the planner unless the road tool is active | DONE | `systems/community/CommunityRoot.gd:26` (`ROAD_TOOL_ID`), `:433-442`; the suite asserts both branches with a real `CommunityRoot` and a real road tool |
| 8 | The lot tool (L and tile) works in Community only, refuses elsewhere, drops on leaving | DONE | `systems/zoning/ParcelRoot.gd:211-217` (mode change drops it), `:239` (key gate), `:282-291` (key and tile share the gate); the suite covers Build refusal, Community arm, leave-and-drop, tile arm |
| 9 | Step gate: Area always; Access once closed; later steps and Review need one accepted entry; exact refusal | DONE | `systems/community/CommunityPlannerSession.gd:47-48` (`ENTRY_REFUSAL`), `:1594-1601` (`_step_enabled`), `:1606-1615` (refusals); the Esc cascade keeps `force`, stated in the report; the suite checks `[area, access]` → refusal text → all six after one entry → Review |
| 10 | `get_preset_catalog()` returns `{id, label, description, preview}` per preset in library order | DONE | `CommunityPlannerSession.gd:755-781`, preview from `thumbnail()` at `:784-806`; the suite compares every id to `PresetLibrary.ids()` and checks the row keys and the polyline type |
| 11 | The Lots tile moves from Build to Community > Communities | DONE | `ui/flyout/flyout_content.gd:302-303` (community rows); `build_tabs():126-248` keeps only the "Lot rules" config tile at `:136` |
| 12 | Docs: skills/11 §8, CONTROLS.md, skills/12, PLAYER-GUIDE, CR-075, CHANGELOG | DONE | `skills/11-tools-and-input.md:138-146`; `CONTROLS.md:24-28,104`; `skills/12-community-planner.md:68-70`; `docs/community-planner/PLAYER-GUIDE.md:13-15`; `docs/CONTRACT-REQUESTS.md:944` (CR-075 resolved); `CHANGELOG.md:60-63` |
| 13 | `tests/test_hv01_modes.gd` covers the prompt's list | DONE | 9 test functions: mode order and Tab, keys through the controller, DATA and a saved DATA, authoring modes, the P rule, the lot tool, the entry gate, the open boundary, the preset catalog |

## Commands, first pass and after the fix

| Command | First pass | After the fix |
|---|---|---|
| `bash scripts/check.sh` | exit 0 — `check: 519 scripts, 0 parse failures` | exit 0, same line |
| `bash scripts/test.sh hv01_modes` | exit 0 — `test_hv01_modes.gd 98 assertions, 0 failures` | exit 0, 98/0 |
| `bash scripts/test.sh architecture` | exit 0 — `879 assertions, 0 failures` | exit 0, 879/0 |
| `bash scripts/test.sh contract_requests` | exit 0 — `239 assertions, 0 failures` | exit 0, 239/0 |

Context: the full gate in `agent-runs/hud-v2/final-gate.md` (same tree, `cd6a18a`) is green —
104 files, 53,958 assertions, 0 failures.

## Report claims checked

- "98 assertions" — true today. The report's `check.sh` 503 scripts and the then-red cp53/cp55
  assertions are its run's numbers; later waves raised the count to 519 and closed both tests.
- The windowed probe (`HV0.1.probe.gd`, 308 lines) and the five `HV0.1.*.png` screenshots exist. I did
  not re-run the windowed probe; the headless suite covers the same rules.
- The report's gap 3 (old bottom bar) is closed by Wave 1: the region suite asserts the four mode
  buttons (`tests/test_hv11_regions.gd:124-150`). Gap 4 (the picker on DATA) is closed too: the
  picker now opens from the View panel's dropdown (`test_hv11_regions.gd:209-229`), and
  `ui/HUDRoot.gd` no longer mentions DATA.
- The report's gate-repair paragraph describes the commit side; the load side is the ParcelManager
  bullet added by this check. The out-of-grant list is now complete.

## Lane

- In grant: `core/GameState.gd`, `project.godot` [input], `InteractionController.gd`,
  `CommunityRoot.gd`, `ParcelRoot.gd`, `CommunityPlannerSession.gd`, `flyout_content.gd` (one tile),
  the six docs, `tests/test_hv01_modes.gd`, and the named legacy tests.
- Out of grant, now recorded in the report: `systems/community/commit/CommunityTransaction.gd` (gate
  repair; HEAD did not parse), `systems/zoning/ParcelManager.gd` (gate repair, load side) and
  `tests/test_inspector.gd` (asserted the retired rule; not in the prompt's test list).
- The named legacy tests the report changed all assert the old mode order, keys or step gate, which
  the prompt allows. `tests/test_inspector.gd` is outside that list and is recorded above.
  `skills/01`'s version bump stays deferred to the wave-end commit, as the report says.

## Verdict

**PASS.** Every deliverable is in place and tested (98/0, with `check.sh`, architecture and the
contract suite green), the lane deviations are now all recorded, and the report's claims match the
tree. The first pass failed on the incomplete out-of-grant list; the fix was a report line, and the
re-check passed.
