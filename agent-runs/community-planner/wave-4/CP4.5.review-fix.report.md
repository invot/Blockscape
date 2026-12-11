## CP4.5 review-fix — preset application keeps authored work, thumbnails cannot be corrupted

Independent review of `CP4.5.report.md`, three questions. No git mutation, no edit outside
this grant (`PresetLibrary.gd`, the two preset `.tres`, `tests/test_cp45_presets.gd`, the
evidence and this report). No UI file, no session file, no kernel file touched.

| question | verdict |
|---|---|
| does a preset application consume authored zones or change saved manual pins? | **yes, at the session call site** — the library now offers the additive seam that fixes it; the call site is lane P's (CP4.1) and is recorded as a CR below |
| is thumbnail generation bounded to an immutable cached copy? | **was not** (one Dictionary was shared with every caller) — now the cache holds one pristine build and every call gets a deep copy; `get_preset()` likewise returns a copy |
| are the reproduction failures preserved? | yes — `cp45_repro.json` is extended, no assertion weakened, and a new finding C pins the alley-half defect the in-flight CP4.2 kernel introduced |

### 1. Preset application vs. authored zones, overrides and pins

**What the code does today.** `CommunityPlannerSession._apply_preset()` (lines 512–528) probes
`PresetLibrary.plan_snapshot(id)` and calls `load_plan(snapshot)`. `load_plan()` (lines
940–962) assigns `plan = loaded`, clears `_history`, the selection and the hover. By
construction that discards everything the player had authored on the open plan: manual zones,
`overrides` (station pins, lot-garage pins, alley toggles), `manual_counter` and the
`key_to_*_ids` maps. The library cannot see the open plan from that call, so the fix cannot
live in `_apply_preset`'s callee without the session passing the plan in.

**What the library now offers.** `PresetLibrary.apply_to_plan(plan, id, boundary := …)`:

- writes only `plan.params`, through the same `apply()` merge (owned keys only; the seed is
  kept unless the preset owns it — `garden_suburb` only);
- derives the boundary from the plan's own edges when none is passed, scales the preset zone
  templates into it and **appends only the zones whose keys are not already present**;
- never touches `edges`, `entries`, `overrides`, `manual_counter`, `key_to_segment_ids`,
  `key_to_node_ids`, `key_to_parcel_ids`, `id`, `name`, `is_committed` or `is_draft`;
- is idempotent: a second click adds nothing and says so in `notes`.

`apply()` gained an additive optional fourth argument, `existing_zone_keys`, so the pure
3-argument form keeps working and a caller that already knows the plan's zone keys gets the
same skip. An authored zone with a colliding key wins: the template is skipped with
`"zone '<key>' already exists; the authored zone was kept."`.

**Verification — immediate full snapshot diff.** New test
`test_preset_application_keeps_authored_zones_and_pins` builds a closed plan from
`plan_snapshot(&"garden_suburb")`, adds an authored commercial zone, two override records
(`pin_station`, `set_block_alley`), `manual_counter = 9` and one `key_to_parcel_ids` entry,
takes `plan.to_snapshot()`, applies `town_centre` through `apply_to_plan()`, and diffs the
whole snapshot with only `params` and `zones` erased:

- every other key equal, byte for byte: `id`, `name`, `edges`, `entries`, `overrides`,
  `manual_counter`, `is_committed`, `is_draft`, `key_to_segment_ids`, `key_to_node_ids`,
  `key_to_parcel_ids`;
- `zones` grows by exactly the two appended preset zones, and `zones[0]` (the authored
  `my_corner_shop`) is byte-identical and still first;
- params: all 8 owned keys equal the preset, `setbacks_m` (unowned) equal to before;
- second apply: zone count unchanged, notes non-empty, overrides untouched;
- a zone-less preset (`garden_suburb`) applied afterwards changes no zone and no override.

`apply()` is additionally covered for the existing-key skip: `town_centre` with
`[&"town_centre_park"]` yields one zone and a note, not two.

**Contract request (skills/01 §11).** The defect remains reachable until lane P changes one
call:

