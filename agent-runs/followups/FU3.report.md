## FU3 — CR-024 (one Bulldoze gesture = one undo entry): report

Lane C (additive `core/CommandStack.gd`) + lane I (`systems/interaction/**`, its two test files).
Engine `4.8.beta3.official.c51ff06e8`, resolved by `scripts/godot.sh`.
`docs/CONTRACT-REQUESTS.md` was NOT edited (run override); the CR-024 resolution is under
**Proposed CRs** below. No frozen signature was changed or removed.

Files edited: `core/CommandStack.gd` (additions only), `systems/interaction/DemolishTool.gd`,
`systems/interaction/DemolishGestureCommand.gd` (comments only), `tests/test_command_stack.gd`,
`tests/test_interaction.gd`.

### 1. `CommandStack.begin_group()` / `end_group()` — FIXED

- `core/CommandStack.gd:22` `class CommandGroup extends EditorCommand` holds the members and is
  the single undo entry; its `cost_cents` is the sum, while each member applies and refunds its
  own cost inside `execute()` / `undo()` (the stack never edits cost).
- `core/CommandStack.gd:111` `begin_group(label)`; `:123` `end_group()`; `:137` `is_group_open()`.
- `core/CommandStack.gd:86` `commit()` captures a command into the open group after its own
  `execute()` succeeds; nothing reaches `_undo` until `end_group()`, which pushes with
  `allow_merge = false` (`:211` `_push()`), so a gesture never merges into the previous stroke.
- `core/CommandStack.gd:229` `_abort_group()` runs when a member's `execute()` returns false: it
  undoes the members already executed newest first under `is_executing = true` (a commit from such
  a rollback is rejected, contract §4 rule 4), clears the group and keeps it open but empty, so the
  caller's matching `end_group()` is valid and adds no entry.
- `core/CommandStack.gd:144`, `:162` `undo()` / `redo()` return false while a group is open (the
  same rule as Ctrl+Z during a live stroke); `:200` `clear()` drops an open group with the history.

Tests in `tests/test_command_stack.gd` (all pass):
- `:292` `test_a_group_is_one_undo_entry_in_reverse_and_one_redo_entry_in_order` — two members,
  one undo entry, undo order `second:undo, first:undo`, redo order `first, second`, treasury
  charged once, refunded exactly and re-charged exactly; Ctrl+Z is refused mid-group.
- `:324` `test_a_nested_group_is_refused_and_leaves_the_outer_group_alone`.
- `:336` `test_an_empty_group_adds_no_entry_and_emits_nothing`.
- `:351` `test_a_group_never_merges_into_the_previous_entry`.
- `:360` `test_a_failed_member_rolls_back_the_members_already_executed` — rollback order
  (`second:undo, first:undo`), exact refund, no entry, and the matching `end_group()` adds nothing.
- `:389` `test_a_commit_from_a_group_rollback_is_rejected` — the rollback runs under
  `is_executing`, so a member's `undo()` cannot commit a change that the group then wipes.
- `:407` `test_clear_drops_an_open_group`.

### 2. One Bulldoze drag / marquee is one undo entry — FIXED

- `systems/interaction/DemolishTool.gd:34` `GROUP_LABEL`; `:164-176` the press opens the group and
  the release closes it; `:246`, `:256` `demolish_in_polygon()` opens and closes it around the whole
  marquee; `:71`, `:79`, `:88` `activate()` / `deactivate()` / `cancel()` close it so no group can
  leak past a stroke; `:343` `_open_gesture_group()` and `:350` `_close_gesture_group()` never nest
  into a group another owner already opened.
- `systems/interaction/DemolishTool.gd:328` `_demolish_prop()` commits each `RemovePropCommand`
  straight into the open group, so props sit in the same entry as the owner lanes' commands. The
  `DemolishGestureCommand` composite remains as the group-less path for a direct `demolish()` call,
  and `systems/interaction/DemolishGestureCommand.gd` now says so.
- No lane R/B/Z edit: those owners already answer `EventBus.action_requested(&"demolish", target)`
  with `CommandStack.commit(...)`, and the signal is synchronous, so their command lands in the
  group the tool opened.

Tests in `tests/test_interaction.gd` (all pass):
- `:1130` `test_a_mixed_gesture_is_one_undo_entry_and_one_redo_entry` — one drag over a prop, a
  road, a building and a lot; each owner answers the bus with its own costing command. Exactly one
  undo entry; undo refunds `8_000` cents to the starting balance and restores the prop; undo order
  is `lot:undo, building:undo, road:undo`; exactly one redo entry; redo re-applies in commit order
  (`road, building, lot`), re-charges exactly `8_000` and leaves one entry.
