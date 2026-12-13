# HV1.3 reviewer check

Reviewer run 2026-12-13, main at 2068f9f, D:\projects\Blockscape. I checked the prompt
(`docs/hud-v2/prompts/HV1.3.prompt.txt`), the report, the delivered code and the suite at its
commit (`46d6e58`). I did not change any project file.

**Verdict: FAIL** — the sliver merge, the grouped advisories and the counted info note are
delivered, but two prompt-mandated test cases are not met, and the report states two things
about the delivered test that are not true.

## Checks run

- `bash scripts/test.sh hv13_commit_quality` → exit 0, **184 assertions**, 0 failures (current
  tree, after Wave 3 edited the suite).
- The task's own gate: `agent-runs/hud-v2/wave-1/wave1.test.log` records
  **84 assertions, 0 failures** for this suite. The report's 184 is the current count, not the
  task's.
- `bash scripts/check.sh` → exit 0 (519 scripts, 0 parse failures).
- `bash scripts/test.sh architecture` → exit 0, 879 assertions, 0 failures.
- Full gate `bash scripts/test.sh`: started; the long cp55 suite was still running when this
  review ended, so no full-gate result is recorded here.
- Probe `HV1.3.sliver_probe.gd` (read-only): courts 18 lots, grid_150 36 lots — the same counts
  as the rebaselined goldens.

## Claims that held

- A generated sliver drops the station between it and its smaller frontage neighbour, and no
  sliver means no merge (`tests/test_hv13_commit_quality.gd:27-38`;
  `systems/community/generation/LotTiler.gd:366-463`). The merge repeats until no station is
  left to drop (`LotTiler.gd:314-333`), keeps coverage (`_partitions`), and never touches a
  pinned or manual lot (`_is_manual`, `LotTiler.gd:455-463`).
- A pinned sliver is kept and raises exactly one `lot_too_narrow` advisory
  (`test_hv13_commit_quality.gd:40-56`).
- Issues carry `group`, `group_label` and `focus`; the reasons hold no `(block|lot)_[0-9a-f]`
  id for the presets the test builds (`test_hv13_commit_quality.gd:59-90`;
  `systems/community/commit/ValidationGates.gd`).
- The pruned-branch note is one `info` line with a count, and `ValidationGates` never treats it
  as blocking or advisory (`test_hv13_commit_quality.gd:108-124`,
  `systems/community/generation/StreetGraph.gd`).
- `advisory_groups` groups by code family, labels in a player sentence, carries one focus per
  issue and sorts by count descending; blocking and info are excluded
  (`test_hv13_commit_quality.gd:112-125`; `ValidationGates.advisory_groups`).
- Determinism: the same seed gives the same plan signature
  (`test_hv13_commit_quality.gd:89-90`).
- Goldens changed only in lot counts, and the report's table matches the code:
  `grid_150` 48 → 36, `mixed_400` 535 → 438, `courts` 30 → 18
  (`tests/test_cp53_perf.gd:54-56`).

## Claims that did not hold, or gaps

- **The report names the wrong presets for the id check.** It says the suite checks "the
  generated plans of `courts` and `alley_grid`". At the task's commit the loop is
  `for preset in [&"courts", &"grid"]` (`git show 46d6e58:tests/test_hv13_commit_quality.gd`,
  line 61). `grid` is not a library preset id, so `plan_snapshot` returned empty and that half
  of the test silently checked nothing. Wave 3 fixed it to `alley_grid` and added the
  empty-snapshot guard (`19b02ea`); the current code is right, the report's claim about this
  task is not.
- **The prompt's fixture acceptance is not met.** The prompt asks that a fixture which used to
  make 1 m², 5 m² and 34 m² lots now makes none. No such fixture exists in the repo, and the
  suite asserts `left <= 2` slivers per preset (`tests/test_hv13_commit_quality.gd:90`). The
  report admits the weaker bound.
- **The CP55 fixture matrix is not checked for internal ids.** The prompt names the CP55
  fixture matrix; the suite uses two `PresetLibrary` plans instead. Nothing in the task's suite
  runs the CP55 fixtures through the id regex.
- **Manual (not pinned) lots are never merged, but that half of the rule is untested.** The
  report admits it; `_is_manual` covers `pinned`, `manual` and the `/freeform_`/`/place_` keys
  (`LotTiler.gd:455-463`), the suite covers `pinned` only.
- No screenshot of the grouped Review and no windowed record; the report states NOT RUN.

## What must change for PASS

1. Add the prompt's sliver fixture (or an equivalent fixture-level acceptance that the named
   1/5/34 m² case now makes no sliver), and run the CP55 fixture matrix through the id regex.
2. Correct the report: the delivered preset pair was `courts` and `grid` (Wave 3 changed it),
   and the task's suite count was 84, not 184.
3. Add a manual-lot case to the merge test.