```
CR-CP4.5-a — CommunityPlannerSession._apply_preset
  file:    systems/community/CommunityPlannerSession.gd, lines 512–528 (lane P / CP4.1)
  current: snapshot = PresetLibrary.plan_snapshot(id); load_plan(snapshot)
  proposed: if plan == null or plan.edges.size() < 3:
                load_plan(PresetLibrary.plan_snapshot(id))          # a fresh start
            else:
                var res := PresetLibrary.apply_to_plan(plan, id)     # additive merge
                dirty = true; active = true; planner_state_changed.emit()
  fallback: the 3-argument apply() plus a set_zone per returned record, skipping keys the
            plan already holds — same preservation, more call-site code.
  blocker:  none for the integrator; this lane cannot edit the session.
  verified: test_preset_application_keeps_authored_zones_and_pins (unit level); the
            call-site reproduction could not be run live — see Limitations.
```

`plan_snapshot()`'s docstring now states plainly that it is a STARTING plan (it replaces the
plan through `load_plan`) and points at `apply_to_plan()` for an open one.

### 2. Thumbnail cache is immutable, callers get copies

Before: `thumbnail(id)` returned the cached Dictionary itself, so a HUD draw pass that
cleared `lots` or rewrote `counts` poisoned the catalogue for the process, and `list()` rows
shared the same dictionaries. `get_preset()` returned the shared `ResourceLoader` instance, so
a caller that edited the resource changed every later `apply()`.

Now:

- the cache holds the single built dictionary and `thumbnail()` returns
  `PlanParams.copy_plain(...)` of it (deep copy: arrays, PackedVector2Arrays, nested dicts);
- `list()` builds rows from those copies, so its `thumbnail` payload is independent too;
- `get_preset()` returns `preset.duplicate_own()`, so mutating what it hands out changes
  neither the catalogue nor a later `apply()`;
- `catalog()` already rebuilt its `keys`/`zone_templates` per call, and is now covered.

`test_a_caller_cannot_corrupt_the_catalogue` proves it: it clears `lots`, appends a street,
sets `counts.lots = 999` and clears `boundary` on a returned thumbnail, then asserts
`var_to_str(thumbnail(id))` is identical to the signature taken before the mutations; it
mutates a `list()` row and re-reads it unchanged; it sets `lot_width_m = 33.3` on a returned
preset and checks `apply()` still yields 24 m and `get_preset()` returns 24 m; it clears a
catalog row's key list and checks a preset still applies its full key set.

Cost: one deep copy per thumbnail read (the five thumbnails are ~0.5 MB of points in total;
the copy is well under a millisecond), and the build itself still happens once per process
until `clear_cache()`.

### 3. Reproduction failures were not masked — and one got worse

The CP4.2 kernel moved while this ran. Two consecutive `test.sh cp45_presets` runs were red
with 6 failures in `test_lots_tile_every_block_they_claim` for `alley_grid` and `row_streets`,
i.e. the two presets that turn `rear_alleys` on:

```
alley_grid   block_2289ac25/alley_a   err 0.2167  overlaps 3
row_streets  block_2289ac25/alley_a   err 0.2167  overlaps 4
row_streets  block_e88eb28a           err 0.0558  overlaps 1
```

Diagnosis (same probe run, `PlanEvaluator` on the canonical fixture): the grid now emits very
small alley halves — `block_2289ac25/alley_a` is 489.4 m² and holds 11 lots — and `LotTiler`
leaves ~22 % of that half untyped while overlapping three pairs. Lots *are* keyed by the half,
so this is not a grouping artefact of the test; the invariant itself fails on a sliver block.
`systems/community/generation/GridPattern.gd` was written at 04:09 and `StreetSynth.gd` at
04:06 (lane P / CP4.2, in flight), so the change is theirs.

What I did about it, in order:

1. retried the suite once (unchanged failures) — recorded, not ignored;
2. swept the two presets' authored parameters on the current kernel: 18 m fails, **20 m is
   clean for both**, 22 m fails, 24 m clean for the 12 m lot and failing for the 9.1 m lot;