- `:1206` `test_a_mixed_marquee_is_one_undo_entry` — a real `RoadNetwork` is attached to
  `RoadService`, and the marquee runs through the real press → `set_marquee_polygon()` → release
  path over a building, a lot, a prop and the road. The release closes the group the press opened
  (no nested group); one undo entry; treasury down `8_000`; one undo restores it exactly and brings
  the prop back, newest-first undo order; exactly one redo entry; redo re-applies all four in commit
  order and re-charges exactly `8_000`.
- `:1304` `test_cancel_and_deactivate_close_the_gesture_group` — Esc/cancel and deactivate both
  close the group, leave one undoable entry each and leave `is_group_open()` false.

### 3. Stale UI-scale comments in `tests/test_interaction.gd` — FIXED

`tests/test_interaction.gd:1518-1523` now says a scale is clamped to
`GameSettings.MIN_LOGICAL_WIDTH` (1120 px), so 150 % needs 1680 px of window width and a 1280 px
window applies 114 %. The old text (150 % needs 1920 px, 1280 px clamps to 100 %) is gone; no other
1920 / “clamped to 100 %” text remains in the file. The test body already used
`GameSettings.factor_for()` and is unchanged.

### Gates (real output, final run)

```
$ bash scripts/check.sh
check: 246 scripts, 0 parse failures
check.sh: OK (project parse)
check=0
```

```
$ bash scripts/test.sh
test_command_stack.gd            89 assertions, 0 failures
test_interaction.gd             311 assertions, 0 failures
...
tests: 27598 assertions, 0 failures
test.sh: OK
test=0
```

(The whole-suite count moves between runs because other fix agents commit to this checkout in
parallel; the two files above are this run's, and both focused runs exited 0.)

### Proposed CRs

The integrator should paste this over the CR-024 entry in `docs/CONTRACT-REQUESTS.md` (above
`## Resolved`) and document the three functions in `skills/01-architecture-contracts.md` §4 when
the contract version is bumped.

```markdown
### CR-024 — One Bulldoze gesture is one undo entry only for props
- **Requested by:** lane I (P2.1 fix)
- **Status:** resolved (FU3) — option (a), an additive group API in lane C
- **Resolution:** `CommandStack` can group commits. Every `commit()` between `begin_group()` and
  `end_group()` is recorded as ONE undo entry, including a command another lane's owner commits
  while answering `EventBus.action_requested` (the signal is synchronous, so the owner's command
  lands in the open group). No frozen name changed; all three functions are additive.
- **New signatures:**
  - `func begin_group(label: StringName) -> void`
  - `func end_group() -> void`
  - `func is_group_open() -> bool`
- **Behaviour:**
  - `end_group()` pushes the group as one undo entry; `undo()` reverses the members newest first,
    `redo()` re-applies them in commit order;
  - the stack emits `command_committed` once for the group, at `end_group()`, and `stack_changed`
    once; members emit neither;
  - a nested `begin_group()` is refused with `push_error` and leaves the outer group open;
  - an empty group adds no entry and emits nothing;
  - a member whose `execute()` returns false rolls back the members already executed (newest
    first) under `is_executing`, refunding their costs through their own `undo()`, and leaves the
    group open but empty, so the caller's matching `end_group()` is valid and adds no entry;
  - `undo()` / `redo()` return false while a group is open (the same rule as Ctrl+Z during a live
    stroke); `clear()` drops an open group; a group never merges into the previous entry.
- **Lane I use:** `DemolishTool` opens the group on press and closes it on release, and around
  `demolish_in_polygon()`, so one drag or marquee over props, roads, buildings and lots is one undo
  entry and one redo entry. `DemolishGestureCommand` remains for group-less calls.
- **Blast radius:** core additive only plus lane I's tool. Lanes R, B and Z need no edit: their
  existing `CommandStack.commit()` inside the `demolish` answer joins the group automatically.
- **Fallback removed:** the per-object undo granularity for roads, buildings and lots is gone.
```

### Known gaps

- **`DemolishGestureCommand` is now the group-less path only.** Every production gesture opens a
  group, so the composite is reached only by a direct `DemolishTool.demolish()` call (a public
  method) or a test. It is kept rather than deleted: the prompt names it, and it still defines the
  one-entry behaviour for a caller that removes props outside a gesture. If the integrator prefers
  one implementation, deleting it and `_gesture` is a behaviour-preserving follow-up.
- **`end_group()` with no open group** is a caller bug and is refused with `push_error`; the tool
  cannot reach it (it tracks `_group_open` and re-checks `is_group_open()`), so it is not tested.
- **`clear()` during a gesture** drops the group; the changes already applied stay and become
  unundoable. That is the existing save/load rule ("a loaded city has no undo history"), now stated
  in the function.
- **A failed marquee member rolls back the whole marquee** and the tool still returns the target
  count. That follows the prompt's rollback rule; the toast does not say "nothing was removed".
- **No windowed probe was run.** The change is undo plumbing with no new visual; the tests drive
  the real tool, network and treasury headless.
