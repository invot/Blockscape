## CP2.4 follow-up — windowed Lots + inspector smoke, CP4.1 batch semantics

- Lane: Z · follow-up to CP2.4 · shared checkout `D:/projects/Blockscape` on `main`.
- Scope: run the report's follow-up #1 (windowed Lots tool and ordinary/planned parcel
  inspector) and pin the refusal / original-index semantics CP4.1 must consume.
- **No production code changed.** `data/ZoneParcel.gd`, `systems/zoning/ParcelManager.gd`,
  `systems/zoning/ZoneOverlayMesh.gd` and `tests/test_cp24_parcel_batch.gd` are untouched by
  this follow-up: community fill alpha / fine outline stay as shipped, and
  `community_parcels()` stays a registration-order linear scan.
- No git mutations. Nothing was written outside `agent-runs/community-planner/wave-2/`.

### 1. What was run

Windowed smoke on the **normal** `Main.tscn` (not a lane scene), driven by a probe kept with the
evidence so the integrator can re-run it:

```bash
"$(bash scripts/godot.sh)" --path . --resolution 1600x900 \
    -s res://agent-runs/community-planner/wave-2/CP2.4.windowed-probe.gd
```

`CP2.4.windowed-probe.gd` is duck-typed on purpose: a `-s` main-loop script compiles before the
autoload globals exist, so it fetches `GameState`/`ToolService`/`SelectionService`/`ServiceLocator`/
`EventBus` from the tree by name and loads `res://data/ZoneParcel.gd` at run time. It:

1. instantiates `Main.tscn` and lets the layered `_ready` finish;
2. sets `GameState.Mode.BUILD` and lets the HUD open its Build sheet;
3. finds the real `ToolTile` with id `lots_tool` and emits its `pressed` signal;
4. registers one **ordinary** lot (24 × 18 m, Residential, id `cp24_smoke_ordinary`) and one
   **comparable planned** lot (same size/zone, id `cp24_smoke_planned`, `community_id =
   community_1f`, `lot_key = block_3/lot_2`, `garage = rear_alley`, front/access directions and
   `setbacks_m` set) through the live `&"parcels"` service;
5. selects each through `SelectionService` (the normal HUD path) and reads the **real**
   `InspectorCard` text;
6. saves two 1600 × 900 screenshots.

| Command | Result |
|---|---|
| `bash scripts/check.sh res://…/CP2.4.windowed-probe.gd` | **exit 0** — `check: 1 script, 0 parse failures` |
| windowed probe (§1 command) | **exit 0** — `CP24W: RESULT PASS`, 20/20 observables ok |
| `bash scripts/check.sh` (whole project) | **exit 0** — `check: 430 scripts, 0 parse failures` |
| `bash scripts/test.sh cp24_parcel_batch` | **exit 0** — `146 assertions, 0 failures` |
| `bash scripts/test.sh test_zoning` | **exit 0** — `312 assertions, 0 failures` |

Full log: `CP2.4.windowed.log`.

### 2. Observed behaviour (verbatim probe output)

```
CP24W: Lots tile found: id=lots_tool visible=true
CP24W: ok   the Lots tile armed a tool
CP24W: active tool id=parcel label=Lots
CP24W: ok   the armed tool is the Lots (parcel) tool
CP24W: mode option=["Marquee", "Polygon", "Frontage", "Erase", "Move", "Reshape"]
CP24W: ok   Move/Reshape modes are still offered
CP24W: ok   the live &"parcels" service exists on normal Main
CP24W: ok   the live zone overlay exists on normal Main
CP24W: overlay surfaces=2
CP24W: ordinary: title='Residential lot' badge='PARCEL' rows=3
CP24W: ordinary: rows=["Zone=Residential", "Area=432 m²", "Density=Low"]
CP24W: ok   ordinary: three frozen rows (zone, area, density)
CP24W: ok   ordinary: no Community row
CP24W: ok   ordinary: no Garage row
CP24W: planned: title='Residential lot' badge='PARCEL' rows=5
CP24W: planned: rows=["Zone=Residential", "Area=432 m²", "Density=Low",
                      "Community=community_1f", "Garage=Rear Alley"]
CP24W: ok   planned: the Community row is rendered
CP24W: ok   planned: the Garage row is rendered
CP24W: ok   planned: no invented protection row
CP24W: final overlay surfaces=2
CP24W: RESULT PASS
```

- **Lots tool:** the ordinary Build-sheet entry still arms `parcel`/Lots, and the generic options
  bar still renders Marquee → Reshape (six modes, no UI change needed).
- **Ordinary parcel inspector:** exactly the three frozen rows; no Community, no Garage.
- **Comparable planned parcel:** same title/badge/zone/area/density, plus the two planner rows.
  Garage renders as "Rear Alley" (the value is the stored `rear_alley`, capitalised for display).
- **Overlay:** two surfaces (fill + lines) with both lots present; screenshots below.

### 3. Screenshots (evidence, wave-2 only)

