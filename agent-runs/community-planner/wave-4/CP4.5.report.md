## CP4.5 — Presets: report

Lane **P · presets**, wave 4. Working directory `D:\projects\Blockscape`, engine
`Godot_v4.8-beta3` via `scripts/godot.sh`. No git mutation was performed; nothing outside the
grant was edited.

### Files

- **Created** `systems/community/generation/PresetLibrary.gd` (623 lines, `class_name PresetLibrary`,
  no `.uid` written by hand — Godot generated `PresetLibrary.gd.uid`).
- **Created** `data/community/presets/garden_suburb.tres`, `alley_grid.tres`, `courts.tres`,
  `town_centre.tres`, `row_streets.tres` — each a `PlanParams` Resource written by
  `ResourceSaver` and reloaded (round-trip equal, see below).
- **Created** `tests/test_cp45_presets.gd` (343 lines) plus its generated `.uid`.
- No file edited. `data/community/PlanParams.gd`, `CommunityPlan.gd`, `CustomZonePlan.gd`,
  `CommunityPlannerSession.gd`, `ui/community/**` and `StreetSynth.gd` are read-only for this
  task and were not touched.

### The five presets (authored values, all inside `PlanParams.param_ranges()`)

| id | pattern | block | lot w | lot d | curviness | alleys | garage | greenway | zones |
|---|---|---|---|---|---|---|---|---|---|
| `garden_suburb` "Garden Suburb" | curving | 120 | 18.0 | 24.0 | 0.35 | off | front | on | – |
| `alley_grid` "Alley Grid" | grid | 120 | 12.0 | 18.0 | 0 | **on** | rear_alley | off | – |
| `courts` "Courts" | courts | 120 | 24.0 | 33.5 | 0.2 | off | side_turn | on | – |
| `town_centre` "Town Centre" | mixed | 120 | 14.0 | 30.0 | 0.3 | on | rear_alley | off | park + commercial |
| `row_streets` "Row Streets" | grid | 60 | 9.1 | 18.0 | 0 | **on** | rear_alley | off | – |

`garden_suburb` owns its seed (`4`, a fixed composition); the other four keep the player's seed.
Every preset writes only `OWNED_KEYS` (`pattern`, `block_length_m`, `lot_width_m`, `lot_depth_m`,
`curviness`, `rear_alleys`, `garage`, `greenway`), so profiles, setbacks and the seed survive a
preset click.

`town_centre` carries two zone templates as normalised polygons, scaled into the caller's boundary:
`town_centre_park` (PARK, 0.40–0.60 × 0.38–0.62) and `town_centre_commercial` (COMMERCIAL, a
high-street band along the 0.05–0.95 × 0.04–0.20 strip). Both return as validated `set_zone`
records with `edges` + `params` (DESIGN §6.6, §14.4).

### Evidence — identical fixture (canonical 160 × 120 m, centred at the origin, 4 CCW edges, two road entries at edge 0 t=0.25 and edge 2 t=0.35)

Produced by `PlanEvaluator.evaluate(PresetLibrary.canonical_snapshot(...))`, i.e. StreetSynth →
BlockExtractor → AlleyCarver → LotTiler with the preset's own params and scaled zones:

| preset | lots | blocks | streets | zones | coverage ok | worst area err | overlap pairs | blocking issues | min junction |
|---|---|---|---|---|---|---|---|---|---|
| garden_suburb | 105 | 8 | 18 | 0 | **true** | 0.0014 | 0 | 0 | 58.3° |
| alley_grid | 99 | 3 | 13 | 0 | **true** | 0.0001 | 0 | 0 | 48.6° |
| courts | 58 | 2 | 22 | 0 | **true** | 0.0001 | 0 | 0 | 62.2° |
| town_centre | 91 | 5 | 12 | 2 | **true** | 0.0007 | 0 | 0 | 49.9° |
| row_streets | 117 | 3 | 13 | 0 | **true** | 0.0004 | 0 | 0 | 48.6° |

Lots tile their blocks (`coverage_ok`), every lot ring is CCW in (x, z), every lot key is unique and
belongs to an extracted block, no graph/lot issue is blocking, and no junction is under 45°. The
thumbnail counts equal the evaluation counts, so the cached thumbnail is the same plan the preview
would draw.

### Commands run (real output, real exit codes)

```
bash scripts/check.sh                         -> check: 469 scripts, 0 parse failures   exit 0
bash scripts/test.sh cp45_presets             -> 800 assertions, 0 failures              exit 0
bash scripts/test.sh architecture             -> 813 assertions, 0 failures              exit 0
bash scripts/test.sh cp41_commit              -> 119 assertions, 0 failures              exit 0   (cross-lane integration signal)
```

