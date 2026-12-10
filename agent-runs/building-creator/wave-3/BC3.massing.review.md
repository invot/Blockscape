# BC3.5 massing — independent review

**Verdict: FAIL.**

Independent review of the completed BC3.5 massing deliverable and its Studio handoff.
Worktree: `D:/projects/Blockscape-creator`, branch `codex/building-creator`, HEAD `2c82725`.
No source or test edits were made. The temporary audit probes were removed; the worktree's
pre-existing Studio-rewrite changes (`BuildingStudio.gd`, 2010 changed lines, and its siblings) were
left untouched.

## 1. Commands and gates

| # | Command | Observed | Exit |
|---|---|---|---|
| 1 | `bash scripts/check.sh` | `check: 304 scripts, 0 parse failures` · `check.sh: OK (project parse)` | 0 |
| 2 | `bash scripts/test.sh bc35_massing` | `test_bc35_massing.gd 420 assertions, 0 failures` · `test.sh: OK` | 0 |
| 3 | `bash scripts/test.sh architecture` | `test_architecture.gd 557 assertions, 0 failures` · `test.sh: OK` | 0 |
| 4 | `bash scripts/test.sh building_math` | `test_building_math.gd 388 assertions, 1 failures` — the known sibling Studio test (§3 F13) | 1 |
| 5 | `"$(bash scripts/godot.sh)" --headless --path . --quit-after 3 res://systems/building_editor/features/massing/massing_preview.tscn` | banner only, no warning/error | 0 |

The **focused lane gate is green**: the BC3.5 test file passes all 420 assertions and the
architecture gate passes. The **full gate is not green** in this tree: the known sibling Studio test
still fails, so `scripts/test.sh` (the full suite) cannot pass. The BC3.5 report already disclosed
that failure; the verdict below is not based on it, but a deliverable that requires a green
`scripts/test.sh` under `skills/08 §1` is not done until the Studio rewrite settles.

The ad-hoc probes in §3 were run from the worktree root:

```bash
"$(bash scripts/godot.sh)" --headless --path . -s res://.bc35_review_probe.gd
```

The probe file was temporary and is not left in the tree. The snippets in §3 are the exact calls
needed to reproduce each result.

## 2. What was reviewed

- `agent-runs/building-creator/wave-3/BC3.5.report.md`, `BC3.5.done`,
  `BC3.5.preview.png`, `BC3.5.base.png`.
- `systems/building_editor/features/massing/*.gd` (9 GDScript modules, 4 092 lines) plus
  `massing_preview.tscn`, especially `massing_plan.gd`, `massing_stack.gd`,
  `massing_levels.gd`, `massing_curve.gd`, `massing_access.gd`, `massing_catalog.gd`,
  `massing_preview_scene.gd`.
- `tests/test_bc35_massing.gd` (916 lines, 18 methods, 420 assertions).
- The handoff consumers: `ExteriorDraft.gd`, `ExteriorDraftHistory.gd`,
  `ExteriorAssembly.gd`, `features/facade/facade_runs.gd`, `BuildingStudio.gd`,
  `BuildingRoot.gd`, `data/BuildingBlueprint.gd`.
- The windowed evidence `BC3.5.preview.png` and `BC3.5.base.png` (1600×900).

