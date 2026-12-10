## BC3 — Massing fix pass: report

**Verdict: PASS** for the fix pass. F1–F4 from `BC3.massing.review.md` are fixed and proven; the
demonstrated F5–F10 gaps are fixed; the report/schema claims are corrected below. The integrated
Studio wiring remains BC4.1 and is **NOT RUN** here, as the grant requires.

- Lane: B · complex massing · Wave 3 fix pass
- Worktree: `D:/projects/Blockscape-creator`, branch `codex/building-creator`
- Acceptance: `agent-runs/building-creator/wave-3/BC3.massing.review.md` §3
- Grant used: `systems/building_editor/features/massing/**`,
  `tests/test_bc35_massing.gd`, this report and its `.done` only

### Files

- **Edited (in grant):**
  - `systems/building_editor/features/massing/massing_plan.gd` — `remove_platform` envelope,
    `insert_story` identity, `before` on every envelope, `evaluate()` load issues, exact
    revert order, JSON change codec, comments.
  - `systems/building_editor/features/massing/massing_stack.gd` — anchor detach rebase, stack-id
    ownership guard, `linked` dirty badge, insert/remove draft intents.
  - `systems/building_editor/features/massing/massing_curve.gd` — story-local extra run with
    `story_base_y`, non-finite bulge refusal in `evaluate()` and `make()`.
  - `systems/building_editor/features/massing/massing_levels.gd` — retaining wall on every story,
    wall-rate face cost.
- **Added (in grant):**
  - `systems/building_editor/features/massing/massing_history.gd` (+ `.uid`) — pure plan undo record.
- **Tests:** `tests/test_bc35_massing.gd` — 18 → 28 test methods, 420 → 606 assertions.
- **Untouched:** `BuildingStudio.gd`, `BuildingStudio.tscn`, `ExteriorDraft.gd`,
  `ExteriorDraftHistory.gd`, `ExteriorAssembly.gd`, `features/facade/**`, `core/**`,
  `project.godot`, `data/**`, `ui/**`. No commit was made.

### Commands run (real final-tree output)

| Command | Observed | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 305 scripts, 0 parse failures` · `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh bc35_massing` | `test_bc35_massing.gd 606 assertions, 0 failures` · `test.sh: OK` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 561 assertions, 0 failures` · `test.sh: OK` | 0 |
| `bash scripts/test.sh` | `tests: 32963 assertions, 0 failures` · `test.sh: OK` | 0 |
| preview scene, headless `--quit-after 3` | banner only, no warning or error | 0 |
| review repro probe (temporary `.gd`, removed) | `PROBE 44 checks, 0 failures` | 0 |

One full-suite run at 01:19 was red: a sibling lane was editing `features/facade/facade_runs.gd`
and `tests/test_bc32_facade.gd` at 01:18, so `test_bc32_facade.gd` could not parse and a concurrent
suite shared `user://`, which broke `test_perf` settings and `test_save`. The clean rerun at 01:24,
after the sibling files were stable for two minutes, is the 32,963/0 run above. No massing test
failed in either run.

### F1 — `remove_platform()` returned a stale plan (fixed)

`MassingPlan.remove_platform()` now builds one ordered change set (pad first, then every access row
on it), applies it to the input plan, and returns that applied plan through `_changes_result()`.
The returned plan and `apply_changes(input, changes)` are the same value, and reverting the returned
plan with its own changes restores the input exactly.

Probe:

```text
F1 remove_platform ok=true changes=2 plan_platforms=0 plan_access=0
OK   F1 the change set projects the returned plan
OK   F1 revert from the returned plan is exact
OK   F1 envelope carries before
```

Test: `test_remove_platform_drops_the_pad_and_its_access` (returned plan, `evaluate()` view,
projection, revert, second-remove refusal).

### F2 — anchor detach and stack-id ownership (fixed)

`MassingStack.detach()` now splits two cases:

- **Anchor** (`stack_id == story_id`): the survivors are re-based on their new lowest member's id;
  the detached story keeps its own id, or takes the caller's free one. The old group name never
  survives as a name for stories that left it.
- **Other member**: one stack-id change, as before.

