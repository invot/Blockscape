# BC5 openings fix — Door Trim, Frame and Glass render as selects

Lane H · Studio HUD · wave 5 follow-up. Worktree `D:/projects/Blockscape-creator`, HEAD
`3e6a2e8 Integrate Building Creator Wave 4` plus the shared uncommitted Wave 5 tree. This lane made
no commit, tag, stage or other Git change. `D:/projects/Blockscape` was not touched. No nested agent.
`APPDATA` was isolated for the windowed run.

Input: on the pinned Vulkan build, Main → Studio → Openings → Door built **SpinBox** widgets for
Trim, Frame and Glass. The `FacadeCatalog` descriptors publish `options` but no `kind`.

---

## 1. Result

| Before | Now |
|---|---|
| `CreatorPanelControls._build_control()` defaulted an absent `kind` to `stepper`, so a descriptor with five named trim profiles became a 0–0 SpinBox. | `control_kind()` resolves an absent `kind` with a published option list (`Array` or `PackedStringArray`) to `select`. Trim, Frame and Glass build `OptionButton`s with every item. |
| The Openings session seeded `_controls` from `FacadeCatalog.default_size()` only (width, height, sill, depth). `has_control("trim")` was false, so `BuildingStudio` never called `set_control()` and a HUD choice could not reach the tool. | `set_tool()` seeds every published row that the catalog defaults omit, from its `default` or its `value`. `set_control()` now accepts a non-default Trim, Frame and Glass. |
| No widget or round-trip evidence for the Door. | The real `Main.tscn → edit_shell → Studio` probe arms Door, chooses a non-default value in all three selects, forces a HUD refresh, and checks the session value and the displayed item. 21 selects proven (16 Details + 2 Site + 3 Door); 0 errors. |

Focused suite: **307 assertions, 0 failures** (was 271; +36). Parse: **338 scripts, 0 failures**.
Architecture: **608 assertions, 0 failures**. Full suite: **36 519 assertions, 0 failures**. Windowed
probe: `PROBE done failures=0`, exit 0.

---

## 2. Root cause

The publisher is honest but incomplete: `FacadeCatalog.controls()` emits Trim, Frame and Glass with
`options` and a material `value`, and no `kind` (`facade_catalog.gd:600-618`). Two readers disagreed
on what an absent kind means.

```gdscript
# creator_panel_controls.gd, before
var kind := StringName(str(control.get("kind", "stepper")))   # options ignored
...
var spin := SpinBox.new()                                      # 0–0, no name list
```

```gdscript
# StudioFeatureTools.gd, before
_controls = _defaults_for(tool_id, tab)   # openings: default_size() only
...
func set_control(control_id, value):
    if not _controls.has(control_id):
        return false                       # trim/frame/glass never present
```

The session's `_clamp_control()` already inferred `select` from an option list, so the text would
have been accepted **if** it had been called. It was not: `_controls` had no entry for the material
controls, and `has_control()` is the gate in `BuildingStudio._set_property()`.

---

## 3. Fix

### 3.1 HUD kind resolution — `ui/building_creator/creator_panel_controls.gd`

```gdscript
static func control_kind(control: Dictionary) -> StringName:
    var declared := StringName(str(control.get("kind", "")).strip_edges())
    if declared != &"":
        return declared
    var options: Variant = control.get("options", null)
    if options is Array or options is PackedStringArray:
        return &"select"
    return &"stepper"
```

- An **explicit kind always wins**. A `stepper` that publishes an option list stays a number.
- A descriptor with **no options** stays a stepper; numeric ranges are untouched.
- An **empty option list** still resolves to `select`, and `_build_control()` returns before
  building a row. No empty `OptionButton`, no `select(0)` call, no stray widget.
- `_build_control()`, `_control_tooltip()` and `_controls_signature()` all use `control_kind()`, so
  the tooltip says “choose one of N” and a kind change cannot silently reuse the wrong widget.
- `option_texts()` from BC4.5 still normalises both list shapes.

### 3.2 Session seeding — `systems/building_editor/StudioFeatureTools.gd`

```gdscript
_control_rows = _rows_for_tool(tool_id, tab)
_controls = _defaults_for(tool_id, tab)
_seed_control_defaults()
```

`_seed_control_defaults()` walks `_control_rows` and fills an absent control id from `default`, or
from `value` when a legacy descriptor has no `default` — **only when the row publishes a non-empty
option list**. The Door's Trim, Frame and Glass now exist in `_controls`, so `has_control()` is true
and `set_control()` reaches `_clamp_control()`, which already accepts a packed option. Numeric
fields keep their existing owner: Details' `width`, `depth` and `elevation_offset` are placement
columns, not params, and a broad seed would have let the HUD override the placement geometry. No
frozen signature changed.

### 3.3 Publisher left unchanged

`FacadeCatalog.gd` was **not** edited. Both receiving layers now read the legacy shape, so the
catalog keeps its data-only contract and other option-bearing descriptors get the same treatment.
The real Door descriptors are still the no-`kind` case in the test and the probe.

---

## 4. Tests

`tests/test_bc45_catalog.gd` (the BC4.5 suite that owns the panel and the feature tools):