The deliverable is a set of pure/headless modules plus an isolated preview scene. **No source file
outside `systems/building_editor/features/massing/` references `MassingPlan`, `MassingCatalog`,
`MassingLevels`, `MassingAccess` or `MassingPreview`.** The six Structure tools are not in the
Studio; the integrated windowed check in the BC3.5 prompt ("open Studio, place an arc, a split level,
link a stack, undo once") is still **NOT RUN** (the report says so in its known gaps).

## 3. Confirmed defects

### F1 — `remove_platform()` returns a stale `plan` (high)

`massing_plan.gd:499-523` builds the correct two changes (platform removal, access removal) but
returns them through `_change_result()` (`massing_plan.gd:820-849`), which copies only `stories`
and never applies object changes.

Exact reproduction:

```gdscript
var p: Dictionary = MassingPlan.from_stories([{"story_id": &"s1", "height": 3.0}])["plan"]
p = MassingPlan.add_platform(p, &"s1", Rect2(0, 0, 4, 3), 0.4, {"platform_id": &"p"})["plan"]
p = MassingPlan.add_access(p, &"p", MassingAccess.KIND_STAIR, 0, 0.5, {"access_id": &"a"})["plan"]
var r := MassingPlan.remove_platform(p, &"p")
print(r["ok"], (r["changes"] as Array).size(),
      (r["plan"]["platforms"] as Array).size(), (r["plan"]["access"] as Array).size())
# observed: true 2 1 1
```

`MassingPlan.apply_changes(p, r["changes"])` produces `platforms=0, access=0`, so the change set is
right. The **envelope's `plan` field is wrong**: the pad and its anchor are still in it.

Observed:

```text
PROBE remove_platform ok=true changes=2 plan_platforms=1 plan_access=1
PROBE remove_platform changes_projection platforms=0 access=0
PROBE remove_platform revert_from_returned_plan_equal=true
```

The last line is the dangerous part: reverting the returned plan is a no-op that compares equal to
the input, so a test that reverts `result["plan"]` would not catch the missing removal. A dispatcher
that stores the envelope's `plan` keeps the pad and anchor; `evaluate()` still resolves them.
Fix: return `_changes_result(safe, apply_changes(safe, all_changes), ...)`, or make
`_change_result()` apply object changes. Add a direct `remove_platform` test.

### F2 — `detach()` cannot unlink a stack's anchor; a custom id leaves a stale stack name (high)

`massing_stack.gd:436-475`. The default `resolved_stack` is the story's own id. For the lowest
member of a linked stack, that id **is already its stack id**, so the change is a no-op that still
reports success.

Exact reproduction:

```gdscript
var p: Dictionary = MassingPlan.from_stories([
    {"story_id": &"s1", "height": 3.0}, {"story_id": &"s2", "height": 3.0},
    {"story_id": &"s3", "height": 3.0}, {"story_id": &"s4", "height": 3.0},
])["plan"]
p = MassingPlan.link_range(p, &"s2", 3)["plan"]
var r := MassingPlan.detach_story(p, &"s2")
print(r["ok"], MassingPlan.stories_of(r["plan"]))
# observed: true; s2, s3 and s4 are still all stack s2
```

Observed:

```text
PROBE detach_anchor ok=true blocking=false changes=1 scope=[&"s2", &"s3", &"s4"]
PROBE detach_anchor before s1[h=3.0,s=s1] s2[h=3.0,s=s2] s3[h=3.0,s=s2] s4[h=3.0,s=s2]
PROBE detach_anchor after  s1[h=3.0,s=s1] s2[h=3.0,s=s2] s3[h=3.0,s=s2] s4[h=3.0,s=s2]
PROBE detach_anchor plan_unchanged=true change=[{ "op": &"detach_story", "story_id": &"s2",
  "stack_id": &"s2", "previous_stack_id": &"s2" }]
```

This is exactly the first step of the requested "unlink followed by lower-story insertion" for the
20-story deliverable: the linked stack's anchor is `story_02`, and `detach_story(plan, story_02)`
does nothing. The existing test detaches `story_03` (a middle member), not the anchor.

A caller can pass a free id, but then the remaining group keeps the old stack id, which now names a
story outside the group:

```text
PROBE detach_custom ok=true changes=1 stacks=s1->s1 s2->stack_x s3->s2 s4->s2
PROBE detach_custom group_scope=[&"s3", &"s4"]
```

`stack_id` is documented as the id of the group's lowest story (`massing_stack.gd` header and the
report); after this detach it is `s2`, which is no longer in the group. `remove()` rebases the
remaining members, but `detach()` does not. Fix: when detaching the stack's first member, require
or mint a new free id and rebase the remaining members; refuse a change whose `stack_id` equals
`previous_stack_id`; add a test for the anchor with and without a supplied id.

### F3 — insert identity diverges from the draft; the plan is not part of the draft undo (high)

`MassingPlan.insert_story()` (`massing_plan.gd:288-301`) requires the caller to pass
`new_story_id`. `MassingStack.draft_intents()` (`massing_stack.gd:705-730`) emits:

```text
add_story {above}
set_property {property: "story_height", value: 3.4}   # no story_id
```

The draft's `add_story()` (`ExteriorDraft.gd:227`) mints its own id and sets `_active_story_id`;
the follow-up `set_property` relies on that active id. Nothing carries the plan's `new_story_id`.

Exact reproduction:

```gdscript
var draft := ExteriorDraft.new()
draft.apply_intent(&"add_story"); draft.apply_intent(&"add_story")
var ids := draft.get_story_ids()
var plan: Dictionary = MassingPlan.from_stories([
    {"story_id": ids[0], "height": 3.0},
    {"story_id": ids[1], "height": 3.0},
    {"story_id": ids[2], "height": 3.0},
])["plan"]
var new_id := Ids.next(&"story")                       # story_4
var r := MassingPlan.insert_story(plan, ids[1], new_id, 3.4, true)
var h := ExteriorDraftHistory.new(draft)
h.begin_gesture(MassingPlan.GESTURE)
for intent in r["intents"] as Array:
    h.apply_intent(StringName(str(intent["action"])), intent["payload"] as Dictionary)
h.end_gesture()
print(new_id, draft.get_story_ids())
# observed: story_4 [story_1, story_2, story_5, story_3]
h.undo()
print(r["plan"]["stories"], draft.get_story_ids())
# observed: the plan still contains story_4; the draft is back to three stories
```