A stack id is refused when a group already uses it **or when any story other than the detached one
owns that id** (`_stack_id_taken()`), so `stack_x = story_04` cannot point at a story that is not in
the group. A middle detach is still one change; its remaining siblings stay linked.

Probe (3-member fixture, 2 survivors):

```text
F2 detach_anchor ok=true changes=2 s2_scope=1 s3_scope=2 s3_stack=s3
OK   F2 the group is re-based on its new lowest story
OK   F2 undo restores the anchor group
F2b detach_custom ok=true s2_stack=stack_x s3_stack=s3
OK   F2 the survivors never keep the old name
OK   F2 the survivor id is refused
```

Test: `test_detaching_the_stack_anchor_rebases_the_survivors` covers the default id, a custom id,
a survivor stack id, a survivor **story** id, an outside story id, exact revert, untouched base
elevations, the anchor's dirty span (1..4), and the unchanged middle-member path.

### F3 — one story identity and exact plan undo (fixed)

- `MassingPlan.insert_story(..., new_story_id = &"")` now takes the id the draft will mint next
  through `next_draft_story_id()`, a peek (`Ids.snapshot()` → `next("story")` → restore) that does
  not consume the id. The returned `add_story` intent carries the same `story_id`, and the height
  intent names it explicitly.
- When the caller passes an id it already owns, the envelope carries only the height intent: a
  dispatcher cannot add the row twice.
- `remove_story()` now emits the frozen `remove_story` intent, so the draft removes the same story
  the plan removes.
- Every envelope carries `before` next to `plan` and `changes`.
- New `MassingHistory` stores one successful envelope per plan edit and restores `before`/`plan`
  exactly (depth 100, redo tail dropped by a new edit, no-op envelopes refused).
- `revert_changes()` restores multiple removed rows of one bucket in ascending index order, so a
  story with two curves keeps their array order after undo.

Probe:

```text
F3 plan_new=story_4 draft_active=story_4 draft_ids=[story_1, story_2, story_4, story_3]
OK   F3 the draft mints the plan id
OK   F3 plan undo is exact
F3b draft_after_undo=[story_1, story_2, story_3] plan_stories=4
```

Tests: `test_insert_shares_one_story_identity_with_the_draft`,
`test_remove_story_intent_removes_the_draft_story`,
`test_massing_history_reverses_every_plan_edit_exactly`,
`test_remove_story_restores_two_objects_in_order`.

The plan-only edits (curve, pad, access, link, detach) are still not draft edits; the draft has no
feature-bucket writer. `MassingHistory` is the second record the Studio must own for those, and the
handoff below states the order.

### F4 — facade base applied once at an upper story (fixed)

`MassingCurve.to_extra_run(curve, story_base_y)` now writes `base_y = 0.0` and records the absolute
elevation in `story_base_y`. `FacadeRuns.collect()` adds the story base from its own `base_y` option,
so a consumer passes the story base exactly once.

Probe:

```text
F4 extra_base=0.0 local=0.0 with_story_base=8.0
OK   F4 the upper story applies the base once
```

Tests: `test_positive_and_negative_bulge` and
`test_one_story_override_keeps_the_stack_and_warns` (17.0 m story base, collected at 17.0, not 34.0).

The raw extra row is still not a full `FacadeRuns` run: it has no `length`, `direction`, `normal`,
`radius` or `sources` until `collect()` builds them. That is corrected in the schema section.

### F5 / F10 — skirt, retaining wall and face rate (fixed)

- A sunken pad gets its retaining wall on **every** story, from the pad top back to its story base
  (the base is always known). The ground story is no longer a special case.
- The skirt/retaining face is priced at `BuildingCosts.WALL_PER_M2` (18,500 ¢/m²), not the slab rate.
  The pinned 4 × 3 m pad at 0.4 m is 144,000 + 103,600 = **247,600 cents**; the second pad at 0.6 m
  is 299,400; the pair is 547,000.

Probe:

```text
F5 retaining=4 cost=247600
OK   F5 the upper sunken pad is valid
```

Tests: `test_split_levels_use_exact_point_two_metre_steps` (updated cents) and
`test_upper_sunken_pad_gets_a_retaining_wall` (parts, bottoms at the story base, cost).

