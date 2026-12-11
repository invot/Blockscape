## CP2.3 review-fix — atomic refusal, allocator safety and the snapshot guard

Lane **R** · Wave 2 review-fix · `main` · no git operations run. Only lane R files touched.

### Files

| File | Change |
|---|---|
| `systems/roads/RoadBatchPlanner.gd` | failed apply restores `Ids` + emits nothing; `before_revision`/`after_revision`; revert/reapply content-guarded, allocator untouched by ordinary undo |
| `systems/roads/RoadNetwork.gd` | `_revision` now advances with every edit; only the `EventBus` emission is suppressed (dry run / batched apply) |
| `tests/test_cp23_road_batch.gd` | 4 new tests (260 assertions total) |

### 1. A refused batch is atomic down to the allocator and the bus

`apply()` now snapshots `Ids.snapshot()` before the loop. On any failure:

1. `network.apply_state(before_state)` restores the graph (as before);
2. `Ids.restore(counters)` puts the allocator back **exactly** — the ids the attempt issued
   never escaped the planner (no command, no returned map, no committed id), so reuse cannot
   collide;
3. `road_network_changed` is **not emitted at all**. The only work between the snapshot and the
   rollback happened under suppression, so no mesh was built and no facade saw the half-batch;
   the restored graph is what every listener still has.

`_live_state` is deliberately left untouched on failure: a refused batch is not a state the
planner will later revert to or reapply.

Tests: exact `Ids.snapshot()` equality after the refusal, zero captured events, graph equality, and
the next issued node continues the pre-call sequence (`counters["node"] + 1`) — proving the failed
attempt burnt no id.

### 2. Ordinary undo does not rewind the global allocator

`revert()` / `reapply()` still only call `apply_state()`, which `Ids.observe()`s restored ids
(raising the counters, never lowering them). No `Ids.restore()` on the undo path: between a commit
and its undo other systems may have issued ids, and rewinding would hand those out twice.

Test: after a successful batch, a revert and a reapply leave `Ids.snapshot()` byte-identical to the
post-apply table; the successful batch itself is asserted to land the counters **exactly** on the
highest `node_*` / `seg_*` id in the graph (no gaps, no overshoot).

### 3. Revert/reapply refuse to clobber unrelated mutations

The planner keeps a deep copy of the graph it last left live (`_live_state`) and
`_states_equal()`-compares it with `capture_state()` before restoring. A snapshot is refused when
the live graph no longer holds that state, so an unrelated road edit — made after the batch — is
never silently rewritten. No record yet (`_live_state` empty: a state restored from elsewhere) is
trusted, which keeps the previous behaviour for save/load.

`_states_equal()` is order-independent for dictionaries, order-sensitive for arrays and
`Packed*Array`s; the capture is ≤ ~500 segments, so the comparison is cheap for an undo and far
more robust than a revision number alone.

Tests: undo refused over a stray node (stray survives, graph unchanged); redo refused over a stray
node after a legal undo (stray survives); plus the existing exact revert/reapply test.

### 4. Stable snapshots

`before_state`/`after_state` are snapshots, not views: `capture_state()` deep-copies control points
and serialises profiles, and `revert()`/`reapply()` deep-copy `_live_state`. Tests hash both
snapshots before and after apply/revert/reapply (unchanged), and assert that a repeated revert or
reapply is idempotent and lands on the same graph.

### 5. Revision constraint for CP4.1 (read this before wiring the command)

- `apply()` now returns additive `before_revision` and `after_revision` (also `-1` on failure), and
  keeps them on the planner as `before_revision` / `after_revision`. `RoadNetwork._revision` is a
  true change counter: it advances on every edit even when the emission is suppressed, so
  `after_revision` is the revision **after** the single coalesced `road_network_changed`.
- **A refused batch also advances the revision** (the rollback is an edit). Never read "revision
  changed" as "content changed"; compare state, which is what the planner's own guard does.
- `revert()`/`reapply()` are content-guarded and take only a state. CP4.1's command must therefore
  not mutate roads between `apply()` and its `undo()`/`redo()`; if the commit needs to interleave
  (a revise that also touches roads), it must apply/revert in LIFO order or capture and restore the
  graph itself. The revision pair is the cheap commit-level check: store `after_revision` with the
  committed plan and refuse a stale reapply when `RoadService.get_revision() != after_revision`
  before calling `reapply()`.
- Money is still outside the planner: a refused batch cost nothing and must not post a transaction;
  `plan().charge_cents` is the only quote (sum of per-edge roundings), deducted once in `execute()`
  and refunded once in `undo()`.

### Commands run (real exit codes)

| Command | Exit | Output |
|---|---|---|
| `scripts/check.sh res://systems/roads/RoadBatchPlanner.gd` | 0 | parses |
| `scripts/check.sh res://systems/roads/RoadNetwork.gd` | 0 | parses |
| `scripts/check.sh res://tests/test_cp23_road_batch.gd` | 0 | parses |
| `scripts/test.sh cp23_road_batch` | **0** | `260 assertions, 0 failures` |
| `scripts/test.sh road_math` | **0** | `417 assertions, 0 failures` (`road_math_rings` included) |
| `scripts/test.sh architecture` | **0** | `759 assertions, 0 failures` — append-only/lane rules |
| `scripts/test.sh cp25_zones` | **0** | `265 assertions, 0 failures` |
| `scripts/test.sh` (whole) run 1 | 1 | `2 failures` in `test_cp25_zones.gd` (coverage with a reserved hole) |
| `scripts/test.sh` (whole) run 2 (the retry) | 1 | `2 failures` in `test_cp21_session.gd` (HUD planner host mount) |
| `scripts/test.sh cp21_session` | 1 | `setbacks_m is a numeric slider (got (7.6, 1.5, 6.1))` |

**Shared-gate status:** the whole-suite failures are not lane R and move between runs — run 1 failed
CP2.5's zone-coverage test (green on its own immediately after), run 2 failed CP2.1's HUD mount
tests, and `cp21_session` alone now fails on CP5/CP2.1 parameter specs. `git status` shows
`ui/HUDRoot.gd` modified and `systems/community/CommunityRoot.*` untracked — another agent's
in-flight work. Lane R's files are unchanged since the review-fix edits, and every gate that covers
them is green. Retried once per skills/10 §7; the failure did not stay in one place, which is the
concurrent-wave signature rather than a lane R regression.

### Append-only verification

- No frozen signature, key or return type changed. `before_revision`/`after_revision` are **added**
  keys (a consumer that does not read them is unaffected); `plan()` is untouched.
- `scripts/test.sh architecture` (the contract/lane/private-member rules): 759 assertions, 0
  failures.
- `road_math` + `road_math_rings`: 417 assertions, 0 failures — the road lane's own suite is intact.

### Remaining work, prioritised

- **P1 — CP4.1:** wire the command as described in §5 (single apply, content-guarded undo, revision
  recorded, one charge/refund).
- **P2:** a revise that must edit roads between apply and undo cannot use these snapshots directly;
  it needs its own planner instance or an explicit re-apply, by design of the content guard.
- **P2:** `_states_equal()` compares the whole capture on every undo. Fine at this district size;
  if a save ever carries thousands of segments, cache the comparison against the recorded revision
  first and only fall back to content when the revision matches.