Observed:

```text
PROBE insert_identity plan_new=story_4 draft_ids=[&"story_1", &"story_2", &"story_5", &"story_3"]
PROBE insert_identity applied=true gesture=true ended=true one_entry=true
PROBE insert_identity after_undo plan=... story_4 ... draft_ids=[&"story_1", &"story_2", &"story_3"] draft_equals_before=true
```

So:

- The **height propagation** case is one reversible draft edit. The existing test proves 18 height
  intents inside one gesture produce one undo entry and restore the exact draft snapshot.
- The **insert** case is not. The plan and the draft use different new-story ids on the documented
  intent path, and the draft undo does not remove the plan's inserted story.
- The **plan-only edits** (curve add/edit/remove, platform add/edit/remove, access add/edit/remove,
  link, detach) have no intents at all. They are recovered only by `apply_changes` /
  `revert_changes` on the plan value. The report's `GESTURE` label cannot make those one draft
  entry.

The handoff says "store the plan in the same gesture". The draft has no public write path for a
feature bucket: `DRAFT_FEATURE_IDS` is `["site"]` (`ExteriorDraft.gd:55`),
`get_draft_features()` returns a copy (`ExteriorDraft.gd:633-634`), and there is no
`set_draft_feature`. `_normalize_buckets()` preserves unknown buckets on restore, and
`ExteriorAssembly.authoring_from_snapshot()` copies features, so the **schema** can carry
`features.massing`; the **interactive writer** does not exist. A whole-document
`ExteriorDraft.restore()`/`ExteriorAssembly.apply_snapshot()` could carry it, but the handoff does
not describe or test that, and it would replace the whole document per edit. The Studio must own a
second undo record for the plan; the lane does not provide one.

This is the direct answer to "is combined propagation truly one reversible draft edit?":
**for `set_story_height` yes; for insert no; for plan objects and stack grouping, no/unproven.**

### F4 — facade extra-run `base_y` doubles at an upper story (high)

`MassingCurve.to_extra_run()` writes the **absolute** story base (`massing_curve.gd:368-385`), and
`FacadeRuns.collect()` adds the extra run's base to its own `options.base_y`
(`facade_runs.gd:197`). A real upper-story facade call that passes the story base gets twice that
base.

Exact reproduction:

```gdscript
var extra := MassingCurve.to_extra_run(curve, 8.0)          # absolute base 8
var local := FacadeRuns.collect(story, [extra], {})         # base 8
var upper := FacadeRuns.collect(story, [extra], {"base_y": 8.0})
print(extra["base_y"], local[0]["base_y"], upper[0]["base_y"])
# observed: 8.0 8.0 16.0
```

Observed:

```text
PROBE facade_base extra_base=8.0 no_option=8.0 with_story_base=16.0
```

The BC3.5 tests call `FacadeRuns.collect(story, [to_extra_run(..., 8.0)])` with no options
(`tests/test_bc35_massing.gd:172`), and the 0-base calls at lines 244/256 also pass no options.
They never exercise the documented `base_y` option at a nonzero story. A consumer that merges the
extra runs into a per-story facade call will place curved runs and their openings one story too
high. Fix: make `to_extra_run()` write `base_y = 0` and let `FacadeRuns.collect()` add the story
base, or make the handoff explicitly require `{"base_y": 0}` for massing extras and add the
nonzero-base test.

Note also that the raw `extra_runs` row is not a full `FacadeRuns` run: its keys are
`run_id, source_id, source_kind, a, b, start, end, bulge, arc_bulge, height, thickness, base_y,
original_edge`, with **no `length`**. `FacadeRuns.collect()` computes `length`. The report's
"already use `FacadeRuns`' shape" is therefore inexact; a consumer must pass them through
`collect`.

### F5 — upper-story sunken pad gets no retaining wall and no advisory (medium)

`massing_levels.gd:177-196` builds the retaining wall only when `story_index == 0`. The
`platform_skirt_needs_ground` advisory is only in the positive-offset branch at line 170; a
sunken upper pad has neither geometry nor warning.

Exact reproduction:

```gdscript
var p: Dictionary = MassingPlan.from_stories([
    {"story_id": &"s1", "height": 3.0}, {"story_id": &"s2", "height": 3.0},
])["plan"]
p = MassingPlan.add_platform(p, &"s2", Rect2(0, 0, 4, 3), -0.4, {"platform_id": &"low"})["plan"]
var e := MassingPlan.evaluate(p, {"ground_y": 0.0})
var platform := (e["platforms"] as Array)[0]
print(platform["parts"], e["issues"], e["massing_cents"])
# observed: [slab] [] 144000
```

Observed:

```text
PROBE upper_sunken add_ok=true issues=[] parts=["slab"] cost=144000
```

