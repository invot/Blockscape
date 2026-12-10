# BC1.5 — Shared warning and fit evaluation: review

- Reviewer: Buffy (independent review pass), 2026-12-09
- Task: `docs/building-creator/prompts/BC1.5.prompt.txt` (lane Z, wave 1)
- Report under review: `agent-runs/building-creator/wave-1/BC1.5.report.md`
- Product contract: `docs/building-creator/DESIGN.md`
- Rules read: `skills/10-agent-lanes-and-handoffs.md`, `skills/01-architecture-contracts.md`,
  `skills/04-zoning-parcels.md`, `skills/05-building-editor.md`, `skills/08-testing-and-verification.md`
- No project file was edited. This review wrote only this file and `BC1.5.check.done`.
  `git status`, `git diff --stat` and `git log` were read-only. No git command changed the checkout.

**Verdict: ISSUES.** The evaluator is complete, in-lane, typed and well tested, and every headless gate
passes. Four real defects remain. The first is a compatibility break that will reach the HUD the day
BC2.1 wires the issue list: a blocking issue is emitted with a numeric severity that the existing HUD
reads as "advisory". The report's PASS line for the headless gate is defensible, but its claim that
the "physical proposal is every shell plus the site work" is not true for the road-body check, and
two of its measurements are stale.

---

## 1. Deliverables against the task

| # | Deliverable (task wording) | Status | Evidence |
|---|---|---|---|
| 1 | Pure lot evaluation using `ZoneParcel`, existing zone/collision utilities, caller footprints and road/neighbour snapshots | **DONE** | `systems/zoning/BuildingLotPolicy.gd:139` `evaluate()`; `:390` `zone_allows_use()`; `:374` `evaluate_for_growth()`. `RefCounted`, static functions, no service call, no stored state. Geometry through `Geom2D` and `ZoneGeom`; the target outline is read with `parcel.get_polygon()` (a copy, `data/ZoneParcel.gd:52-54`). |
| 2 | Separate advisory rule mismatches from physically blocking issues | **DONE** | `:43-44` `SEVERITY_ADVISORY := 1`, `SEVERITY_BLOCKING := 2`; block split at `:345-368`; `ok` is "no blocking", `can_apply` adds "every advisory acknowledged". The split is correct. The record shape does not match the wave's other issue producer or the HUD; that is defect B1 in §4. |
| 3 | Study `BuildingPlacer` checks and record how manual placement routes the existing refusal text | **DONE** | Report §5. The table matches the code: `systems/building_editor/BuildingPlacer.gd:47` `no_blueprint`, `:53` `no_slab`, `:59` `geometry`, `:91` `bounds`, `:93` `steep`, `:95/:102` `overlap`, `:104` `road`, `:107` `zone`, `:113` `unaffordable`. `legacy_reason_code()` `:428-441` maps exactly the lot-policy subset and leaves `steep`/`unaffordable`/`no_blueprint` out. `make_issue()` `:401` preserves caller text. |
| 4 | Evaluate the actual rotated shell and site polygons for lot fit and district bounds; return reason, target, stable code and severity | **DONE** | District `:170-182`; lot fit `:224-260`; issue record `:401-418` with `code`, `severity`, `severity_name`, `reason`, `target`, `target_kind`. Tests use world-space rotated polygons (`tests/test_bc15_policy.gd:28-42`, `:138`). |
| 5 | Strict-growth policy over the same checks | **DONE** | `:374-386`: deep-copies the request, erases `acknowledged`, calls `evaluate()`, sets `eligible = strict_eligible`. Test `:554`. |
| 6 | Derive no price and mutate no parcel | **DONE** | No money identifier in the file (`grep` for `cost`/`price`/`cents` finds only comments/strings). Polygon and area compared before/after at `tests/test_bc15_policy.gd:594-619`; result keys checked for `cost`, `price`, `total_cents`, `cost_cents`, `balance_cents`. |
| 7 | Document which issues refresh when geometry or rule inputs change | **DONE** | Class header `:14-31` and report §4. The map covers shells, site, parcel/zone, use/height, rules, roads, neighbours, driveway and revisions. |

