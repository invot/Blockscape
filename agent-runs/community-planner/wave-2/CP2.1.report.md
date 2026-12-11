# CP2.1 — Planner root, tool, session, history and registry: report

- **Outcome:** PASS (headless gates green). Integrated windowed P/Esc check NOT RUN — see
  "Windowed" and follow-up P1; it needs lane H to mount the HUD host first.
- **Lane / tree:** P, `main`, shared checkout. No branch, commit, tag, stash or checkout run.
  All writes are inside the CP2.1 grant (plus generated `.uid` sidecars for the new files).
- **Read for history:** CP1.1, CP1.2 and CP1.5 follow-up reports; stored arc fix, HUD host
  (`ensure_for_session`, `set_bottom_inset`) and CP1.1's signature audit were applied as recorded.

## Files

Created (grant):

| File | What it is |
|---|---|
| `systems/community/CommunityRoot.gd` | Node3D spine: owns registry/session/tool, registers `&"communities"`, `&"community_planner"` and the save provider, arms on action + `P`, pointer fallback, HUD bind/unbind, draft on mode exit |
| `systems/community/CommunityRoot.tscn` | The reserved `Main.LANE_ROOTS[11]` scene (Node3D + script) |
| `systems/community/CommunityPlannerSession.gd` | Draft plan, step/selection/hover, §11 snapshot + intents, module routing, `apply_edit`/`preview_edit`, preview context keys, drafts/load |
| `systems/community/CommunityPlannerTool.gd` | `ToolBase`, `tool_id = &"community_planner"`; forwards pointer/options/quote, `cancel()` = Esc cascade |
| `systems/community/PlanHistory.gd` | Snapshot undo/redo, cap 200 |
| `systems/community/CommunityRegistry.gd` | Committed plans + drafts; `community_at`; save provider `&"communities"` v1 |
| `systems/community/WorldSnapshot.gd` | Plain-data `build(rect)` for snapping/gates; per-service degradation |
| `systems/community/editing/PlanEditModule.gd` | §11 module interface, all no-ops |
| `tests/test_cp21_session.gd` | 132 assertions (see evidence) |

Edited — only the CP0.1 assertions invalidated by the live root (`tests/test_cp01_baseline.gd`):

- `test_install_lane_root_skips_a_missing_scene_quietly`: the reserved scene now exists and
  Main mounts it at boot; the "skipped until CP2.1 writes the scene" branch is replaced by
  "exists" + "`%World/CommunityRoot` is a CommunityRoot".
- `test_planner_service_keys_are_unregistered_at_boot` → renamed
  `test_planner_service_keys_resolve_after_boot`: asserts `&"communities"` and
  `&"community_planner"` resolve after boot, `SaveService.has_provider(&"communities")`, and all
  three are gone after the root is freed. It never asserts on `&"community_planner_hud"` (CP1.5)
  or `&"road_batch"` (CP2.3); both run in parallel and absence is normal. Nothing else in the
  file was deleted; the `P`/contract assertions are unchanged.

## Design decisions worth knowing

- **HUD:** CP2.1 binds an *already registered* `&"community_planner_hud"` host and tolerates
  `null`; it never creates one. A systems file may not import `ui/` (contract §1, architecture
  test rule 2), and loading the host by `res://ui/...` path would also trip that rule. **HUDRoot
  must mount the host in its own lane** — see follow-up P1. The bind also calls
  `host.get_hud().set_bottom_inset(40.0)` (`BottomBar.HEIGHT` = 34 + 2·3, stated as a constant
  because `ui/` is not importable).