The report says "a sunken pad gets a retaining wall from its top back to the story base" (report
lines 67-69). That is true only on the ground story. A split-level upper floor is left open, and
`massing_cents` prices only the slab. The test only covers a sunken pad on `story_01`
(`test_split_levels_use_exact_point_two_metre_steps`). Fix: build the retaining face for any story
(the story base is known), or make the upper sunken case blocking/advisory; add a test.

### F6 — malformed persisted rows disappear in `evaluate()` and `from_feature()` (medium)

`evaluate()` calls `normalize(plan)` (`massing_plan.gd:111-112`), which calls `read_plan()` and keeps
only the plan, discarding the load issues. `from_dict()`/`from_feature()`
(`massing_plan.gd:688-700`) return only a plan. A consumer loading a saved plan via the documented
`from_feature()` gets no blocking state and no issue list.

Exact reproduction:

```gdscript
var bad := {"curve_id": &"c", "story_id": &"s1",
            "a": Vector2.ZERO, "b": Vector2.ZERO, "bulge": 0.2}
var plan := {"version": 1, "title": "Bad",
             "stories": [{"story_id": &"s1", "height": 3.0}],
             "curves": [bad], "platforms": [], "access": []}
var loaded := MassingPlan.from_stories(plan["stories"], {"curves": [bad]})
var evaluated := MassingPlan.evaluate(plan)
print(loaded["blocking"], loaded["issues"], evaluated["issues"], (evaluated["curves"] as Array).size())
# observed: true [curve_chord_too_short] [] 0
```

Observed:

```text
PROBE bad_row load_blocking=true load_issues=["curve_chord_too_short"] eval_issues=[] eval_curves=0
```

The report says `normalize()` "skips a malformed row with an issue". That is true of
`read_plan()`/`from_stories()`; it is not true of the `evaluate()`/`from_feature()` path a Studio
or a loader uses. A corrupt saved curve silently vanishes. Fix: have `evaluate()` merge
`read_plan()` issues, and expose `read_plan()`'s `{plan, issues, blocking}` (or a matching envelope)
in the persistence handoff.

### F7 — non-finite bulge silently becomes a straight wall (medium-low)

`MassingCurve._number()` maps a non-finite float to its fallback; `_clamp_bulge()` maps a
non-finite value to `0.0`. No issue is emitted.

Observed:

```text
PROBE bulge_in=nan ok=true out=0.000 issues=[]
PROBE bulge_in=inf ok=true out=0.000 issues=[]
PROBE bulge_in=-inf ok=true out=0.000 issues=[]
PROBE bulge_in=0.0 ok=true out=0.000 issues=[]
PROBE bulge_in=0.49 ok=true out=0.490 issues=[]
PROBE bulge_in=-0.49 ok=true out=-0.490 issues=[]
PROBE bulge_in=0.5 ok=true out=0.490 issues=["curve_bulge_clamped"]
```

The test covers a non-finite **point**, a zero-length chord, a huge bulge and a long chord, but not a
non-finite **bulge**. The report says "a non-finite point or a degenerate arc is refused with a
blocking issue"; a NaN/Inf bulge is silently accepted as a straight wall, and the original-edge
witness records `0.0`. Add a blocking `curve_not_finite` for a non-finite bulge (or an advisory if
the intent is to repair). This is the only "degenerate bulge" gap found; the ±0.49 clamp, the 0.25 m
minimum chord, the 500 m advisory and negative bulges all behave as documented.

### F8 — the documented dirty-span schema is not the actual schema (medium)

Actual `dirty` keys and span keys (probe):

```text
PROBE schema_dirty=["spans", "count", "story_ids", "codes"]
PROBE span=["from_index", "to_index", "first_story_id", "last_story_id", "codes"]
```

The report (`BC3.5.report.md:102-104`) says a span is
`{from_index, to_index, from_id, to_id, code}`. A consumer implementing that reads three nulls; the
BC3.5 test only checks `from_index`/`to_index` and the flat `codes`, so it does not pin the claimed
schema. Fix the report/handoff, or rename the implementation (with the test updated).

### F9 — change rows are not "plain primitives" (medium-low)

The report (`BC3.5.report.md:107-108`) says `changes` are plain primitives. Observed change rows
contain typed Godot values:

```text
PROBE change_platform_add={ "op": "add_story_object", "bucket": "platforms", "id": "p1",
  "row": { ..., "rect": [P: (0.0, 0.0), S: (4.0, 3.0)], ... }, "index": 0 }
PROBE change_curve_add={ ..., "row": { ..., "a": (0.0, 0.0), "b": (5.0, 0.0), ... }, ... }
```

`Rect2`, `Vector2` and `StringName` are fine for in-memory `apply_changes()`/`revert_changes()`, and
`to_dict()` is primitive. The change sets are not JSON-safe, so a Studio undo record that persists
or replays them needs an encoder. The test's primitive walk only covers `to_dict()`
(`test_plan_round_trips_as_primitives`), not the change sets.

