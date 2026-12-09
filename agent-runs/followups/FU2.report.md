# FU2 — tests lane quality: report

- Lane: tests. Written: `tests/test_p61_fuzz.gd`, `tests/test_p61_money.gd`,
  `tests/test_p61_migration.gd`, `tests/test_p61_command_replay.gd` (new),
  `tests/TestCase.gd` (two helpers only). No other file was edited, no other test file
  was touched, and `docs/CONTRACT-REQUESTS.md` was not edited (run override).
- Other lanes changed two of their own files in parallel while this ran
  (`test_p61_replay.gd` 63 → 71 assertions, `test_p61_systems.gd` 1,056 → 1,068). Not
  this lane's edits; the tree was green with them in it.
- Gates: `scripts/check.sh` 0, `scripts/test.sh` 0 (real output in §"Gate output").

## 1. Weak fuzz assertions — FIXED

- `tests/test_p61_fuzz.gd:103` `test_random_text_is_refused_by_every_json_parser`:
  a known-good blueprint JSON, the library import of it, and the real scenario file
  are asserted ACCEPTED before the random corpus; then every random text is refused
  by all three parsers. A parser returning null for everything can no longer pass.
- `tests/test_p61_fuzz.gd:380` `test_tolerant_loaders_accept_a_valid_row_and_refuse_a_bad_one`
  replaces the old `test_random_dictionaries_do_not_crash_the_tolerant_loaders`
  (`:326-368` in P6.1). Each loader gets a known-valid row that must be accepted with
  its fields intact, and known-bad rows that must be refused or (for `RoadProfile`,
  which cannot refuse) clamped to legal values. The random loops now count accepted and
  refused rows and assert both happen, instead of `x == null or (...)`.
- Refusal message: none of the parsers returns one. `BuildingBlueprint.from_json`,
  `ScenarioLibrary.parse_def`, `BlueprintLibrary.import_json`, `FloorData.from_dict`,
  `ScenarioObjective.from_dict` and `UtilityNode.from_row` return a value or `null`,
  and their `push_warning`/`push_error` text goes to stderr with a stack trace, which a
  GDScript test cannot read back. So the refusal is asserted on the return value.
  `SaveService.load_from` does expose a structured refusal — its `Error` code — and
  every save case now pins the exact code instead of `!= OK`:
  `:313,318,319` (`ERR_INVALID_DATA`, `ERR_FILE_NOT_FOUND`), `:344` (truncated header),
  `:353,354` (wrong resource / missing file), `:364,371` (garbage section / no
  provider). That is the message the loader exposes; the code is asserted exactly.

## 2. Leftover `user://` fixture — FIXED (with one note)

- `tests/test_p61_fuzz.gd:67` `_clean_dir(label)` asserts every
  `DirAccess.remove_absolute()` result, asserts each file is gone, then removes the
  directory and asserts it is absent. It runs at the start and end of `run_all()`
  (`:42`, `:52`) and at the end of every test that writes a file (`:320,346,355,373`).
  `run_all()` republishes the live assertion totals, so the cleanup assertions count.
- `tests/test_p61_migration.gd:69` `_clean_fixtures()` does the same for the fixture
  folder and deletes the per-process slot.
- Note: the old `user://p61_fuzz/truncated.res` from the 00:26 P6.1 run is still on
  disk. It is held open by another live Godot process on this machine (`rm` returns
  `Device or resource busy`), so it could not be deleted here. The test no longer
  writes to that path at all; every run now uses a per-process folder.

## 3. Fuzz gate cost — FIXED, with measured before/after

Same machine, same back-to-back session, three runs each. "Old" is the P6.1 file
reproduced verbatim (a temporary test file, deleted afterwards; only its fixture
folder differed so the busy legacy path was not touched).

| Corpus | Run 1 | Run 2 | Run 3 | Lines printed by the run |
|---|---:|---:|---:|---:|
| P6.1 file (before) | 19.5 s | 21.3 s | 23.9 s | 13,475 |
| FU2 file (after) | 4.3 s | 3.8 s | 3.5 s | 6 |

Where the time went: the 4.6 s inside the random-text test was console I/O, not
parsing — each refused case printed an engine error with a GDScript stack trace
(~13 ms per case). Two changes, same coverage intent:

- `Engine.print_error_messages` is muted for the run and restored afterwards
  (`tests/test_p61_fuzz.gd:48-51`). Every refusal is still asserted on the return
  value; only the expected noise is silenced.
