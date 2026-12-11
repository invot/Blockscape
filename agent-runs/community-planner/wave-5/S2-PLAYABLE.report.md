# S2-PLAYABLE — a connected, playable two-alley fixture

- **Status:** DONE as a **connected** fixture (Gate 2 entry attached, Gate 3 measured, land
  clean, two generated alleys). **Not a release claim**: the in-game commit cannot be driven
  from a `-s` probe (no autoloads), so the exact fixture is handed to QA with the acceptance
  list in §5.
- **Tree:** `AlleyCarver.gd` 11:44:16 (end-tangent gate), `BlockExtractor.gd` 11:43:25,
  `LotTiler.gd` 11:36:28, `PlanEvaluator.gd` 11:36:34 (2026-12-11).
- **Files:** this report, `S2-PLAYABLE.done`, `S2-PLAYABLE.probe.gd`, `S2-PLAYABLE.probe.log`.
  No production or test file was edited for this fixture.

## 1. The fixture (exact)

```
boundary : 200 x 120 m rectangle, x -100..100, y -60..60
entries  : edge 0 (bottom) t = 0.5, mode ROAD            -> one real road entry
params   : rear_alleys = true, greenway = false, other defaults, pattern grid, seed 9
streets  : 25 `add_edge` records, all class local / profile street, straight (bulge 0)
           node keys are coordinate-derived (`m:node:<x*10>_<y*10>`), so every crossing is a
           SHARED node - no coincident unconnected bands
```

Record generation (the probe builds exactly this, in order):

| group | count | geometry |
|---|---|---|
| horizontals | 12 | y = -36 and y = 36, segments between consecutive x of `[-100, -76, -4, 0, 4, 76, 100]` |
| verticals | 12 | x = -76, -4, 4, 76, three segments each between y of `[-60, -36, 36, 60]` |
| connector | 1 | the real entry node at (0,-60) to the shared node (0,-36) |
| `delete_edge` | 9 | every generated `g:` edge from the entry-only base evaluation |

Every record carries `a_pos`/`b_pos` and `a_kind`/`b_kind = junction`, exactly like
`StreetEditModule._build_draw_record()`; all 25 pass `PlanRecords.validate()` (no
`override_invalid` advisory appeared).

The two 60 x 60 m cells are `x -76..-4` and `x 4..76`, `y -36..36`; each has a street on all
four sides. The horizontals and verticals reach the plan boundary (required: a street that
stops inside the area becomes a hole and splits nothing - measured on this snapshot, one
interior street left the whole area as a single block).

## 2. Measured result

| Claim | Value |
|---|---|
| blocks / lots | 14 / 120 |
| alley edges | **2** - `a:block_c44e75e4`, `a:block_e8c8c3ba` |
| blocks carved | 2, each into `alley_a` / `alley_b` |
| Gate 3 (measured per spine end, local segment) | **90.0° / 90.0°** on both blocks (floor 45°) |
| lots whose access is an alley | 24 |
| those reporting `garage = rear_alley` | **24** |
| `garage = front` while access is the alley | **0** |
| block land: coverage bad / overlaps / outside | **0 / 0 / 0.00 m²** |
| Gate 2 | entry present, all 25 streets in its component: no `no_road_entry`, no `streets_disconnected` blocking issue |
| advisory only | `street_components_linked` (one isolated group joined), ordinary `alley_refused` rows for the boundary strips |

The earlier **no-entry** variant of this probe had 12 of 24 alley-access lots on `front`; with
the real entry and the connected grid, **none** do. DESIGN §6.4's "rear_alley when access is
the alley" therefore holds on this fixture, and there is no garage mismatch to hand the
tiler owner.

## 3. Why the previous wave-6 S2-R2 could not be used

On this tree the old S2-R2 (entry-only 180 x 120 grid) has **0 alley edges**: its two former
"cuts" were dead-end lanes whose spines stopped on the plan boundary
(`endpoint_not_a_street`). That is recorded in `S2-ALLEY-CHECK.report.md`. This fixture
replaces it with a drawn street grid whose cells genuinely front streets on all four sides.

## 4. Replay

```
"$(bash scripts/godot.sh)" --headless --path . \
    -s res://agent-runs/community-planner/wave-5/S2-PLAYABLE.probe.gd
```

The probe runs the two-phase build (entry-only base to read the entry node key, then the 25
records plus the `g:` deletes), evaluates through `PlanEvaluator.evaluate()`, and prints the
numbers in §2. It is deterministic (no random input beyond `seed 9` in the plan params).

## 5. Handoff to QA (commit proof)

A `-s` SceneTree probe has no autoloads, so `CommunityTransaction.prepare()` /
`CommunityCommitCommand` cannot run here; I am **not** claiming a committed release from this
probe. QA should adopt the fixture above and assert, in the real session:

1. the plan has exactly one ROAD entry and it is connected to the drawn grid (Gate 2);
2. evaluation yields 2 distinct `a:` alley edges and 2 blocks carve (Gate 3 ≥ 45° on both
   ends, measured locally - 90° here);
3. every lot whose `access_edge` starts `a:` reports `garage = rear_alley` (24/24 here, no
   pins present; a user `set_lot_garage` pin must still win);
4. block land stays 0 bad / 0 overlaps / 0.00 m² outside;
5. `CommunityTransaction.prepare()` succeeds and the committed parcels keep the alley access
   and the rear-alley garage;
6. the quote round-trips and the save/reload key maps match (the two wave-6 S3 reds are
   outside this fixture).

The fixture is defined entirely by records, so QA can replay it through the session history
rather than through the probe.