### F10 — skirt/retaining face is priced at the slab rate, not the wall rate (medium)

Report line 70-71: "Platform-area cost is `BuildingCosts.SLAB_PER_M2` × area, the skirt/retaining
face is priced by the shared wall rate". Code line 200:

```gdscript
var face_cents := BuildingCosts.round_to_100(roundi(facing_area * float(BuildingCosts.SLAB_PER_M2)))
```

For the pinned 4 × 3 m pad at 0.4 m: 12 m² × 12 000 = 144 000, 5.6 m² × 12 000 = 67 200, total
211 200 (the test pins this). At `WALL_PER_M2 = 18 500`, the face is 103 600 and the total is
247 600. The handoff adds `massing_cents` to the building quote, so this understates the quote by
36 400 cents for that pad. Decide which rate is intended and align code, report and test; the
current code and report disagree.

### F11 — `snapshot_fragment()` catalog is the full set, not the delta (low)

`massing_plan.gd:212` returns `MassingCatalog.catalog_rows()` (all six massing rows). Handoff item 1
says merge `MassingCatalog.added_rows()` into the existing Structure tab. A consumer that merges the
fragment's `catalog` into the Studio tab can drop the BC2.1 rows. The fragment is a standalone
snapshot value, not a delta; state that in the handoff or return `added_rows()`.

### F12 — the Studio handoff is not consumed (completion, high)

- `BuildingStudio.gd` has **zero** `massing`/`Massing` references. The six Structure rows are not
  merged, the dispatcher does not call `MassingPlan`, and the tool handles are not wired.
- `ExteriorAssembly.gd` does not merge `evaluate()["extra_runs"]`, does not add `massing_cents` to
  the quote, and does not merge the massing issues into the assembly warnings.
- `ExteriorDraft`/`ExteriorDraftHistory` have no story-stack or plan history; the handoff's
  "store the plan in the same gesture" has no implementation.
- The integrated windowed check required by the BC3.5 prompt is **NOT RUN**. The report admits this
  in its known gaps. The isolated preview is not in `Main.LANE_ROOTS` and the headless suite never
  loads it.

The lane's own files are inside the write grant and the focused gate is green, but the deliverable
as a user-facing massing feature is not complete. The report's "PASS for the lane" is defensible as
a lane-scoped statement; it is not a wave gate PASS.

### F13 — gate/evidence drift (low)

The current tree reports `check: 304 scripts` and `test_architecture: 557 assertions`; the BC3.5
report records 304 and 559. The tree contains the in-flight Studio rewrite
(`BuildingStudio.gd`, 2010 changed lines; `data/BuildingBlueprint.gd`, 54; `BlueprintLibrary.gd`;
`BuildingRoot.gd`). The BC3.5 focused test is unchanged at 420. Re-run the architecture/full gates
after the Studio settles; the current full gate fails the sibling Studio test:

```text
FAIL  test_building_math.gd: test_studio_scene_opens_prices_and_closes ::
      one shell mesh is shown: got 2, want 1
```

I did not re-run the whole 32 518-assertion suite; I re-ran the known failing file (388 assertions,
1 failure).

## 4. Exact exposed data schemas

The following is what the code actually exposes, from the probe and the source. This is the schema a
Studio/integrator will see; the mismatches with the report are called out above.

### Plan value (`MassingPlan.normalize` / `to_dict`)

```text
{version:int, title:String,
 stories:[{story_id:StringName, height:float, stack_id:StringName}],
 curves:[{curve_id, story_id, source_id, source_kind,
          a:Vector2, b:Vector2, bulge:float, height:float, thickness:float, segments:int,
          original_edge:{source_id:String, a:[x,y], b:[x,y], bulge:float, chord:float, length:float}}],
 platforms:[{platform_id, story_id, rect:Rect2, level_steps:int, skirt:bool, skirt_thickness:float}],
 access:[{access_id, platform_id, story_id, kind, side:int, t:float, width:float,
          max_riser:float, tread:float}]}
```

`to_dict()` converts to primitives: arrays for `a`/`b`/`rect`, Strings for ids, floats for numbers.
`from_dict()`/`from_feature()` return only the plan; use `read_plan()` to see load issues.

### Edit envelope (every stack/object edit)

```text
{ok:bool, blocking:bool, plan:Dictionary, changes:Array[Dictionary], intents:Array[Dictionary],
 issues:Array[Dictionary], scope:Array[StringName], dirty:Dictionary,
 atomic:bool, gesture:StringName}
```

Observed keys:

```text
PROBE schema_envelope=["ok", "blocking", "plan", "changes", "intents", "issues", "scope", "dirty", "atomic", "gesture"]
```

Change rows:

