# BC4.3 fix — restart-safe template writes and placement-ready resolves

> Update: loose props now survive a variant resolve and bill once. See
> `BC4.3.props.fix.report.md`; it supersedes the loose-props limitation below.

- Lane: B · templates. Tree: `D:/projects/Blockscape-creator`, branch
  `codex/building-creator` at `1750f08` plus the uncommitted Wave 4 tree.
- Scope: the two template defects in `BC4.templates-lots.review.md`
  (D1, D2), the variant resolve carrying the source `authoring.feature_cents`
  (BC4.2 A2), and the write paths that could fork or corrupt a stored record.
  No commit, no tag, no contract edit, no sibling file changed.
- Result: a write after a restart mints fresh ids, a write by the published
  handle lands on the canonical blueprint file, and a resolved variant is a
  placement-ready shell with a fresh quote. The two-process probe passes
  twice, and every gate is green, including the full suite.

## Files changed

| File | Change |
|---|---|
| `systems/building_editor/features/templates/template_schema.gd` | `observe_ids()` moves the process-wide `Ids` counters past every id in a record; schema transforms observe their output and re-validate it |
| `systems/building_editor/features/templates/template_library.gd` | `save()` de-duplicates the template id; `save_copy()` mints both ids and reserves the source; `_persist()` resolves a handle to the canonical file, validates before the write, re-validates the read-back and refuses stock ids; `row_for()` observes ids |
| `systems/building_editor/features/templates/variant_resolver.gd` | the resolve rebuilds the shell through `ExteriorAssembly.assemble()`; `feature_cents` is published on success and refusal; a blocking assembly refuses `resolved_invalid`; loose source props are no longer copied into the shell |
| `tests/test_bc43_templates.gd` | five new tests and `_id_set()` (309 assertions total) |

`systems/building_editor/BlueprintLibrary.gd` keeps the BC4.3 delegation append
(131 added lines, 0 deletions vs `HEAD`). This fix added no contract change and
no new authoring key.

## What was wrong

### D1 — a write after a restart reuses the loaded ids

A stored `.tres` is the only memory a fresh process has. `Ids` counters start at
zero. Loading a template did not move them, so the first copy, variant or
colorway write minted `var_1` / `cw_1` again and wrote two rows with one id. A
copy also reused the source `template_id`, and a copy of an imported design
reused its in-memory path-shaped id. A write could overwrite an unrelated
blueprint at `user://blueprints/bp_1.tres`.

The reviewer's two-process probe reproduced this: 12 failing checks, including a
duplicated `var_1` / `cw_1`, a copy that shared `tmpl_1`, and a sentinel `bp_1`
that the copy overwrote.

### D2 — a write by the published handle forks the file

`TemplateLibrary` looks a design up by blueprint id, but a browse row publishes
`template_id` as its handle. A write by that handle (`rename_template`, a
selection, a variant or colorway add) found no blueprint and saved a second file
named `user://blueprints/tmpl_1.tres`. The original kept the old name and the
selection, and the library then held two templates with one identity.

### The resolve quote

`VariantResolver` duplicated the source blueprint, patched openings, slots and
attachments, and returned it. The copy kept the source shell's
`authoring.feature_cents`, its floor meshes and its opening cuts. A variant with
another roof, another attachment or a custom opening set therefore carried a
quote that no Save & Place of that variant produces.

## What changed

### Restart-safe ids

`TemplateSchema.observe_ids(value)` walks a record and calls `Ids.observe()` for
the template id, every variant id, every colorway id, every opening id and every
finish id. Every read path calls it: `TemplateLibrary.row_for()`,
`list_templates()` rows, `_find_blueprint()` and the schema transforms
(`add_variant`, `add_colorway`, `duplicate_variant`, `set_layout`, the opening
and selection setters). A browse, a load or a transform is now enough to move
the counters past the file. A transform re-validates its output, so a duplicate
that would previously be written is refused with `bad_variant` or
`bad_colorway`.

`save_copy()` takes both a fresh blueprint id and a fresh template id.
`_fresh_blueprint_id(reserved)` skips a file that already exists and the id the
source design holds in memory. `_fresh_template_id(extra)` skips every stored
handle. A copy can no longer alias the source or an unrelated design.

### Canonical writes and validation

`_persist(blueprint, record, forced_id)` is now the one write gate:

1. `TemplateSchema.validate(record)` runs before anything touches the disk. A
   duplicate id, a missing plan, a bad layout or a stock lock refuses here, so a
   malformed record never becomes a `.tres`.
2. The blueprint id is forced to the canonical file. A record loaded by its
   `template_id` handle is persisted to the blueprint that owns that handle.
   Stock refusal runs after this resolution, so a stock template cannot be
   bypassed by passing its handle.
3. The saved resource is read back and validated again. If the read-back does
   not validate, the write is undone and refused.

The stored `template_id` is unchanged by a rename or a handle write; only the
canonical file changes. Parked custom rows survive every write because the
whole record is written, not a rebuilt subset.

### Placement-ready resolve

`VariantResolver.resolve_record()` still projects the shared or parked custom
openings, the variant attachments and the colorway slots into the authoring
value. It then calls `_assemble_variant()`, which uses the frozen
`ExteriorAssembly.assemble()` path. The result has the floors, opening cuts,
finish materials and `feature_cents` of a fresh assembly of that variant. The
resolver re-attaches the template stamp with the chosen `selected` ids, so a
placed building keeps its own variant after the library selection moves on.

