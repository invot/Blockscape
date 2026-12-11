# CP0.1 — Reserve the planner lane, keys and seams: report

- **Outcome:** PASS. Serial integrator run on `main`, no branch, worktree, commit, tag or stash.
- **Scope:** reservations only; no planner code exists yet (`CommunityRoot.tscn` absent).

## Baseline (before edits, clean tree apart from two unrelated Studio acceptance edits)

| Command | Result |
|---|---|
| `bash scripts/check.sh` | `check: 367 scripts, 0 parse failures`, exit 0 |
| `bash scripts/test.sh architecture` | 644 assertions, 0 failures, exit 0 |
| `bash scripts/test.sh` | 38592 assertions, 0 failures, exit 0 |

Baseline was green, so the pack started.

## Files created
- `skills/12-community-planner.md` (122 lines: what the planner is, path table, invariants, seams, tests).
- `tests/test_cp01_baseline.gd` (+ generated `tests/test_cp01_baseline.gd.uid`).

## Files edited
- `scenes/Main.gd` — 12th `LANE_ROOTS` entry `res://systems/community/CommunityRoot.tscn`. No change to
  `install_lane_root`: `_instantiate_optional()` already returns `null` silently when
  `ResourceLoader.exists()` is false, so a missing scene is not an error.
- `docs/CONTRACT-REQUESTS.md` — CR-063 … CR-068 appended under `## Resolved` (see below).
- `skills/01-architecture-contracts.md` — bumped v3 → **v4** (v3 was already taken when this ran; the bump
  is additive), four keys in §9, §10 now says 12 paths, new §14 planner seam.
- `skills/10-agent-lanes-and-handoffs.md` — lane `P` row with the DESIGN §10 path table; `ui/community/**`
  added to the `H` exceptions (owned by H, not P).
- `skills/11-tools-and-input.md` — `P` in §8 (Community-only), mode-separation note, `&"community_planner"`
  in §9.
- `CONTROLS.md` — `P` row in Communities and the Road-tool `P` note.
- `skills/README.md` — skill 12 row. `AGENTS.md` §9 table row only.
- `tests/test_architecture.gd` — recursion proof (`data/scenarios/*.json`) and community-root coverage;
  no rule loosened (`ui/community/**` deliberately **not** an exception).
- `tests/test_scene.gd` — **out of grant, disclosed:** its hardcoded 11-path expectation had to gain the
  12th entry or the gate would be red; one line, test expectation only, no ownership claim.
- Uncommitted `tests/acceptance/studio_*.gd` edits were left untouched (other agent/user).

## Commands (after edits)

| Command | Result |
|---|---|
| `bash scripts/check.sh` | `check: 368 scripts, 0 parse failures`, exit 0 |
| `bash scripts/test.sh cp01_baseline` | 27 assertions, 0 failures, exit 0 |
| `bash scripts/test.sh architecture` | 651 assertions, 0 failures, exit 0 |
| `bash scripts/test.sh` | 38645 assertions, 0 failures, exit 0 |

Windowed: `godot --path . --quit-after 240` (title screen) exit 0, no output beyond the engine banner.
`godot --path . --quit-after 300 -- --no-title` (Main + all lane roots, CommunityRoot.tscn absent) exit 0,
no errors or warnings. No screenshot; visual planner behaviour is not verifiable yet.

## Interface handoffs (reserved for later prompts)

- `Main.LANE_ROOTS[11] == "res://systems/community/CommunityRoot.tscn"` (CP2.1 creates the scene).
- `ServiceLocator` keys: `&"communities"`, `&"community_planner"`, `&"community_planner_hud"`, `&"road_batch"`.
- Save provider id `&"communities"` (CommunityRegistry). Zoning communities stay in `ParcelManager`
  under its `&"parcels"` section's optional `communities` key (CR-062) — unchanged.
- `tool_id &"community_planner"`; `P` handled inside `CommunityRoot` like `ParcelRoot`'s `L`.
  `RoadTool.KEY_PROFILE` keeps `P`, reachable only via `RoadRoot`'s gate (road tool active **and**
  `GameState.is_authoring_mode()`; Community is not an authoring mode). Test asserts no InputMap action
  binds `P` and `KEY_P` appears only in `RoadTool.gd`.
- Pre-approved additive seams (exact signatures in contract §14 and CR-067): `&"road_batch"` surface +
  `&"alley"` profile (R), additive `ZoneParcel` fields and `register_batch` / `remove_batch` /
  `community_parcels` (Z), `EventBus.action_requested` ids `tool:community_planner`, `edit_community`,
  `delete_community`.

## Contract requests
CR-063 lane root · CR-064 four keys · CR-065 lane P ownership · CR-066 `P` in Community mode ·
CR-067 pre-approved Wave 2 seams · CR-068 contract v4. All recorded as resolved with their signatures.

## Known gaps / follow-ups
1. CP2.1 takes over `tests/test_cp01_baseline.gd`: its "keys unregistered" and "missing scene" assertions
   become inert once `CommunityRoot.tscn` exists; add registration tests there.
2. ~~`RoadRoot` does not deactivate the road tool when the mode leaves an authoring mode.~~ **Corrected
   by the CP0.1 review:** `InteractionController._on_ui_mode_changed()` already deactivates the active
   tool when the new mode is not an authoring mode, and `RoadRoot`'s no-controller fallback refuses the
   same input on the same condition. No change is needed; see `CP0.1.review-fix.report.md`.
3. Document and test the two-owner save story: `CommunityRegistry` (`&"communities"`) versus
   `ParcelManager`'s `communities` key inside `&"parcels"`; a save → load → save round-trip should show no
   duplicate zoning communities and no re-issued ids.
4. Add CP0.1's `tests/test_scene.gd` expectation (and any future shared test) to the prompt's write grant;
   it is a required edit that the grant omits.
5. Give lane P a named test prefix in the prompts (`tests/test_cp*.gd`) so parallel lanes do not collide.
6. `run_tests.gd` only discovers `tests/*.gd` (flat); planner tests must stay top-level, not in subfolders.

## Remaining work
Waves 1–5 (kernels, spine, editing, commit, revise) and CP6.1 release; the integrated windowed planner
check belongs to those waves.