```text
set_story_height   {op, story_id, value, previous}
link_story         {op, story_id, stack_id, previous_stack_id}
detach_story       {op, story_id, stack_id, previous_stack_id}
insert_story       {op, story_id, above_story_id, height, stack_id}
remove_story       {op, story_id, index, row, previous_stack_id}
add_story_object   {op, bucket, id, row, index}
set_story_object   {op, bucket, id, row, previous}
remove_story_object{op, bucket, id, row, index}
```

Object rows can contain `Rect2`/`Vector2` and StringName ids (F9). The stack ops are plain
`StringName`/float/int/String values.

Draft intents:

```text
height: {action:"set_property", payload:{property:"story_height", story_id, value}}
insert: {action:"add_story", payload:{above}}
        {action:"set_property", payload:{property:"story_height", value}}   # no story_id
```

The insert intent cannot carry the plan's new id (F3).

Dirty:

```text
{spans:[{from_index:int, to_index:int, first_story_id:StringName,
         last_story_id:StringName, codes:Array[StringName]}],
 count:int, story_ids:Array[StringName], codes:Array[StringName]}
```

The report's `{from_id, to_id, code}` is wrong (F8).

### Evaluate result

```text
PROBE schema_evaluate=["version", "ok", "blocking", "plan", "stories", "stacks", "levels",
  "curves", "extra_runs", "platforms", "access", "walk_surfaces", "issues", "dirty",
  "cost_items", "massing_cents", "quantities"]
```

`stories` are the plan rows; `stacks` rows are
`{stack_id, story_ids, count, base_index, top_index, base_y, top_y, height, uniform_height}`;
`levels` rows are `{story_id, index, height, base_y, top_y, stack_id}`;
`issues` rows are `{code, severity: "blocking"|"advisory", reason, target_id}`;
`curves` are the normalized plan rows; `platforms` are solved rows with `parts`; `access` are
resolved rows with `anchor`, `anchor_y`, `direction`, `walk_surface` and `quantities`;
`extra_runs` raw keys are `run_id, source_id, source_kind, a, b, start, end, bulge, arc_bulge,
height, thickness, base_y, original_edge` (no `length`; F4);
`quantities` includes `story_count, stack_count, curve_count, curve_wall_area_m2, platform_count,
platform_area_m2, skirt_area_m2, access_count, total_height_m`.

### Snapshot fragment

```text
PROBE schema_fragment=["catalog", "stories", "stacks", "levels", "issues", "massing_cents",
  "cost_items", "quantities", "dirty"]
PROBE schema_story_row=["story_id", "index", "label", "height", "height_m", "elevation",
  "base_y", "top_y", "stack_id", "stack_size", "linked"]
PROBE schema_stack_row=["stack_id", "story_ids", "count", "base_index", "top_index",
  "base_y", "top_y", "height", "uniform_height"]
```

`catalog` is `{structure: [six massing rows]}` (F11). The fragment does not write
`estimated_cents`; `massing_cents` is the additive quote value the assembly is supposed to merge
but does not (F12).

## 5. What passes

The following were checked and are correct as far as the tests and probes go:

- **20 stories and an 8 m lobby.** `MAX_STORIES=20`, `MAX_STORY_HEIGHT=8.0`. A 20-row plan
  (8 m lobby + 19 × 3 m linked) evaluates to 2 stacks, `total_height_m=65.0`, top base 62.0, top
  65.0, 0 issues. The 21st insert is refused with `story_too_many`; the existing test pins it.
- **Height propagation.** 18 linked stories, 18 changes, 18 intents, one
  `begin_gesture`/`end_gesture`, one undo entry, exact base snapshot after undo and 4.0 m after redo
  (`test_history_restores_one_atomic_linked_edit_exactly`). This is the one part of "one reversible
  draft edit" that is proven.
- **Negative and positive bulges.** A ±0.25 bulge on a 10 m chord gives an apex at ±2.5 m and an
  analytic length of 11.59119 m; the handle clamps at ±0.49 with an advisory; a 0.25 m chord is the
  minimum; a 500 m chord is an advisory; a zero chord and a NaN point are blocking. The negative
  bulge keeps the original-edge witness. The 5 cm sagitta snap and 0.25 m anchor snap work.
- **Curve identity and wall geometry.** `source_id`, `source_kind` and `original_edge` survive a
  handle drag, a detach + lower-story insertion, `to_dict()`/`from_dict()`, and JSON. Probe:
  source `comp_wall` before/after, base 11.0 → 14.4 m, arc length equal, original edge hash equal,
  reload equal. `FacadeRuns.collect()` + `FacadeRuns.anchor()`/`resolve_anchor()` in
  `test_curve_keeps_source_id_and_original_edge_for_remap` resolve an opening after the curve is
  reshaped. The identity record itself is stable; the handoff's base_y semantics (F4) and the
  absence of a production consumer (F12) are the problems.
