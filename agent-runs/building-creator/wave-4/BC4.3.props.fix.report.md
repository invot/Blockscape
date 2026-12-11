# BC4.3 props fix — loose props survive a variant rebuild and bill once

- Lane: B · templates, plus the narrow `ExteriorAssembly` seam granted for this
  fix. Tree: `D:/projects/Blockscape-creator`, branch `codex/building-creator` at
  `1750f08` plus the uncommitted Wave 4 tree.
- Scope: the loose-prop loss recorded in `BC4.3.fix.report.md` and the reviewer's
  D2 note. This report supersedes that limitation.
- Result: an awning and an HVAC on a legacy shell survive a variant resolve, are
  charged once through the canonical blueprint price, survive the `.tres` and
  JSON round trips, keep the template stamp, keep independent rows, and reopen
  in the real Studio at the same price. Malformed prop rows are tested. The
  draft shape is unchanged when no props are present. `git diff --check` is
  clean. No frozen signature changed.

## What was wrong

`BuildingBlueprint.props` is a loose list beside the authoring value:
`{prop_id, xform}` for awnings, HVAC and signage. `BuildingCosts.shell_cost()`
prices those rows. A variant resolve drops them:

1. `VariantResolver._assemble_variant()` rebuilds the shell from
   `ExteriorAssembly.snapshot_from_authoring()`.
2. `props` are not part of authoring, so the draft has none.
3. `ExteriorAssembly.assemble()` creates a new blueprint from that draft, and
   the new blueprint has an empty `props` list.

The resolved shell was therefore cheaper than the source by the prop cost, and
the source's props were gone from the placed design.

## Reproduction

A new focused test, `test_loose_props_survive_a_variant_rebuild`, adds one
awning (38 000 cents) and one HVAC (120 000 cents) to the BC4.3 fixture, captures
the template, and resolves the first variant. Before the fix:

```
ISO="$(mktemp -d)"; export APPDATA="$(cygpath -w "$ISO")"
bash scripts/test.sh bc43_templates
```

```
test_bc43_templates.gd          314 assertions, 1 failures
FAIL  test_bc43_templates.gd: test_loose_props_survive_a_variant_rebuild
      :: both loose props survive the rebuild: got 0, want 2
test.sh: FAILED (exit 1)
```

After the fix the same test file passes `344 assertions, 0 failures`, exit 0.

## Files changed

| File | Change |
|---|---|
| `systems/building_editor/features/templates/variant_resolver.gd` | `_assemble_variant()` hands `blueprint.props` to the assembly draft, so the rebuilt shell keeps the rows and the assembly prices them |
| `systems/building_editor/ExteriorAssembly.gd` | optional `props` key in the draft; `_normalize_props()` validates and copies each row onto the new blueprint before pricing; `snapshot_from_blueprint()` carries props on both the authoring and legacy paths through `_snapshot_props()` |
| `tests/test_bc43_templates.gd` | the new loose-prop test (35 assertions) |
| `systems/building_editor/BlueprintLibrary.gd` | removed the trailing blank line at EOF; `git diff --check` now exits 0. The BC4.3 delegation append is 130 added lines, 0 deletions |

No new authoring key and no contract change. The draft key is optional: a caller
without `props` assembles exactly as before.

## What changed

### The seam

`ExteriorAssembly._normalize_draft()` now keeps an optional `props` array.
`assemble()` runs each row through `_normalize_props()` before the blueprint is
validated or priced:

- `prop_id` must be non-empty after trimming.
- `xform` must be an array of 12 finite numbers.
- a malformed row adds a blocking `bad_draft` issue and is skipped, never
  half-loaded.

Valid rows are deep-copied onto the new blueprint. Extra primitive keys are
preserved; the two required keys are normalized. A non-list `props` value is a
blocking row-set issue, not a silent drop. The normalized draft carries the key
only when props are present and non-empty, so every existing caller sees the
same shape as before.

`snapshot_from_blueprint()` adds `props` to the snapshot it returns, for both a
shell with authoring and a legacy shell. A later
`assemble(snapshot_from_blueprint(shell))` therefore keeps the rows and the
price. `apply_snapshot()` ignores the extra key, so the Studio draft shape is
unchanged.

### The resolve

`VariantResolver._assemble_variant()` copies the source blueprint's props into
the draft. The assembly now builds the shell with its loose props, and
`BuildingCosts.shell_cost()` includes them. The resolver already publishes
`shell_cents = placed.calculate_base_cost()` and the assembly's fresh
`feature_cents`; the props sit in the shell line only.

### Pricing once

The canonical price is `BuildingCosts.calculate()` =
`shell_cost() + feature_cost()`:

- `shell_cost()` adds every prop row once, then applies the facade multiplier.
- `feature_cost()` is the assembly's fresh feature total. It has no prop line.
- The assembly's own preview price is `shell_cents + open_runs + feature_cents`;
  the shell part now includes the props once.

The test pins this two ways:

1. The resolved price minus the same blueprint with `props` cleared is
   181 700 cents (± 100 for cent rounding): (38 000 + 120 000) × 1.15.