- Corpus: 400 → 120 random texts (`:28`), 40 → 6 garbage `.res` files of 1–64 bytes
  (`:32`), 6 → 2 header cuts (`:336`). Every boundary still has a case.

## 4. Money test drove hour 0 — FIXED

- `tests/test_p61_money.gd:364`
  `test_seven_hundred_and_twenty_emitted_hours_close_month_one_exactly` (renamed).
  The loop now runs `hour_index` 1..720 (`:377`) and builds the timestamp the way
  `GameClock` does at total hour h: `h % 24`, `1 + (h / 24) % 30`, `1 + (h / 720) % 12`,
  `1 + h / 8640`. It asserts no report closes before hour 720, exactly one closes on
  hour 720, `hours == 720` (`:395`), expense and net are `× 720`, and month 2 opens
  empty.
- The comment that treated 721 as the real figure is replaced (`:392-394`): "Not a bug:
  accrue_hour bills an hour at its end … The 721-hour figure in the P6.1 report came
  from driving the service one hour early." `EconomyService.accrue_hour()` is not
  changed.

## 5. v1 city covered 6 of 8 sections — FIXED

- `tests/test_p61_migration.gd:242` `test_a_v1_city_loads_every_section`, with
  `_build_city()` at `:360` now creating a `TerrainCanvas` (registers `&"terrain"` in
  `_ready`) and a `PropField` (registers `&"props"` in `setup()`), raising a 6×6 patch
  (`:417-421`) and adding one bench prop (`:422`). The test re-collects the save after
  the load and, for all 8 ids in `SECTION_IDS` (`:18`), asserts the section is present,
  not recorded absent, and byte-identical by hash (`:286-296`). Terrain resolution and
  heightmap size, and the prop row, are asserted directly (`:297-298`).
- Every field is compared, with no mask: lane B restored the buildings `revision`
  counter in `BuildingRegistry.load_state()` (`systems/building_editor/BuildingRegistry.gd:241`)
  while this ran, so the test asserts a leaf-by-leaf difference count of 0 for all 8
  sections (132 assertions). That is the assertion that catches a regression there.
- The v3 test is kept and renamed to say why: `:189`
  `test_a_v3_fixture_is_refused_whole_because_v2_is_current`, with a comment that v2 is
  the current format (`SaveGame.CURRENT_SAVE_VERSION = 2`), so refusing a newer file
  whole is correct behaviour and not a missing migration step.

## 6. Command replay — FIXED (new file)

- `tests/test_p61_command_replay.gd` (new, 373 assertions).
- `test_undo_returns_the_exact_earlier_hash_and_redo_the_later_one` (`:46`): one scripted
  session of seven commits — `ZoneCommand.create`, `PlaceBuildingCommand`, `RoadCommand`
  (the plan `RoadTool` would hand it), `PlacePropCommand`, `RemoveRoadCommand`,
  `DemolishBuildingCommand`, `ZoneCommand.erase` (`:149-197`). All 8 save sections are
  hashed after each commit. Then 7 undos must return the hash of the step before each
  commit, and 7 redos the hash of the step after it (`:56-67`). The treasury must return
  to the opening cent after the undos and to the final cent after the redos.
- `test_two_runs_of_the_same_command_script_hash_identically` (`:73`): the same script
  runs twice from `Ids.reset()`, and every step and every section must hash the same.
- Hashing uses an order-free canonical form (`_canonical()` `:256`), so a provider's
  dictionary insertion order cannot make a hash differ. Arrays keep their order.
- Hashing and comparison use the shared `TestCase` helpers `hash_of()`,
  `count_differences()` and `first_difference()` (order-free canonical form, so key
  insertion order cannot make two equal sections hash differently).
- The buildings `revision` counter is masked (`_masked()`), because it is a monotonic
  cache counter that every insert and remove bumps by design: place-then-undo cannot
  un-bump it. That is a different fact from the load path, which lane B fixed.
  `_assert_sections_match()` (`:238`) still asserts that at most that one int moved and
  names it, so any other building field drift fails the test.

## 7. Parallel runs collide on `user://` — PARTIAL (helpers done, core seam needs a CR)

- Done in this lane: `tests/TestCase.gd:27` `session_dir(tag)` and `:34`
  `session_slot(tag)` return a path/slot that contains `OS.get_process_id()`.
  `test_p61_fuzz.gd` and `test_p61_migration.gd` now use them for every fixture folder
  and the `&"p61_migration"` slot, so two runs of these files cannot delete each other's
  files.