- **Platform steps and ground skirts.** 0.2 m steps are exact; a 4 × 3 pad at 0.4 m gives a 5.6 m²
  skirt and 211 200 cents; a sunken pad on the ground story gives a 5.6 m² retaining wall; two pads
  on one story overlap as a blocking issue; a pad below grade is advisory. The upper-story raised
  pad gets the `platform_skirt_needs_ground` advisory. The upper-story sunken case is F5.
- **Access anchor elevations.** A pad at 0.4 m on story 2 (`base_y=8.0`) resolves with
  `anchor_y=8.4`, `platform_top=8.4`, `rise=8.4`, 47 steps, blocking `access_too_many_steps`; this
  is correct elevation and a correct one-flight refusal. A ground pad at 1.2 m gives 7 steps and
  1.96 m run; a 0.4 m ramp gives 4.8 m at 1:12; a 0.8 m width is blocking; an orphan anchor is
  blocking. These pass.
- **Focused gates.** 420 BC3.5 assertions and 557 architecture assertions pass.
- **Preview scene load.** The headless load of `massing_preview.tscn` exits 0 with no
  "fixture is blocking" warning; the windowed PNGs show a 20-story tower with the 8 m glazed lobby
  and two curved bays. The split-level pads/skirts are not legible in the images, so the visual
  evidence does not prove the pad or skirt claims; the unit tests do for the ground and raised
  cases.

## 6. Windowed evidence

I viewed both committed images at their native 1600×900:

- `BC3.5.preview.png`: caption "BC3.5 massing — 20 stories · 8 m lobby · linked stack · 1 detached",
  "2 curves · 2 split levels · 2 access anchors". A centered tower with two setbacks, a glazed
  lobby with two curved bays (one south, one east), and two white grade-level access strips. The
  detached top story reads as a continuous top block at this distance.
- `BC3.5.base.png`: close-up of the lobby; the curved glazed bays read clearly; the two white strips
  are the stair/ramp landings; trim bands at the story lines. The split-level pads and their
  skirts/retaining walls are not legible from this camera.

I did **not** re-run the windowed `--write-movie` capture; I inspected the committed PNGs and ran
the scene headless (banner only, exit 0). The images are static evidence, not a live re-run. The
report's "3 frames at 60 FPS" claim was not re-measured.

## 7. Coverage gaps in `test_bc35_massing.gd`

The 18 methods and 420 assertions cover the happy paths and several edge cases, but they miss every
defect above:

- no `remove_platform()` test (F1);
- detach test uses `story_03`, never the stack anchor (F2);
- no insert-through-history/identity test (F3);
- `FacadeRuns.collect` is called only with `{}` (base 0), never with a story base (F4);
- sunken pad is tested only on the ground story (F5);
- no malformed-row-through-`evaluate`/`from_feature` test (F6);
- no non-finite bulge test (F7);
- dirty-span test checks `from_index`/`to_index` and the flat `codes`, not the documented
  `from_id`/`to_id`/`code` (F8);
- no primitive check on `changes`, only on `to_dict()` (F9);
- no cost-rate assertion beyond the pinned slab-rate total (F10);
- no Studio integration or integrated windowed test (F12).

The tests are real and useful; the report's PASS overstates what they prove because the schema and
integration claims are not asserted.

## 8. Reproduction appendix

The full audit probe is reproduced below in compact form. Save it as `.bc35_review_probe.gd` at the
worktree root and run:

```bash
"$(bash scripts/godot.sh)" --headless --path . -s res://.bc35_review_probe.gd
```

