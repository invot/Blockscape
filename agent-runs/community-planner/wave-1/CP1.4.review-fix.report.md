# CP1.4 review-fix — occupancy validation and canonical freeform identity

Lane P (Planner), Wave 1 review-fix. Working directory `D:\projects\Blockscape`, branch `main`.
No git mutation. Files touched: `systems/community/generation/LotTiler.gd` and
`tests/test_cp14_lot_tiling.gd`. No sibling file, no schema break.

## Fix 1 — `check_coverage` validates occupancy, not only areas

**Problem.** `check_coverage` accepted any non-empty `kind` as typed and only compared the summed
area with the block area. A lot that sticks out of the block is therefore invisible whenever its own
area still balances the total (the 0.5 % slack also hides a strip of up to 42 m² on a 120 x 70 m
block), and a lot sitting in a zone hole was counted as covered area.

**Change** (`LotTiler.check_coverage`):

- `VALID_ITEM_KINDS = [&"lot", &"gap", &"path", &"commons"]` — the four wedge kinds of DESIGN §6.4
  step 5. A non-empty but unknown kind is no longer a licence; it is recorded in `untyped` with
  `reason: &"unknown_kind"` (the empty kind keeps `&"untyped_kind"`).
- A direct containment pass per item (independent of the area total):
  - `hole_area = area(item ∩ holes)`; above 0.05 m² → `outside` entry with
    `reason: &"in_hole"` and that area;
  - else `off = area(item) − area(item ∩ buildable region)`; above 0.05 m² → `outside` entry with
    `reason: &"outside_block"`, the strip area and the item index.
  - The buildable region is `outer − holes`, computed with the same boolean helpers the tiler uses.
- New result key **`outside: Array[Dictionary]`**, each entry
  `{index: int, key: StringName, area_m2: float, reason: &"outside_block" | &"in_hole"}`.
  `ok` now also requires `outside.is_empty()`.
- Existing keys (`ok`, `area_error_ratio`, `overlaps`, `untyped`) are unchanged. The check only got
  stricter: a caller that read `ok` before now sees a failure where an item left the block.

**Regression (exact block area + < 0.5 % outside strip).**
`test_coverage_rejects_off_block_occupancy` takes a genuine tiling of the 120 x 70 m block (8400 m²),
moves one 15 x 35 m bottom lot 2 m outward and keeps its area, so:

- `area_error_ratio < 0.005` — the area total still balances (the moved lot keeps its 525 m²);
- `outside` has exactly one entry, `reason = outside_block`, `area_m2 ≈ 30` (15 m x 2 m = 0.36 % of
  the block), keyed to that lot;
- `ok == false`.

The same test asserts the designated non-lot fills are preserved: a `gap` from `LotReflow.add_gap`
and the `commons` of the deep-block fixture both keep `ok == true` and report no `outside` entry.
`test_coverage_rejects_a_lot_inside_a_zone_hole` adds a lot whose polygon is the zone hole and
asserts `reason = in_hole` plus `ok == false`, while the untampered tiling around the hole passes.
`test_coverage_rejects_an_unknown_nonempty_kind` relabels one lot `parking_apron` and asserts
`untyped` carries `unknown_kind` and `ok == false`.

**Absence check.** With the containment pass disabled (`for i in 0:`), both occupancy tests fail
(`the off-block item is reported separately … got 0, want 1`, `a lot occupying a zone hole is
reported as in_hole`), exit 1. Restored and re-verified.

## Fix 2 — freeform identity is rotation-canonical

**Problem.** The fallback identity hashed the polygon's vertex labels in the order given, so the same
freehand ring started at a different vertex produced a different key (and a different lot).

**Change** (`LotTiler.freeform_identity`):

- Vertex labels stay `"%.3f,%.3f"` (1 mm rounding). The identity now hashes the **lexicographically
  smallest rotation** of those labels (`_rotation_before` compares candidate rotations; equal
  rotations keep the earliest candidate, so the choice is deterministic).
- `LotTiler.freeform_key` still prefers `record["id"]` and only derives an identity when no id is
  supplied, so an explicit override id is used verbatim and does not depend on the polygon at all.
- Direction (CW/CCW) is still part of the identity: the helper path
  (`LotReflow.freeform_to_stations`) normalises to CCW, an external caller should pass a canonical
  ring. This keeps the change additive; reversal canonicalisation would change existing identities.

**Regression.** `test_freeform_identity_is_rotation_canonical` verifies that the same ring rotated by
two vertices gives the same `freeform_identity`, the same `freeform_key`, and the same key when both
orientations are tiled; a record with `id = "pick_9"` and a *different* polygon keys as
`<block>/freeform_pick_9`, and the same id with no polygon gives the same key.

**Absence check.** With rotation canonicalisation off (`_rotation_before` returns `false`), the test
fails three assertions (`got h33ddb994, want hd0dfadfc`, both keys and both tiled keys), exit 1.
Restored and re-verified.

## Evidence (real runs, real exit codes)

| Command | Exit | Evidence |
|---|---|---|
| `bash scripts/test.sh cp14_lot_tiling` | 0 | `130 assertions, 0 failures` (was 106; +3 methods) |
| `bash scripts/check.sh` | 0 | `check: 404 scripts, 0 parse failures` |
| `bash scripts/test.sh architecture` | 0 | `714 assertions, 0 failures` |
| `bash scripts/test.sh` (run 1) | 1 | 2 failures in `test_cp13_street_synth.gd` (CP1.3, another lane's in-flight file) |
| `bash scripts/test.sh` (retry) | 0 | `42,405 assertions, 0 failures` |

The shared-suite failure on the first run was CP1.3's `test_park_zone_pulls_the_greenway`
(`0.0 m inside`/`0.0 m vs 0.0 m`) and cleared on the immediate retry; no CP1.4 file appears in any
failure. Windowed: **NOT APPLICABLE** (headless maths).

## Handoff implications

- **CP2.1 Gate 4** should map `coverage["outside"]` to a **blocking** `parcels` issue per entry
  (`reason` selects the copy: "lot leaves the block" / "lot covers a reserved zone") with
  `target_key = entry.key`. `untyped` entries with `reason = unknown_kind` are a schema bug in the
  producer, not a player-facing warning; surface them as blocking too.
- **CP2.2** can keep using `ok` only; `outside` is diagnostic data for the Review step. Nothing in
  the preview path changed shape.
- **Wave 3** helpers return `ok = false` when a freeform polygon (or any override-placed lot) lands
  outside the block, which is the intended refusal path; `remove_gap`/`merge` behaviour is unchanged.

## Limits

- `outside` is per item, not per polygon pair; an item split by a hole reports one entry with the
  total hole area it covers.
- Direction (CW vs CCW) is still identity-bearing (see Fix 2); an inverted-but-equivalent ring gets a
  different fallback identity, by design.
- The containment pass adds one intersect + one hole subtraction per item. `check_coverage` is a
  Gate 4 / test-path call, not a per-frame one; the 100-block stress test still runs inside the
  suite's normal time.