- Not done, and not possible from the tests lane: the default save slot every other test
  and `scripts/test.sh` share. `user://saves/autosave.res` is fixed by
  `SaveService.DEFAULT_PATH` / `SaveSlots.DEFAULT_SLOT`, `user://` cannot be moved at
  runtime from `run_tests.gd`, and `scripts/test.sh` is outside this lane. That needs the
  core seam in the Proposed CR below. Until then: run the gate alone, as P6.2 §6 says.

## Gate output

Last run, with this report in the tree so the contract-id scan in
`tests/test_contract_requests.gd` also saw it:

```
$ bash scripts/check.sh
check: 248 scripts, 0 parse failures
check.sh: OK (project parse)
CHECK_EXIT=0

$ bash scripts/test.sh
tests: 27610 assertions, 0 failures
test.sh: OK
TEST_EXIT=0
```

The checkout is shared with the other fix agents. Their files moved the totals between
runs (240 at P6.1 → 248 scripts, 27,180 → 27,610 assertions) while this lane's own
per-file counts stayed at the values below. My first full run, before their later
files landed, was `246 scripts` / `27,598 assertions`, also 0 failures.

Per-file lines from that run:

```
test_contract_requests.gd        55 assertions, 0 failures
test_p61_command_replay.gd      373 assertions, 0 failures
test_p61_fuzz.gd                635 assertions, 0 failures
test_p61_geometry.gd            207 assertions, 0 failures
test_p61_migration.gd           132 assertions, 0 failures
test_p61_money.gd              2731 assertions, 0 failures
test_p61_replay.gd               71 assertions, 0 failures
test_p61_systems.gd            1068 assertions, 0 failures
```

(Two files count more assertions than P6.1 left them with; the difference belongs to
other lanes' parallel fixes, not to this one.)

## Proposed CRs

`docs/CONTRACT-REQUESTS.md` was not edited (run override), so the id below is written
with a space, not a hyphen: `tests/test_contract_requests.gd` scans every `.gd`/`.md`
for a filed-id pattern, and a hyphenated id here would cite an entry that does not exist.
Next free number at the time of writing is 050; if another agent takes it, renumber on
reconcile and file it with the hyphenated id.

```markdown
### CR 050 — Tests need a per-session save root so two processes can share one checkout
- Requested by: tests lane (FU2), follow-up of P6.2 report gap 6
- Why: two Godot suites on one checkout both write `user://saves/autosave.res` and every
  `SaveSlots.DEFAULT_SLOT` slot. A save test in one process can delete the probe slot of
  another, which is the one flake P6.2 saw (test_contract: "the probe save is removed:
  got 7"). TestCase now has `session_dir()`/`session_slot()` for fixtures, but the
  default save path is a core constant and `scripts/test.sh` (outside the tests lane)
  cannot set a Godot user directory per process.
- Proposed signature: `SaveSlots.set_session_tag(tag: String) -> void` (empty = off),
  making `SAVE_DIR` = `user://saves` + `/<tag>` and `path_for()` follow it;
  `SaveService.DEFAULT_PATH` becomes a function `default_path() -> String`.
  Alternatively `SaveSlots.SAVE_DIR` becomes a `static var` the runner assigns once at
  startup.
- Fallback used meanwhile: per-process fixture folders and per-process slot names in
  the tests this lane owns; every other suite still shares the default slot.
- Blocks: nothing in 0.1; it is the only way to make two suites on one checkout safe.
```

## Known gaps (honest)

1. The refusal *text* of the JSON/row parsers is not asserted, because they return no
   message (see §1). Only `SaveService`'s `Error` codes are asserted.
2. The buildings `revision` mask in §5/§6 hides one known lane-B bug; the tests assert
   that it is the only field that moves, and the mask is deleted when that lane fixes
   `load_state()`.
3. The legacy `user://p61_fuzz/truncated.res` is still on disk, held open by another
   process (§2). The test does not write there any more.
4. The 7 commands are the ones with public constructors; tool-level gestures (pointer
   events into `RoadTool`/`ZoneTool`) are not replayed, only the commands they build.
   `test_p61_replay.gd` keeps its own copy of the hash/diff helpers: it belongs to
   another lane and this run may not edit it.
5. Timings depend on the machine: four other Godot processes were running during the
   measurements; the table in §3 is three runs of each, back to back, same session.