### F6 — malformed persisted rows on the consumer path (fixed)

`MassingPlan.evaluate()` now starts from `read_plan(plan)`, so the load issues are part of `issues`,
`blocking` and the snapshot. A corrupt saved curve no longer vanishes silently.

Probe:

```text
F6 load_blocking=true eval_blocking=true eval_curves=0 issues=["curve_chord_too_short"]
```

Test: `test_malformed_persisted_curve_is_reported_on_the_load_path`. `from_feature()`/`from_dict()`
still answer the plan only; `read_plan()` is the reader that keeps `{plan, issues, blocking}`.

### F7 — non-finite bulge (fixed)

`MassingCurve.evaluate()` refuses a NaN/Inf bulge with blocking `curve_not_finite`, and
`MassingCurve.make()` returns `{}` for the same input instead of silently producing a straight wall.

Probe (NAN, +INF and -INF each):

```text
OK   F7 a non-finite bulge is refused
OK   F7 the refusal names the bulge          # curve_not_finite
OK   F7 the constructor refuses it too
```

Test: `test_non_finite_bulge_is_refused` (all three values, blocking severity, the constructor).

### F8 / F9 — schema and primitives (corrected here)

The review's schema claims were wrong. The **current code** exposes:

```text
dirty   {spans:[{from_index:int, to_index:int, first_story_id:StringName,
                 last_story_id:StringName, codes:Array[StringName]}],
         count:int, story_ids:Array[StringName], codes:Array[StringName]}
```

The report's `{from_id, to_id, code}` was wrong; `first_story_id`/`last_story_id`/`codes` are the
real keys. A detach of a solo anchor also marks the anchor with `stack` because its `linked` badge
changes, even though its row value does not.

Change rows are typed in memory (`Rect2`, `Vector2`, `StringName`), not "plain primitives". For a
persisted or replayed Studio record use the new codec:

```gdscript
var rows := MassingPlan.changes_to_dict(envelope["changes"])   # JSON-safe
var changes := MassingPlan.changes_from_dict(rows)             # typed again
MassingPlan.apply_changes(plan, changes)
```

The codec restores `Rect2` under the key `rect` (4 numbers) and `Vector2` under `a`/`b`/`start`/`end`
(2 numbers). A future change row that reuses those key names for a different shape must extend the
codec; this is a known limitation, not a hidden one.

Probe:

```text
F8 dirty_keys=["spans", "count", "story_ids", "codes"]
F8 span_keys=["from_index", "to_index", "first_story_id", "last_story_id", "codes"]
F9 the change set is JSON-safe
F9 the decoded change set applies
F9 the decoded change set reverts exactly
```

Tests: `test_change_sets_round_trip_as_primitives`.

### F11 — snapshot catalog (documented, not changed)

`snapshot_fragment()["catalog"]` is the full six-row set, because a fragment is a standalone
snapshot value. `MassingCatalog.added_rows()` is currently identical to `catalog_rows()`; a Studio
that already owns the BC2.1 Structure rows must merge `added_rows()` (the delta), not the fragment's
`catalog`. The fragment is not a delta.

### Data keys / examples (actual, for the integrator)

**Plan value**

```text
{version:int, title:String,
 stories:[{story_id:StringName, height:float, stack_id:StringName}],
 curves:[{curve_id, story_id, source_id, source_kind, a:Vector2, b:Vector2, bulge:float,
          height:float, thickness:float, segments:int, original_edge:{source_id:String,
          a:[x,y], b:[x,y], bulge:float, chord:float, length:float}}],
 platforms:[{platform_id, story_id, rect:Rect2, level_steps:int, skirt:bool,
             skirt_thickness:float}],
 access:[{access_id, platform_id, story_id, kind, side:int, t:float, width:float,
          max_riser:float, tread:float}]}
```

**Edit envelope** (every stack/object edit)

```text
{ok:bool, blocking:bool, before:Dictionary, plan:Dictionary, changes:Array[Dictionary],
 intents:Array[Dictionary], issues:Array[Dictionary], scope:Array[StringName],
 dirty:Dictionary, atomic:bool, gesture:StringName}
```

**Change ops**

