# BC4.2 tower fix — 20-storey save bound

- Lane: B · assembly, Wave 4. Tree: `D:/projects/Blockscape-creator`, branch
  `codex/building-creator` plus the uncommitted Wave 4 tree. No Git writes.
- Scope: a real Main → Studio 20-storey tower assembled and quoted, but Save to
  Library refused it with `invalid_blueprint`. The blueprint floor cap was 12
  while the draft, assembly and authoring caps were 20.
- Result: a populated 20-storey authored tower now saves, reloads and reopens in
  the real Studio with every floor, feature and the same quote. A 21st floor is
  still refused. Saves with 12 or fewer floors keep loading and pricing as before.

## Root cause

`data/BuildingBlueprint.gd` declared `MAX_FLOORS := 12` and used it in both
`validate()` and `from_dict()`. The 20-storey draft assembled to 20 `FloorData`
rows, `ExteriorAssembly` then called `blueprint.validate()`, the floor-size check
failed, and it added the blocking `invalid_blueprint` issue. The Studio's
`can_save()` saw that issue and stopped before writing the `.tres`. The price was
already positive, which is why the failure looked like a save-only defect.

`DESIGN.md` requires 1–20 stories in the first creator release, and
`ExteriorDraft.MAX_STORIES`, `ExteriorAssembly.MAX_STORIES` and
`BuildingBlueprint.MAX_AUTHORING_STORIES` were already 20.

## Files changed

| File | Change |
|---|---|
| `data/BuildingBlueprint.gd` | `MAX_FLOORS := MAX_AUTHORING_STORIES` (20) with the design bound documented; both `validate()` and `from_dict()` now use the one 20-floor bound |
| `tests/test_bc42_assembly.gd` | New 20-storey tower regression: real `ExteriorDraft` with a 12 × 8 block and 19 Duplicate Story operations, window, finish, awning, flat roof and site apron; real Studio save and reopen; serial round trip; 21-floor refusal; 12-floor authored and legacy old saves |
| `tests/test_p61_fuzz.gd` | The stale "thirteen floors" refusal case now uses "twenty-one floors"; 13 floors are valid under the design bound (P6.1 handoff note below) |
| `agent-runs/building-creator/wave-4/BC4.2.tower.fix.report.md`, `BC4.2.tower.fix.done` | This report and the PASS marker |

`systems/building_editor/ExteriorAssembly.gd` was not edited. No product mesh,
contract, signature or authoring shape changed. The only test edit outside the
explicit BC4.2 grant is the one fuzz case that pinned the old 12-floor cap; it
must refuse 21 floors now or the shared suite would enforce the defect.

## Evidence

### The 20-storey Studio draft

The new test builds the document through the real `ExteriorDraft` API:

- one 12 × 8 m block on the first story, then 19 `duplicate_story()` calls;
  the 21st call is refused by the draft;
- a window, a `timber_board` wall finish and an awning on the top story
  (an awning, not a porch: a porch on storey 20 correctly reports a 297-step
  stair and blocks the shell);
- one flat roof piece over the 12 × 8 outline and one driveway site apron;
- `ExteriorAssembly.assemble()` returns 20 floors, `validate()` is true, the
  quote is positive, all 20 stories are in `authoring`, and the top opening,
  finish, detail plus the roof and site survive assembly.

The test then instantiates the real `BuildingStudio.tscn`, opens the assembled
shell, checks `get_cost_text()` against the estimate, and calls the real
`save_to_library()`. It loads the saved `.tres` with
`BlueprintLibrary.load_blueprint()`, checks 20 floors, the same quote and every
authored feature, opens a second real Studio on the stored shell, and checks the
same cost text. The reopened session is checked directly too: its blueprint has
20 floors, and the top story still holds the opening, finish and awning while
the draft holds the roof and site plan. The temporary `.tres` is deleted.

### Serial round trip

`BuildingBlueprint.to_json()` → `from_json()` keeps 20 floors, all 20 stories,
the top opening and the same `calculate_base_cost()`.

### 21-floor refusal

A 21-floor copy fails `validate()`, `to_json()` returns empty, and
`from_dict()` returns null. The one bound now covers both entry paths.

### Old saves

- A real 12-storey authored tower, built through the same `ExteriorDraft` path
  with 12 stories and 11 duplicates, still assembles and validates, serialises,
  reads back with 12 floors and 12 authored stories, and keeps its quote. It is
  not a 20-storey shell truncated after the fact.
- A 12-floor legacy `save_version` 2 shell with no authoring still validates,
  reads back as legacy, and keeps its quote.
- The pre-existing 1-floor legacy test still passes, so the v1/v2 fallback is
  unchanged.

## Commands and results

Every command ran from `D:/projects/Blockscape-creator` with `APPDATA` and
`LOCALAPPDATA` pointed at a fresh `mktemp -d` directory under the Windows temp
folder; the directory was removed after the run. No real `user://blueprints`
entry was touched.

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 317 scripts, 0 parse failures` | 0 |
| `bash scripts/test.sh bc42_assembly` | `202 assertions, 0 failures` | 0 |
| `bash scripts/test.sh p61_fuzz` | `635 assertions, 0 failures` | 0 |
| `bash scripts/test.sh architecture` | `576 assertions, 0 failures` | 0 |
| `bash scripts/test.sh` | `34590 assertions, 0 failures` | 0 |

The first two focused runs failed on test-fixture mistakes, not product code:
the draft already owns a first story (an extra blank story blocked), and the
top-storey porch legitimately needed 297 stair steps. Both were fixed in the
fixture; the final runs above are clean.

## Handoff

- The blueprint bound is now 20 for every shell, matching the draft, assembly and
  authoring bounds. If a later wave changes the design bound, change
  `MAX_AUTHORING_STORIES`; `MAX_FLOORS` follows it.
- **P6.1 owner:** `tests/test_p61_fuzz.gd` changed one refusal fixture from 13
  floors to 21 floors because 13 is legal under the design bound. No product code
  in that lane changed.
- `ExteriorAssembly` was kept read-only, so the template lane can keep editing it.
- No windowed run: this is a validation-bound change plus a headless Studio scene
  test. The failing windowed flow from the report is now covered by the real
  Studio save and reopen test.
