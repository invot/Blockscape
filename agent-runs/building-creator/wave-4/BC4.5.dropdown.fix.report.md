# BC4.5 dropdown fix — live Details and Site selects

Lane H · Studio HUD · wave 4 follow-up. Worktree `D:/projects/Blockscape-creator`, branch
`codex/building-creator`, HEAD `1750f08` plus the uncommitted Wave 4 tree. This lane made no
commit, tag, stage or other Git change; an external process staged the tree during the run, see
§9. No helper agent. `D:/projects/Blockscape` was not touched.

Input: a furnished 20-story real `Main → Studio` build sent `OptionButton._select index 0 of 0`
from `ui/building_creator/creator_panel_controls.gd:517` when a Details or Site tool was armed.
Write grant: BC4.5's HUD files and tests, plus the narrow option adapter in
`systems/building_editor/StudioFeatureTools.gd` for this follow-up.

---

## 1. Result

| Before | Now |
|---|---|
| Details and Site controls publish `options` as a `PackedStringArray`. The panel's test `options is Array` was false, so it added no items and then called `option.select(0)` on an empty `OptionButton`. Six engine errors in the reported path; every select in those tabs was blank. | `CreatorPanelControls.option_texts()` reads both `Array` and `PackedStringArray`; the panel adds every item and selects the value or the first item. A truly empty list builds no select row, so there is no `select()` call and no blank stray control. |
| `StudioFeatureTools._clamp_control()` had the same `options is Array` assumption. A packed-option select was treated as invalid and `set_control()` returned false, so a chosen value could not reach the session. | `StudioFeatureTools._option_list()` reads both shapes. A non-default packed option is accepted and stored in the tool's live control values; an empty select refuses the value cleanly. |
| No real-path evidence for a non-default option. | The real `Main.tscn → edit_shell → Studio` probe arms all 10 Details tools and the first Site tool, chooses a non-default option in every select, and checks the session's `feature_controls` and the refreshed widget. 18 selects proven, 0 errors. |

Focused suite: **271 assertions, 0 failures** (was 250; +21). Full suite: **34 611 assertions, 0
failures**. Project parse: **317 scripts, 0 failures**. Architecture: **576 assertions, 0
failures**.

---

## 2. Root cause

`DetailsCatalog._select()` and `SiteCatalog._control()` both store options as
`PackedStringArray` (`details_catalog.gd:681`, `SiteCatalog.gd:306`). Two readers assumed a plain
`Array`:

```gdscript
# creator_panel_controls.gd, before
var options: Variant = control.get("options", [])
if options is Array:
    for raw_option in options as Array:
        option.add_item(str(raw_option))
option.select(selected)          # line 517: index 0 on an empty OptionButton
```

```gdscript
# StudioFeatureTools.gd, before
if kind == "select":
    if options is Array:
        for option in options as Array:
            if str(option) == str(value):
                return option
    return null                  # every packed option refused
```

The first path produced the six `OptionButton._select index 0 of 0` errors. The second meant a
fixed panel alone would show the list but the session would still refuse the choice.

---

## 3. Fix

### Panel adapter

`creator_panel_controls.gd:473` adds:

```gdscript
static func option_texts(raw: Variant) -> PackedStringArray
```

It returns a `PackedStringArray` unchanged; it converts a plain `Array` item by item with `str()`;
any other shape, including an absent list, is empty.

- `_build_control()` uses it for both shapes, adds every item, and selects `value` (then `default`,
  then index 0).
- A `select` whose option list is empty returns before the row is built. There is no empty
  `OptionButton`, no `select()` call and no stray placeholder.
- `_sync_control_values()` skips an `OptionButton` with zero items defensively.
- `_control_tooltip()` counts both shapes.

Plain `Array` options keep the old behaviour, which the existing fixture (`bracket` with
`["none", "wood", "steel"]`) still exercises.

### Session adapter

`StudioFeatureTools.gd:348` adds `_option_list(raw: Variant) -> Array`. It returns a plain `Array`
unchanged and flattens a `PackedStringArray` to an `Array` of its strings.

