## CP4.1 — Validation gates and the atomic commit command

> **Superseded in part by `CP4.1.followup.report.md`** (same day): the CP2.1 assertion (P1 #1), the
> windowed commit/undo/redo probe (P1 #2) and zero-lot Gate 4 coverage (P2 #3) are now done, and two
> gate severities changed after measuring real plans. Read that file for the current behaviour.

Lane **P** · Community Planner Wave 4 · shared checkout `D:/projects/Blockscape` on `main`.
No git operation that changes the checkout was run (read-only `git status` only). Writes stayed
inside the grant.

### Files

| File | State | Content |
|---|---|---|
| `systems/community/commit/ValidationGates.gd` | new | DESIGN §9 gates, issue shape + `fix` descriptor, never mutates |
| `systems/community/commit/CommunityTransaction.gd` | new | `prepare()` / `apply()` / `revert()` / `reapply()`, rollback, replica of DESIGN §12 fields |
| `systems/community/commit/CommunityCommitCommand.gd` | new | one `EditorCommand`: revision re-check, one charge, exact undo/redo, `to_dict()` |
| `systems/community/CommunityPlannerSession.gd` | edited | `commit` / `confirm_commit` / `fix_issue` / `apply_preset`, `commit_confirm`, `can_commit`, gate issues, preset seam |
| `systems/community/CommunityRegistry.gd` | **untouched** | already sufficient (`add`/`replace`/`remove`, community_parcels linkage); no edit needed |
| `tests/test_cp41_commit.gd` (+ `.uid`) | new | 9 tests, 121 assertions, real `RoadNetwork` / `ParcelManager` / `EconomyManager` / registry |

`.uid` sidecars were generated for the four new scripts by the class-cache pass.

### Interfaces created (handoff surface for CP4.2–CP4.5 and CP5.1)

```gdscript
# ValidationGates (pure)
static func run(evaluation: Dictionary, world: Dictionary = {}) -> Array[Dictionary]
static func blocking(issues: Array) -> Array[Dictionary]
static func advisories(issues: Array) -> Array[Dictionary]
static func has_blocking(issues: Array) -> bool
static func signature(issues: Array) -> Array[String]
static func make_issue(code, gate, severity, reason, target_key := &"", fix := {}) -> Dictionary

# issue = {code, gate, severity: &"blocking"|&"advisory", reason, target_key, fix}
# gate  = &"topology" | &"access" | &"angles" | &"parcels"
# fix   = {action: &"select_step"|&"select_item"|&"reset_overrides", step, key} or {}

# CommunityTransaction
static func prepare(plan: CommunityPlan, evaluation: Dictionary, world: Dictionary = {}) -> Dictionary
#   -> {ok, reason, quote{items,total_cents,revision,...}, issues, road_edges, parcels,
#       entry, revisions{roads,parcels,terrain}, lot_keys, counts{lots,roads,street_m}, plan}
static func current_revisions() -> Dictionary
func apply(prepared: Dictionary, registry: CommunityRegistry = null) -> Dictionary  # {ok, reason}
func revert() -> bool
func reapply() -> bool
func has_applied() -> bool
func charged_cents() -> int

# CommunityCommitCommand
var plan: CommunityPlan; var prepared: Dictionary; var prepare_callable: Callable
var registry: CommunityRegistry
func get_last_refusal() -> String
func execute() -> bool; func undo() -> bool; func to_dict() -> Dictionary

# Session additions (snapshot keys, all additive)
"commit_confirm": {items, total_cents, balance_after_cents, advisories, blocking, quote_revision, counts}
"can_commit": bool        # open + closed + preview result + no blocking gate
"presets": Array          # CP4.5's rows, [] when the file is absent
func can_commit() -> bool
func get_commit_confirm() -> Dictionary
func get_last_commit_refusal() -> String
```

Intents now handled: `commit`, `confirm_commit {quote_revision}`, `fix_issue {code, target_key}`,
`apply_preset {id}` (also `{preset}`). The preset seam calls CP4.5's `PresetLibrary` **by path**
(`presets()`/`get_presets()`/`list_presets()` and `plan_snapshot(id)`), whether the library is
static (it is, as written) or instance-based; an absent file publishes `[]` and refuses cleanly.

### How commit works

1. `commit` → `_prepare_commit()` → synchronous `evaluate_preview_now()` → `ValidationGates.run()`
   over `WorldSnapshot.build()` + plan params → quote from the evaluator (same function the HUD
   shows). Blocking issue ⇒ toast, no `commit_confirm`.
2. `confirm_commit` must carry the `quote_revision` from the confirm; a mismatch clears the confirm
   and refuses (nothing written).
3. `CommunityCommitCommand.execute()` compares the recorded revisions (roads/parcels/terrain). If the
   world moved it re-prepares through the session callable; if the quote total or the issue signature
   differs it refuses with a toast so the HUD asks again. Then `can_afford`, then the transaction.
4. Transaction order is DESIGN §8: `&"road_batch".apply` → `&"parcels".register_batch` → registry
   add/replace → `EconomyManager.deduct`. Every failure restores the earlier writes in reverse; the
   road half uses CP2.3's `revert(before_state)` (content-guarded, allocator untouched). `_state`
   keeps `before_state`/`after_state` plus the key→id maps.
5. `undo()` = reverse order (treasury, registry, parcels, roads), with every check that can refuse
   run before the first write. `redo()` goes back through `execute()` and re-applies the stored
   after-states, so segment/node/parcel ids are identical (proved by test).
6. On success the session closes the planner, marks the plan committed, clears planner history and
   toasts `"Community built: N lots"`.

### Gates implemented (DESIGN §9)

| Gate | Blocking | Advisory |
|---|---|---|
| 1 topology | `boundary_not_simple`, `area_too_small` (< 2 500 m²), `out_of_bounds`, `overlaps_community`, `overlaps_parcel` | `area_too_thin` (inradius < `lot_depth_m`) |
| 2 access | `no_road_entry` | `entry_unlinked` |
| 3 angles | `junction_too_acute` (< 45°), `street_radius_tight` (measured arc radius < class minimum) | — |
| 4 parcels | `coverage_incomplete` (`LotTiler.check_coverage`, every tiled kind counted, and a block with no cover at all) | `lot_too_narrow` (< 9.1 m), `lot_too_small` (< 0.4 × width × depth), `lot_alley_only`, `override_orphaned` |

Gate 1 skips the plan's own community (`world.plan_id`) and its own parcels
(`exclude_parcel_ids`), so a revision does not overlap itself. `fix_issue` routes a descriptor to the
owning step (`select_step` / `select_item`) or to `replace_overrides([])`.

### Commands run (real output, exit codes from the command itself)

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 469 scripts, 0 parse failures` |
| `bash scripts/check.sh res://systems/community/commit/ValidationGates.gd` | **0** | `check: 1 script, 0 parse failures` |
| `bash scripts/check.sh` (same for Transaction / Command / Session) | **0** | each parses |
| `bash scripts/test.sh cp41_commit` | **0** | `test_cp41_commit.gd 121 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | **0** | `test_architecture.gd 813 assertions, 0 failures` |
| `bash scripts/test.sh cp36_integration` | **0** | `103 assertions, 0 failures` |
| `bash scripts/test.sh cp21_session` | 1 | `228 assertions, 1 failures` — **stale placeholder, see P1** |
| `bash scripts/test.sh` run 1 | 1 | `45 879 assertions, 3 failures` |
| `bash scripts/test.sh` run 2 (retry) | 1 | `45 954 assertions, 24 failures` — different set; concurrent-wave signature |
| `"$(bash scripts/godot.sh)" --headless --path . --quit-after 90` | **0** | boot smoke: no error line matched (`grep -Ei "error|script error|invalid|null instance"` found nothing) |

Full-suite failures, attributed:

- `test_cp21_session :: test_unknown_or_malformed_intents_return_false :: the commit refusal names
  the arrival wave` — **caused by this task** in the sense that the CP2.1 placeholder assertion
  (`get_last_refusal().contains("CP4.1")`) can never hold now that commit exists. The `check_false`
  before it still passes (the plan is refused by Gate 2 as intended). Fix listed as P1; the file is
  outside this grant.
- `test_hud_binding` / `test_hud_chrome :: res://ui/community/dev/cp44_probe_body.gd imports a data
  resource` — CP4.4's in-flight probe (lane H), not lane P commit code.
- `test_cp42_site` (2 assertions green in run 1, 21 failures in run 2, assertion count grew between
  runs) — CP4.2's live site/adoption work, not this task. Retried once per skills/10 §7; the failure
  set moved between runs, which is the concurrent-wave signature rather than a CP4.1 regression.

At the time of the run, `git status` shows other lanes' modified files (`WorldSnapshot.gd`,
`StreetSynth.gd`, `ParcelTool.gd`, `ui/community/*`, `systems/building_editor/*`) and untracked
`systems/community/site/`, `data/community/presets/`, `ui/community/dev/cp44_*`. Untouched.

### Fault injection (explicit)

`test_failed_parcel_batch_rolls_the_roads_back` replaces `&"parcels"` with a duck-typed service whose
`register_batch()` returns `false` **after** the road half has been built. Observed:

- `var_to_str(_net.capture_state())` is byte-identical before and after → the road graph is exactly
  restored (segment ids from the attempt never survive);
- `EventBus.parcel_changed` count is **0** during the refused commit → no half-world signal;
- registry `0`, treasury unchanged, `CommandStack.get_undo_count() == 0` → a refused command is not
  pushed.

`test_stale_quote_refuses_and_the_new_quote_differs` adds a road node after quoting; the command
re-prepares through a stub that returns a 150 000 c quote, refuses (`"changed"` refusal), and leaves
parcels, registry, treasury and the road graph untouched. `test_insufficient_funds_*` proves a short
treasury refuses before any write.

### Remaining work, prioritised

1. **P1 — integrator, 1 line, outside this grant:** `tests/test_cp21_session.gd`,
   `test_unknown_or_malformed_intents_return_false` — replace
   `check_true(session.get_last_refusal().contains("CP4.1"), "the commit refusal names the arrival wave")`
   with an assertion on the real refusal (e.g. `check_true(session.get_last_refusal().contains("road entry"))`
   for that fixture, or just `check_false(session.get_commit_confirm().size() > 0, ...)`).
2. **P1 — windowed check NOT RUN.** Scenario 1 through commit/undo/redo needs an input probe, and the
   CP4.1 grant names no probe path. Exact check for the integrator: extend
   `ui/community/dev/cp44_probe.gd` (or add a CP4.1 probe) to draw the §13 scenario 1 area, accept a
   road entry, press Commit, confirm, then `CommandStack.undo()` and `redo()`, asserting treasury,
   `RoadService.get_segments().size()` / `get_nodes().size()` and `community_parcels(id)` each time;
   run it with `"$(bash scripts/godot.sh)" --path . --write-movie shots/cp41_commit.png --quit-after N`.
   Headless boot was clean (exit 0), and the session-level commit path is covered by
   `test_session_commit_requires_the_matching_quote_revision`.
3. **P2 — Gate 4 coverage scope:** coverage runs only for blocks that have at least one lot. A block
   with zero lots (e.g. a carved zone block) is not reported, to avoid false blocking while CP4.2/
   CP4.3 own zone layouts. If DESIGN wants a bare-block block, add it once zone-lot `block_key`
   coverage is settled.
4. **P2 — Gate 3 radius policy:** `RADIUS_LIMITS_M` (avenue 60 / street 30 / alley 15 / walkway 6 /
   bike 12 m) is a local table in `ValidationGates.gd`; DESIGN gives no numbers. Move to
   `CommunityCosts` (or `PlanParams`) when the design values land, and re-run `cp41_commit`.
5. **P2 — adopted roads:** `_road_edges()` skips `source == &"existing"` rows, so a committed plan's
   `key_to_segment_ids` has no entry for an adopted span. CP4.2 owns that mapping; the seam is
   `entry` + `revisions.roads` today.
6. **P2 — id allocation at prepare:** every `prepare()` allocates `Ids.next(&"parcel")` ids (as the
   prompt requires) and `plan.id` when empty; a cancelled confirm therefore burns counters. Ids are
   never reused, so there is no collision — only gaps. If gap-free ids matter, allocate in `apply()`
   instead, at the cost of the pre-quote "these exact rows" guarantee.
7. **P3 — `to_dict()` size:** the command serialises the whole plan (`plan.to_save_dict()`). Replay
   code that stores many commands may prefer the plan id plus the parcel/segment maps; the reference
   is available but not yet needed by any caller.
8. **P3 — HUD duplication check:** the snapshot's `issues` now appends gate issues to the preview's
   own list. Their codes do not currently overlap (`lot_oversized` vs `lot_too_*`, `coverage_*`,
   `junction_*`), but CP4.4's review card should confirm one card per finding.

### Contract requests

None. No frozen name, parameter or return type was renamed or removed; the session gained additive
snapshot keys and intents, and `_issues()` now also returns the CP4.1 gate issues (a superset, which
DESIGN §11 already describes as the Review list). No `docs/CONTRACT-REQUESTS.md` entry is needed.