- `test_legacy_option_controls_build_selects_and_keep_their_choice` copies the **real**
  `FacadeCatalog.controls(&"door")` and strips `kind` to model the legacy publisher, so a later
  explicit `kind` declaration will not break the test. It builds an `OptionButton` with all five
  profiles showing `trim_flat_90`, keeps `height` a `SpinBox`, keeps an explicit
  `kind: "stepper"` a `SpinBox` even when it carries options, and builds nothing for an empty
  legacy option list. Choosing `trim_flat_60` sends `set_property`; a refresh keeps the same node
  and the same selected text.
- `test_door_legacy_options_seed_and_round_trip_in_the_session` arms the real Door with
  `StudioFeatureTools`, checks `has_control()` for Trim/Frame/Glass, accepts `trim_flat_60`,
  `frame_steel` and `glass_tinted`,   checks both `get_control_values()` and the published
  `get_controls()` rows, and confirms an unknown Trim is refused without losing the choice. It also
  arms the real Porch and confirms `columns` is live while the placement fields `width` and
  `elevation_offset` stay out, so the narrowed seed cannot override placement geometry.

Focused: **307 assertions, 0 failures** (+36).

---

## 5. Windowed evidence

```bash
cd /d/projects/Blockscape-creator
APPDATA="$(mktemp -d)" "$(bash scripts/godot.sh)" --path . \
  res://ui/building_creator/dev/studio_probe.tscn --quit-after 8000
```

The probe now treats an explicit `select` **or** a legacy option list as a select. New Door block:

```
PROBE PASS door/trim builds its OptionButton
PROBE PASS door/trim shows all 5 options
PROBE PASS door/trim accepted trim_storefront
PROBE PASS door/trim displays trim_storefront after a refresh
PROBE PASS door/frame accepted frame_paint
PROBE PASS door/glass accepted glass_wire
PROBE dropdown tab=openings tool=door selects=3
PROBE door trim=trim_storefront frame=frame_paint glass=glass_wire
PROBE PASS Door/trim uses a non-default choice
PROBE PASS Door/frame uses a non-default choice
PROBE PASS Door/glass uses a non-default choice
PROBE PASS Door/trim displays the session value after a refresh
PROBE PASS Door/frame displays the session value after a refresh
PROBE PASS Door/glass displays the session value after a refresh
PROBE dropdown_shot=BC5.openings.door.png tool=door option=trim value=trim_storefront declared_default=none
PROBE done failures=0
```

Catalog defaults are `trim_flat_90`, `frame_timber` and `glass_clear`; the probe selected
`trim_storefront`, `frame_paint` and `glass_wire`. `_prove_dropdowns()` now forces
`_host.refresh()` and checks that the **same** `OptionButton` still displays the chosen text, so
“stays selected across refresh” is a checked assertion, not a screenshot inference.

Evidence frame: `agent-runs/building-creator/wave-5/BC5.openings.door.png`, 1920 × 1080, Vulkan
1.4.359 Forward+. It shows Openings → Entry door with Trim, Frame and Glass as dropdowns showing
the three non-default values above. The shot was viewed.

The same run re-proved the BC4.5 regressions: Details 16 selects across 10 tools and Site garage 2
selects, all accepted and displayed; `PROBE done failures=0`.

No `OptionButton._select`, `index 0 of 0` or `SCRIPT ERROR` appeared in the probe output.

---

## 6. Gates

| Check | Result |
|---|---|
| `bash scripts/check.sh` | 338 scripts, 0 parse failures, exit 0 |
| `bash scripts/test.sh bc45_catalog` | 307 assertions, 0 failures, exit 0 |
| `bash scripts/test.sh` | 36 519 assertions, 0 failures, exit 0 |
| architecture (inside the full run) | 608 assertions, 0 failures |
| windowed `studio_probe.tscn` | `PROBE done failures=0`, exit 0 |

Two earlier full runs, at 13:55 and 14:05, caught transient red states in the concurrently edited
BC5.3 growth-policy and BC5.1 curb lanes (`test_bc53_growth_policy` 1 failure; then
`test_bc51_transactions` 26). Both suites passed in isolation before the final run, and the final
full run at 14:12 is green. The two lanes were not edited here. A gate snapshot from a shared,
still-moving tree can go stale; this report uses the final run.

---

## 7. Scope and Git

Changed only:

- `ui/building_creator/creator_panel_controls.gd`
- `systems/building_editor/StudioFeatureTools.gd` (the granted minimal control normalisation)
- `tests/test_bc45_catalog.gd`
- `ui/building_creator/dev/studio_probe.gd`
- `agent-runs/building-creator/wave-5/BC5.openings.fix.report.md` and `.done`
- `agent-runs/building-creator/wave-5/BC5.openings.door.png` and the re-run evidence frames

No Git add, unstage, commit, tag, push or reset. The shared index and the other Wave 5 lanes are
left alone. The probe used synthetic `Control` signals, not a physical mouse.

---

## 8. Follow-ups

1. The probe uses synthetic `Control` signals, not a physical mouse; the HUD handler and the
   session round-trip are real, but pointer hit-testing is not exercised.
2. The Openings descriptors remain legacy by design. A later facade pass may add
   `kind: "select"`; the HUD test strips the kind, and the session seed is option-driven, so both
   paths keep working either way.