`_clamp_control()` now:

- infers `select` when the raw shape is either `Array` or `PackedStringArray`;
- scans the flattened list and returns the matching option;
- returns `null` for a select with no matching or no available choice, so `set_control()` reports
  a clean refusal instead of storing an invalid value.

This is the only edit outside `ui/building_creator/**` and `tests/test_bc45_catalog.gd`. It is the
adapter the follow-up granted.

### Evidence tooling

`ui/building_creator/dev/studio_probe.gd` now:

- reads the real `feature_catalog` ids for Details and Site;
- arms every Details tool and the first Site tool through the real session;
- checks the `OptionButton` item count against the published list;
- chooses the last option whose text differs from the live value, selects it and emits
  `item_selected` through the real widget signal;
- checks the session's `feature_controls` value and the refreshed widget text;
- captures one frame per tab with a value that differs from the control's default.

The probe remains dev tooling under `ui/`; it has no static `systems/` reference.

---

## 4. Files

Edited:

- `ui/building_creator/creator_panel_controls.gd` — `option_texts()`, both-shape build, empty-list
  guard, zero-item sync guard, tooltip count.
- `systems/building_editor/StudioFeatureTools.gd` — `_option_list()`, both-shape kind inference and
  select clamp.
- `ui/building_creator/dev/studio_probe.gd` — real Details/Site dropdown proof and two frames.
- `tests/test_bc45_catalog.gd` — two tests, +19 assertions.

Created:

- `agent-runs/building-creator/wave-4/BC4.5.dropdown.fix.report.md` (this file).
- `agent-runs/building-creator/wave-4/BC4.5.dropdown.fix.done`.
- `agent-runs/building-creator/wave-4/BC4.5.dropdown.fix.details.png` (1920×1080).
- `agent-runs/building-creator/wave-4/BC4.5.dropdown.fix.site.png` (1920×1080).

The existing `BC4.5.fix.compact.png` and `BC4.5.fix.wide.png` were refreshed by the same probe run.

No `.uid` file changed. `BuildingStudio.gd` was not edited.

---

## 5. Commands and exit codes

All runs from `D:/projects/Blockscape-creator`.

| Command | Exit | Observed |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 317 scripts, 0 parse failures` · `check.sh: OK (project parse)` |
| `bash scripts/test.sh bc45_catalog` | **0** | `test_bc45_catalog.gd 271 assertions, 0 failures` · `test.sh: OK` |
| `bash scripts/test.sh architecture` | **0** | `test_architecture.gd 576 assertions, 0 failures` · `test.sh: OK` |
| `bash scripts/test.sh` | **0** | `tests: 34 611 assertions, 0 failures` · `test.sh: OK`; includes `test_bc41_tools 349/0`, `test_bc45_catalog 271/0`, `test_architecture 576/0` |
| `APPDATA="$(mktemp -d)" "$(bash scripts/godot.sh)" --path . res://ui/building_creator/dev/studio_probe.tscn --quit-after 8000` | **0** | `PROBE done failures=0`; see §6 |

The windowed run used a fresh temporary `APPDATA`, so Godot's user data and caches did not touch the
real profile. The temporary directory and the log were deleted after the scan.

A final parse run after the last probe-only edit also returned
`check: 317 scripts, 0 parse failures` and exit 0.

---

## 6. Real Main → Studio evidence

The probe loads `res://scenes/Main.tscn`, opens the Studio with the ordinary
`EventBus.action_requested.emit(&"edit_shell", null)` action, adds 19 floors (20 stories), then
walks the real Details and Site catalogs. It does not use the fixture session.

Observed dropdown output (exit 0):

