# HUD v2 pack — status audit

Read-only audit, 2026-12-12. Working tree: `D:\projects\Blockscape`, branch `main`, one worktree.
No source file, test, commit, tag or branch was changed. Scratch output is under
`agent-runs/hud-v2/audit/` only.

**Pack documents read:** `docs/hud-v2/README.md` (the pack README), `docs/hud-v2/PROPOSAL.md`
(§1, §2, §6, §8), `docs/hud-v2/prompts/HV*.prompt.txt` (all nine), `docs/community-planner/README.md`
("Running a wave with Freebuff"), `agent-runs/hud-v2/` (reports, done markers, logs, screenshots,
`mkcheck.sh`).

**A file the prompt names does not exist:** `agent-runs/hud-v2/README.md`. The pack README lives at
`docs/hud-v2/README.md`; `agent-runs/hud-v2/` holds only `mkcheck.sh` and the wave folders. Every
other named file exists: `docs/hud-v2/PROPOSAL.md`, the nine prompts under `docs/hud-v2/prompts/`,
`docs/community-planner/README.md`, `agent-runs/hud-v2/mkcheck.sh`, and all five wave folders.

**Headline:** all nine tasks have their code on `main`, and **every gate is green on this tree**
(`check.sh`, the full `test.sh` and `architecture`, and the per-task suites for all nine). The pack
is tagged through Wave 4. The **bookkeeping is not complete**: Wave 1 has no report and no done
marker for any of its five tasks, Wave 2 has no report or done marker, and `HV0.1.done` is an empty
file. No task has a reviewer check (`<id>.check.md`) — `mkcheck.sh` generated
`HV0.1.check.prompt.txt` but no check was ever run. The working tree is dirty with an editor rewrite
of `project.godot` and nine `.import` files that must not be committed.

---

## 1. HV0.1 — Wave 0, modes, keys, Community authoring, community-first gate

**State: DONE AND TESTED, but the done marker is empty.**

- Report: yes — `agent-runs/hud-v2/wave-0/HV0.1.report.md`.
- `.done`: the file exists and is **0 bytes**. It says neither PASS nor FAIL. (Committed in `e0f17e5`
  as an empty file.)
- Files the prompt names are on `main` at HEAD `c5eb579`:
  `core/GameState.gd` (`MODE_ORDER = [BUILD, COMMUNITY, LANDSCAPE, SETTINGS]`; DATA lands on
  Community; `is_authoring_mode` includes Community), `project.godot` `[input]`
  (`mode_build` 49, `mode_community` 50, `mode_landscape` 51, `mode_settings` 52, `mode_data` no
  events, `mode_cycle` Tab, `mode_build_last` B), `systems/interaction/InteractionController.gd`,
  `systems/community/CommunityRoot.gd` (`ROAD_TOOL_ID`), `systems/zoning/ParcelRoot.gd`,
  `systems/community/CommunityPlannerSession.gd` (`ENTRY_REFUSAL`, step gate, `get_preset_catalog()`),
  `ui/flyout/flyout_content.gd` (Lots tile in Community), the docs and `tests/test_hv01_modes.gd`.
- Test: yes, and it passes — `bash scripts/test.sh hv01_modes` → `98 assertions, 0 failures`, exit 0.
- Lane note: the wave-0 commit also changed `systems/community/commit/CommunityTransaction.gd` and
  `systems/zoning/ParcelManager.gd`, both outside HV0.1's write grant. The report names the first as
  an integrator gate repair; `ParcelManager.gd` is not mentioned there. Both are on `main`.
- `agent-runs/hud-v2/wave-0/gate.test.log` (17:49) records 8 failures (`test_hud.gd`,
  `test_hud_binding.gd`, `test_hud_chrome.gd`, `test_inspector.gd`, `test_interaction.gd`,
  `test_music.gd`, `test_perf.gd`, `test_cp53_perf.gd`). That log is from a later gate run with
  Wave 1 work in the tree, not from HV0.1 itself. All eight pass at HEAD.
- The report's "known gaps 1 and 2" (`test_cp53_perf` golden, `test_cp55_invariants` round trip)
  are **stale at HEAD**: both suites pass now (53,253 assertions, 0 failures). Wave 1's cp53
  re-baseline and the Wave 3 gate fix closed them.

## 2. HV1.1 — Wave 1, HUD regions

**State: PARTIAL — code and test are on `main`; no report, no done marker.**