```gdscript
extends SceneTree

func _initialize() -> void:
    # F1 remove_platform
    var p: Dictionary = MassingPlan.from_stories([{"story_id": &"s1", "height": 3.0}])["plan"]
    p = MassingPlan.add_platform(p, &"s1", Rect2(0, 0, 4, 3), 0.4, {"platform_id": &"p"})["plan"]
    p = MassingPlan.add_access(p, &"p", MassingAccess.KIND_STAIR, 0, 0.5, {"access_id": &"a"})["plan"]
    var r := MassingPlan.remove_platform(p, &"p")
    print("F1 ", r["ok"], (r["changes"] as Array).size(),
        (r["plan"]["platforms"] as Array).size(), (r["plan"]["access"] as Array).size())

    # F2 detach anchor
    var s: Dictionary = MassingPlan.from_stories([
        {"story_id": &"s1", "height": 3.0}, {"story_id": &"s2", "height": 3.0},
        {"story_id": &"s3", "height": 3.0}, {"story_id": &"s4", "height": 3.0},
    ])["plan"]
    s = MassingPlan.link_range(s, &"s2", 3)["plan"]
    var d := MassingPlan.detach_story(s, &"s2")
    print("F2 ", d["ok"], MassingPlan.same(s, d["plan"]), d["changes"])
    var c := MassingPlan.detach_story(s, &"s2", &"stack_x")
    print("F2b ", MassingPlan.stories_of(c["plan"]))

    # F3 insert identity + undo
    var draft := ExteriorDraft.new()
    draft.apply_intent(&"add_story"); draft.apply_intent(&"add_story")
    var ids := draft.get_story_ids()
    var plan: Dictionary = MassingPlan.from_stories([
        {"story_id": ids[0], "height": 3.0}, {"story_id": ids[1], "height": 3.0},
        {"story_id": ids[2], "height": 3.0},
    ])["plan"]
    var new_id := Ids.next(&"story")
    var ins := MassingPlan.insert_story(plan, ids[1], new_id, 3.4, true)
    var h := ExteriorDraftHistory.new(draft)
    h.begin_gesture(MassingPlan.GESTURE)
    for intent in ins["intents"] as Array:
        h.apply_intent(StringName(str(intent["action"])), intent["payload"] as Dictionary)
    h.end_gesture()
    print("F3 ", new_id, draft.get_story_ids())
    h.undo()
    print("F3b ", MassingPlan.stories_of(ins["plan"]), draft.get_story_ids())

    # F4 facade base
    var curve := MassingCurve.make(&"s2", Vector2.ZERO, Vector2(5, 0), 0.2, {"curve_id": &"c"})
    var extra := MassingCurve.to_extra_run(curve, 8.0)
    var story := {"story_id": &"s2", "height": 3.0, "blocks": [], "components": [], "features": {}}
    print("F4 ", extra["base_y"],
        (FacadeRuns.collect(story, [extra], {})[0] as Dictionary)["base_y"],
        (FacadeRuns.collect(story, [extra], {"base_y": 8.0})[0] as Dictionary)["base_y"])

    # F5 upper sunken pad
    var u: Dictionary = MassingPlan.from_stories([
        {"story_id": &"s1", "height": 3.0}, {"story_id": &"s2", "height": 3.0},
    ])["plan"]
    u = MassingPlan.add_platform(u, &"s2", Rect2(0, 0, 4, 3), -0.4, {"platform_id": &"low"})["plan"]
    var e := MassingPlan.evaluate(u, {"ground_y": 0.0})
    print("F5 ", (e["platforms"][0] as Dictionary)["parts"], e["issues"])

    # F6 bad persisted row
    var bad := {"curve_id": &"c", "story_id": &"s1", "a": Vector2.ZERO, "b": Vector2.ZERO, "bulge": 0.2}
    var raw := {"version": 1, "title": "Bad", "stories": [{"story_id": &"s1", "height": 3.0}],
        "curves": [bad], "platforms": [], "access": []}
    var loaded := MassingPlan.from_stories(raw["stories"], {"curves": [bad]})
    var evaluated := MassingPlan.evaluate(raw)
    print("F6 ", loaded["blocking"], loaded["issues"], evaluated["issues"],
        (evaluated["curves"] as Array).size())

    # F7 degenerate bulge
    for value in [NAN, INF, 0.0, 0.49, 0.5]:
        var res := MassingCurve.evaluate({"curve_id": &"c", "story_id": &"s1",
            "a": Vector2.ZERO, "b": Vector2(5, 0), "bulge": value})
        print("F7 ", value, res["ok"], (res["curve"] as Dictionary).get("bulge"), res["issues"])

    # F8 dirty span keys
    var twenty: Array = [{"story_id": &"lobby", "height": 8.0}]
    for i in 19:
        twenty.append({"story_id": StringName("s%02d" % (i + 1)), "height": 3.0, "stack_id": &"s01"})
    var tp: Dictionary = MassingPlan.from_stories(twenty)["plan"]
    var ed := MassingPlan.set_story_height(tp, &"s01", 3.5, true)
    print("F8 ", (ed["dirty"] as Dictionary).keys(), (ed["dirty"]["spans"][0] as Dictionary).keys())
    print("F20 ", MassingPlan.evaluate(tp)["quantities"]["total_height_m"])

    quit(0)
```

Observed output for the probes is quoted in §3 and §4.

## 9. Verdict

**FAIL.** The focused BC3.5 test is green, but the deliverable is not clean:

1. `remove_platform()` returns the wrong plan (F1).
2. `detach()` cannot unlink the stack anchor, the exact first step of the requested scenario (F2).
3. Insert identity and plan history are not one reversible draft edit (F3).
4. The facade handoff doubles the extra-run base at an upper story (F4).
5. The upper-story sunken pad loses its retaining wall and warning (F5).
6. Malformed saved rows and non-finite bulges are silently accepted on the consumer path (F6/F7).
7. The report's dirty-span and primitive-change schemas are wrong (F8/F9).
8. The Studio handoff is not consumed and the integrated windowed gate is not run (F12).

Fix F1-F5 first; they are small, local and testable. Then add the missing tests, align the report's
schema claims, and re-run the integrated Studio check after the Studio rewrite settles.