### Acceptance checks in the task

| Acceptance item | Status | Test evidence |
|---|---|---|
| Coincident boundary tolerances | **DONE** | `tests/test_bc15_policy.gd:100` `test_coincident_boundaries_are_tolerated`: shell on the lot outline clean; a shared edge with a neighbouring lot is not an overlap; a 2 m setback warns. |
| Rotated fit | **DONE** | `:138`: 20 × 10 at 45° is strict-eligible in a 40 × 40 lot with a 3 m setback; the same shell at (35,35) is `outside_parcel`; at (6,20) it is `setback_overhang`. |
| Overhang across a setback | **DONE** | `:175`: `(1,18,8,4)` crosses a 3 m setback; advisory, target `lot_a`, reason names "3.0 m"; acknowledgement enables Apply. |
| Site access | **DONE** | `:445` and `:501`: 5 m clean, 95 m warns, absent `roads` skips, `roads: []` warns, a rule can widen reach, and the closest of two shells owns the frontage. |
| Zone/height warnings | **DONE** | `:204`: industrial on residential and 12.4 m against 10 m are both advisory; both acknowledged gives `can_apply` true and `strict_eligible` false. Zone-table parity with `ParcelManager.zone_allows_use()` at `:250`. |
| Neighbouring overlap | **DONE** | `:269`, `:303`, `:322`, `:353`: building and parcel overlaps block with the neighbour id; a shared edge does not; site work under a neighbour building or across a neighbour lot blocks; `neighbor_clearance_m` reproduces the old grading halo. |
| Strict growth rejecting an override | **DONE** | `:554` (not `:479`, see §6): acknowledged setback gives `can_apply` true, `strict_eligible` false, `eligible` false; a clean shell is eligible. |
| Deterministic fixtures | **DONE** | Literal polygons, literal road/neighbour dictionaries, no RNG, no clock. `_rotated_rect()` uses a fixed `Basis`. |
| No direct imports of Building systems | **DONE** | Neither file contains `res://systems/building_editor`. The only hit is the assertion message at `tests/test_bc15_policy.gd:220`. |
| All money in integer cents | **N/A, correctly** | The policy has no money path; the task says "derive no price". |

Nothing in the task is MISSING. Two items are PARTIAL in effect, not in construction: the shared issue
record (B1) and the physical coverage of "the big proposal" (B2).

---

## 2. Lane discipline

`git status --porcelain` (read-only) and attribution from each prompt's write grant:

**BC1.5's whole footprint, all inside the grant:**

| File | Grant |
|---|---|
| `systems/zoning/BuildingLotPolicy.gd` (+ `.gd.uid`) | named |
| `tests/test_bc15_policy.gd` (+ `.gd.uid`) | named |

The `.gd.uid` files are the engine sidecars the prompt explicitly allows. `git status` shows both as
untracked (`??`), and `git diff --stat` shows no modified file from this lane. The policy edits
nothing existing, so there is no frozen-signature exposure in the diff.

**Present in the worktree, not BC1.5's, attributed by the sibling grants:**

| File(s) | Owner | Evidence |
|---|---|---|
| `M systems/building_editor/StudioCamera.gd`, `?? StudioViewInput.gd` (+uid), `?? tests/test_bc13_camera.gd` (+uid) | BC1.3 | `BC1.3.prompt.txt` write grant; BC1.3 report |
| `?? systems/building_editor/ExteriorShapeKernel.gd` (+uid), `?? tests/test_bc11_shape.gd` (+uid) | BC1.1 | `BC1.1.prompt.txt` write grant |
| `?? ExteriorDraft.gd`, `ExteriorDraftHistory.gd` (+uid), `?? tests/test_bc12_draft.gd` (+uid) | BC1.2 | `BC1.2.prompt.txt` write grant |
| `M ui/HUDRoot.gd`, `?? ui/building_creator/**`, `?? tests/test_bc14_hud.gd` (+uid) | BC1.4 | `BC1.4.prompt.txt` write grant; BC1.3/BC1.2 reviews agree |
| `M ui/chrome/**`, `ui/theme/tokens.gd`, `ui/vitals/**`, `ui/minimap/**`, `ui/flyout/flyout_content.gd`, `tests/test_hud_chrome.gd` | the user | Named in the review prompt as the user's own HUD work |
| `?? docs/building-creator/**`, `?? agent-runs/building-creator/**` | prompt pack / wave reports | Not a code lane |