- Report: **missing**. `.done`: **missing**.
- Files on `main` (committed by the user in `cb3f63c "updates to hud"`, not by the task's own run):
  `ui/chrome/view_panel.gd`, `ui/chrome/tool_strip.gd`, `ui/chrome/money_panel.gd`,
  `ui/chrome/status_panel.gd`, `ui/chrome/toast_stack.gd`, `ui/chrome/bottom_bar.gd`,
  `ui/chrome/mode_switcher_module.gd`, `ui/minimap/mini_map_module.gd`, `ui/HUDRoot.gd` (+211
  lines), `ui/HUDRoot.tscn`, `ui/format.gd`, `ui/theme/tokens.gd`.
- Test: yes — `tests/test_hv11_regions.gd` (381 lines), and it passes:
  `bash scripts/test.sh hv11_regions` → `146 assertions, 0 failures`, exit 0.
- Screenshots: `agent-runs/hud-v2/wave-1/HV1.1.build.png`, `HV1.1.picker-1280.png`,
  `HV1.1.planner-1920.png`; log `HV1.1.test.log` (its own run ended `1 failures`, the cp53 golden).

## 3. HV1.2 — Wave 1, polygon, rectangle and circle outline tools

**State: PARTIAL — code and test are on `main`; no report, no done marker.**

- Report: **missing**. `.done`: **missing**.
- Files on `main` (commit `46d6e58`): `systems/community/editing/AreaEditModule.gd` (+152),
  `systems/community/CommunityRoot.gd` (+50, the `planner:new:<shape>` answers),
  `systems/community/pipeline/StreetOverrides.gd`.
- Test: yes — `tests/test_hv12_outline_tools.gd` (289 lines), and it passes:
  `bash scripts/test.sh hv12_outline_tools` → `61 assertions, 0 failures`, exit 0.

## 4. HV1.3 — Wave 1, sliver lots, grouped advisories, no internal ids

**State: PARTIAL — code and test are on `main`; no report, no done marker.**

- Report: **missing**. `.done`: **missing**.
- Files on `main` (commit `46d6e58`): `systems/community/generation/LotTiler.gd` (+155, sliver
  merge), `systems/community/commit/ValidationGates.gd` (+118, groups), `test_cp53_perf.gd` and
  `test_cp52_feel.gd` adjusted.
- Test: yes — `tests/test_hv13_commit_quality.gd` (124 lines), and it passes:
  `bash scripts/test.sh hv13_commit_quality` → `184 assertions, 0 failures`, exit 0. Probe:
  `agent-runs/hud-v2/wave-1/HV1.3.sliver_probe.gd`.

## 5. HV1.4 — Wave 1, tool strip support, retire the cursor toolbar

**State: PARTIAL — code and test are on `main`; no report, no done marker.**

- Report: **missing**. `.done`: **missing**.
- Files on `main` (commit `46d6e58`): `systems/interaction/ToolOptionsBar.gd` (+35, dock),
  `systems/interaction/InteractionRoot.gd`.
- Test: yes — `tests/test_hv14_tools.gd` (89 lines), and it passes:
  `bash scripts/test.sh hv14_tools` → `17 assertions, 0 failures`, exit 0.

## 6. HV1.5 — Wave 1, planner labels and lot preview

**State: PARTIAL — code and test are on `main`; no report, no done marker.**

- Report: **missing**. `.done`: **missing**.
- Files on `main` (commit `46d6e58`): `systems/community/preview/DimensionLabels.gd` (180 changed,
  pill + collision + clamp), `systems/community/preview/OverlayLayers.gd`,
  `systems/community/preview/label_pill.gdshader`.
- Test: yes — `tests/test_hv15_preview.gd` (90 lines), and it passes:
  `bash scripts/test.sh hv15_preview` → `22 assertions, 0 failures`, exit 0.

## 7. HV2.1 — Wave 2, the column catalog

**State: PARTIAL — code and test are on `main`; no report, no done marker.**

- Report: **missing**. `.done`: **missing**.
- Files on `main` (commit `9f333ba`): `ui/flyout/flyout_content.gd` (+296, the content tree),
  `ui/flyout/catalog_tree.gd` (new), `ui/chrome/flyout_drawer.gd` (+398, the column renderer and
  the collapse rule), `ui/HUDRoot.gd`, plus `ui/widgets/catalog_column.gd` (moved to
  `ui/flyout/catalog_column.gd` by Wave 3).
- Test: yes — `tests/test_hv21_catalog.gd` (292 lines), and it passes:
  `bash scripts/test.sh hv21_catalog` → `269 assertions, 0 failures`, exit 0.

## 8. HV3.1 — Wave 3, planner inside the catalog

**State: DONE AND TESTED.**

- Report: yes — `agent-runs/hud-v2/wave-3/HV3.1.report.md`.
- `.done`: yes — contains `PASS`.
- Files on `main` (commit `19b02ea`): `ui/community/planner_catalog.gd`,
  `ui/community/planner_review_card.gd`, `ui/community/community_planner_hud.gd`,
  `ui/community/community_planner_hud_host.gd`, `ui/community/planner_step_panel.gd`,
  `ui/HUDRoot.gd`, `ui/flyout/catalog_column.gd`, `systems/community/commit/ValidationGates.gd`,
  `systems/community/pipeline/PlanEvaluator.gd` (reverted at the gate).
- Test: yes — `tests/test_hv31_planner_columns.gd`, and it passes:
  `bash scripts/test.sh hv31_planner_columns` → `2 896 assertions, 0 failures`, exit 0.
  Screenshots: `HV3.1.planner-*.png` (4).
- Report says its own full gate was green: `wave3.test.log`, 52,069 assertions, 0 failures.

## 9. HV4.1 — Wave 4, release

**State: DONE AND TESTED.**

- Report: yes — `agent-runs/hud-v2/wave-4/HV4.1.report.md`.
- `.done`: yes — contains `PASS`.
- Files on `main` (commit `c5eb579`): `tests/test_hv41_release.gd`, `agent-runs/hud-v2/wave-4/
  walkthrough.gd` + 17 `HV4.1.*.png` screenshots + `HV4.1.walkthrough.log`, docs
  (`skills/07`, `CONTROLS.md`, `PLAYER-GUIDE.md`, `CHANGELOG.md`, `PROPOSAL.md` status,
  `docs/CONTRACT-REQUESTS.md` CR-076/CR-077), and the three integrator fixes the report names.
- Test: yes — `tests/test_hv41_release.gd`, and it passes:
  `bash scripts/test.sh hv41_release` → `1 166 assertions, 0 failures`, exit 0. The report records 1,166 assertions, 0 failures for
  `bash scripts/test.sh hv41_release`, and `hv41.test.log` shows 1,163 assertions, 0 failures.
- The report's own walkthrough marks step 4 **FAIL through the catalog** (CR-076): a Buildings
  catalog item opens a settings sheet and arms no tool. That is recorded as remaining work, not
  hidden.

## 10. Git state

- Branch: `main`. `git worktree list` shows one worktree: `D:/projects/Blockscape c5eb579 [main]`.
- HEAD: `c5eb579 HUD v2 Wave 4: release (HV4.1)`.
- Recent history: `c5eb579` (Wave 4) · `19b02ea` (Wave 3) · `9f333ba` (Wave 2) · `46d6e58` (Wave 1)
  · `cb3f63c` "updates to hud" (the user's commit that carries HV1.1 and the CP6.1 log) ·
  `e0f17e5` (Wave 0) · `62c6492` (the proposal and prompt pack, the pack's base).
- Tags: `hud-v2-wave-0-start`, `hud-v2-wave-0-end`, `hud-v2-wave-1-end`, `hud-v2-wave-2-start`,
  `hud-v2-wave-2-end`, `hud-v2-wave-3-start`, `hud-v2-wave-3-end`, `hud-v2-wave-4-start`,
  `hud-v2-wave-4-end`. **`hud-v2-wave-1-start` does not exist.**
- The working tree is **dirty**:
  - `project.godot` — rewritten by an editor: the three header comment lines are replaced by the
    engine's default header, `config/features` reads `("4.7", "Forward Plus")` instead of `4.8`,
    `window/size/resizable=true` and `window/vsync/vsync_mode=1` are gone, and every input event
    gained `device: 16` and the default `InputEventKey` fields. The `[input]` key map itself is
    still correct (`1`–`4`, Tab, B, `mode_data` with no events). This looks like the project was
    opened once in a 4.7 editor. **Do not commit it.**
  - Nine `.import` files under `assets/materials/building_creator/textures/` — the editor switched
    them from a plain `.ctex` to `s3tc`/`vram_texture` import. Disk noise from the same editor run.
  - `agent-runs/hud-v2/wave-1/HV1.1.test.log` — appended by a later run.
  - Untracked: `agent-runs/hud-v2/audit/` (this audit's logs and this file).
- The engine is 4.8-beta3 through `scripts/godot.sh`, but the working `project.godot` now claims
  feature `4.7`. The gates still ran and passed (section 11), but the tree should be restored:
  `git checkout -- project.godot 'assets/materials/building_creator/textures/*.import'`.

## 11. Gates (run on this tree, 2026-12-12)

All green. Logs: `agent-runs/hud-v2/audit/`.

| Command | Exit | Summary line |
|---|---|---|
| `bash scripts/check.sh` | 0 | `check: 519 scripts, 0 parse failures` / `check.sh: OK (project parse)` |
| `bash scripts/test.sh` | 0 | `tests: 53253 assertions, 0 failures` / `test.sh: OK` (104 test files, about 75 minutes) |
| `bash scripts/test.sh architecture` | 0 | `tests: 879 assertions, 0 failures` / `test.sh: OK` |

Per-task suites, each run alone (exit 0 for all):

| Task | Command | Result |
|---|---|---|
| HV0.1 | `bash scripts/test.sh hv01_modes` | 98 assertions, 0 failures |
| HV1.1 | `bash scripts/test.sh hv11_regions` | 146 assertions, 0 failures |
| HV1.2 | `bash scripts/test.sh hv12_outline_tools` | 61 assertions, 0 failures |
| HV1.3 | `bash scripts/test.sh hv13_commit_quality` | 184 assertions, 0 failures |
| HV1.4 | `bash scripts/test.sh hv14_tools` | 17 assertions, 0 failures |
| HV1.5 | `bash scripts/test.sh hv15_preview` | 22 assertions, 0 failures |
| HV2.1 | `bash scripts/test.sh hv21_catalog` | 269 assertions, 0 failures |
| HV3.1 | `bash scripts/test.sh hv31_planner_columns` | 2 896 assertions, 0 failures |
| HV4.1 | `bash scripts/test.sh hv41_release` | 1 166 assertions, 0 failures |

**No failing check exists on this tree**, so there is no reproduction command to give. The current
`git status` changes do not affect the result: the input map in the rewritten `project.godot` still
has the right keys, and the `.import` differences are resource flags.

Timing note: the full run is dominated by `test_cp55_invariants`
(`test_three_hundred_seeded_boundaries_hold_every_invariant`), which writes about 340,000 warning
lines (`LotTiler` "Convex decomposing failed", `PlanEvaluator`) before it finishes. The whole gate
took about 75 minutes here. That is not a failure, but it is why a full gate is slow.

Historical failures, for reference only (all fixed at HEAD):
- `agent-runs/hud-v2/wave-1/HV1.1.test.log`: `FAIL test_cp53_perf.gd :: mixed_400 keeps its golden
  hash` — fixed by the cp53 re-baseline in `46d6e58`.
- `agent-runs/hud-v2/wave-1/wave1.test.log`: `FAIL test_cp52_feel.gd :: the pool shows the east
  width` — fixed by HV1.5's `DimensionLabels` work.
- `agent-runs/hud-v2/wave-2/wave2.test.log`: four `test_building_math.gd :: the studio tile…`
  failures — fixed by `9f333ba`'s `test_building_math.gd` change.
- `agent-runs/hud-v2/wave-4/wave4.test.log`: two `test_contract_requests.gd :: test_section_and_status_agree`
  failures (CR-076/CR-077 under Resolved while open) — fixed by moving the entries to `## Open`.
  `wave3.test.log` and `wave4.arch.log` were already green.

## 12. What must be fixed before the next wave work

The code gates are green, so nothing here is a code blocker. These are pack-protocol and tree items:

1. **`HV0.1.done` is empty.** Write `PASS` (or `FAIL` with a reason). A 0-byte marker is not a verdict.
2. **Wave 1 has no reports and no done markers** for HV1.1–HV1.5, though all five have code, a test
   and a green suite. Each needs a short report and a `.done`, or one integrator note that says so.
3. **Wave 2 (HV2.1) has no report and no done marker**, though its code and test are on `main` and
   green.
4. **No reviewer check exists** for any task (`<id>.check.md` / `.check.done`). `mkcheck.sh` was run
   once (wave 0's prompt exists); the check itself never happened, so no task has an independent
   review. The pack's step 4 was skipped for every wave.
5. **Revert the dirty `project.godot` and the nine `.import` files** before any commit:
   `git checkout -- project.godot 'assets/materials/building_creator/textures/*.import'`. The 4.7
   feature string and the removed `resizable`/`vsync` keys are not this pack's change. Also revert
   the appended `agent-runs/hud-v2/wave-1/HV1.1.test.log` or leave it out of the commit.
6. **Tag `hud-v2-wave-1-start`** (or record that wave 1 starts at `cb3f63c`) so all five waves have
   the same start/end shape. Wave 1's code landed in the user's `cb3f63c`, not in a wave-1 task
   commit, and `46d6e58` is the rest of wave 1.
7. **Open items the reports already name**, not Wave 1 blockers but release work: CR-076 (Build
   catalog items arm no tool — the HV4.1 walkthrough failed that step), CR-077 (planner Lots tools
   Line/Merge/Split), the folded-lot polygons from the CP2.x generators, the toast under the Review
   card, and the "Terraform" tool-options title that should say "Terrain".
8. **`test_cp55_invariants` log volume.** The 300-seed test emits ~340,000 warning lines per run. It
   is worth quieting (a warning budget or a smaller printed trace) so the gate is not a 75-minute
   log flood.
