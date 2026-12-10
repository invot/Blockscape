# BC4.1 props edit fix — loose props survive a live Studio geometry edit

- Lane B · wave 4 · tree `D:/projects/Blockscape-creator`, branch
  `codex/building-creator` at `1750f08` plus the uncommitted Wave 4 tree.
- Scope: the BC4.3 handoff. A Studio geometry edit must keep the loose legacy
  props (awning, HVAC) that an authored blueprint carries. This is
  pass-through data, not a Studio control.
- Result: the session keeps an independent copy of the opened rows and hands it
  to every reprojection and save. The rows and their price survive a geometry
  edit, undo, redo, save and reopen. No `ExteriorDraft` change was needed. No
  Git change, tag, stage or commit. No HUD or `StudioFeatureTools.gd` edit.

## 1. What was wrong

`BuildingBlueprint.props` is a loose list beside the authoring value. The
assembly already accepts an optional `props` draft key and validates it, and
`BlueprintLibrary` already saves and loads the list. The Studio lost it on the
first edit:

1. `StudioSession.value()` returned only `title`, `stories`, `features` and
   `options`. It did not include `props`.
2. `StudioSession._init()` kept the opened shell in `blueprint`, but every
   geometry change calls `_reproject()`.
3. `_reproject()` calls `ExteriorAssembly.assemble(value())`. Without the key,
   the fresh blueprint has an empty `props` list.
4. Undo and redo restore the draft and reproject the same way. Save then writes
   the prop-less blueprint.

The session did not hold any other copy of the rows, so the original values
were gone after the first edit.

## 2. Reproduction

A new focused test first failed on the unmodified session:

```
ISO="$(mktemp -d)"; export APPDATA="$(cygpath -w "$ISO")"
bash scripts/test.sh bc21_studio
```

```
test_bc21_studio.gd             395 assertions, 1 failures
FAIL  test_bc21_studio.gd: test_loose_props_survive_a_studio_geometry_edit_and_reopen
      :: the reopened session carries both props: got 0, want 2
test.sh: FAILED (exit 1)
```

The test authors a shell through the real session, attaches one awning and one
HVAC to the authored blueprint, saves it, opens a new session on it, and makes
one geometry edit. The old session reported 0 rows straight after the open.

## 3. The fix

Only `systems/building_editor/BuildingStudio.gd` changed:

- `StudioSession` keeps `_props: Array[Dictionary]`, one independent deep copy
  taken from the opened shell (`source.props`, or the snapshot as a fallback)
  before the first assembly. A later edit of the source resource cannot change
  the session's rows.
- `value()` appends `props` through `_copy_props()` when the list is non-empty.
  Every `_reproject()` and save therefore sees the original rows, and callers
  without props keep the old draft shape.
- `_copy_props()` copies only Dictionary rows, deep. The assembly validates the
  rows again on every rebuild, so an invalid row is refused there as before.

Props stay outside `ExteriorDraft` and its history. They are not editable, so
they need no draft bucket, no undo entry and no HUD control. Undo and redo of a
geometry edit reproject the draft and the unchanged `_props` copy is added back.

No change was made to `ExteriorAssembly.gd`, `BlueprintLibrary.gd`,
`ExteriorDraft.gd`, `StudioFeatureTools.gd`, `data/BuildingBlueprint.gd` or any
file under `ui/`.

## 4. Regression test

`tests/test_bc21_studio.gd`, one new test:
`test_loose_props_survive_a_studio_geometry_edit_and_reopen`.

It checks, in order:

- the authored shell carries authoring data and both prop rows;
- the reopened session reports both rows in `value()`;
- mutating the source shell's `xform` after the open does not change the
  session's copy;
- one real block edit adds one undo entry and the reprojected blueprint still
  has both rows;
- the prop charge is still 181 700 cents ± 100 (38 000 + 120 000, × 1.15);
- undo and redo each keep both rows;
- save writes the rows and the canonical price;
- the first load from disk (no cached copy) carries both rows and the same
  price, and a new session on it reports both rows and the same price.

The final load is deliberately the first load of that path in the test. Godot's
resource cache would otherwise return the pre-save resource and hide the saved
state.

Result after the fix: `409 assertions, 0 failures`, exit 0.

## 5. Commands and results

All runs used a fresh isolated `APPDATA`; the temporary directory was deleted
after each run.

| Command | Observed | Exit |
| --- | --- | --- |
| `bash scripts/test.sh bc21_studio` (before the fix) | `395 assertions, 1 failures` — the new test | 1 |
| `bash scripts/test.sh bc21_studio` | `409 assertions, 0 failures` | 0 |
| `bash scripts/check.sh` | `check: 317 scripts, 0 parse failures` | 0 |
| `bash scripts/test.sh bc41_tools` | `349 assertions, 0 failures` | 0 |
| `bash scripts/test.sh bc43_templates` | `344 assertions, 0 failures` | 0 |
| `bash scripts/test.sh architecture` | `576 assertions, 0 failures` | 0 |
| `bash scripts/test.sh` | `34 574 assertions, 0 failures` — OK | 0 |

An earlier full run overlapped two sibling edits and recorded 5 transient
failures: 4 in `test_bc42_assembly.gd` (edited at 11:34, while that run was in
progress; it passes alone at `192/0`) and 1 in `test_p61_fuzz.gd` (the sibling
`MAX_FLOORS` change to 20 left its 13-floor fixture stale). The sibling updated
the fuzz test at 11:36; it passes alone at `635/0`. The final full run above
started after both edits and is green. The full run re-ran `test_bc21_studio.gd`
(409/0), `test_bc41_tools.gd` (349/0) and `test_architecture.gd` (576/0).

## 6. Limits

- Props remain pass-through data. There is no prop control, no prop mesh path
  and no per-prop undo. This fix only keeps the rows and their price.
- Only the awning and HVAC catalogue ids were exercised. Signage uses the same
  row shape and cost map; it is not in the focused test.
- The test is headless. It opens the real `StudioSession`; no windowed run was
  made.
- A legacy shell (no authoring data) also gets `_props` from its blueprint, but
  the focused repro is the authored shell named by BC4.3.

## 7. Files

| File | Change |
| --- | --- |
| `systems/building_editor/BuildingStudio.gd` | session `_props` copy, `props` in `value()`, `_copy_props()` |
| `tests/test_bc21_studio.gd` | one focused regression test |
| `agent-runs/building-creator/wave-4/BC4.1.props-edit.fix.report.md` | this file |
| `agent-runs/building-creator/wave-4/BC4.1.props-edit.fix.done` | one-line marker |
