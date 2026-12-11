# W5-CONTRACT-FIX — documentation-only v6 integration

Scope: `docs/CONTRACT-REQUESTS.md`, `skills/01-architecture-contracts.md`,
`skills/12-community-planner.md`, and the Wave 5 audit's carryover section. **No code, test, scene
or game file was edited; no git command was run.** CR-5.4-B and `EntryNode.pair_id` persistence are
deliberately left open. The seeded/full suite was not run.

**Result: the four confirmed additive seams are CR-070–CR-073 (all resolved), skills/01 is v6 with
§14.2/§14.5 describing only the shipped behaviour and its defaults, and skills/12 records the same
public surfaces. The carryover list now separates current blockers (seeded result pending, goldens
pending) from historical reds.**

## 1. Contract requests appended

| CR | Seam | Default / optionality captured |
|---|---|---|
| **CR-070** | `PlanEvaluator.evaluate(snapshot, previous = {}, job = null)`, `PlanJob.is_stale`, `incremental_report()` | `null` job = v5 path; normal results omit `cancelled`; cancelled result keeps the top-level key set with empty items; `RESULT_VERSION` stays 1 |
| **CR-071** | Snapshot milestones `area_closed`, `entry_accepted`, `pattern_chosen` | additive booleans, derived, `false` when absent; closes the proposed CR-5.4-A |
| **CR-072** | `get_site_metadata()`, optional snapshot `site`, generator `params.adopted_edges` / `entries[].pair_id` | `site` absent when there is no world; pairing published, not persisted (open) |
| **CR-073** | `open_revision`, `is_revision`, `get_revision_base`, `adopted_segment_ids`, revise/delete/diff classes | additive; `commit` routes to `CommunityReviseCommand`; no frozen signature changes |

Each entry is under `## Resolved` with `Status: resolved (integrator, Wave 5 documentation
integration)`, matching the file's own Open/Resolved rule. No new signature, key or promise was
invented beyond what the tree already does.

## 2. skills/01 v6

- Header bumped `v5 → v6` with a documentation-only note naming CR-070–CR-073 and stating that no
  frozen name/parameter/return type was renamed or removed.
- §14.2 adds the five v6 session methods and the four snapshot keys, with their derivations and the
  "absent is the old snapshot" rule.
- New §14.5 states the evaluate token/defaults, the cancelled-result shape, `incremental_report()`
  keys, `preview_drag()`'s `{}` case and non-authoritative partial, the site/revision surfaces, and
  the private seams that are **not** contract: the `remnant` block flag, Gate 4's coverage
  classifier and the evaluator stage cache.

## 3. skills/12

- Session row lists the v6 methods/keys; new Site metadata and Revision rows; Preview row records
  the three-argument `evaluate`, `incremental_report` and `preview_drag`.
- A defaults paragraph states the `false`/omitted/`{}`/no-`job` behaviour and that the remnant flag
  and stage cache are private.

## 4. Carryovers refreshed

`W5-CONTRACT-AUDIT.report.md` §3 now reads:

- **Current blockers:** seeded full-suite result pending; cp53 goldens/`PLAN_SHAPE` intentionally
  not re-baselined (131/11 last); S3 park polylines handed to Wave 6 (`points` vs `polyline`);
  CR-5.4-B and pair persistence open.
- **Green/closed:** S2 playable commit 84 parcels / **24 rear garage**, `cp55_repro` **266/0**;
  `cp32` **249/0**; seed canaries 25/35/42 clean; SAVE-REVIEW S3 maps exact; mixed_400/courts Gate 4
  0 failing; grid_150 leak 0.
- **Historical, not current:** S2-R2 0-alley/avenue-radius reds, the 11 `garage = front` lots,
  cp32's old 212/5 oracle failures, `cp55_invariants` 343/7 and its fuzz counts, and cp53 118/12.
  None is carried as an open defect.

## 5. Checks

| Check | Result |
|---|---|
| `bash scripts/test.sh contract_requests` | **exit 0 — 227 assertions, 0 failures** (Open/Resolved rule agrees) |
| `bash scripts/check.sh` | not run: no script changed (Markdown only) |
| full / seeded suite | NOT RUN (integrator's gate) |
| git writes | none |

Evidence for the refreshed numbers is in `S2-COMMIT.report.md`, `STREET-REVIEW.report.md`,
`SEED-CANARY.report.md`, `SAVE-REVIEW.report.md`, `MIXED-FINAL.report.md` and `COVERAGE-FIX.report.md`;
the Wave 6 park-trail item is in `agent-runs/community-planner/wave-6/RELEASE-FIXTURES.report.md`.