`scripts/test.sh` (full suite) was intentionally left to the integrator: it covers all five wave-4
lanes and several are still writing into the shared checkout.

Resource generation probe (headless script, no repo file left behind):

```
SAVE res://data/community/presets/<id>.tres err=0 round_trip_equal=true   (× 5)
```

Tests added (`tests/test_cp45_presets.gd`):
`test_the_five_presets_load_and_sanitise`, `test_apply_writes_exactly_the_preset_keys`,
`test_the_seed_is_the_players_unless_the_preset_sets_one`,
`test_every_preset_generates_a_tidy_plan_on_the_canonical_fixture`,
`test_lots_tile_every_block_they_claim`, `test_zone_templates_scale_skip_and_validate`,
`test_plan_snapshot_is_a_loadable_plan_with_the_presets_values`,
`test_thumbnails_are_deterministic_and_distinctive`.

None of them can pass with the feature removed: they read the five `.tres` files, measure the
generated geometry through the real pipeline, and compare a cold thumbnail rebuild byte for byte.

### Interface handoffs (exact names and signatures)

`systems/community/generation/PresetLibrary.gd` — all static, plain data in/out, no scene access:

```gdscript
static func list() -> Array[Dictionary]            # {id, label, description, thumbnail}
static func presets() -> Array[Dictionary]         # alias for list() — CP4.1 probes this name
static func get_presets() -> Array[Dictionary]     # alias
static func list_presets() -> Array[Dictionary]    # alias
static func ids() -> Array[StringName]
static func catalog() -> Array[Dictionary]         # full rows: file, keys, sets_seed, seed, zone_templates
static func describe(id: StringName) -> Dictionary # {id, label, description, sets_seed, seed, keys}
static func get_preset(id: StringName) -> PlanParams            # null when missing
static func apply(id: StringName, params: Dictionary,
        boundary: PackedVector2Array = PackedVector2Array()) -> Dictionary
static func plan_snapshot(id: StringName) -> Dictionary         # CommunityPlan.to_snapshot() shape
static func canonical_boundary() -> PackedVector2Array          # 160 × 120 m, CCW
static func canonical_entries() -> Array[Dictionary]
static func canonical_snapshot(params: Dictionary, zones: Array = []) -> Dictionary
static func thumbnail(id: StringName) -> Dictionary
static func clear_cache() -> void
const MIN_ZONE_AREA_M2 := 400.0
const ZONE_KEEP_RATIO := 0.6
const SET_ZONE_KIND := &"set_zone"
const OWNED_KEYS: Array[StringName]
```

`thumbnail` keys: `ok`, `id`, `boundary: PackedVector2Array`, `streets: Array[PackedVector2Array]`
(centrelines), `lots: Array[PackedVector2Array]` (rings), `zones: Array[PackedVector2Array]`,
`blocks: Array[{key, polygon, holes}]`, `counts: {lots, blocks, streets, zones}`.

`apply` result keys: `ok`, `id`, `params` (`PlanParams.to_dict()` shape), `keys` (the preset's owned
keys), `changed_keys` (those that actually differ), `zones` (`set_zone` records), `zone_polygons`
(`{key, category, zone, polygon}`), `notes`, `reason`. An unknown id returns `ok == false` with a
reason and the caller's params unchanged; a boundary that cannot hold a template skips it and
appends a note instead of failing.

### Preset payload for CP4.1 and CP4.4

**CP4.4 (HUD).** `snapshot.presets` is a non-empty `Array[Dictionary]` whose rows are exactly
`{id: StringName, label: String, description: String, thumbnail: Dictionary}`. Draw
`thumbnail.streets` and `thumbnail.lots` (and `thumbnail.zones` when non-empty) as polylines scaled
from `thumbnail.boundary`; send `apply_preset` with `{"id": <row.id>}`. A refused or unknown id
returns `false` and the HUD re-reads the snapshot. `list()` is cached per process, so a HUD refresh
does not regenerate a thumbnail.

**CP4.1 (session).** The session loads this file by path and looks for `presets` /
`get_presets` / `list_presets`; all three exist and return the rows above. For `apply_preset` the
session probes `plan_snapshot` / `to_plan_snapshot` / `plan_for` / `get_plan`; `plan_snapshot(id)`
exists and returns a full `CommunityPlan.to_snapshot()` dictionary (`id`, `name`, `edges`,
`entries`, `params`, `zones`, `overrides`, counters and the three key→id maps), accepted by
`CommunityPlan.from_snapshot()` and by `session.load_plan()`. Verified through the session's own
discovery loop (probe output): `session discovery -> 5 rows`, first row keys
`["id","label","description","thumbnail"]`, `plan_snapshot town_centre` loads as a
`closed=true zones=2 entries=2` plan on 19200 m². `apply(id, params, boundary)` remains the
parameter-level seam for a caller that already has a plan open.