**Result: no file outside BC1.5's grant.** `docs/CONTRACT-REQUESTS.md` was not touched (`git status`
shows no entry), which matches the report and the integrator-only rule in `skills/10 §3`.

---

## 3. Gates: real output and exit codes

Run from `D:\projects\Blockscape` on this checkout, pinned engine `4.8.beta3.official.c51ff06e8`.
This was the only suite this review started.

| Command | Exit | Observed summary |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 257 scripts, 0 parse failures` / `check.sh: OK (project parse)` |
| `bash scripts/test.sh bc15_policy` | **0** | `test_bc15_policy.gd  194 assertions, 0 failures` / `tests: 194 assertions, 0 failures` / `test.sh: OK` |
| `bash scripts/test.sh` | **0** | `tests: 29377 assertions, 0 failures` / `test.sh: OK`. BC1.x: BC1.1 205, BC1.2 312, BC1.3 214, BC1.4 308, BC1.5 194 — all 0 failures. |
| `bash scripts/test.sh architecture` | **0** | `test_architecture.gd  478 assertions, 0 failures` / `tests: 478 assertions, 0 failures` / `test.sh: OK` |

**Attribution: none.** There is no failure to attribute. The full-suite count is 15 assertions more
than the report's 29362, and BC1.4's file is 308, not 293; those are stale numbers, not defects (§6).

The report's single-file check is also real; the full project parse above covers the same file. The
windowed check is **NOT RUN** by this review: it opens a window on the user's desktop and the
review prompt forbids project writes. The report's exact command is valid (`scripts/godot.sh` prints
the binary path; `--quit-after <int>` exists in 4.8-beta3 and quits after N iterations).

---

## 4. Real bugs

Each has the line and a one-line failure scenario. B1 is the one that must be settled before BC2.1.

### B1 — a blocking issue is emitted with a numeric `severity`; the HUD reads a string. HIGH (integration)

- Producer: `BuildingLotPolicy.gd:43-44` (`SEVERITY_ADVISORY := 1`, `SEVERITY_BLOCKING := 2`) and
  `:401-418` (`make_issue()` writes `"severity": severity` as an `int`; the string is under
  `"severity_name"`).
- The other issue producer in the same wave:   `systems/building_editor/ExteriorShapeKernel.gd:41-42`
  (`const SEVERITY_BLOCKING := &"blocking"`, `SEVERITY_ADVISORY := &"advisory"`) and `:1173-1180`
  (`{"code", "severity", "reason", "target_id"}`; `"severity"` at `:1176`, `"target_id"` at `:1178`).
- The consumer: `ui/building_creator/building_creator_hud.gd:833`
  `StringName(str(issue.get("severity", "advisory"))) == &"blocking"`; `:835` sets
  `_has_advisory = true` for every non-"blocking" row; `:888` shows the Acknowledge button when
  `_has_advisory` is true, the session is in live mode (`live`), and a quote exists.
- DESIGN.md: "An issue carries a stable code, severity (advisory or blocking), player-readable
  reason, and target identity if available."

**Failure scenario.** BC2.1 feeds a lot-policy result into the HUD snapshot with a road overlap
present. `severity` is `2`; `str(2)` is `"2"`, not `"blocking"`. In live mode with a quote, the panel prints
"Warning: Too close to a road.", sets `_has_advisory`, and shows the Acknowledge button for a
physically blocking issue. Apply stays disabled because `can_apply` is false, but the player is
invited to acknowledge a conflict that can never be acknowledged. Any future code that gates on
`severity` alone also gets `_has_advisory` wrong.

**Suggested fix (producer side, before the wave gate):** make `severity` the `StringName` token
`&"advisory"`/`&"blocking"`, as BC1.1 already does; keep a private/documented numeric if wanted
(e.g. `"severity_value": 2`) and update the tests that currently `int()` the field. A BC2.1-side
normaliser is the fallback, but then two issue shapes live in one HUD list.

### B2 — site work and a driveway may cover the road body. MEDIUM

- `BuildingLotPolicy.gd:184-190` runs the road-band test against `shells` only:
  `if _any_overlaps(shells, band)` at `:190`.
- The `physical` array at `:197-200` — shells plus site — is used for the neighbour checks
  (`:215`, `:219`) but never for the road check.
- Report §1 says "the physical proposal is every shell plus the site work"; DESIGN.md says to
  prevent "overlaps with neighboring parcels/buildings or road bodies".
- The driveway is also never tested against the band.

**Failure scenario.** A site polygon `Rect2(10, -2, 4, 2)` (2 m into the asphalt) with one road edge
at `y = 0`, `side = 1`, `half_width = 5`, a shell inside the lot, and a driveway that reaches the
curb. The road test sees only the shell. The site escape points are within `apron_reach_m = 4` of the
edge, so `site_outside_parcel` is not raised either. `evaluate()` returns no issue and
`strict_eligible` is true: automatic growth can select a design whose apron sits on the road.
A driveway strip that crosses the asphalt is likewise clean.

**Suggested fix:** run the band test over `physical` (shells + site) and over the driveway, or add a
separate `driveway`/`site` target. Keep the curb-line touch legal; block positive-area coverage.

### B3 — the lot-fit loop stops after the first shell, so one shell hides another's issue. MEDIUM

- `BuildingLotPolicy.gd:233-245`: the `for shell in shells:` loop `break`s after
  `outside_parcel` at `:236` and after `setback_overhang` at `:245`.

**Failure scenario.** A two-wing draft: shell A is inside the lot but crosses the 3 m setback;
shell B sits outside the lot. The first shell raises `setback_overhang` and `break`s, so
`outside_parcel` for B is never produced. Reverse the array order and only `outside_parcel` appears.
The player sees an incomplete warning list, `codes` is incomplete, and the HUD cannot tell them
which wing is outside. Both issues are advisory today, so `can_apply` is not wrongly true, but the
"shared warning evaluation" is not complete.

**Suggested fix:** `continue` instead of `break` for both branches. `_add_issue()` already collapses
the same `(code, target)` pair, so a second shell outside the lot still yields one issue.

### B4 — a malformed road row crashes on a typed assignment instead of being skipped. LOW

- `BuildingLotPolicy.gd:552-565` (`_road_band`): `var a: Vector2 = edge.get("a", Vector2.ZERO)`,
  same for `b`; `:573-585` (`_distance_to_edges`) repeats it.
- `_dictionary_array()` (`:640-648`) checks only that a row is a `Dictionary`. The neighbour
  polygon is type-checked (`:210-214`); road `a`/`b` are not.

**Failure scenario.** A road snapshot row arrives with `"a": null` (a serializer bug, or a future
CR-010 field change). The typed assignment from `Variant` is a runtime type error, so a preview
call fails instead of skipping the row. The class's own `_dictionary_array()` comment says "a
malformed snapshot entry is skipped, not a crash".

**Suggested fix:** read into a `Variant`, test `is Vector2`, and `continue` on a mismatch — the same
pattern the neighbour polygon uses.

### B5 — the tests do not cover B2, B3 or B4. LOW (test gap)

`tests/test_bc15_policy.gd` has one test per accepted item, but:
- no test puts site work or a driveway on the road body (B2);
- no test uses two shells where one is outside and one overhangs (B3);
- no test passes a malformed road row (B4).

The 194 assertions are real and would fail if the checks were removed; these are missing cases, not
vacuous assertions.

### Checked and clean

- **Float money:** none. No cents, cost or price field. The only numeric field in an issue is
  severity; the revision values are caller-supplied ints read from the request, not result fields.
  The result key test at `:594` proves the absence of money keys.
- **Frozen-signature changes:** none. The file is new; `git diff --stat` shows no modified file from
  this lane.
- **Broken undo/rollback:** not applicable; the evaluator is pure and records no state. No command,
  no mutation, no acknowledgement storage.
- **Unstable IDs:** none minted. The policy echoes caller ids only (`parcel.id`, `neighbor.id`,
  `segment_id`).
- **Missing ServiceLocator degradation:** not applicable; the policy consumes no late-bound service.
  It reads two constants (`GridManager.DISTRICT_BOUNDS` at `:170`, `ParcelManager.ZONE_USES` at
  `:393`), both lane-local or core, both present in the autoload-aware test runner.
- **Unhandled nulls:** `parcel == null` is handled (`:163`, `:224`); non-dictionary snapshot rows,
  non-array `acknowledged`/`ignore_ids`, and non-`PackedVector2Array` driveway/neighbour polygons
  are handled. B4 is the one remaining field-level hole.
- **Tests that assert nothing:** none. Every method uses `check_*`; the zone table alone contributes
  30 parameterised assertions (5 zones × 6 uses) plus three unzoned/unknown/empty-tag checks.

---

## 5. DESIGN.md seams

DESIGN.md's "Lot policy and edit plans" row asks for: Zoning-owned parcel geometry and policy; a pure
evaluation over proposed shapes and current site snapshots; structured issues that let the editor
display warnings without changing district state; and strict automatic growth. The record rule above
the handoff table asks for a stable code, severity (advisory or blocking), a readable reason, and a
target identity.

| Seam | Required by DESIGN.md | Present | Verdict |
|---|---|---|---|
| Entry point | Pure evaluation over shapes + snapshots | `evaluate()` `:139`, no state, no service | Match |
| Issue fields | `code`, severity advisory/blocking, reason, target | `code`, `reason`, `target`, `target_kind` present; severity is `int` + `severity_name` | **Mismatch (B1)** |
| Severity values | `advisory` / `blocking` | `1` / `2` under `severity`; tokens under `severity_name` | **Mismatch (B1)** |
| Target key | "target identity if available" | `target`; the wave's other producer uses `target_id` (`ExteriorShapeKernel.gd:1178`) | **Mismatch of key name** (consumer must normalise) |
| Warnings vs blockers | Advisories acknowledged per proposal; blocks never | `can_apply`/`ok` correct in the policy (`:359-368`) | Match in data; the HUD seam breaks it (B1) |
| Acknowledgement lifetime | Clears when geometry, rules or issue set changes | Documented in the header `:28-31` and report §4; caller clears; no stored state | Match |
| Strict growth | Applies zoning, setbacks, height, access and fit as filters; never reuses overrides | `evaluate_for_growth()` `:374-386` erases `acknowledged`; `eligible` is `strict_eligible` | Match |
| No district mutation | Evaluation changes no district state | `get_polygon()` copy; test `:594` proves polygon and area unchanged | Match |
| No price | Price belongs to the quote path | No money field or key | Match |
| Snapshot fields | BC1.5 produces no HUD snapshot field | None added | Match (nothing to break) |
| Contract requests | Frozen signatures unchanged; exceptions in the report | None edited; §9 note uses §11 format | Match, with a process caveat below |

**Process caveat.** Report §5's integration snippet calls `BuildingLotPolicy.evaluate()` directly
from BC2.1 (lane B). `skills/01 §1` allows another system only through `ServiceLocator`, and the
report's own §9 says the direct static call is the "fallback". The note is in the correct §11 shape
and names callers, signature, fallback and blocker, so the integrator can decide. But the sentence
"No frozen signature changed, so no CR is required" is not the same as "the cross-lane call is
allowed"; the integrator should either bless the precedent (`BuildingSitePrep` already calls
`SitePrepCalculator` directly) or approve the `&"lot_policy"` key. This does not block BC1.5; it does
block a clean BC2.1 handoff.

---

## 6. Does the report match reality?

**Verified true:**

- File list, "files edited: none", `.uid` sidecars, and the lane-discipline file list.
- 19 test methods and 194 assertions — counted and reproduced.
- `check: 257 scripts, 0 parse failures` — reproduced.
- `test_bc15_policy.gd 194 assertions, 0 failures` — reproduced.
- `test_architecture.gd 478 assertions, 0 failures` — reproduced.
- Every cited test line from `:100` through `:621` is correct except one (§ below): `:100`, `:138`,
  `:175`, `:204`, `:250`, `:269`, `:303`, `:322`, `:353`, `:382`, `:394`, `:421`, `:445`, `:501`,
  `:516`, `:594`, `:621`.
- The interface list (`default_rules`, `evaluate`, `evaluate_for_growth`, `zone_allows_use`,
  `make_issue`, `severity_name`, `legacy_reason_code`) matches the code.
- "Reads `ZoneParcel.get_polygon()` only as a copy", "no re-rotation/re-snap", "no service call",
  "no price", "no mutation", "no `print()`", "no `JSON`" — all true.
- The `BuildingPlacer` refusal table matches the real reason ids and strings, including the two
  `overlap` texts and the grading-halo explanation (`BuildingPlacer.gd:94-107`, `:173-183`).
- "No direct import of Building systems" — true in both files.
- "Windowed check NOT RUN" — honest, allowed by the task, and the exact integrator command is valid.

**Stale or inaccurate:**

1. **`test_strict_growth_rejects_a_manual_override` is cited at `:479`; it is at `:554`.**
   Line 479 is inside `test_site_access_is_ordinary_guidance`. The same wrong line is repeated in
   the acceptance table. This is a false citation, not a stale one.
2. **Full-suite count: report says `29362`, this tree gives `29377`. BC1.4: report says `293`, this
   tree gives `308`.** All five BC1.x files are green in the run above. The report says "final run
   ... after the wave's parallel lanes settled"; the numbers show a sibling landed more tests
   afterwards. Treat them as stale, not fabricated, and re-quote the current counts before the wave
   commit.
3. **Check-order item 1 includes the driveway's geometry validity, but the code checks it last**
   (`:309-343`), after zone, height and access. The order is otherwise correct.
4. **"The physical proposal is every shell plus the site work" is true for the neighbour checks and
   false for the road body** (`:190`). This is the report-level face of B2.
5. **Omission: the report never names the issue-record consumer.** It documents `severity: int`
   carefully but not that BC1.1 emits a string and BC1.4 reads a string. That is the one fact BC2.1
   needs from §2.

**Not verifiable by this review:** the earlier "transient failure" narrative (the sibling reports
describe the same contention; no trace remains), and the windowed boot smoke (not run here). The
report does not claim the windowed check passed, so there is no false claim there.

---

## 7. Verdict and what to do

**Implementation: complete for the headless gate; not ready for the BC2.1 seam without B1.**

All seven deliverables and all nine acceptance items are genuinely implemented and tested. The
geometry maths is careful: real clipping for containment, inclusive district bounds, positive-area
overlap, one issue per code and owner, acknowledgements erased for growth. The lane is clean and the
headless gates are green.

Before the wave gate, in order:

1. **Fix B1.** Emit `severity` as `&"advisory"`/`&"blocking"` (matching BC1.1 and the HUD), or add a
   documented normaliser and change the HUD contract. Update the tests that call
   `int(issue.get("severity", 0))`. Without this, BC2.1 shows blocking lot issues as warnings and
   offers an acknowledge button that cannot help.
2. **Fix B2.** Include the site and the driveway in the road-body test, or state in DESIGN/BC2.1 that
   site work is exempt from the band and why.
3. **Fix B3.** Replace the two `break`s in the lot-fit loop with `continue`; add the two-shell test.
4. **Fix B4** (or record it): type-check `a`/`b` in `_road_band` and `_distance_to_edges`, skip a
   malformed row.
5. **Correct the report:** the strict-growth line (`:554`), the current suite counts (29377 /
   BC1.4 308), the check order (driveway last), and the road-body coverage sentence.
6. **Integrator:** decide the cross-lane call (direct static call vs `&"lot_policy"` key) before
   BC2.1 starts; the report's §11 note is ready for that decision.

Status for the integrator: **ISSUES (non-blocking for the parse/test gates; B1 must be settled before
BC2.1 consumes the issue list).**