A blocking assembly now refuses with `resolved_invalid` instead of returning a
shell the placement would reject.

`feature_cents` is published on both the success and refusal dictionaries, so a
caller can show the variant's own feature line without reading the blueprint.

### Known behavior change

A resolve no longer copies the source blueprint's loose `props` rows into the
placed shell. The assembly has no props of its own, and copying the source props
made the resolve quote differ from a fresh assembly. Template attachments are
unaffected: they are projected into the variant's story buckets and built by the
assembly. If the product needs loose props carried through a template, that is a
new authored bucket, not a copy of the source shell.

## Evidence

### Two-process probe

The probe used one isolated `APPDATA` and two processes. `ProbeSave` built an
8 × 6 m gable shell, captured it, added a hip/render variant, added a slate
colorway, parked a custom 2.4 m opening and a porch on that variant, and saved.
`ProbeWrite` then ran twice, each time as a new process with empty counters. It
loaded by blueprint id, wrote by the published `template_id` handle, saved a
sentinel at `bp_1`, copied the template, and resolved the custom variant.

```
ISO="$(mktemp -d)"; export APPDATA="$(cygpath -w "$ISO")"
GODOT="$(bash scripts/godot.sh)"
STAMP="$(date +%s)"
"$GODOT" --headless --path . res://.bc43-probe/ProbeSave.tscn -- "$STAMP"
"$GODOT" --headless --path . res://.bc43-probe/ProbeWrite.tscn -- "$STAMP"
"$GODOT" --headless --path . res://.bc43-probe/ProbeWrite.tscn -- "$STAMP"
```

Final run: `PROBE_SAVE_RESULT checks=12 failures=0` and two times
`PROBE_WRITE_RESULT checks=39 failures=0`, all exit 0. The write checks cover:

- the write process starts with empty counters;
- the stored template loads and its record reads;
- the loaded variant and colorway ids are unique;
- one browse row carries the handle, before and after the writes;
- a variant add by the handle returns the canonical id, leaves one file, and
  creates no file named after the handle;
- a colorway add by the handle saves, validates, adds exactly one row, and
  keeps every id unique;
- a sentinel at `bp_1` survives a copy; the copy avoids `bp_1`, the source
  blueprint id and the source template id, and its record validates;
- the parked custom variant survives the restart, resolves with the custom
  2.4 m cut and its porch, keeps the stamp with the chosen variant and colorway,
  carries no source `feature_cents`, and re-assembles to the same price, feature
  total, floor count, floors and cuts as a fresh assembly.

The second write process repeated the whole set on a library that had already
been written once. It passed with the same 39 checks.

The pre-fix probe failed 12 checks, with exit 1: a copy shared `tmpl_1`, the
`bp_1` sentinel was overwritten, a handle write forked `tmpl_1.tres`, and
duplicate `var_1` / `cw_1` rows corrupted the record. The repo held no committed
probe; `.bc43-probe/` was a throwaway tree and was deleted after the run.

### Focused tests

`tests/test_bc43_templates.gd` now has 15 tests and 309 assertions. The five new
tests are:

- `test_a_fresh_process_write_mints_new_ids` — a restart with empty counters:
  browse, load, variant, colorway, custom park/restore, import copy, occupied
  `bp_1`, and a captured `tmpl_1` clash.
- `test_a_write_by_the_published_handle_keeps_one_file` — rename, selection,
  variant and colorway adds by `template_id`; canonical path only; parked row
  and browse row retained.
- `test_a_variant_resolve_is_placement_ready` — fresh quote, no source
  `feature_cents`, floor/wall/cut equality with a fresh assembly, stamp and
  selection kept, colorway geometry stable.
- `test_a_duplicate_record_is_refused_before_it_is_written` — no file on a
  refused duplicate.
- `test_an_incomplete_story_is_not_placement_ready` — `resolved_invalid` on a
  blocking assembly.

### Gates

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 317 scripts, 0 parse failures` | 0 |
| `bash scripts/test.sh bc43_templates` | `309 assertions, 0 failures` | 0 |
| `bash scripts/test.sh architecture` | `576 assertions, 0 failures` | 0 |
| `bash scripts/test.sh` | `34 419 assertions, 0 failures` | 0 |

The full suite is clean. The `test_bc14_hud` failure seen in earlier runs is
gone; a sibling fixed it before this final run. No other test failed.

## Remaining failures and limits

- No remaining test failure. All four gates above exit 0.
- No stock template ships yet (BC5.5). The stock lock and its refusal after
  resolving the canonical id are proven with the library's stock marker in
  `test_save_copy_never_shadows_a_stock_design`, not against a shipped record.
- No UI was exercised. The Templates tab is BC6.1; this fix covers the library
  and resolver API it will call.
- Each resolve runs a full `assemble()` (the same six feature meshes as a Save
  & Place). It is deterministic and tested, but no timing was measured; a BC6.1
  preview that resolves on every hover should cache or debounce it.
- A resolve drops the source blueprint's loose `props` rows (see the behavior
  change above).
- The work is headless. The final acceptance still needs the integrator's
  windowed run: save a template, restart, add a variant, resolve it, and place
  it.

## Handoff

1. BC6.1 should call the library with either handle. Both are stable now, and
   the browse row's `template_id` is the intended one.
2. BC6.1 previews should treat an `ok: false` resolve as "not placeable" and
   show `reason`, not place the returned null blueprint.
3. If templates need loose props, add an authored `props` bucket to the
   template record and project it before assembly; do not restore the old
   source-shell copy, which breaks the quote.
