# BC5.3 mixed-use fix — Commercial admits the High Street tower (lane Z, Wave 5)

**Verdict: PASS.** F4 from `BC5.3.fix.report.md` is closed. The common zone table
admits the original `mixed_use` tag on Commercial parcels, so the shipped High Street
mixed-use tower grows on a fitting Commercial lot. The same lot in Industrial or Park
is refused by the zone rule, and every other zone row is unchanged. The full suite is
green (36,586 assertions, 0 failures).

- Lane: **Z · zoning/growth** · Wave 5 follow-up · base `3e6a2e8`
- Workspace: `D:/projects/Blockscape-creator`, branch `codex/building-creator`
- Local first, pinned `Godot 4.8-beta3 (official c51ff06e8)`, a fresh `APPDATA` for
  every run, no git operation, no worker agent.

## 1. Change

One row in `systems/zoning/ParcelManager.gd`:

```gdscript
const ZONE_USES := {
	ZoneParcel.Zone.RESIDENTIAL: [&"residential", &"civic"],
	ZoneParcel.Zone.COMMERCIAL: [&"commercial", &"civic", &"mixed_use"],  # was [commercial, civic]
	ZoneParcel.Zone.CIVIC: [&"civic"],
	ZoneParcel.Zone.INDUSTRIAL: [&"industrial"],
	ZoneParcel.Zone.PARK: [&"park"],
}
```

No other row, no signature, no save key, no new file. The transaction agent's edits in
the same file (per-lot revisions, the batch window, `_changed()`, the district pool)
are preserved: the diff for this pass is the one array element.

## 2. Why Commercial

The tower is `stock_highstreet_tower` and its `use_tag` is `mixed_use`. A high-street
mixed-use building is a commercial lot use, so Commercial is the narrowest correct
row. Residential, Civic, Industrial and Park keep their rows. Unzoned ground
(`zone = -1`) stays permissive, as before.

`BuildingLotPolicy.zone_allows_use()` reads `ParcelManager.ZONE_USES`, so the one row
is the whole policy change. No caller changes.

## 3. Test

`test_a_commercial_lot_admits_the_shipped_mixed_use_tower` in
`tests/test_bc53_growth_policy.gd`:

- Loads the shipped tower by explicit `res://` path and checks `use_tag == mixed_use`.
- Builds the same 40 × 36 m lot in Commercial, Industrial and Park, with the same
  shipped-tower candidate and no setback. Only the zone differs.
- **Commercial:** `planned`, the tower is `chosen`, the step keeps `use_tag =
  mixed_use`, and the strict codes are empty.
- **Industrial and Park:** `refused`; the step reason is `no_fit` (the policy's
  outward code) and the strict code is `zone_mismatch`; `ranked = 1`, so the tower
  was ranked before the zone refused it. The identical Commercial lot is chosen, so
  the refusal is the zone, not the fit.
- **Table:** Commercial allows `mixed_use`, `commercial` and `civic`; Residential,
  Industrial and Park still refuse `mixed_use`; Residential still takes
  `residential`; Industrial still takes `industrial`; Park still takes `park` and
  still refuses `commercial`; unzoned still allows `mixed_use`;
  `BuildingLotPolicy.zone_allows_use` agrees with the manager.

26 new assertions (254 → 280 in the file).

## 4. Gates

All runs from `/d/projects/Blockscape-creator` with a fresh
`APPDATA=$(mktemp -d /tmp/bc53mu-*)`.

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/test.sh bc53_growth_policy` | `280 assertions, 0 failures` · `OK` | **0** |
| `bash scripts/check.sh` | `check: 339 scripts, 0 parse failures` · `OK` | **0** |
| `bash scripts/test.sh` | `tests: 36586 assertions, 0 failures` · `OK` | **0** |
| `bash scripts/test.sh architecture` | `608 assertions, 0 failures` · `OK` | **0** |

The first full run overlapped a concurrent edit to `tests/test_bc51_curb_delta.gd`
(mtime 14:15:00) and showed 9 failures in that file. The file passed alone
(`65 assertions, 0 failures`), and the clean full re-run was `36586 assertions, 0
failures`. The failure was outside this change and did not repeat.

## 5. Lane discipline

Only `systems/zoning/ParcelManager.gd` (one row) and
`tests/test_bc53_growth_policy.gd` (one test) changed, plus this report and
`BC5.3.mixed-use.fix.done`. No git operation, no worker agent, no other lane. The
transaction edits in `ParcelManager.gd` are preserved.
