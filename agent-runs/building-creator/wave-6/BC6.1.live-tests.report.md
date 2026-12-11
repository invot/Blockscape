# BC6.1 live-lot durable tests — report

- Date: 2026-12-11
- Workspace: `D:/projects/Blockscape-creator`
- Engine: `scripts/godot.sh` → `Godot 4.8.beta3.official.c51ff06e8`
- Scope: `tests/test_bc61_workflows.gd` only. The Studio agent owns the production
  fix; this report does not claim it. No production, UI, contract or Git change.
- Verdict: **COMPLETE — 288 assertions, 0 failures, exit 0** on the current working
  tree.

## What the tests now cover

### 1. Stale quote: observe the target lot before Apply (`:562`)

The old test only pressed Apply on a stale revision. The new test keeps two lots
alive and measures the live-lot repair at the seam the HUD uses:

- The target is a 40 × 40 commercial lot with a staged storefront quote. The
  other is a 20 × 20 residential lot.
- The other lot is genuinely edited through `ApplyLotEditCommand` while the quote
  is open (`_commit_new(_box(), OTHER_LOT_ID, Vector2(50, 50))`). The target quote
  keeps its revision and `can_apply()` stays true; the context emits no
  `editor_state_changed`. The other lot's building is still there at the end.
- `parcels.touch(LOT_ID)` before any Apply: the context publishes a changed state,
  `quote["stale"]` is true, `can_apply()` is false, and the revision on screen is
  still the one the player saw.
- Apply with that old displayed revision is refused. Treasury and undo count are
  unchanged and the target lot stays empty. The review toast is shown.
- The refused quote is re-read fresh (`stale=false`, `can_apply=true`, a new
  revision). The **old revision is refused a second time after the refresh**, which
  is the explicit reconfirmation check. Funds and undo are still unchanged and the
  fresh quote keeps its price.
- Apply with the fresh revision succeeds. The debit equals the reviewed charge,
  one undo entry is added, and undo refunds the charge, empties the target lot and
  leaves the other lot's entry alone.

This is the durable form of `shots/bc6_coord_review/repro.log` F3
(`target lot changes notify creator before user input` — FAIL before the fix).

### 2. Live template identity through save, load and reopen (`:834`)

- Fixture: a 50 m commercial lot, the real stock storefront
  `tmpl_corner_storefront` / `stock_corner_storefront`, opened through
  `StudioLotContext`, with `var_store_render` and `cw_store_brick` selected.
- Apply runs through the live lot. The placed record must contain the exact
  `template_id`, `variant_id` and `colorway_id`.
- The city saves to a process-unique slot (`session_slot`). The building is then
  removed and the lot released, so the load cannot pass on live memory. After
  `SaveService.load_slot`, the shell keeps its lot, its protection and the exact
  three ids.
- The occupied lot reopens through `StudioLotContext` twice: from the restored
  building (the `edit_shell` route) and from the occupied parcel (the
  `edit_live_lot` route). The parcel resolves its building. Both reopened sessions
  report the same template, elevation, colorway and a non-empty template record.
- The slot file is deleted at the end.

This is the durable form of `repro.log` F7 (`template handle immediately after
live Apply`, `template handle after reload` — FAIL before the fix).

### 3. Presentation test isolation (`:708`)

`test_live_presentation_frames_and_restores_camera_clock_and_view` loads the real
`Main.tscn`, so it cannot take `_begin()`/`_end()` without installing fixture
services into the scene. It now snapshots `Ids.snapshot()` and the
`user://blueprints` file list at the start, and on every exit path:

- restores the `Ids` table exactly, and
- deletes only `.tres` files that did not exist before the test.

Evidence that the guard is needed, in file order: before this change the method
moved the shared `tmpl` counter 0 → 2 (`shots/bc6_template_regression/bisect_bc61.log`),
and the old `bc61 → bc43` repro failed `test_a_fresh_process_write_mints_new_ids`.
On the current tree the full-file order still shows `tmpl=2` after the method body;
the guard returns it to 0: the ordered run prints
`POST test_bc61_workflows.gd tmpl=0` and bc43 now passes.

