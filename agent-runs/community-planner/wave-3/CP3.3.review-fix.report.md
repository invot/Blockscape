# CP3.3 review-fix — frozen record replay, targeted gap removal, stable-key merge/split

Lane P (community planner, lots). Independent review-fix following CP3.4's report of
kernel defects. No git mutations; `project.godot`, `core/`, `data/`, `docs/CONTRACT-REQUESTS.md`
and `ui/` untouched. Other lanes' uncommitted edits left alone.

## Files changed

| File | Change |
|---|---|
| `systems/community/generation/LotTiler.gd` | `_record_s` resolves `t0`/`t1` (and `t_center`); `add_gap` replay anchors the exact span, drops interior stations across the loop seam, maps the item kind; `remove_gap` removes only the targeted station; `merge_lots` resolves the divider from `lot_a`/`lot_b`; `split_lot` resolves `lot_key` geometrically. New helpers `_gap_item_kind`, `_gap_station_kind`, `_key_index`, `_station_index_of_lot_key`, `_freeform_lots`. |
| `systems/community/generation/LotReflow.gd` | `remove_gap` resolves the gap's start station from its geometry instead of using the lot-list index (which counted freeform lots), and accepts `path`/`walk`/`green`/`easement` items. New `_is_gap_item`. |
| `tests/test_cp33_lot_edit.gd` | Five new tests (35 assertions) covering the fixed paths; 133 → 168 assertions. |

Read-only (unchanged) for this fix: `LotEditModule.gd`, `LotBrush.gd`, session, `PlanRecords`,
HUD/UI.

## Defects fixed

1. **`_record_s` fell back to `s = 0` for gap edges.** It only read `s`, `s_center`, `t_center`,
   `t`. A frozen `add_gap` record — `{block_key, edge_key, t0, t1, gap_kind}` per DESIGN §6.6 —
   resolved both edges to `0.0`, so the span collapsed. `_record_s` now maps the request to the
   matching field: `s0`→`t0`, `s1`→`t1`, `s`→`t_center` then `t`, each anchored through
   `FrontageLoop.s_for(edge_key, …)`. A stored `s0`/`s1` is still used verbatim.
2. **`add_gap` replay widened the gap.** It inserted the pair without dropping the stations that
   fall inside the span, so a 6 m gap replayed as the sum of several re-cut wedges (CP3.4 saw
   6 m → 23 m). The replay now computes `span = fposmod(s1 - s0, length)`, calls `_drop_between`
   with that span (strictly interior stations only, seam-safe) and then inserts. Two further
   corrections were needed and are covered by tests:
   - **Only the start station is the gap.** `LotTiler._insert_pair` stamps the same kind on both
     ends, which produced two adjacent gap wedges for one record. The replay now pins the start
     with the item kind and the end with `lot`, exactly as `LotReflow.add_gap` inserts its pair.
   - **Kind mapping.** `kind_after` when present (`walk` → `path`), else `gap_kind`
     (`walk` → `path`, `green`/`easement` → `gap`), so every replayed kind is inside
     `VALID_ITEM_KINDS`.
3. **`remove_gap` stripped every gap station and missed path/walk items.** It kept only stations
   whose kind was not `"gap"` and ignored `gap_key`. It now resolves `gap_key` to its start
   station (`_station_index_of_lot_key`, 0.6 m `cyclic_delta` tolerance), falls back to the
   numeric key suffix when that station is a gap-ish item, and removes that one station only. The
   rest of the ring then re-flows normally, so the joined span becomes one lot and every other
   pin survives. `LotReflow.remove_gap` had the same class of bug (list index used as station
   index, so freeform lots shifted it) and now resolves by geometry too.
4. **`merge_lots` removed the wrong divider.** `LotReflow.merge` stores `station_index: index_a`
   (the lot that survives), and the replay removed that station — deleting lot A instead of the
   line between A and B. The replay now resolves `lot_a`/`lot_b` from their keys against the
   current station set, refuses a pair the keys say is not adjacent, and always removes
   `(index_a + 1) % count`; `station_index` is only a fallback for a record without usable keys.
5. **`split_lot` could not follow anchor keys.** The old `lot_<n>` parse is meaningless once
   manual `/place_…` lots exist, so a frozen split could cut the wrong lot. `lot_key` is now
   resolved geometrically through a `tile_with_stations` replay (freeform records included, so
   the lot order matches the committed tiling); `station_index`/`lot_index` remain fallbacks.

New helper contract (this lane, additive):

```gdscript
static func _station_index_of_lot_key(block, params, stations: Array[Dictionary], overrides: Array, lot_key: Variant) -> int
static func _freeform_lots(block: Dictionary, overrides: Array) -> Array[Dictionary]
static func _gap_item_kind(record: Dictionary) -> StringName
static func _key_index(value: Variant) -> int
```