```
PROBE dropdown tab=details tool=porch selects=4
PROBE dropdown tab=details tool=deck selects=3
PROBE dropdown tab=details tool=balcony selects=3
PROBE dropdown tab=details tool=loggia selects=2
PROBE dropdown tab=details tool=rail selects=1
PROBE dropdown tab=details tool=column selects=1
PROBE dropdown tab=details tool=stair selects=0
PROBE dropdown tab=details tool=ramp selects=1
PROBE dropdown tab=details tool=awning selects=0
PROBE dropdown tab=details tool=bridge selects=1
PROBE dropdown_shot=BC4.5.dropdown.fix.details.png tool=porch option=columns value=evenly default=corners
PROBE dropdown tab=site tool=garage selects=2
PROBE dropdown_shot=BC4.5.dropdown.fix.site.png tool=garage option=mount value=detached default=attached
PROBE done failures=0
```

`stair` and `awning` publish no select control; their `selects=0` is correct, not a failure. The other eight Details tools publish **16 selects**; the first Site tool publishes **2**. All 18
selects passed five checks each:

- the `OptionButton` exists;
- its item count equals the published list length;
- it has a non-default option;
- the non-default value reaches the session's `feature_controls`;
- the refreshed widget shows that value.

The stderr scan over the full probe log used:

```
grep -n "OptionButton._select\|index 0 of 0\|SCRIPT ERROR" "$probe_log"
```

It printed `no OptionButton or script errors`. The six errors from the reported path are gone.

---

## 7. Frames viewed

- `BC4.5.dropdown.fix.details.png` (1920×1080) — Exterior Details, Porch armed, 20 stories in the
  context panel. The strip shows **Posts = evenly** (the control's default is `corners`), plus
  Access, Rails and Rail infill lists. No blank button and no error line.
- `BC4.5.dropdown.fix.site.png` (1920×1080) — Site, Garage armed. The strip shows
  **Mount = detached** (default `attached`) and **Walls = timber** (default `concrete`). The tick
  rows and the Site tile row stay on screen.

Both frames are real viewport captures from the run above, not mocked layouts.

---

## 8. Tests added

`tests/test_bc45_catalog.gd`:

| Test | Pins |
|---|---|
| `test_packed_option_lists_render_and_empty_lists_have_no_select` | `PackedStringArray(["none","corners","evenly"])` builds 3 items and shows `corners`; selecting `evenly` sends `set_property` with that text; a refresh keeps it without rebuilding; a `PackedStringArray()` select builds no node and cannot emit a stray selection. |
| `test_feature_tool_reads_packed_options_and_refuses_an_empty_select` | The real `Porch` descriptor accepts `columns=evenly` through `StudioFeatureTools.set_control()`; an unknown option is refused and the old value stays; a select with `PackedStringArray()` options refuses `set_control()` and keeps its value; `_option_list()` reads both shapes. |

The pre-existing `bracket` test still covers plain `Array` options end to end. The focused suite is
271/0; the full suite is 34 611/0.

---

## 9. Contract and Git

No contract key, intent or published shape changed. The fix consumes the existing
`feature_controls` rows and `set_property`; it adds no new intent. No frozen name was edited.

This lane made no commit, tag, stage, push or reset. `git log -1` still shows
`1750f08 Integrate Building Creator waves 1–3`. At the lane's first status check the lane files
were untracked; a later read-only status showed the Wave 4 tree staged (`A`/`AM`, 92 index
entries), including this lane's files. The index was changed by an external process, not by this
lane. Nothing was staged or unstaged here; the integrator owns the index.

---

## 10. Remaining gaps

- The windowed probe drives the real `OptionButton` API with `select()` plus `item_selected.emit()`,
  not a physical OS mouse. The signal is the same one a click sends; the frame shows the resulting
  display.
- A truly empty option list exists in the unit fixture, not in the current Details/Site catalogs.
  The HUD test pins the panel (no select node) and the `StudioFeatureTools` test pins the session
  (`set_control()` false, old value kept).
- Openings controls (outside this lane) publish `options` without a `kind`
  (`facade_catalog.gd:603-618`). The HUD defaults a missing kind to `stepper`, so those render as
  spin boxes even though the session now infers `select`. This fix does not change Openings; record
  it as a separate follow-up.
- The 20-story draft still shows 40 blocking issues and Save is refused until the exterior is
  closed. That is draft validity, not this dropdown path.
- No remaining test failures were observed at this checkout.
