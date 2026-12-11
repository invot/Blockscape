## CP4.4 review-fix — bounded advisory list, honest refusal, preset thumbnails (lane H)

Scope stayed inside the CP4.4 HUD grant (`ui/community/**`, `ui/flyout/flyout_content.gd`
Community rows, `tests/test_cp44_hud_review.gd`). No git operations; the checkout was not
mutated. `keep_draft` session behaviour is CP4.1's, untouched here.

- Files edited: `ui/community/community_planner_hud.gd`,
  `ui/community/community_planner_hud_host.gd`, `ui/community/dev/cp44_probe_body.gd`,
  `tests/test_cp44_hud_review.gd`.
- Files created: this report and `CP4.4.review-fix.done`.

### 1. Long advisory sets no longer hide the footer

- The advisory rows now live in an inner vertical `ScrollContainer`
  (`ModalAdvisoryScroll`) with a bounded height: **7 whole rows** (`ADVISORY_ROW_HEIGHT = 26`
  including separation, `MAX_ADVISORY_HEIGHT = 182`). The list never ends on a half-clipped row.
- The **Acknowledge all N advisories** control is pinned **above** the scroll, and
  **Back / Commit** stay outside it, so all three are continuously reachable at 720p.
- The individual checkboxes and the hard Confirm gate are unchanged; the collective control
  still mirrors the list.
- New accessors: `get_advisory_scroll() -> ScrollContainer`, `get_modal_card() -> Control`,
  `get_pending_quote_revision() -> int`, `get_commit_advisory_signature() -> String`.

### 2. "The plan's cost changed" only when it did

The host now captures the revision and advisory signature the modal displayed, refreshes, and
asks `CommunityPlannerHud.show_commit_refused(sent_revision, sent_advisories) -> bool`:

- **revision differs, or the advisory set differs** → changed-cost state: banner
  "The plan's cost changed", republished numbers, checks reset, Confirm re-blocked, hint strip
  repeats it;
- **same revision and same advisory set** (insufficient funds, a blocking gate, a stale world) →
  the modal stays closed, no banner is shown, and the session's own reason
  (`get_last_refusal()`, duck-typed) is kept in the hint strip. Nothing claims a cost change.

`show_commit_refused()` keeps default arguments (`-1`, `""`) so a direct caller still gets the
changed state; the host always passes the captured pair.

### 3. Preset thumbnails

The Streets preset row now renders `PlannerPatternCard` (the same card the pattern row uses)
instead of a text button, fed from `presets[].thumbnail` (falling back to `preview`), with the
description as the tooltip. `get_preset_card(id) -> PlannerPatternCard` is the new accessor;
`get_preset_button()` still answers (the card is a `Button`). A press still sends
`apply_preset {preset, id}`.

### 4. Typed fix guards (CP4.1 probe finding)

`_is_falsey()` compared `value == false` on a `Variant`, which raises
"Invalid operands 'Dictionary' and 'bool'" for every issue whose `fix` is a descriptor
Dictionary — one SCRIPT ERROR per issue row. It now type-guards in order: `null`, `bool`,
`String`, `StringName`, `Array`, `Dictionary`, and only then answers false. `fix` is exercised in
all supported shapes: `true`, a descriptor Dictionary, a non-empty String, `false`, and absent.

### Tests

`tests/test_cp44_hud_review.gd` — **157 assertions, 0 failures**. New:

- `test_thirty_five_advisories_keep_the_footer_reachable` — 35 rows: the scroll exists and is
  bounded to the cap, the row list is taller than the window (so it scrolls), the modal card's
  minimum height stays inside 720, the acknowledge-all control exists, Confirm starts blocked,
  the footer button takes keyboard focus, one tick acknowledges all 35 and unblocks.
- `test_issue_rows_render_every_supported_fix_type` — five issues (bool, descriptor Dictionary,
  String, `false`, absent): all five rows render, the first three get a Fix button, the last two do
  not, and pressing the descriptor row's Fix sends `fix_issue {code, target_key}` with the `target`
  spelling resolved.
- `test_a_hard_refusal_does_not_claim_a_cost_change` — same-revision refusal: modal stays closed,
  `is_commit_modal_changed()` false, no notice text, status keeps the session's reason
  ("Not enough funds for this plan.").
- `test_acknowledge_all_clears_every_advisory_and_the_gate`,
  `test_a_new_quote_resets_the_acknowledge_all_control` (from the follow-up) still pass.
- Preset test now drives the card (`get_preset_card`) and asserts the id and tooltip.

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` (each touched file, then the project) | **0** | `check: 469 scripts, 0 parse failures` |
| `bash scripts/test.sh cp44_hud_review` | **0** | `tests: 157 assertions, 0 failures` |
| `bash scripts/test.sh cp15_hud` | **0** | `tests: 302 assertions, 0 failures` |
| `bash scripts/test.sh cp35_hud_panels` | **0** | `tests: 173 assertions, 0 failures` |
| `bash scripts/test.sh hud_binding` | **0** | `tests: 635 assertions, 0 failures` |
| `bash scripts/test.sh hud_chrome` | **0** | `tests: 523 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | **0** | `tests: 813 assertions, 0 failures` |
| `bash scripts/test.sh` | **0** | `tests: 46304 assertions, 0 failures` |
| `"$(bash scripts/godot.sh)" --path . -s res://ui/community/dev/cp44_probe.gd` | **0** | `PROBE PASS cp44_hud_review_720p` |

One full-suite run aborted mid-way inside `tests/test_bc62_growth.gd` (another lane's file, no
summary line, exit 1); the immediate retry was green at 46,289 assertions. Recorded, not hidden.

### Windowed capture (1280×720, real Main, 35-advisory fixture)

`cp44_720p_commit_modal.png` — 35 advisories, "Acknowledge all 35 advisories" pinned above a
seven-row scroll, Back/Commit visible at the bottom of a card that fits 720p.
`cp44_720p_changed_cost.png` — after the revised quote: banner, `$15,000`, checks reset,
Confirm blocked, footer still reachable.

Probe checks that pass: 35 rows listed; card fits 720p; scroll bounded; hard refusal leaves the
modal closed with no banner and the session's reason; revised quote reopens with the banner;
Back/Commit inside 720p in the changed state; both issue rows render with their typed fixes;
close flow and flyout rows unchanged.

**Probe log: 0 `SCRIPT ERROR` lines** (`grep -c 'SCRIPT ERROR'` on the full run output), with a
descriptor-Dictionary fix and a bool fix present in the snapshot.

### Remaining work

- Only the advisory list is bounded. A very long **quote item list** still grows the card; if a
  plan ever quotes dozens of lines, the same inner-scroll treatment is needed for `ModalLines`.
- `PrimaryButton` still has no distinct `disabled` stylebox in `ThemeBuilder` (`ui/theme/**`,
  outside this grant), so a blocked Confirm is functionally disabled but not strongly greyed.
- `keep_draft` closing the session is CP4.1's fix (CR-C in the main report).