| File | Shows |
|---|---|
| `CP2.4.windowed-ordinary.png` | Normal Main, Build sheet open, Lots options bar (Mode Marquee, Zone Residential, Depth 20 m, Setback 3 m, Max width 40 m), Zoning chip active; ordinary lot selected with the inspector card `Zone / Area / Density` only; the planned lot to its right draws the fainter blueprint fill inside its fine hairline |
| `CP2.4.windowed-community.png` | Same frames later: the planned lot selected (gold outline), inspector card adds `Community = community_1f` and `Garage = Rear Alley`; the ordinary lot keeps its normal green fill |

Visual read: the two lots are visibly distinguishable — the planner lot is a paler wash with a
fine pale hairline, the ordinary lot keeps the 0.16 zone fill. At the default camera height the
hairline is subtle by design (1 px `PRIMITIVE_LINES`); it is legible over both grass tones and does
not compete with the selected gold outline.

### 4. CP4.1 handoff — refusal and original-index semantics (as shipped)

Exact signatures (unchanged from CP2.4):

```gdscript
func register_batch(parcels: Array[ZoneParcel]) -> bool
func remove_batch(ids: Array[StringName]) -> Array[ZoneParcel]
func get_last_removed_indices() -> Array[int]
func community_parcels(community_id: StringName) -> Array[ZoneParcel]
```

**`register_batch` — all or nothing, `false` means untouched.**

- Validated *before* any write: non-null, `id != &""`, id not already registered, id not repeated
  inside the batch, `ZoneParcel.canonical_outline()` non-empty, area `> MIN_AREA_EPSILON` (0.01 m²).
- On refusal: returns `false`, **no** row added, **no** revision bump, **no** `parcel_added` /
  `parcel_changed`, the argument resources are left exactly as the caller passed them, and the
  spatial index is not dirty. The caller can roll back earlier commit steps (roads) knowing zoning
  did nothing.
- On success: ids kept verbatim (the planner assigns `Ids.next()` once at commit — zoning never
  re-issues), rows appended at the tail in argument order, one revision bump **per lot**, one
  `parcel_added` + `EventBus.parcel_changed` **per lot**, and the index marked dirty once
  (rebuilt lazily by the first query, not once per lot).
- Empty input is a successful no-op (`true`).
- Refusal reasons are logged with `push_warning` naming the offending id; there is **no reason
  enum** on the return value yet (known gap #4 in `CP2.4.report.md`). CP4.1's commit command should
  pre-validate against its own plan keys and treat `false` as a generic zoning refusal; if the HUD
  needs a player-facing reason, add `get_last_batch_error()` as an additive helper (contract
  request, not done here).

**`remove_batch` — all or nothing, result order is registration order.**

- Every id must exist exactly once; a duplicate in `ids`, an unknown id, or an empty registry
  match returns `[]` and removes nothing (same silence: no revision bump, no signal).
- On success: returns the parcels in **original registration order**, regardless of the order the
  ids were given; `get_last_removed_indices()` returns the parallel original indices; the call
  clears that record at entry, so a refused call leaves it empty.
- Each removed lot emits one `parcel_removed` + `EventBus.parcel_removed`; one revision bump;
  index dirty once.
- Empty input returns `[]` and does not touch the index record.

**Exact undo/rollback recipe for CP4.1** (`hoisted` indices so the record cannot be overwritten):

```gdscript
var removed: Array[ZoneParcel] = manager.remove_batch(lot_ids)
if removed.is_empty() and not lot_ids.is_empty():
    return false                       # nothing changed; roll back roads only
var indices: Array[int] = manager.get_last_removed_indices()
...
for i in removed.size():                # ascending index == the order they were recorded in
    manager.insert_parcel_at(indices[i], removed[i])
```

`insert_parcel_at()` stores verbatim (no grid snap), restores the association/protection fields
through the same resource and keeps `parcel_at()` results identical — pinned by
`test_remove_batch_returns_order_and_reinsert_restores_everything` (20 lots, shuffled removal,
ids + order + five `parcel_at` probes).

For the commit direction, CP4.1 should build the whole `Array[ZoneParcel]` first (plan keys → ids
once), then call `register_batch()` as the atomic zoning step; a `false` there means no lot landed,
so the road batch and registry add can be reverted with their own before-states.

### 5. Known limitations

- The probe's planned lot carries `community_id`, `lot_key` and garage data but no
  `CommunityRegistry` plan exists in this checkout state; the smoke is about zoning/overlay/HUD
  reading, not commit integration (CP4.1/CP4.4).
- The probe selects through `SelectionService` (the same path the HUD and the metric pickers use)
  rather than a synthetic OS mouse click on the 3D world; the pointer path itself is covered
  headlessly by `test_zoning` and `test_bc44_boundaries`.
- Screenshots are 1600 × 900 at the default camera; a zoomed-in capture would make the community
  hairline more obvious than the shipped default view does.
- `check.sh` now counts the probe as one project script; it is inert (never autoloaded, never a
  test) and lives under `agent-runs/` as evidence, not product code.
- Whole-wave gate status is unchanged from `CP2.4.report.md` §6: failures remain in lane R's
  road-profile counts and lane P's CP2.1 session files, none in zoning.