### Visual check

**NOT RUN.** The presets row lives in the Streets step of the HUD (`ui/community/**`, lane H,
CP4.4) and `apply_preset` is wired by CP4.1; both are being written by other agents in this same
checkout while this task ran, and a windowed run of an in-flight HUD would prove the neighbours'
state, not this task's. There is also no Chromium on this machine, so no screenshot path exists.

Exact check for the integrator, once the wave is integrated:

```bash
"$(bash scripts/godot.sh)" --path . -- --dev
# Community mode -> P -> draw a 160 x 120 m area -> Access: accept two road entries
# -> Streets: click each of the five preset cards in turn on the same drawn area
# Expect: five visibly different, tidy layouts (curving garden lanes; 12 m grid with rear
# alleys; wide courts with pie lots; a mixed core with a central park and a commercial
# high street; short 9.1 m row-street blocks), no blocking issue chip, and Ctrl+Z
# restoring the previous preset's params in one step.
```

### Contract requests

**None.** Every new name is additive and lives in files this prompt grants. Nothing frozen was
renamed, re-signed or removed; `apply()` gained one optional third argument, which the prompt
allows as an additive seam and which the two-argument form still satisfies.

### Known gaps and findings (measured, not guessed)

1. **Grid on a deep-lot fixture disconnects.** With `lot_depth_m` 24 and above, `StreetSynth`
   emits 5 blocking `street_disconnected` issues on the canonical 160 × 120 m fixture for *every*
   grid entry layout and block length tried (1 entry, 2 adjacent, 2 opposite, t = 0.1…0.9,
   `block_length_m` 60…240). At `lot_depth_m` 18 the same fixture is clean (0 blocking). The two
   grid presets therefore ship an 18 m depth; that is an authored choice, not a workaround inside
   the preset (nothing in `StreetSynth` was changed). If the street lane fixes grid connectivity,
   these depths can be revisited.
2. **Coverage is seed-sensitive.** For `garden_suburb`'s geometry at `lot_width_m` 18 and
   `lot_depth_m` 24, seeds 1/3/4/5/12 tile cleanly while seeds 2/6/9 report area errors of
   35 %–115 % with 3–9 overlapping lot pairs, and seed 7 puts 12 items outside their block. The
   preset therefore fixes seed 4. This is a `LotTiler`/`StreetSynth` property, outside this grant;
   the practical consequence for the product is that **Vary** can currently produce a layout whose
   lots do not tile, which Gate 4 must catch at commit.
3. **Thumbnail cost is paid once per process, not per HUD refresh** — 5 canonical evaluations at
   construction (`PresetLibrary.list()` first call). No timing budget was measured on this machine
   beyond the test runs staying well inside `scripts/test.sh`'s normal duration.
4. **A parallel lane broke the shared tree mid-run.** `systems/community/generation/StreetSynth.gd`
   was unparseable for a period (`Parse Error: Not all code paths return a value` at line 253 and
   `Identifier "nodes_by_id" not declared` at 316–317) while CP4.2 (existing roads / paired
   entries) edited it; `scripts/check.sh` reported 2 parse failures then. That file is outside this
   grant and was left untouched. Retried once after the other lane's write settled: parse and all
   gates green.
5. `planet`-facing polish not in scope: no raster thumbnail or icon art (asset lane), no HUD
   drawing code (CP4.4), no per-preset preview imagery.

### Prioritised follow-ups

1. **P0 — grid connectivity in `StreetSynth`** (lane P, CP4.2 owner): a grid at `lot_depth_m >= 24`
   on a 160 × 120 m boundary yields blocking `street_disconnected`; reproduce with
   `PresetLibrary.canonical_snapshot({pattern: grid, rear_alleys: true, ...})`.
2. **P1 — seed-independent tiling**: Gate 4 / `LotTiler` should never leave >0.5 % area untyped or
   overlap lots for any seed on the canonical fixture; the measured failures at seeds 2/6/7/9 are
   the reproduction cases.
3. **P2 — integrate the preset card art** once CP4.4 lands: render `thumbnail` polylines into the
   HUD card background and confirm five visually distinct cards (windowed check above).
4. **P3 — prune the CP4.1 method probes**: session and library now agree through `presets()` and
   `plan_snapshot()`; the extra probe names (`to_plan_snapshot`, `plan_for`, `get_plan`) can be
   retired at the integrator's gate.

### `.done`

`agent-runs/community-planner/wave-4/CP4.5.done` contains `PASS`: the implementation is complete,
every file is inside the grant, and the headless gates this task owns pass. The windowed check
remains open for the integrator, as the prompt requires of wave completion.
