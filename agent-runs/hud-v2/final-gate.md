# HUD v2 final gate

Verification run, 2026-12-13 UTC (local clock 2026-12-12, -0600). Tree: `D:\projects\Blockscape`,
branch `main`, HEAD `cd6a18a`. No product code and no test was changed; this file is the only
file in the run's commits.

## Result

**PASS.** `bash scripts/test.sh` exited 0 and no test failed.

| | Final run | Baseline | Change |
|---|---|---|---|
| Test files | 104 | 104 | 0 |
| Assertions | 53,958 | 53,253 | +705 (+1.3 %) |
| Failures | 0 | 0 | 0 |
| Exit code | 0 | 0 | — |

- Command: `bash scripts/test.sh` (no filter, so every `tests/test_*.gd`). One command, one run;
  it did not time out and was not split by file group.
- Run: 2026-12-12 20:16:36 → 21:20:13 local (-0600), 63 min 37 s.
- Log: `agent-runs/hud-v2/audit/full-gate-2026-12-13.log` (26 MB, untracked, not committed).
  Its last lines are `test_zoning.gd 312 assertions, 0 failures`,
  `tests: 53958 assertions, 0 failures`, `test.sh: OK` and `EXIT:0` (the shell recorded the
  `test.sh` exit code).
- Checks on that log: `grep -c '^FAIL'` → 0, and no per-file line has a nonzero failure count.
- Baseline: `agent-runs/hud-v2/audit/full.log` (2026-12-12 19:22, before CR-076 `2068f9f` and the
  review fixes) — 104 files, 53,253 assertions, 0 failures, `TEST_EXIT=0`; also
  `agent-runs/hud-v2/status-audit.md` §11.

All +705 assertions sit in four HUD v2 suites: `test_hv12_outline_tools` 61 → 84 (+23),
`test_hv13_commit_quality` 184 → 848 (+664, the fixture matrix in `cd6a18a`),
`test_hv15_preview` 22 → 27 (+5, the outline assertions) and `test_hv21_catalog` 269 → 282
(+13, the CR-076 fix). The other 100 files have the same counts. The run took 11 min less than
the baseline's "about 75 minutes", on the same Godot build (4.8-beta3).

## Failures

None. There is no failing file, test name, line or task area to report, and no reproduction
command.

## Release record

State at the gate run. The commit that adds this file sits on top of `cd6a18a`.

`git log --oneline -20`:

```
cd6a18a Close the three HUD v2 reviewer FAILs with tests and corrected records
e93d84d HUD v2: reviewer checks for HV1.1-HV1.4 and HV2.1
4f55ac7 HUD v2: check the outline in two zones
1cd384d HUD v2: assert the lot outline in the HV1.5 test
54d1634 HUD v2: correct the reviewer checks
4b58952 HUD v2: reviewer checks for HV1.5 and CR-076
e10923e HUD v2: carry the HV1.5 measurement inside its report
4fed024 HUD v2: refresh the HV2.1 check count after CR-076
384ff26 HUD v2: measure HV1.5's frame cost and pass it
2068f9f HUD v2: a Build catalog item arms the placement tool (CR-076)
6c66b62 HUD v2: mark HV1.5 FAIL and tighten the wave-1/2 reports
54af11a HUD v2: complete the pack record for waves 0-2
c5eb579 HUD v2 Wave 4: release (HV4.1)
19b02ea HUD v2 Wave 3: the planner inside the catalog (HV3.1)
9f333ba HUD v2 Wave 2: the Sims-style column catalog (HV2.1)
46d6e58 HUD v2 Wave 1: outline tools, commit quality, top tools, preview polish
cb3f63c updates to hud
e0f17e5 HUD v2 Wave 0: modes, keys and the community-first gate
62c6492 Add the HUD v2 proposal and prompt pack
f0a0a6b wave 5 and 6 for community
```

`git tag --list "hud-v2-*"`:

```
hud-v2-wave-0-end
hud-v2-wave-0-start
hud-v2-wave-1-end
hud-v2-wave-1-start
hud-v2-wave-2-end
hud-v2-wave-2-start
hud-v2-wave-3-end
hud-v2-wave-3-start
hud-v2-wave-4-end
hud-v2-wave-4-start
```

`git status --short` (after the run, with the `.import` churn restored and before this file was
added):

```
 M agent-runs/hud-v2/wave-1/HV1.1.test.log
?? agent-runs/hud-v2/audit/
?? agent-runs/hud-v2/status-audit.md
```

The two reviewer checks this record first listed as missing (HV0.1 and HV3.1) were run on
2026-12-13; the marker table below shows the state at this commit. That paperwork does not change
the gate result above.

Nine `assets/materials/building_creator/textures/*.import` files were dirty at the start (earlier)
editor passes) and after the run; the class-cache step starts a headless editor, which re-imports
them. They were restored with `git checkout -- 'assets/materials/building_creator/textures/*.import'`
and are not committed. `project.godot` was not changed by the run. The three paths above stay uncommitted by
instruction.

## Nine tasks, final marker state

| Task | Wave | `.done` | `.check.done` |
|---|---|---|---|
| HV0.1 | 0 | PASS | PASS |
| HV1.1 | 1 | PASS | PASS |
| HV1.2 | 1 | PASS | PASS |
| HV1.3 | 1 | PASS | PASS |
| HV1.4 | 1 | PASS | PASS |
| HV1.5 | 1 | PASS | PASS |
| HV2.1 | 2 | PASS | PASS |
| HV3.1 | 3 | PASS | PASS |
| HV4.1 | 4 | PASS | PASS |

All nine have a `HV*.check.md` and a `.check.done` that reads `PASS`. HV0.1's first pass failed on
its incomplete out-of-grant list (the report now names `ParcelManager.gd`) and passed after that line;
HV3.1 passed with CR-077 (the Lots Line/Merge/Split tools) and its windowed end-to-end run recorded
as open.

`HV1.5.done` carries its measured line (`hv15_preview 22/0, preview frame cost 10.2 ms against the
16 ms CP5.3 budget (7.5 ms before)`); the other eight contain `PASS`. The HV1.5 suite has 27
assertions now (`1cd384d`, `4f55ac7`), and its check record says 27/0.
