# BC6.1 live-lot production repair — template record and stale quote

- Workspace: `D:/projects/Blockscape-creator` (Git Bash `/d/projects/Blockscape-creator`),
  branch `codex/building-creator`, HEAD `d2200a8`.
- Engine: the pinned `4.8-beta3` from `scripts/godot.sh`.
- Scope: production files only — `systems/building_editor/BuildingStudio.gd` and
  `systems/building_editor/StudioLotContext.gd`. No UI, test, ledger or Git write in this
  repair. The test file is owned by a separate agent.

**Result: PASS.** The confirmed trace `shots/bc6_coord_review/repro.log` (17 checks, 7
failures) now runs 17 checks, 0 failures. Both live-lot failures are fixed.

## 1. F7 — the template record was lost after a live Apply

**Root cause.** `ExteriorAssembly.assemble()` rebuilds `authoring` without the `template`
key. `StudioLotContext._request()` passed that assembled shell to
`ApplyLotEditCommand.prepare()`, so the committed instance and every later save held an
anonymous shell. The library design still had the record; the placed copy did not.

**Fix.**

- `BuildingStudio.StudioSession.template_authoring()` (BuildingStudio.gd:263) returns
  `blueprint.authoring` with the session's resolved `_template_record` attached through
  `TemplateSchema.attach()`. With no record it returns a deep copy of the authoring.
- `StudioLotContext._request()` assigns that value to a `duplicate_blueprint()` of the
  session shell before `prepare()`. The duplicate keeps the stock resource untouched; the
  record now rides on the blueprint the command stores, so it survives the transaction,
  the placed instance, `SaveService.save_slot`/`load_slot` and a reopened live session.

The exact appearance is unchanged: only the `template` authoring key is added. The
selection is read from the session that staged it, never from a later global library
lookup.

**Proof.**

- Probe after live Apply:
  `template=tmpl_corner_storefront selected={variant_id:"var_store_render", colorway_id:"cw_store_brick"}`.
- Probe after save + reload: the same three ids.
- `test_live_apply_keeps_template_identity_through_save_and_reopen` (test agent): identity
  after Apply, after save/load, and on the reopened occupied-lot session, including the
  exact variant and colorway.

## 2. F3 — a target-lot change sent no editor update and left the old quote enabled

**Root cause.** `StudioLotContext` never listened to the world, so another writer could
change the target lot while the player looked at a quote that still said `can_apply=true`.

**Fix.**

- `open()` calls `_connect_world()`; `close()` calls `_disconnect_world()`.
- `_on_parcel_changed()` accepts only the target `parcel_id`.
  `_on_building_removed()` accepts only the target building, or a building the target
  parcel still lists. Any other lot or building is ignored.
- An accepted change sets `quote["stale"] = true` and emits `editor_state_changed` once,
  before any player input. `can_apply()` then returns false.
- `_committing` guards `apply_lot()` and both listeners while `CommandStack.commit()` runs,
  so the transaction's own parcel touch and replaced-shell signal cannot restage, publish
  or re-enter the apply. A re-entrant `apply_lot` returns false; the charge and undo entry
  stay single.
- The existing confirmation interface is unchanged. A stale apply is refused, the revision
  bases are re-read, the quote is restaged with a fresh revision, and only an explicit
  apply on that fresh revision spends money. `confirm_quote_change` from the HUD is still
  accepted; callers without it keep the working fresh-quote path.

**Proof (probe).**

```text
F3 editor updates=1 stale=true old revision=4102110285 displayed=4102110285 can_apply=false
PASS  target lot changes notify creator before user input
PASS  another lot cannot invalidate this quote
PASS  old quote refused
PASS  refusal leaves account and undo clean
PASS  reviewed quote applies
```

The stale quote keeps the revision the player saw. The old revision is refused without a
charge or an undo entry; the refreshed revision applies once and one undo restores it.
`test_live_stale_quote_requires_review_then_applies` (test agent) also proves that a
neighbouring lot build publishes no state change and keeps the quote current, and that the
old revision stays refused after the review.

## 3. Gates (final tree)

| # | Command | Observed | Exit |
|---|---|---|---|
| 1 | `bash scripts/check.sh` | `check: 352 scripts, 0 parse failures` | **0** |
| 2 | `"$GODOT" --headless --path . -s res://shots/bc6_coord_review/entry.gd` | `CHECKS 17 FAILURES 0` | **0** |
| 3 | `bash scripts/test.sh bc61_workflows` | `283 assertions, 0 failures` | **0** |
| 4 | `bash scripts/test.sh architecture` | `623 assertions, 0 failures` | **0** |
| 5 | `bash scripts/test.sh` with a fresh isolated `APPDATA` | `37,690 assertions, 0 failures` | **0** |

The probe ran with the command given in the brief:

```bash
cd /d/projects/Blockscape-creator
export APPDATA=$(cygpath -w $(mktemp -d))
GODOT=$(bash scripts/godot.sh)
"$GODOT" --headless --path . -s res://shots/bc6_coord_review/entry.gd
```

`test_bc61_workflows` is owned by another agent and was edited during this repair. One
intermediate isolated run (283 assertions) reported 3 failures while that file was being
written; the settled file passes 283/0, and the full suite run above is green. This repair
did not edit the test file.

## 4. CR-059 coordination

The stale-quote review request recorded as CR-059 stays the HUD's named review intent. This
repair does not add an interface:

- The producer keeps `apply_lot` with `quote_revision` and the existing
  `confirm_quote_change` payload.
- A stale quote is published, refuses an old revision, refreshes and asks again. The
  explicit confirmation is the next apply on the fresh revision.
- The HUD's existing stale branch still renders `Quote is stale: …` and disables the
  primary as "Review the quote"; the dedicated review control remains CR-059's HUD work.
  No UI file was touched.

## 5. Limits

- No windowed run in this repair. The proof is the headless probe, the focused suite and
  the full suite. The HUD's stale primary state was reviewed by reading
  `building_creator_hud.gd`, not by pressing it in a window.
- `close()` disconnects both world listeners (inspection); the current focused suite does
  not assert the connection count after teardown.
- The probe covers live Apply and district save/reload. The test agent covers the reopened
  occupied-lot session; a user fork save followed by a live Apply is not separately
  asserted.
