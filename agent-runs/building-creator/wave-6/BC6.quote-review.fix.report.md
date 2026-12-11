# BC6 quote-review fix — the stale quote's review press

- Workspace: `D:/projects/Blockscape-creator` (Git Bash `/d/projects/Blockscape-creator`).
- Engine: the pinned `4.8-beta3` from `scripts/godot.sh`.
- Scope: behavior only. No layout, theme, control or geometry change. No edit to the
  actual main checkout, no temporary merge worktree, no Git write.

**Result: PASS.** The real bound HUD's primary button now offers an actionable
"Review the quote" press on a refreshable stale quote. The review press spends nothing
and pushes no undo. The existing "Confirm new price" press then completes the refreshed
proposal exactly once. A stale site plan that cannot refresh stays disabled.

## 1. What was wrong

`StudioLotContext` publishes a stale quote when the target lot or building moves. The HUD
correctly named it "Review the quote", but `_apply_gate()` disabled the primary for every
stale quote. The player could not invoke the review, so the existing refresh-and-confirm
path was unreachable. The reproducer logged:

```text
HUD after external touch: label=Review the quote disabled=true
FAIL  real HUD exposes an actionable quote review after external touch
```

## 2. Fix

### Producer — `systems/building_editor/StudioLotContext.gd`

- `can_review_quote()` returns true only when the stale quote can be cleared by
  `_refresh_revision_bases()`: the lot revision base or the building revision base no
  longer matches the live city.
- It is false for a fresh quote, a `site_stale` site/road plan, a removed target and a
  policy-only stale quote whose target revisions did not move. Those are hard blocks.
- `get_editor_snapshot()` publishes the result as `apply_quote.reviewable`. A missing key
  reads as false, so legacy sessions and older callers keep Apply disabled.

### HUD — `ui/building_creator/building_creator_hud.gd`

- In `_apply_gate()`, the stale branch enables the existing primary with the same
  "Review the quote" text only when `reviewable` is true and `site_stale` is false.
- The press uses the existing `_on_primary_pressed()` path: `apply_lot` with the displayed
  `quote_revision`, and no `confirm_quote_change` flag.
- The host's existing refusal handling sets the review-required state. The refreshed
  snapshot has `stale=false`; the same button becomes "Confirm new price" and sends the
  existing confirmation payload with the fresh revision.
- No control was added, moved or resized. The label, panel and footer are unchanged.

## 3. Behavior proven

The scratch probe binds the real `BuildingCreatorHudHost` to a real `StudioLotContext` on
a 50 m commercial lot and presses the real primary `Button`:

1. Fresh quote: button enabled, "Apply to district".
2. Stale site plan (`is_stale() == true`): `site_stale=true`, button disabled,
   "Review the quote". Clearing the plan restores Apply.
3. Other lot touched: quote stays current, button stays enabled.
4. Target lot touched: button "Review the quote", enabled. The first press:
   - balance unchanged, undo count unchanged, registry empty;
   - host stays bound;
   - button becomes "Confirm new price", enabled;
   - the quote is fresh with a new revision.
5. Second press: exactly one charge, exactly one undo entry, exactly one building, and the
   HUD session ends (the existing `apply_lot` ending action).

The F7 template identity after live Apply and after save/reload still passes in the same
probe.

## 4. Results

| Check | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `352 scripts, 0 parse failures` | **0** |
| `shots/bc6_quote_review/entry.gd` (real bound button) | `CHECKS 37 FAILURES 0` | **0** |
| `shots/bc6_coord_review/hud_entry.gd` (the bound reproducer) | `CHECKS 20 FAILURES 0`; `disabled=false` | **0** |
| `bash scripts/test.sh bc63_hud_workflows` | `299 assertions, 0 failures` | **0** |
| `bash scripts/test.sh bc61_workflows` | `288 assertions, 0 failures` | **0** |
| `bash scripts/test.sh` with a unique `APPDATA` | `37,711 assertions, 0 failures` | **0** |

The reproducer command:

```bash
cd /d/projects/Blockscape-creator
export APPDATA=$(cygpath -w $(mktemp -d))
GODOT=$(bash scripts/godot.sh)
"$GODOT" --headless --path . -s res://shots/bc6_quote_review/entry.gd
```

`hud_entry.gd` now prints `label=Review the quote disabled=false` and passes its check.

## 5. Durable test

`tests/test_bc63_hud_workflows.gd` gains
`test_a_reviewable_stale_quote_exposes_the_existing_review_press`. It binds the real host
and asserts:

- a reviewable stale quote offers the enabled "Review the quote" press;
- the press sends `apply_lot` with the displayed revision and no confirmation flag;
- the review refusal keeps the session open and becomes "Confirm new price";
- the second press carries the confirmation and the refreshed revision;
- a `site_stale` quote stays disabled even when a producer wrongly sets `reviewable`.

The existing stale test (without the `reviewable` key) still asserts a disabled button, so
legacy snapshots and hard blocks keep their behavior.

## 6. Hard blocks and false positives

- Blocking issues are checked before the stale branch and still disable Apply as "Blocked".
- `site_stale` is excluded twice: by the producer's `reviewable=false` and by the HUD's
  explicit `site_stale` check.
- A removed target building and a policy-only stale quote keep `reviewable=false`; one
  press cannot refresh them.
- A fresh quote, an unaffordable quote, an advisory-blocked quote and a no-op quote keep
  their existing gates. The new branch only runs for a stale quote with `reviewable=true`.
- Sessions that do not publish `reviewable` behave exactly as before.

## 7. CR-059

The CR-059 player-path gap is closed without a new intent. The existing
`apply_lot` + `quote_revision` + `confirm_quote_change` payload now does the whole
exchange: review, refresh, confirm, commit once. A dedicated `review_quote` action is no
longer needed for this path; the HUD keeps its existing controls and geometry.

## 8. Limits

- Headless probe only. The real HUD host, HUD and primary `Button` are bound and pressed
  through the real `pressed` signal, but no windowed screenshot or OS-level mouse click was
  taken. The panel geometry is unchanged from the retained compact HUD.
- The short top-bar status still reads "That action is not available right now." during
  the review refusal; the live block and the primary button carry the correct review and
  confirmation wording. This was not changed to keep the diff narrow.