```text
set_story_height    {op, story_id, value, previous}
link_story          {op, story_id, stack_id, previous_stack_id}
detach_story        {op, story_id, stack_id, previous_stack_id}
insert_story        {op, story_id, above_story_id, height, stack_id}
remove_story        {op, story_id, index, row, previous_stack_id}
add_story_object    {op, bucket, id, row, index}
set_story_object    {op, bucket, id, row, previous}
remove_story_object {op, bucket, id, row, index}
```

**Draft intents**

```text
height  {action:"set_property", payload:{property:"story_height", story_id, value}}
insert  {action:"add_story",    payload:{above, story_id}}
        {action:"set_property", payload:{property:"story_height", story_id, value}}
remove  {action:"remove_story", payload:{story_id}}
```

An insert with a caller-owned id emits only the height intent.

**Evaluate / extra run**

`evaluate()` returns `{version, ok, blocking, plan, stories, stacks, levels, curves, extra_runs,
platforms, access, walk_surfaces, issues, dirty, cost_items, massing_cents, quantities}`. `issues`
now includes load issues. An extra run row is:

```text
{run_id, source_id, source_kind, a, b, start, end, bulge, arc_bulge, height, thickness,
 base_y: 0.0, story_base_y: float, original_edge}
```

`length`, `direction`, `normal`, `radius` and `sources` exist only after `FacadeRuns.collect()`.

### Pure handoff for BC4.1

1. Merge `MassingCatalog.added_rows()` after the BC2.1 Structure rows. The descriptors are data;
   the UI needs no edit to render their controls.
2. Keep the plan as the source of stack ids and feature rows; the draft is the source of story
   ids, heights and order. When the Studio rebuilds after a draft edit it did not make through
   `MassingPlan`, copy each story's `stack_id` from the previous plan by `story_id` before
   `from_stories()`; a new id starts its own stack. A story the draft removed leaves its objects
   orphaned and blocking, so remove it through `MassingPlan.remove_story()` first.
3. For each massing edit: call the plan function, apply `intents` to
   `ExteriorDraftHistory` in **one** `begin_gesture`/`end_gesture`, then `MassingHistory.push()` the
   same envelope. One edit is one draft entry and one plan entry.
4. Insert: call `insert_story(plan, above, &"", height, link)` immediately before the gesture, with
   no other story id minted in between; after `add_story`, the draft's active story must equal the
   change row's `story_id`.
5. Facade: `FacadeRuns.collect(story, evaluate(...)["extra_runs"], {"base_y": story_base})`. Do not
   add `base_y` yourself; the extra row is story-local.
6. Quote: add `evaluate()["massing_cents"]` to the building quote. The pad slab and the
   skirt/retaining face are already integer cents.
7. Snapshot: merge `snapshot_fragment()["dirty"]` and `["issues"]` into the shared snapshot instead
   of recomputing elevations.
8. Persistence: one Dictionary in `features.massing` through `to_feature()` / `from_feature()`.
   Use `read_plan()` when the loader needs `blocking` and the issue list.
9. The plan undo record is `MassingHistory`; it is pure and takes the same envelopes. The Studio must
   not copy the plan into the draft.

### Contract requests

None. No frozen name, parameter or return type changed. `insert_story` gained a default value on its
third parameter (existing explicit-id calls still compile); the envelope gained `before`; the extra
run gained `story_base_y`. All are lane-owned values.

### Known gaps

- Studio wiring (the six tools, handle picking, selection, the undo plumbing above) is BC4.1 and is
  not in this grant. The integrated windowed check (open Studio, place an arc and a split level,
  link a stack, undo once) is **NOT RUN**.
- `snapshot_fragment()["catalog"]` is the full set; merge `added_rows()`.
- The change codec decodes typed values by key name (`rect`, `a`/`b`/`start`/`end`).
- `next_draft_story_id()` peeks the process-wide counter; the ordering rule in handoff step 4 is
  part of its contract.
- A draft edit made by a non-massing tool can leave the plan's story rows stale until BC4.1
  reconciles them.
- `MassingPlan.from_stories()` does not prune objects whose story disappeared; `evaluate()` reports
  them as blocking `massing_feature_orphaned`, and `remove_story()` is the exact-pruning path.
