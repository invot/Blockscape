## CP4.4 follow-up — one accessible "Acknowledge all" for a long advisory list (lane H)

Follows the CP4.1 720p gate, which produced 30+ advisory acknowledgements in one modal.
Scope stayed inside the CP4.4 HUD grant; no git operations.

- Files edited: `ui/community/community_planner_hud.gd`,
  `ui/community/dev/cp44_probe_body.gd`, `tests/test_cp44_hud_review.gd`.
- Files created: this report and `CP4.4.followup.done`. Refreshed evidence in
  `agent-runs/community-planner/wave-4/evidence/`.

### What changed

- When `commit_confirm.advisories` has **more than one** row, the modal now renders a single
  `CheckBox` labelled **"Acknowledge all N advisories"** above the individual rows
  (`AcknowledgeAll`, tooltip "Ticking this acknowledges every advisory below").
- The individual checkboxes are untouched and stay independently toggleable; unticking one
  re-closes the gate. The collective box mirrors the list (ticked only while all are ticked).
- The hard block is unchanged: `_sync_confirm_gate()` still disables Commit until every advisory
  is acknowledged. A republished quote rebuilds the list, so both the individual boxes and the
  collective box come back unticked and Commit is blocked again.
- With exactly one advisory (every CP1.5/CP3.5 fixture) there is **no** collective control, so
  existing layouts are unchanged.

New public accessor: `CommunityPlannerHud.get_acknowledge_all_checkbox() -> CheckBox` (null when
there is zero or one advisory).

### Tests

Added to `tests/test_cp44_hud_review.gd`:

- `test_acknowledge_all_clears_every_advisory_and_the_gate` — 3 advisories: the control exists and
  states the count, starts unticked, Confirm blocked; one tick acknowledges all three and unblocks;
  unticking one row re-blocks and unticks the collective control; ticking again commits.
- `test_a_new_quote_resets_the_acknowledge_all_control` — an accepted confirm after a refused one:
  the changed quote rebuilds the list, the collective control is unticked and Confirm is blocked.

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` (all seven touched files, one at a time) | **0** each | no parse errors |
| `bash scripts/test.sh cp44_hud_review` | **0** | `tests: 124 assertions, 0 failures` |
| `bash scripts/test.sh cp15_hud` | **0** | `tests: 302 assertions, 0 failures` |
| `bash scripts/test.sh cp35_hud_panels` | **0** | `tests: 173 assertions, 0 failures` |
| `bash scripts/test.sh hud_binding` | **0** | `tests: 635 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | **0** | `tests: 813 assertions, 0 failures` |
| `bash scripts/check.sh` (whole project, before the breakage below) | **0** | `check: 469 scripts, 0 parse failures` |
| `bash scripts/test.sh` (whole project, before the breakage below) | **0** | `tests: 46135 assertions, 0 failures` |
| `"$(bash scripts/godot.sh)" --path . -s res://ui/community/dev/cp44_probe.gd` | **0** | `PROBE PASS cp44_hud_review_720p` |

**Shared-gate status at report time:** red from a parallel lane, not from these files.
`scripts/check.sh` reported 41–42 parse failures in
`systems/building_editor/{ApplyLotEditCommand,BuildingRoot}.gd`, `systems/utilities/*`,
`systems/zoning/{BuildingLotPolicy,CommunityCommand,CommunityOverlay,CommunityTool,DistrictBuildingGrowth,...}.gd`
and `systems/community/commit/CommunityTransaction.gd`. Retried once after 45 s: still 41.
All seven files this follow-up touches parse individually (exit 0 each) and the focused suites
above pass. The integrator's gate rerun is the authoritative one.

### Probe (windowed, 1280×720)

`ui/community/dev/cp44_probe_body.gd` now publishes three advisories and checks:

- initial state: three individual boxes + one collective box, collective unticked, **Confirm
  disabled**;
- one tick on the collective box enables Confirm;
- after the refused confirm (quote republished at revision 42): banner "The plan's cost changed",
  **Confirm disabled again**, collective box unticked again, new total `$15,000`.

Screenshots (refreshed): `cp44_720p_commit_modal.png` shows
"Acknowledge all 3 advisories" over the three rows and still fits 720p;
`cp44_720p_changed_cost.png` shows the same list reset and Confirm dimmed under the banner.

Still a fake session (the planner cannot commit through this lane), so this proves the HUD state
machine and layout, not a charged commit — same limitation as the main report.

### Remaining work

- The 30+ advisory list itself is a generator/site condition (CP4.2/CP4.3); the HUD now survives it
  but the modal will scroll only with the card's own height growth, so a very long list can exceed
  720p. A scroll container inside the modal is the next step if the count stays high.
- `PrimaryButton` still has no distinct `disabled` stylebox in `ThemeBuilder` (`ui/theme/**`,
  outside this grant): a blocked Confirm is functionally disabled but not strongly greyed.
- Proposed CR-C from the main report still stands: an accepted `keep_draft` should set the session
  inactive so the world is not left with a hidden open planner.