## Tests added (`tests/test_cp33_lot_edit.gd`)

1. `test_frozen_add_gap_record_anchors_its_exact_span` — a record with only
   `(block_key, edge_key, t0, t1, gap_kind)`; asserts exactly one gap item, frontage equal to the
   authored `t0..t1` span (6 m), `s0` anchored at `t0` (not 0), coverage ok.
2. `test_add_gap_replay_drops_interior_stations_and_keeps_pins` — pin a station, open a 30 m gap
   on the pinned lot's far line; one 30 m gap, the pinned lot keeps its two lot lines, its
   frontage and its pin flag, coverage ok.
3. `test_remove_gap_removes_only_the_targeted_gap` — one `gap` and one `path` (walk) gap on
   different frontages; closing either by key leaves exactly the other one, coverage ok. This is
   the CP3.4 `close_gap` contract (count restored, not every gap swept).
4. `test_add_gap_record_wraps_across_the_loop_seam` — `s0 = length - 10`, `s1 = 10`: one 20 m gap
   across the seam, coverage ok.
5. `test_merge_and_split_replay_by_key_with_a_manual_lot_present` — a manual `/place_…` lot, two
   generated neighbours merged by key, then the merged lot split; the manual lot keeps its anchor
   key and exact polygon throughout, counts and coverage return.

## Evidence (this machine, 4.8-beta3)

| Check | Result |
|---|---|
| `bash scripts/check.sh` | **exit 1** — one parse failure, `tests/test_cp34_gaps_alleys.gd` (untracked, in-flight CP3.4): `static function "nearest_s()" not found in base "FrontageLoop"`. `FrontageLoop.gd` is unmodified (`git status`); that test file is not this lane's. Nothing this fix touched fails to parse — `test_cp33_lot_edit.gd` loads and runs, which parses `LotTiler.gd` and `LotReflow.gd`. |
| `bash scripts/test.sh cp33_lot_edit` | **0** — 168 assertions, 0 failures |
| `bash scripts/test.sh cp14_lot_tiling` | **0** — 130 assertions, 0 failures |
| `bash scripts/test.sh cp22_preview` | **0** — 151 assertions, 0 failures |
| `bash scripts/test.sh architecture` | **0** — 787 assertions, 0 failures |
| `bash scripts/test.sh cp34_gaps_alleys` | **1** — 175 assertions, 4 failures, all in CP3.4's in-flight walk-target work (`test_walk_gap_joins_the_street_to_the_opposite_street`, `test_a_walk_that_stops_inside_the_block_is_not_built`), none in the tiler replay path. The same file has a parse error at `test_cp34_gaps_alleys.gd:892`, i.e. it is mid-edit; earlier this session it was 143/0. Not attributable to this fix. |

Windowed check not run (no probe script in this grant; synthetic events only). Integrator steps:
run the full suite once CP3.4's test file parses, then check `cp34` with the tiler replay cases.

## Findings / handoffs

1. **`PlanEvaluator._carve_alleys` ignores `set_block_alley`** and `context_action`/Del routing
   (`CP3.4.report.md`) stay CP3.4's. This fix only makes the records replay correctly.
2. **Pinned lot clipped by an unpinned neighbour across a corner.** After a replay, the pinned
   lot's `s0`, `s1`, frontage and pin flag are unchanged, but its polygon can lose a corner sliver
   when its unpinned neighbour re-spaces over the same corner wedge (observed: depth 15 → 5.26 at
   one corner sample). Coverage stays ok and no overlap is committed; this is the pre-existing
   corner-strip overlap in `tile_with_stations` (`_subtract_pieces(pieces, placed)`), not the
   record replay. Test 2 therefore asserts pinned boundaries/frontage/pin, not the whole polygon.
   Worth a follow-up if corner lots must be pixel-stable.
3. **Still open CRs** (recorded here, not written to `docs/CONTRACT-REQUESTS.md`):
   session `replace_overrides(overrides, label)` for lots-only reset; `context_action` routing to
   the active module; `[`/`]` key routing in `CommunityRoot`; anchor keys for generated lots
   (index-based `lot_<i>` keys still re-key on insertion before them — the reason
   `_station_index_of_lot_key` resolves geometrically instead of trusting the suffix);
   `PlanEvaluator` honouring `set_block_alley`.
4. **Reset behaviour** (CR1) unchanged by this fix: the module still reports
   `reset_needs_set_overrides` when the context lacks `replace_overrides`.

## Result

`PASS` — scoped to this lane's files. The only failing project-wide gate is another lane's
in-flight `test_cp34_gaps_alleys.gd` (parse error + 4 walk-target assertions), which the integrator
must re-run after CP3.4 lands.
