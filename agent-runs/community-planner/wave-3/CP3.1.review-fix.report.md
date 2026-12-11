# CP3.1 review-fix — shared zone policy, atomic entry anchors: report

- **Outcome:** PASS. Targeted gates and the full suite are green (`44,575 assertions, 0 failures`).
- **Grant:** the existing scoped Session addendum — CP3.1 plus `CommunityPlannerSession` /
  `PlanRecords` handlers and the CP3.1 tests. No other session edits, no `docs/CONTRACT-REQUESTS.md`
  edit, no git mutation.
- **Follows:** `CP3.1.report.md`, `CP3.1.followup.report.md`.

## 1. Direct `set_zone` shared the module's predicates (was: only structure checked)

The session validated a zone's *shape* (closed chain, simple ring) but not its *place*, so any
caller that wrote a record directly — the future script/commit path, a replayed record, another
lane's tool — could legally create a zone outside the community outline or on top of an existing
zone.

`ZoneShapeModule` now exposes its policy as one pure static function, and **both** the live gesture
and the session call it:

```gdscript
# systems/community/editing/ZoneShapeModule.gd
static func zone_problem(edges: Array, boundary: PackedVector2Array,
                         zones: Array, ignore_key: StringName) -> String   # "" = legal
static func zone_edge_rows(zone: Dictionary) -> Array                      # row accessor

# systems/community/CommunityPlannerSession.gd  _apply_zone()
var problem := ZoneShapeModule.zone_problem(edge_rows, _boundary_polygon(), _zone_rows(), key)
if not problem.is_empty():
    return _refuse(problem)
```

- **Shared, not copied:** the instance method is now a one-line delegation
  (`zone_problem(edges, _boundary(), _zones(), ignore_key)`), so the module's drag preview, its
  commit, and a direct session record cannot drift apart.
- **No recursion, no side effects:** the predicate reads its arguments only — no session call, no
  module state, no signals, no world access. `_boundary_polygon()` / `_zone_rows()` are read-only
  projections of the current plan.
- **Replace by key never self-overlaps:** `ignore_key` is the record's own key, so reshaping
  `zone_1` is compared against every *other* zone, never its previous ring.
- Structural checks stay first (chain closure in the session, since the module's polygons always
  come from a chained gesture), then the shared policy decides inside/overlap.
- Refusals are the module's own player-facing strings (`"The zone must stay inside the community
  area."`, `"The zone overlaps another zone."`), so the HUD text is identical on both paths.

## 2. Combined `set_edges` entries validated atomically

An entry's `edge_index` is an index into the boundary carried by the *same* record. PlanRecords
checked shape and range of `t` but not that index against that boundary, so a re-anchor that fell
off the new ring could survive into the plan (the entry loader would clamp it, silently desyncing
the anchor).

Two layers, both before any assignment:

- `PlanRecords._check_entry_anchors(edge_rows, entry_rows)` — cross-field check inside
  `set_edges`: `edge_index` must be `< edges.size()`; message
  `set_edges: 'entries[2].edge_index' 9 has no edge (the record has 6)`.
- `CommunityPlannerSession._replace_edges()` — builds the new edge list and every entry *first*,
  refusing the record on an out-of-range anchor or a non-dictionary row, and only then assigns
  `plan.edges` / `plan.entries`. A refusal therefore mutates nothing and adds no `PlanHistory`
  entry (`apply_edit` returns before the push).

`set_zone`'s geometry and `remove_zone` were already validated before mutation; the new zone
policy also runs before the zone list is touched, so a refused zone record leaves `zones` and
history untouched as well.

## 3. Tests (CP3.1: 123 → 148 assertions, 18 → 21 tests)

Added to `tests/test_cp31_area_edit.gd`, all through the real `CommunityPlannerSession`:

- `test_direct_set_zone_refuses_a_zone_outside_the_plan` — a 4-edge ring at 120..150 on a 0..100
  plan: `apply_edit` false, refusal contains `inside`, `zones.size() == 0`, `undo_depth() == 0`.
- `test_direct_set_zone_refuses_overlap_but_replaces_its_own_key` — `zone_2` over `zone_1` is
  refused (`overlaps`, one zone, no history); then `zone_1` replaced by a smaller ring inside its
  old ring is applied as **one** history entry, one zone, and one undo restores 10,10 exactly.
- `test_combined_set_edges_refuses_an_entry_off_the_new_boundary_atomically` — `edge_index: 9`
  refused (refusal names the anchor, no history, boundary 4 edges unchanged, entry `t` still 0.8);
  `t_along_edge: 1.5` refused the same way; a valid in-range anchor then applies as exactly one
  history entry.
- Helper `_ring_rows(points)`; no existing test was weakened or skipped.

## 4. Commands run (real output, final state)

| Command | Exit | Output |
|---|---|---|
| `scripts/check.sh` on `PlanRecords.gd`, `CommunityPlannerSession.gd`, `ZoneShapeModule.gd`, `test_cp31_area_edit.gd` | **0** each | `0 parse failures` |
| `scripts/test.sh cp31_area_edit` | **0** | `148 assertions, 0 failures` |
| `scripts/test.sh cp21_session` | **0** | `228 assertions, 0 failures` |
| `scripts/test.sh cp11_plan_data` | **0** | `383 assertions, 0 failures` (old `set_edges: []` / key+category `set_zone` records still valid) |
| `scripts/test.sh architecture` | **0** | `787 assertions, 0 failures` |
| `scripts/check.sh` (whole project) | **0** | `450 scripts, 0 parse failures` |
| `scripts/test.sh` (full) | **0** | `44,575 assertions, 0 failures` |
| `scripts/test.sh cp34_gaps_alleys` / `cp35_hud_panels` | **0** / **0** | 175 / 173 assertions, 0 failures |

One full-suite run mid-session showed 6 failures in `test_cp34_gaps_alleys` and
`test_cp35_hud_panels`. They are **not** from this change: those files were being written by the
CP3.4/CP3.5 lanes at `03:00:00` and `02:59:04`, i.e. after my last green pass and while the suite
was running (their `GapAlleyModule`, HUD host and tests carry the latest mtimes). Both suites, and
the full suite afterwards, pass unchanged; no CP3.1 file was touched for them.

## 5. Remaining gaps (unchanged or newly explicit)

1. `zone_problem` samples at 2 m, so a zone that crosses the outline only in a sub-2 m sliver can
   pass. The same tolerance governs the module's live preview, so the two paths stay consistent;
   CP4.1's commit gate should use the same sampling rather than a stricter one.
2. Overlap is an area test (`> 1.0 m²`), not an intersection test: a hairline touch (< 1 m²) is
   allowed by both paths. That tolerance is now a single constant, not two.
3. Zone delete is still immediate and undoable, with no confirmation.
4. Windowed draw/curve/accept/undo check remains **NOT RUN** (no input-injection harness in this
   grant; overlay is lane H). Integrator check: draw a five-point area with one curved edge, accept
   a road ghost, Ctrl+Z once — area, entries and ghost should return together.
5. CR detail for the additive keys is unchanged from `CP3.1.followup.report.md` §"Contract
   extension"; this fix adds no new record key and changes no frozen signature — only *when* a
   direct record is refused.