3. re-authored `alley_grid.tres` and `row_streets.tres` from 18 m to **20 m** depth, which is
   a legitimate preset change (the presets must tile on the kernel they ship against) —
   `alley_grid` 0.0027 err / 0 overlaps / 130 lots, `row_streets` 0.0007 / 0 / 152 lots;
4. kept the failing 18 m cases as **finding C** in `cp45_repro.json`, including the clean 20 m
   controls, so the kernel defect stays visible and owned by lane P. Nothing was relaxed:
   `test_lots_tile_every_block_they_claim`, its coverage invariant and the blocking-issue
   assertions are untouched, and the preset assertions still require zero overlaps.

Current `cp45_repro.json` (18 → 22 cases, still exit 0):

| finding | owner | failing | detail |
|---|---|---|---|
| A grid connectivity | lane P, `StreetSynth` | 4 / 6 depths | fail at 18 (coverage), 22, 26, 30 (6 blocking); clean at 20 and 24 |
| B curving coverage | lane P, `LotTiler` | 7 / 12 seeds | 2, 6, 7, 8, 9, 10, 11 (area error 0.023–1.15, 3–9 overlap pairs) |
| **C alley halves** | lane P, `AlleyCarver` + `LotTiler` | 2 / 4 cases | `alley_grid_depth_18` err 0.2167 / 3 overlaps; `row_streets_depth_18` 0.2167 / 4; both clean at 20 m |

### Handoffs preserved

- Public seams unchanged and append-only: `list/presets/get_presets/list_presets`, `ids`,
  `catalog`, `describe`, `get_preset`, `apply` (3-argument form still valid), `plan_snapshot`,
  `thumbnail`, `clear_cache`, `canonical_*`.
- New: `apply_to_plan`, the optional 4th `apply()` argument. CP5.3's preset consumers and
  CP4.1's session probe keep working — the session probe was re-run after the change and still
  passes with five distinct plans.
- `cp45_repro.gd` only gained cases; A and B keep their ids and params.
- Windowed evidence regenerated at the new preset depth (`cp45_720p_preset_row.png`,
  `cp45_720p_thumbnails.png`): Alley Grid 130 lots/12 streets, Row Streets 152/12, Courts
  58/22, Town Centre 91/12 with 2 zones, Garden Suburb 105/18, all five still distinct and
  legible.

### Commands run (final, exit codes)

```
bash scripts/check.sh                    -> 469 scripts, 0 parse failures   exit 0
bash scripts/test.sh cp45_presets        -> 916 assertions, 0 failures      exit 0
bash scripts/test.sh architecture        -> 813 assertions, 0 failures      exit 0
godot --headless -s evidence/cp45_session_probe.gd   -> PROBE PASS, 5 rows  exit 0
godot -s evidence/cp45_window_probe.gd               -> PROBE PASS, 2 shots exit 0
godot --headless -s evidence/cp45_repro.gd           -> 22 cases written     exit 0
```

Intermediate state, kept for the record: between the scoped runs the project gate went red
twice for **foreign, in-flight** files — a first wave of 42 parse failures (zoning/,
building_editor/, utilities/) and later 26, ending at `systems/zoning/ParcelManager.gd` and
`tests/test_bc71_release.gd`. None of this lane's files ever appeared in that list, and the
same gate is green in the final run above.

### Limitations

- The session-level wipe could not be reproduced live: while it was attempted, the session's
  dependency chain (`systems/community/commit/CommunityTransaction.gd`) was unparseable from
  another lane's in-flight edit, and the HUD snapshot exposes no plan/zone section, so the
  probe was removed rather than shipped half-working. The claim rests on the cited call path
  (code, not speculation) plus the unit-level diff test.
- The 20 m preset depth is a value chosen for the kernel at hand; if CP4.2 restores clean
  tiling at 18 m, the `.tres` can go back — finding C records what to re-check.
- Windowed screenshots were regenerated and both were re-read: the card row shows the five
  presets with Garden Suburb's 18 m / 24 m / 0.35 sliders, the board shows the five new
  layouts with the counts quoted above.

### `.done`

`CP4.5.review-fix.done` says `PASS`: the additive application path and the immutable thumbnail
cache are implemented and tested, the reproduction is extended instead of softened, and every
gate in the final run exits 0.
