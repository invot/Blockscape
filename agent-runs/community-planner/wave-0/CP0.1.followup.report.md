# CP0.1 follow-up — test naming, grants, handoffs: report

- **Outcome:** PASS. Docs-only follow-up on `main`; no git operation of any kind, no file outside the
  four documents below touched.
- **Scope:** the six follow-ups from `CP0.1.report.md` §"Known gaps", resolved as three doc edits,
  one deliberate exclusion, and two written reports.

## 1. `skills/12-community-planner.md` — flat test naming and discovery

Added §6 "Naming and discovery" (6 lines) above the existing test-quality paragraph:

- Planner tests are flat `tests/test_cp<nn>_<topic>.gd` plus the generated `.uid`.
- `tests/run_tests.gd` discovers only top-level `tests/test_*.gd` and does not recurse, so a test in
  `tests/community/` never runs and its green result is meaningless.
- `test_cp*.gd` is lane P's prefix only; other lanes keep theirs, so parallel waves cannot collide.

Closes follow-up 5 (named prefix) and 6 (top-level only), in the file agents read before writing a
test rather than only in a prompt they may not re-read.

## 2. `docs/community-planner/prompts/CP0.1.prompt.txt` — grant amendment

- Write grant now ends `...; tests/test_cp01_baseline.gd; tests/test_scene.gd (its hardcoded
  LANE_ROOTS expectation only)`.
- Step 2a states that `tests/test_scene.gd` hardcodes the lane-root list, that its 12th-entry
  expectation is the whole permitted edit, and that it is no ownership claim.

Closes follow-up 4: the required edit is now in the grant, with the same one-line bound that was
actually applied (the CP0.1 report already disclosed it as out of grant).

## 3. `docs/community-planner/prompts/CP2.1.prompt.txt` — live-root registration handoff

- Write grant gains `tests/test_cp01_baseline.gd (the CP0.1 assertions invalidated by the live root
  only)`.
- The CommunityRoot bullet now names CP0.1's handoff explicitly: with the real scene present,
  `Main.LANE_ROOTS[11]` instantiates a node and boot registers what CP0.1 could only reserve, so the
  "keys unregistered at boot" and "missing scene is tolerated" assertions go inert. CP2.1 updates
  exactly those assertions to the live contract — four keys resolve after boot, SaveService has
  provider `&"communities"`, the reserved scene loads as the last lane root, freeing the root
  unregisters in `_exit_tree` — mirrors the coverage in `tests/test_cp21_session.gd`, and deletes
  nothing else.
- The test paragraph leads with live-root registration.

Closes follow-up 1 without leaving CP0.1's baseline test silently dead: ownership transfers to the
task that makes the assertions meaningful.

## 4. `docs/community-planner/prompts/CP6.1.prompt.txt` — two-owner save acceptance

- New step 4 in `tests/test_cp61_release.gd`: commit a plan, then save → load → save across both
  providers — `CommunityRegistry` under `&"communities"` and zoning communities under
  `ParcelManager`'s optional `communities` key inside `&"parcels"` (CR-062). Asserts:
  second serialization equals the first; both providers populated after load; committed ids are the
  same `Ids.next()` ids before and after (none re-issued, none dropped); no duplicate community,
  plan or parcel in either provider; the empty case (no plans) loads under both without inventing
  entries.
- Windowed step now also saves again after the reload and compares the second file with the first.
- Acceptance requires the round-trip explicitly, not just "all gates pass".

Closes follow-up 3. Follow-up 2 was **wrong**: `InteractionController._on_ui_mode_changed()` already
deactivates the active tool when a mode change leaves an authoring mode, and `RoadRoot`'s fallback
refuses the same input on the same condition. It is retracted here and corrected in
`CP0.1.review-fix.report.md`; nothing was filed because nothing is missing.

## Files

| File | Change |
|---|---|
| `skills/12-community-planner.md` | §6 naming/discovery block, 8 lines added, 122 → 130 lines |
| `docs/community-planner/prompts/CP0.1.prompt.txt` | grant + step 2a sentence |
| `docs/community-planner/prompts/CP2.1.prompt.txt` | grant, CommunityRoot handoff, test lead-in |
| `docs/community-planner/prompts/CP6.1.prompt.txt` | new step 4, renumbered windowed step, acceptance |
| `agent-runs/community-planner/wave-0/CP0.1.followup.report.md` | this file |
| `agent-runs/community-planner/wave-0/CP0.1.followup.done` | `PASS` |

No `.gd`, scene, resource or CR file changed; no UID sidecars generated (none needed).

## Verification

Docs only, so no GDScript gate can observe these changes; none was run and none is claimed. Checked
by read-back instead:

- `skills/12` is 130 lines, under the 150-line cap, and its new block sits inside §6 after the test
  commands, with the quality paragraph it qualifies.
- `CP6.1` step numbering is contiguous 1–6 with exactly one windowed step and one acceptance
  paragraph.
- `grep -rn "test_scene.gd" docs/community-planner/prompts/CP0.1.prompt.txt` shows the grant and the
  step 2a bound; `grep -n "two-owner\|save -> load -> save"` hits CP6.1 only.
- `git status --short` shows my four documents modified and `agent-runs/community-planner/wave-0/`
  untracked (this report and `.done`), and nothing else was touched by this round. The checkout also
  carries unrelated in-flight edits from other agents/user — `systems/building_editor/**`,
  `tests/test_bc71_release.gd`, `tests/test_zz_bc71probe.gd`, `tests/acceptance/studio_*.gd`,
  `systems/zoning/ParcelBoundaryEdit.gd` — left exactly as found and not mentioned as mine.

## Remaining work

Waves 1–5 and CP6.1 as before. The `RoadRoot` mode-exit item is retracted: the behaviour already
exists in `InteractionController`, so no input-lane prompt is needed.