In a process that runs **only** this method, `tmpl` does not move (0 → 0) and the
method creates no user blueprint file. The three files seen in the full-file run
(`bc61_plain.tres`, `bp_5.tres`, `bp_t.tres`) are written earlier by
`test_templates_open_variants_layouts_save_and_place_exactly`, inside its own
`_begin`/`_end`; they are left alone, not deleted by the presentation guard. The
file-deletion path has no live file to remove in this state, but it only ever
targets `.tres` files absent from the start snapshot.

## Results

All runs used `cd /d/projects/Blockscape-creator`, a fresh isolated
`APPDATA`/`LOCALAPPDATA`, and `scripts/godot.sh`.

| # | Command | Result |
|---|---|---|
| 1 | `bash scripts/test.sh bc61_workflows` | **288 assertions, 0 failures**, exit 0 |
| 2 | ordered runner, `bc61_workflows,bc43_templates` | **635 assertions, 0 failures**, exit 0; bc43 347/0; `POST bc61 tmpl=0` |
| 3 | presentation method only (scratch runner, since deleted) | 0 failures; `tmpl` 0 → 0; no new user file |
| 4 | pre-fix probe (`shots/bc6_coord_review/repro.log`) | 17 checks, 7 failures: F3 notification, F7 identity after Apply and after reload |

Run 1:

```bash
cd /d/projects/Blockscape-creator
rm -rf /tmp/bc61_final /tmp/bc61_final_local
mkdir -p /tmp/bc61_final /tmp/bc61_final_local
export APPDATA="$(cygpath -w /tmp/bc61_final)"
export LOCALAPPDATA="$(cygpath -w /tmp/bc61_final_local)"
bash scripts/test.sh bc61_workflows
# test_bc61_workflows.gd          288 assertions, 0 failures
# tests: 288 assertions, 0 failures
# test.sh: OK
```

Run 2:

```bash
rm -rf /tmp/bc61_order /tmp/bc61_order_local
mkdir -p /tmp/bc61_order /tmp/bc61_order_local
export APPDATA="$(cygpath -w /tmp/bc61_order)"
export LOCALAPPDATA="$(cygpath -w /tmp/bc61_order_local)"
"$(bash scripts/godot.sh)" --headless --path . \
  -s res://shots/bc6_template_regression/ordered_runner.gd -- bc61_workflows,bc43_templates
# POST test_bc61_workflows.gd  tmpl=0
# test_bc61_workflows.gd      288 assertions, 0 failures
# test_bc43_templates.gd      347 assertions, 0 failures
# ordered: 635 assertions, 0 failures
```

The file grew from 227 to 288 assertions (61 new). The count is the exact scoped
result. `bc43_templates` ran only as the Ids-isolation check from the template QA
report, not as a lane gate; no other lane was run.

## Dependency on the Studio fix

The tests are written against the live-lot repair the Studio agent is landing:

- `BuildingStudio.gd:263` `StudioSession.template_authoring()`, used by
  `StudioLotContext._request()` at `StudioLotContext.gd:271`;
- `StudioLotContext._connect_world()` / `_on_parcel_changed()` at `:148-174`.

Both are present in the current working tree, and the tests pass with them. If
`template_authoring()` is absent, the whole file cannot parse, because
`StudioLotContext` references it; rerun after the Studio change settles.

## Limits and outside scope

- Full suite, other lanes, screenshots and visual checks were not run.
- `test_templates_open_variants_layouts_save_and_place_exactly` still leaves
  `bc61_plain.tres`, `bp_5.tres`, `bp_t.tres` and a `tmpl_2` library record in
  `user://blueprints` inside its own `_begin`/`_end`. It is outside the requested
  presentation isolation and was not changed.
- `tests/test_bc43_templates.gd:834` still has no defensive `Ids.restore({})`.
  It is not touched here; the old bc61 → bc43 failure disappears because bc61 now
  restores `tmpl` to 0.
- No production, UI, contract or Git change. The only edited file is
  `tests/test_bc61_workflows.gd`; the scratch presentation runner was deleted.

## Files

- `tests/test_bc61_workflows.gd` — three test changes above.
- `agent-runs/building-creator/wave-6/BC6.1.live-tests.report.md` — this file.
- `agent-runs/building-creator/wave-6/BC6.1.live-tests.done` — marker.