- **Preview:** `PreviewPipeline.gd` is loaded by path lazily on first open (so a test session does
  not boot CP2.2's worker driver just to replace it). Absence = inert preview. The session follows
  the pipeline's returned revision, so `result_ready` is never discarded as stale; on teardown it
  calls `shutdown()` before dropping the reference.
- **Draft retention:** deactivation, mode exit and `request_close` all call `keep_draft()`: a
  modified plan is duplicated with `is_draft = true` into the registry (one draft per id, replaced
  on re-keep) and the session stops reporting dirty. `discard` is the only path that drops it.
- **History:** `apply_edit` is the only writer. It validates with `PlanRecords.validate()` first,
  applies, then pushes the pre-gesture snapshot only if the snapshot actually changed — one entry
  per completed gesture. `preview_edit` mutates nothing and pushes nothing; its record rides in
  the submitted snapshot under `preview_edit`. Undo/redo return `false` while a gesture is open.
- **Steps:** Area is always enabled; access/streets/lots/gaps_alleys/zones are disabled until
  `plan.is_closed()`. `review` is a valid `select_step` target but is not one of the six rail
  rows (`PlannerStepRail.DEFAULT_STEPS` order and ids are matched exactly, incl. `gaps_alleys`).
- **CP1.1 recommendations followed:** `PlanRecords.validate()` is the first statement of
  `apply_edit`; saves go through `to_save_dict()`/`from_save_dict()`; `param_specs` is the
  ToolOption-shaped dict array (`toggle|slider|select|stepper|button`) built from
  `PlanParams.param_keys()` × `param_ranges()`, with the three setback scalars added. No manual
  item is created in Wave 2, so `CommunityKeys.next_manual_key()` is not called yet.

## Commands and real results

| Command | Exit | Output |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 431 scripts, 0 parse failures` |
| `bash scripts/test.sh cp21_session` | **0** | `test_cp21_session.gd 132 assertions, 0 failures` |
| `bash scripts/test.sh cp01_baseline` | **0** | `test_cp01_baseline.gd 41 assertions, 0 failures` |
| `bash scripts/test.sh` | **0** | `tests: 43446 assertions, 0 failures` |
| `bash scripts/test.sh architecture` | **0** | `test_architecture.gd 759 assertions, 0 failures` |
| `"$(bash scripts/godot.sh)" --headless --path . --quit-after 30` | **0** | boots with CommunityRoot installed; no `SCRIPT ERROR`, no leaked objects |
| `"$(bash scripts/godot.sh)" --path . -s res://ui/community/dev/planner_hud_probe.gd` | **0** | `PROBE district=true hud=true bound=true` · `panels=5` (both sizes) · `PROBE OK: 2 captures` |

**Retry record (parallel wave).** Two earlier full-suite runs were red on other lanes' in-flight
files, not this lane:

1. `check.sh` exit 1 — `systems/community/pipeline/PlanEvaluator.gd` parse failure (CP2.2), plus
   full-suite red: 3 failures from lane R's new `alley` profile
   (`test_hud_binding` 12→13 thumbnails, `test_p61_geometry` 6→7 profiles) and 6 in
   `test_cp22_preview.gd` (CP2.2). `test_cp21_session` and `test_cp01_baseline` were already green.
2. Retried after those lanes advanced: `check.sh` 431/0, full suite 43,446/0, architecture 759/0 —
   the final row above. No CP2.1 file ever failed a gate.

Observed only at that earlier stage: freeing CP2.2's `PreviewPipeline` logs
`SCRIPT ERROR: Attempt to call function 'shutdown' in base 'null instance'` from its
`_notification(NOTIFICATION_PREDELETE)` (`PreviewPipeline.gd:143`). CP2.1 works around it (lazy
creation, `shutdown()` on teardown, tests inject a fake) so its own logs are clean; the production
root's pipeline free still hits CP2.2's predelete path — follow-up P3.

## What the tests actually cover (`tests/test_cp21_session.gd`)

- Live root after boot: `&"communities"` / `&"community_planner"` resolve, registry is the service,
  SaveService has `&"communities"`, `CommunityRoot.tscn` is the last `LANE_ROOTS` entry and lands as
  the last child of `%World`; `main.free()` unregisters the two keys and the provider.
- Step gating before/after closing; module activation/deactivation on step change.
- `apply_edit` = one history entry; undo restores the exact snapshot; redo restores the exact
  post-edit snapshot; a second valid record and an invalid record behave.
- `preview_edit` = no plan mutation, no history, one submit; snapshot carries
  `profile_table` + `terrain_grid` + `world` + `preview_edit`; Ctrl+Z (`undo`) refused mid-gesture.
- Esc cascade order: `gesture` → `step` → `discard_offered`; root-level Esc dispatch reaches the
  session through `ToolService.cancel()` and keeps the tool armed.
- Unknown action, missing payload fields, unknown param, unknown pattern, non-string name,
  `context_action` without key → all `false`; `commit` returns `false` with reason
  `"Commit arrives in CP4.1"`.
- Registry: add/keep draft, save v1 → load, ids/names/overrides survive, `community_at` inside and
  outside; malformed rows and a non-array drafts key are tolerated.
- Modified draft retention: arm → `apply_edit` → switch to Build mode → session inactive,
  one registry draft holding the edit, stable `draft_*` id.
- Tool arms from `EventBus.action_requested tool:community_planner` and from `P` in Community mode
  only; in Build mode the action is refused and `P` is **not consumed** (RoadTool keeps its
  profile cycle).
- HUD bind: missing host is a no-op; a fake host registered under `&"community_planner_hud"` is
  bound and gets inset 40.0; `request_close` unbinds it.
- Inactive session consumes no pointer events; active routes to the module for the current step.
- `WorldSnapshot.build()` publishes every documented key with plain types; `plan_polygon()` is CCW
  via `Geom2D.signed_area`.
- `PreviewPipeline.gd` path is loadable and exposes `submit`/`evaluate_now`/`get_latest` when CP2.2
  is present (no instantiation, so no worker driver in tests).

## Interface handoffs (exact names created for later prompts)

`CommunityPlannerSession` (ServiceLocator `&"community_planner"`, `signal planner_state_changed`):

```gdscript
func setup(owner_registry: CommunityRegistry = null, initial_plan: CommunityPlan = null) -> void
func register_module(module: PlanEditModule) -> bool
func clear_modules() -> void
func get_modules() -> Array[PlanEditModule]
func set_pipeline(pipeline: Object) -> void
func get_pipeline() -> Object
func evaluate_preview_now() -> Dictionary
func build_preview_snapshot(extra: Dictionary = {}) -> Dictionary
func apply_edit(record: Dictionary, label: String) -> bool
func preview_edit(record: Dictionary) -> void
func cancel_gesture() -> bool
func cancel() -> StringName            # gesture | step | discard_offered | ""
func undo() -> bool ; func redo() -> bool
func can_undo() -> bool ; func can_redo() -> bool ; undo_depth()/redo_depth() -> int
func is_gesture_open() -> bool
func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool
func get_hover() -> Dictionary
func get_option_specs() -> Array[ToolOption]
func set_option(id: StringName, value: Variant) -> void
func get_planner_snapshot() -> Dictionary
func get_plan_snapshot() -> Dictionary
func get_preview_result() -> Dictionary
func request_planner_action(action: StringName, payload: Dictionary) -> bool
func get_quote() -> Dictionary            # {items, total_cents:int, revision}
func get_cost_preview() -> Dictionary     # {items, total_cents:int, valid, reason}
func keep_draft() -> bool ; func request_close() -> bool
func load_plan(source: Dictionary) -> bool  # snapshot or save dict (has "version")
func get_last_refusal() -> String ; func get_last_edit_label() -> String
const EDIT_MODULE_PATHS : Array[String]   # the six Wave 3 module paths
const STEPS ; STEP_AREA ; STEP_REVIEW ; STEP_AFTER_AREA
```

`CommunityRoot` (`&"communities"` registry + `&"community_planner"` session + save provider):

```gdscript
func arm() -> bool
func handle_input(event: InputEvent) -> bool   # public fallback path for tests
var registry: CommunityRegistry ; var session: CommunityPlannerSession ; var tool: CommunityPlannerTool
var ground_picker: Callable
const TOOL_ACTION := &"tool:community_planner" ; const TOOL_KEY := KEY_P
const BOTTOM_BAR_INSET_PX := 40.0
```

`CommunityRegistry`: `get_communities()`, `get_community(id)`, `community_at(xz) -> CommunityPlan`,
`get_drafts()`, `get_draft(id)`, `has_community`, `count`, `add(plan)`, `replace(plan)`,
`remove(id)`, `add_draft(plan)`, `remove_draft(id)`, `clear`, `get_save_version()`, `save_state()`,
`load_state(Dictionary) -> Error` (version 1).

`WorldSnapshot`: `static build(rect: Rect2) -> Dictionary`, `static plan_polygon(plan)`,
`static edge_rows(plan)`.

Snapshot keys published (DESIGN §11): `active`, `step`, `steps`, `tool_mode`, `selection`, `params`,
`param_specs`, `patterns`, `counts`, `quote`, `issues`, `hint`, `can_undo`, `can_redo`,
`can_commit`, `dirty`, `is_revision`, `seed`, `name`, `presets`, `commit_confirm`. Intents accepted:
`select_step`, `set_param`, `select_pattern`, `vary_seed`, `undo`, `redo`, `discard`,
`request_close`, `keep_draft`, `context_action` (well-formed, refused until Wave 3), `fix_issue`
(refused until CP4), `reset_all`, `focus_item`, `set_name`, `apply_preset` (no presets yet),
`commit`/`confirm_commit` (refused, CP4.1), `load_plan`.

## Windowed

- **Run:** lane H's probe over the real `Main.tscn` with CommunityRoot installed — exit 0,
  `district=true hud=true bound=true`, five panels at 1280×720 and 2560×1440, pointer surface
  unchanged (`Commit:Button` takes the pointer; free canvas stays on the world viewport). This
  proves the new root coexists with lane H's HUD; it uses a **fake** session, so it does not
  exercise the real planner.
- **NOT RUN: P in Community mode with the real HUD, Esc leaves, Build mode unaffected.** Reason:
  (a) there is no input-injection harness inside this grant, and (b) the real `&"community_planner_hud"`
  host is not mounted by anything at runtime yet (follow-up P1), so pressing `P` today arms the
  session but shows no HUD. Headless equivalents are covered (root P gate, Build-mode pass-through,
  root Esc dispatch, draft retention).
- **Exact check for the integrator:** after HUDRoot mounts the host, launch the district, press `P`
  in Community mode → planner shell appears docked above the district bar (inset 40), step rail on
  Area, quote/counts at zero; press `Esc` → gesture/step cascade, close → shell hides, any edit is
  kept as a draft; switch to Build/Landscape → `P` still cycles RoadTool's profile and does not
  consume the key.
- **Evidence side effect:** running the probe regenerated the tracked
  `agent-runs/community-planner/wave-1/evidence/cp15_hud_over_district_2560x1440.png` (now `M`).
  The 1280×720 capture is unchanged. No git operation was used to revert it; the integrator may
  `git checkout --` it or keep the regenerated frame (same probe, same scene, plus the invisible
  CommunityRoot).

## Contract requests

**None.** Every signature used or created is inside contract §14 / DESIGN §11; `PlanRecords`,
`CommunityPlan`, `SaveService.register_provider(id, node)`, `ServiceLocator.register/unregister`
and the HUD host seam are called as frozen.

## Known gaps / prioritized follow-ups

1. **P1 (blocker for the windowed gate, lane H):** `HUDRoot` must mount
   `CommunityPlannerHudHost.ensure(...)` at startup (next to `_build_building_creator_host()`),
   exposing `get_community_planner_host()`. CP2.1 cannot: `systems/**` may not reference `res://ui/`.
   Until then `&"community_planner_hud"` is absent and the planner has no visible shell.
2. **P2 (lane H):** while the planner is bound, close/hide the district drawer — CP1.5 observed it
   ghosting through the pearl glass and its tab strip sitting under the rail. The planner does not
   own that chrome.
3. **P3 (lane P, CP2.2):** `PreviewPipeline._notification(NOTIFICATION_PREDELETE)` calls
   `shutdown()` on a detached instance on 4.8-beta3 → `SCRIPT ERROR` whenever the pipeline is
   freed. Guard the predelete path (or disconnect via a static/proxy callable). CP2.1 already calls
   `shutdown()` explicitly and never creates the driver in tests, so test logs are clean.
4. **P4 (integrator):** the integrated windowed P/Esc/draw check (above); wave completion requires it.
5. **Wave 3 modules:** with no `AreaEditModule` etc. on disk, pressing P opens the session but the
   Area step has no pointer behaviour yet; `set_zone`/`remove_zone` records refuse until CP2.5, and
   `context_action`/`fix_issue`/`apply_preset` refuse until their owners land. The session already
   routes by step, so those files need no session edit.
6. **CP4 wiring:** `commit`/`confirm_commit` refuse with `"Commit arrives in CP4.1"`; `can_commit`
   is `false`; `commit_confirm` is `{}` and `quote.total_cents` is 0 until CP2.2's result arrives
   (the session reads, never recomputes, the quote).
7. **Draft reopen path:** drafts are saved/loaded and `load_plan` accepts one, but no UI path exists
   yet to resume a kept draft on planner open (HUD intent `keep_draft`/`load_plan` are ready).
8. **History granularity:** each `set_param` commit (slider release) is its own entry; drag merging
   is not implemented in Wave 2. Undo during a gesture is correctly ignored.
