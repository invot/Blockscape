# FU1 — lane B and M bug fixes: report

- Agent: Buffy (single fix agent, this checkout)
- Date: 2026-12-09
- Lane: B (`systems/building_editor/`) and M (`systems/metrics/`), plus `tests/` per the FU1 write list
- Files edited: `systems/building_editor/BuildingRegistry.gd`, `systems/metrics/MetricField.gd`,
  `tests/test_p61_replay.gd`, `tests/test_p61_systems.gd` — all inside the FU1 write list. This
  report file is the only other file written.
- Files not edited: `docs/CONTRACT-REQUESTS.md` (per the run override), `project.godot`, `core/`,
  every other lane's paths. No git command that changes files was run.
- Other fix agents worked in this checkout at the same time. The gate run below saw 242 scripts,
  not the 240 of my first run, because their files appeared between runs. Nothing outside my four
  files was changed by me.

## 1. BuildingRegistry.load_state() now restores `revision` — FIXED

- Fix: `systems/building_editor/BuildingRegistry.gd:244`
  `_revision = maxi(int(state.get("revision", _revision)), 0)`, one restore point at the end of
  `load_state()`. The `_clear_silent()` and `_insert()` calls above it bump `_revision`; the saved
  counter now wins, so save -> load -> save is exact. The value is clamped at zero because a
  hand-edited save could carry a negative.
- A malformed `instances` value is now treated as an empty row list (`BuildingRegistry.gd:224`),
  warns once, and reaches the same restore point. No duplicated restore line can drift.
- Test: `tests/test_p61_replay.gd:62` `test_building_registry_restores_its_saved_revision`.
  It saves a two-building registry (revision 2), loads it into a fresh registry, checks the
  re-save (`revision` included) is byte-identical and field-by-field equal, then adds one building
  and checks the revision is 3. It also loads `{"instances": "nope", "revision": 7}` into an empty
  registry and checks the re-save keeps revision 7. On the old code the first re-save wrote 3
  (1 clear + 2 inserts) instead of 2, and the empty case wrote 1 instead of 7.
- Test repair: the KNOWN_BUG mask is gone. `_stable_section()` was deleted from
  `tests/test_p61_replay.gd`; `test_every_section_survives_a_save_load_save_round_trip` now
  compares the raw `buildings` section, `revision` included, using a deep copy of the original
  (`tests/test_p61_replay.gd:98`) so a loader that mutated its input cannot compare a mutated tree
  with itself. The wrong line-number comment (`:203` / `:221`) went with the mask.

## 2. MetricField.write_region() refuses rects outside the field — FIXED

- Fix: `systems/metrics/MetricField.gd:67` checks `rect.position` and both ends before any write:
  `if rect.position.x < 0 or rect.position.y < 0 or end_x > width or end_y > height`.
  A rect not fully inside the field is refused whole, with a `push_warning`
  (`MetricField.gd:68`) that names the field and the rect. No partial row is written and
  `values[]` is never indexed past its end. The size-vs-region check is unchanged and still runs
  after the bounds check.
- Test: `tests/test_p61_systems.gd:232` `test_metric_field_refuses_rects_outside_the_field`.
  Covers out-of-range (starts past the right edge, starts past the bottom edge, negative position),
  partly outside (hangs over the corner, over the right edge, over the bottom edge) and the valid
  case (a 2 x 2 rect flush with the far edge writes all four cells; a neighbour keeps its value;
  zero-size rects are a no-op). Every refusal asserts `values` is byte-unchanged and the field
  keeps its 64 cells. On the old code the first call changed `values` in row 1 (so the unchanged
  check fails) and the next call indexed past the 64-cell array, which aborts the caller.
- The previous commented-out call site in `tests/test_p61_systems.gd` is removed; the
  short-region assertion stays in the original test.
- The only caller, `MetricsService._apply_result()` (`systems/metrics/MetricsService.gd:289`), passes
  rects clipped by `_cell_rect()` to `[0, FIELD_SIZE)`, and fields are always 100 x 100. The guard
  cannot drop a legitimate write; `test_metrics.gd` still passes (134 assertions).

## 3. Gates

Full run from `D:\projects\Blockscape`, final tree:

```
$ bash scripts/check.sh
check: 242 scripts, 0 parse failures
check.sh: OK (project parse)
CHECK_EXIT=0

$ bash scripts/test.sh
...
tests: 27169 assertions, 0 failures
test.sh: OK
TEST_EXIT=0
```

Per-file counts for the touched tests:

| File | Assertions | Failures |
|---|---:|---:|
| `test_p61_replay.gd` | 71 (was 63) | 0 |
| `test_p61_systems.gd` | 1068 (was 1056) | 0 |

The project total is not additive with the pre-FU1 baseline: tests from other lanes changed
between my first and final run (`test_p61_fuzz` 1478 -> 635, `test_p61_money` 2013 -> 2731, two
more scripts). Both full gate runs exited 0. My files added 20 assertions in total.

The final run's stderr carries the warnings the tests expect:
`BuildingRegistry.load_state(): skipped 1 malformed entr(ies).` (one case in `test_building_math.gd`)
and seven `MetricField.write_region(...): rect ... is not inside the 8 x 8 field.` lines, which are
the seven deliberate refusals in the new metric test. No unexpected warning was added.

## 4. Visual check

NOT RUN, and not needed: both changes are headless logic (a save counter and a bounds guard), and
no UI or scene changed. The gate above is the verification.

## 5. Proposed CRs

None. Both fixes stay inside the FU1 write list and change no frozen signature:
`load_state(state: Dictionary) -> Error` and `write_region(rect: Rect2i, region: PackedFloat32Array) -> void`
keep their names, parameters and return types. `docs/CONTRACT-REQUESTS.md` was not edited.

## 6. Known gaps (honest)

- `_revision` is restored exactly. Loading an *older* save into a live registry can therefore
  lower the counter; a cache that keyed on that number earlier in the session could alias it.
  Exact restore is what the save round-trip contract requires, and no building cache keys on this
  revision today (`_mesh_cache` keys on the blueprint signature). A monotonic floor would break
  save -> load -> save equality for an empty registry, so it was not used.
- `MetricsService._apply_result()` still bumps `_revision` after a refused region write
  (`systems/metrics/MetricsService.gd:290`). Nothing is corrupted, but a stale rect now costs one
  warning and one revision bump instead of a crash. That file is outside the FU1 write list.