2. A fresh assembly of `snapshot_from_blueprint(resolved)` quotes the same cents
   as `resolved.calculate_base_cost()`, and both canonical prices agree. The
   fresh `feature_cents` equals the resolved `feature_cents`, so the prop
   change did not move the feature line.
3. A malformed row and a non-list value each block a rebuild; the malformed row
   is not half-loaded.

## Evidence

The new test covers, in order:

- the fixture with the awning and HVAC validates;
- both rows survive the rebuild, with their ids;
- the first variant keeps its brick facade;
- the prop charge is 181 700 cents, once;
- the snapshot carries the rows and the fresh assembly quotes the same price;
- the template stamp is present and keeps the selected variant;
- the source blueprint still has both props;
- a second resolve quotes the same; mutating its first prop row's `xform` and
  then clearing its props does not touch the first (independent rows and array);
- `save_user()` → `load_blueprint()` keeps both props and the price;
- `to_json()` → `from_json()` keeps both props and the price;
- the real `BuildingStudio.tscn` instance, opened on the saved shell, shows
  `EconomyManager.format_cents(placed.calculate_base_cost())` in
  `get_cost_text()`.

The existing `test_a_variant_resolve_is_placement_ready` still passes: the
fresh `feature_cents`, floors, cuts, materials, stamp and selection are
unchanged. The other 14 BC4.3 tests also pass.

## Commands and results

All runs used an isolated `APPDATA`. The full-suite runs used a fresh temporary
directory and deleted it afterwards.

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/test.sh bc43_templates` (before the fix) | `314 assertions, 1 failures` — the new test | 1 |
| `bash scripts/test.sh bc43_templates` | `344 assertions, 0 failures` | 0 |
| `bash scripts/check.sh` | `check: 317 scripts, 0 parse failures` | 0 |
| `bash scripts/test.sh architecture` | `576 assertions, 0 failures` | 0 |
| `bash scripts/test.sh` | `34 503 assertions, 0 failures` | 0 |
| `git diff --check` | no output | 0 |

`git diff --check` reported one new blank line at EOF in
`BlueprintLibrary.gd:313`; it is removed and the check is clean.

### Transient sibling state

An earlier full-suite run overlapped a sibling edit to
`tests/test_bc45_catalog.gd` and `ui/building_creator/dev/studio_probe.gd`
(mtime 11:19:50). It recorded 4 failures in
`test_bc45_catalog::test_feature_action_buttons_name_their_targets` and a parse
failure in the sibling dev probe. I did not edit those files. The catalog test
passes alone (`250 assertions, 0 failures`), `check.sh` passes 317/0 after the
sibling edit. The pre-audit full suite was 34 497/0, and the final suite after
the audit follow-up is 34 503/0. No failure remains.

## Audit follow-up

The audit found the resolve fix sound and named these gaps. In-grant fixes made:

- The prop fixture now compares the fresh `feature_cents` with the resolved one.
- It mutates a prop row's `xform` on the second resolve, so row-level aliasing
  is caught, not only array aliasing.
- A malformed row and a non-list `props` value both block a rebuild, and the
  malformed row is not half-loaded. Both branches are tested.
- The normalized draft carries `props` only when it is present and non-empty,
  so every caller without props keeps the old shape. A non-empty non-list value
  is still reported as blocking.
- The last `BlueprintLibrary.gd` EOF blank line is gone (`git diff --check` 0).

Not changed, by grant:

- The 12-float prop rule now has a local copy in `_normalize_props`, beside
  `BuildingBlueprint.validate()` and `from_dict()`. A shared validator belongs
  in `data/BuildingBlueprint.gd`, which this lane does not own.
- A Studio geometry edit still drops loose props: `ExteriorDraft.Snapshot` has
  no props field, `apply_snapshot()` ignores the key, and
  `StudioSession.value()` rebuilds without them. The fix would need
  `ExteriorDraft` and `BuildingStudio`, both outside this grant. Reopen and
  resolve are correct; the limit below stands.

## Limits

- A Studio *edit* still reprojects from the session draft, which has no prop
  bucket, so loose props drop on the first geometry edit in the Studio. Reopen
  and resolve are correct; carrying props through an edit needs a prop bucket in
  `ExteriorDraft` and is outside this grant. `snapshot_from_blueprint()` →
  `assemble()` already carries them, so a re-opened shell keeps its price.
- No prop mesh path was added or changed. Loose props are data and price only,
  as before. This fix did not invent rendering for them.
- The Studio check is headless (the real scene, added to the test tree). No
  windowed run was made.
- Only the awning and HVAC catalogue ids were exercised. Signage uses the same
  row shape and cost map; it is not in the focused test.

## Handoff

1. If BC6.1 needs props to survive a Studio geometry edit, add a props bucket to
   `ExteriorDraft` and include it in `StudioSession.value()`. Do not put props
   into the template authoring record: they are per-shell data, not shared
   variant data.
2. Placement and the runtime bake read the blueprint's props as before. The
   price path is unchanged; only the rows now exist on a resolved shell.
