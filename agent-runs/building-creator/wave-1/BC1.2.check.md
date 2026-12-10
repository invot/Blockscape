# BC1.2 — Draft state and undo/redo: independent review

- Reviewer: Buffy (independent review pass), 2026-12-09
- Task: `docs/building-creator/prompts/BC1.2.prompt.txt` (lane B, wave 1)
- Report under review: `agent-runs/building-creator/wave-1/BC1.2.report.md`
- Product contract: `docs/building-creator/DESIGN.md`
- Rules read: `skills/10-agent-lanes-and-handoffs.md`, `skills/01-architecture-contracts.md`,
  `skills/08-testing-and-verification.md`, `skills/00-engine-and-cli.md`
- No project file was edited. The only files this review wrote are this document and
  `BC1.2.check.done`. No git command changed the checkout (`git status` and `git diff` only).

**Verdict: ISSUES (minor).** Every deliverable and every acceptance check in the task is met, and the
headless gates pass. Five real defects and two untested limits are listed in §5; one of them
(feature ids inside a duplicated story) must be fixed before BC3.x fills the reserved buckets. No
false claim was found in the report; §7 lists stale numbers and one omission.

---

## 1. Deliverables against the task

Task sentence, split into its deliverables. Evidence is the file and line in the current tree.

| # | Deliverable | Status | Evidence |
|---|---|---|---|
| 1 | One session-local exterior draft and history model | DONE | `systems/building_editor/ExteriorDraft.gd:1-2` (`class_name ExteriorDraft extends RefCounted`), `systems/building_editor/ExteriorDraftHistory.gd:1-2` (`class_name ExteriorDraftHistory extends RefCounted`). Neither is an autoload, node or service; the session owns the pair. |
| 2 | Stable story/object IDs | DONE | Ids are minted only by `Ids.next()`: `ExteriorDraft.gd:780` (`story`), `:485` and `:258` (`block`), `:799` (`comp`). No id is built from geometry. A restored snapshot bumps the global counters: `:857` `_observe_restored_ids()` → `Ids.observe()`. |
| 3 | Deep ownership of editable data (no aliasing out) | DONE | Every getter deep-copies: `:191` `get_story`, `:199` `get_stories`, `:833` `_story_view`, `:452` `get_blocks`/`:462` `get_block`, `:534` `get_components`, `:337` `get_selection`. Tests prove it: `tests/test_bc12_draft.gd:661` (`test_deep_copy_components_and_history_snapshots`). |
| 4 | Typed snapshot/restore boundary over value data | DONE | `ExteriorDraft.gd:61` `class Snapshot extends RefCounted` (`title: String`, `stories: Array[Dictionary]`, `features: Dictionary`), `:739` `capture()`, `:752` `restore()`, `:913` `_validate_snapshot()`. `restore()` validates the whole snapshot and refuses it whole; the snapshot is deep-copied in (`:756`). |
| 5 | Initial story | DONE | `:135` `_init()` appends `_make_story()`; `:28` `DEFAULT_STORY_HEIGHT := 2.8`. Test `test_initial_story_and_hud_snapshot`. |
| 6 | Per-story blocks and standalone components | DONE | Blocks: `:475` `add_block`, `:491` `set_block_rect`, `:511` `remove_block`, `get_blocks`/`get_block`. Components: `:557` `add_component` (kinds `wall`/`half_wall`/`fence`, `:50`), `:574` `set_component_endpoints`, `:594` `remove_component`. |
| 7 | Reserved feature buckets from DESIGN.md | DONE | `:53` `STORY_FEATURE_IDS = [roofs, openings, finishes, details]`, `:55` `DRAFT_FEATURE_IDS = [site]`; `:817` `_normalize_buckets()` restores a missing bucket; `:619` `get_story_features`, `:626` `get_draft_features`. Test `test_restore_normalizes_reserved_buckets`. |
| 8 | Transactional intent application | DONE | `ExteriorDraft.gd:636` `apply_intent()` (13 actions), `:704` `_apply_set_property()`. History entry point: `ExteriorDraftHistory.gd:108` `apply_intent()`, `:148` `request_editor_action()` (the DESIGN.md name). A refusal changes nothing and records nothing. |
| 9 | Undo/redo | DONE | `ExteriorDraftHistory.gd:211` `undo()`, `:230` `redo()`, `:251` `can_undo()`, `:255` `can_redo()`, `:26` `MAX_UNDO_DEPTH := 100` enforced at `:308` and `:244`. Undo/redo are refused while a gesture is open (`:212`, `:231`). |
| 10 | Dirty baseline | DONE | `:272` `mark_saved()` re-captures the baseline and keeps both stacks; `:283` `is_dirty()` returns a cached flag; `:322` `_sync_dirty_from()`; `:315` `_set_dirty()`. Test `test_title_save_resets_dirty_and_keeps_undo`. |
| 11 | Branch truncation after undo | DONE | `:310` `_redo.clear()` inside `_record()`; tested by `test_undo_then_edit_truncates_redo`. |
| 12 | Cancel of a pending gesture | DONE | `:184` `cancel_gesture()` restores the pre-gesture snapshot, records nothing and re-syncs dirty; `begin_gesture()` `:153`, `end_gesture()` `:165`. Test `test_canceled_gesture_records_zero`. |
| 13 | Add, select, duplicate above/below, remove; ≥1 and ≤20 stories | DONE | `:227` `add_story`, `:244` `duplicate_story(story_id, above)`, `:280` `remove_story` (refuses at one), `:300` `move_story`, `:360` `select_object`; `:25` `MAX_STORIES := 20`. `add_story`/`duplicate_story` return `&""` at 20 (`:229`, `:246`). Test `test_twenty_story_limit_and_last_story`. A direct `add_story()` with an unknown anchor appends silently instead of refusing (`:230-234`; defect 9). |
| 14 | Snapshots protect Resources/values and preserve IDs on undo/redo | DONE | Deep copy both ways (`:739-774`); `restore()` repopulates the document from values only. Test `test_snapshot_is_value_data_only` walks the snapshot for `Object` and finds none; `test_undo_redo_keeps_object_ids`, `test_undo_restores_a_removed_story_with_its_objects`. |
| 15 | Blueprint serialisation and the city command stack left to later tasks | DONE | Neither file references `BuildingBlueprint`, `CommandStack`, `ResourceSaver` or `.tres` (`code_search` returns only the word "fingerprint"). The test file line 4 records the same rule. |
| 16 | Independent of BC1.1 | DONE | No reference to `ExteriorShapeKernel` in either file or in the test. All fixtures are value data built in the test. |

Nothing in the task is MISSING or PARTIAL. One item is **deferred by the prompt but owed by the
skill**: `skills/01` §5b asks every stateful Wave-1 lane for
`get_save_version()` / `save_state()` / `load_state()`; this pair has none. The prompt says
"Leave existing blueprint serialization ... to later tasks", so the omission is authorised, but the
integrator should record it: a live-lot draft that must survive a reload (BC5.1) needs that
boundary or a documented reason why the session is rebuilt from the parcel instead.

## 2. Acceptance checks

| Acceptance in the task | Status | Proof |
|---|---|---|
| one drag records once | DONE | `tests/test_bc12_draft.gd:101` `test_one_drag_records_once`: 6 intent steps inside one gesture, `entries_before + 1` after `end_gesture()`, nested gesture refused, undo restores the first rect, redo the last. Driven through `begin_gesture`/`end_gesture` (`ExteriorDraftHistory.gd:153`, `:165`), which record one pair of snapshots at release. |
| canceled work records zero | DONE | `:140` `test_canceled_gesture_records_zero`: document restored, 0 entries, no redo branch, clean. |
| invalid work records zero | DONE | `:162` `test_invalid_intents_change_nothing`: 13 malformed actions/payloads (unknown action, unknown tab, blank title, non-number height, missing story, degenerate rect, non-finite rect, string rect, unknown kind, zero-length run, last story, unknown anchor, missing move index); 0 entries, 0 document change, not dirty. The history also rolls back defensively if a refused intent mutated anything (`ExteriorDraftHistory.gd:130-136`). |
| undo then edit clears redo | DONE | `:229` `test_undo_then_edit_truncates_redo`: redo count 1 after undo, 0 after the next edit (`:310`). |
| title save can reset dirty without losing undo | DONE | `:333` `test_title_save_resets_dirty_and_keeps_undo`: `mark_saved()` clears dirty and keeps the entry and undo; undo past the saved state is dirty again; redo compares clean. `mark_saved()` is refused while a gesture is open (`:273`). |
| story IDs survive reordering | DONE | `:368` `test_story_ids_survive_reordering` (direct `move_story`, `:300`) and through the intent with undo; `:395` `test_duplicate_story_above_and_below` proves duplicates get new ids and the copy is independent. |
| 20/21-story boundary tested | DONE | `:429` `test_twenty_story_limit_and_last_story`: 20 allowed, the 21st refused through both the draft and the intent (0 entries), removals down to 1, last removal refused, the survivor keeps its id. |

Two extra DESIGN.md rules are covered as well: "Cancel any active gesture before switching tools"
(`ExteriorDraftHistory.gd:29` `GESTURE_CANCEL_ACTIONS`, test `:205`) and "Undo and redo ...
ignored during an unfinished gesture" (`ExteriorDraftHistory.gd:212`/`:231`, asserted at `test_one_drag_records_once`).

## 3. Lane discipline

`git status --porcelain` (read-only) and `git diff` on this checkout:

**BC1.2 wrote these, all inside its grant:**

| File | Grant |
|---|---|
| `systems/building_editor/ExteriorDraft.gd` + `.gd.uid` | named |
| `systems/building_editor/ExteriorDraftHistory.gd` + `.gd.uid` | named |
| `tests/test_bc12_draft.gd` + `.gd.uid` | named |

The `.uid` sidecars are engine-generated for the named scripts and the grant says they are allowed.

**Present in the worktree, not BC1.2's, attributed by each prompt's own Write grant line:**

| File(s) | Owner | Evidence |
|---|---|---|
| `systems/building_editor/StudioCamera.gd` (M), `systems/building_editor/StudioViewInput.gd` (+uid), `tests/test_bc13_camera.gd` (+uid) | BC1.3 | `docs/building-creator/prompts/BC1.3.prompt.txt:13`; BC1.3 report §files |
| `systems/building_editor/ExteriorShapeKernel.gd` (+uid), `tests/test_bc11_shape.gd` (+uid) | BC1.1 | `BC1.1.prompt.txt:13` |
| `systems/zoning/BuildingLotPolicy.gd` (+uid), `tests/test_bc15_policy.gd` (+uid) | BC1.5 | `BC1.5.prompt.txt:13` |
| `ui/building_creator/**` (untracked), `ui/HUDRoot.gd` (M, +73), `tests/test_bc14_hud.gd` (+uid) | BC1.4 | `BC1.4.prompt.txt:13`; the `ui/HUDRoot.gd` diff is BC1.4's host mount (`_build_building_creator_host`, `owns_history_shortcuts`), and BC1.4's report claims it. `ui/HUDRoot.gd` is **not** in the review prompt's list of the user's own HUD work, but it is inside BC1.4's grant: no violation. |
| `ui/chrome/**`, `ui/theme/tokens.gd`, `ui/vitals/**`, `ui/minimap/**`, `ui/flyout/flyout_content.gd`, `tests/test_hud_chrome.gd` (M) | the user | named in the review prompt; untouched by BC1.2 |
| `agent-runs/building-creator/wave-1/*.report.md`, `*.done`, `docs/building-creator/**` | integrator / each lane's report | new docs, not project code |

**Result: BC1.2 has no file outside its grant.** It also edited nothing existing, which is the
strongest form of lane compliance, and it did not touch `docs/CONTRACT-REQUESTS.md`.

## 4. Gates: real output and exit codes

Run from the repo root on this checkout, pinned engine `4.8.beta3.official.c51ff06e8`.

```
$ bash scripts/check.sh
check: 257 scripts, 0 parse failures
check.sh: OK (project parse)                                    exit 0

$ bash scripts/test.sh bc12_draft
test_bc12_draft.gd              312 assertions, 0 failures
tests: 312 assertions, 0 failures
test.sh: OK                                                    exit 0

$ bash scripts/test.sh architecture
test_architecture.gd            478 assertions, 0 failures
tests: 478 assertions, 0 failures
test.sh: OK                                                    exit 0

$ bash scripts/test.sh            # first run
FAIL  test_assets_credits.gd: test_a_new_pack_ledger_is_honoured :: the probe ledger is removed
FAIL  test_assets_credits.gd: test_a_new_pack_ledger_is_honoured :: the probe pack folder is removed
FAIL  test_building_math.gd: test_off_grid_wall_endpoints_are_refused_at_the_blueprint_boundary ::
      remove the temporary off-grid .tres: got 1, want 0
tests: 29363 assertions, 3 failures
test.sh: FAILED (exit 1)                                        exit 1

$ bash scripts/test.sh            # retry, same tree, nothing changed in between
tests: 29363 assertions, 0 failures
test.sh: OK                                                    exit 0

$ bash scripts/test.sh assets_credits   ->  27 assertions, 0 failures, exit 0
$ bash scripts/test.sh building_math    -> 388 assertions, 0 failures, exit 0
```

These totals are a timestamp, not a constant: the checkout is live and `test_bc14_hud.gd` grew from
294 to 308 assertions while this review was being written (suite total 29,363 → 29,377). The
`check.sh` and `bc12_draft` lines are exact for the reviewed scripts, which did not change.

**The three failures belong to neither BC1.2 nor a sibling's code.** Both files pass alone
(27/0 and 388/0), both failing assertions only check that a *shared* path was cleaned
(`res://assets/<probe pack>` in `tests/test_assets_credits.gd:144-145`, and
`user://blueprints/test_off_grid.tres` in `tests/test_building_math.gd:636`), and the whole suite is
green on the immediate retry with no edit in between. That is the signature of a second suite
running in the same checkout: one process created the probe path, the other removed it first, so
the first process's "is it gone" and "can I delete it" assertions saw a foreign file. A leftover on
disk is ruled out — `find` shows no `assets/*probe*` folder and no `*off_grid*` file.

Gate instruction for the integrator: run `scripts/test.sh` with no other Godot suite running on this
checkout, and treat a failure in `test_assets_credits` / `test_building_math` of this exact shape as
contention between two runs, not as a lane defect. The two assertions are still a real flake source
and should get per-process paths (the `session_dir()` helper exists for this) in a later core fix.

## 5. Real bugs and risks

Ordered by how much they matter. Each has the file:line and one failure scenario.

1. **A duplicated story re-uses the ids inside its feature buckets.** MEDIUM, latent.
   `ExteriorDraft.gd:253` copies `source["features"].duplicate(true)` while blocks (`:258`) and
   components (`:799`) get fresh ids.
   Scenario: BC3.1 stores a roof piece with `stable id roof_5` in story A; the player duplicates
   story A; both stories now hold `roof_5`, and DESIGN.md's "Keep stable identities for ... roof
   pieces, openings, and anchored objects" plus any id-keyed lookup (selection, remap after a wall
   move, BC3.x anchors) resolve to the wrong piece or to both. Not visible today only because the
   buckets are empty.
   Fix (before BC3.x, not now): re-mint contained ids during the deep copy, the way blocks and
   components already do, or make `duplicate_story` refuse a story whose buckets are non-empty
   until BC3.x defines the copy rule.

2. **`unbind()` clears dirty without emitting `dirty_changed`.** LOW.
   `ExteriorDraftHistory.gd:70-94`, the assignment is `:88` (`_dirty = false`) and only
   `_refresh()` (`:93`) follows; `bind()` clears at `:57` and emits at `:65`, `_set_dirty()` at `:315-320`.
   Scenario: the session is dirty, the Studio closes, a HUD widget that mirrors `dirty_changed`
   keeps its unsaved marker on because no `dirty_changed(false)` arrives. One-line fix:
   `_set_dirty(false)` before `_refresh()` in `unbind()`.

3. **`cancel_gesture()` returns the restore result, not "a gesture was open".** LOW.
   `ExteriorDraftHistory.gd:184-198`; the docstring says "True when a gesture was open" but `:196`
   returns `restored`.
   Scenario: a caller uses the return to decide whether it must clear a "drag in progress" banner;
   if the pending snapshot is ever refused by `restore()` the gesture is closed yet the call returns
   false, so the banner stays. Unreachable with a `capture()` snapshot today (it always validates),
   so this is a contract/doc mismatch rather than a live bug.

4. **Two invented per-story caps have no test and no DESIGN.md basis.** LOW.
   `ExteriorDraft.gd:29-30` (`MAX_BLOCKS_PER_STORY := 256`, `MAX_COMPONENTS_PER_STORY := 256`),
   enforced at `:480` and `:566` — and `MAX_TITLE_LENGTH := 80` at `:33`.
   Scenario: a story with 257 small blocks (a complex wing, or a courtyard made of many pieces)
   silently refuses the 257th block with an empty id, and no test says so. Either test the cap or
   raise it; a refusal a player can reach must be asserted.

5. **`Snapshot.copy()` seals the clone with the source's fingerprint.** LOW, contract-documented.
   `ExteriorDraft.gd:73-78` (`clone._fingerprint = fingerprint()`, `clone._sealed = true`).
   Scenario: a caller copies a snapshot, then edits the copy (the tests do exactly this in
   `test_restore_refuses_corrupt_snapshots` and `test_restore_normalizes_reserved_buckets`) and asks `matches()` — the answer uses the pre-edit hash. Safe
   today because `restore()` re-validates instead of trusting the hash, and the class docstring says
   a snapshot is immutable after capture. Worth a comment or a `copy()` that re-hashes.

6. **The fingerprint is a 32-bit `hash()`.** THEORETICAL.
   `ExteriorDraft.gd:91-99`; consumers at `ExteriorDraftHistory.gd:174` (`end_gesture` no-op test)
   and `:326` (dirty). Scenario: two different documents with the same 32-bit hash make a real
   stroke look like a no-op, so `end_gesture()` returns false and the stroke gets no undo entry.
   Negligible probability, and it matches the repo's existing `hash_of()` pattern, so no action
   needed — recorded so nobody is surprised later.

7. **Every direct (non-history) edit costs a full capture.** PERF NOTE.
   `ExteriorDraftHistory.gd:335-345` (`_on_draft_changed` → `_draft.capture()`).
   Scenario: BC2.1 edits the draft directly in a drag loop while a history is bound and does not
   wrap it in a gesture — each pointer move pays a document-wide copy. The gesture path is cheap
   (`_pending != null` short-circuits at `:338`), so the fix is a rule for BC2.1, not code:
   document edits go through the history or through a gesture.

8. **`restore()` stores the title untrimmed.** LOW.
   `ExteriorDraft.gd:755` assigns `_title = snapshot.title`, while `set_title()` stores a trimmed
   value (`:150-157`, assignment at `:156`).
   Scenario: a stored draft whose title is `"  Deck  "` restores with the padding; the player then
   sets the visible title `Deck`, `set_title()` sees `trimmed != _title` (`:154`) and the session
   records a spurious undo entry and flips dirty. Fix: `_title = snapshot.title.strip_edges()`
   (the validator at `:914` already measures the trimmed length).

9. **A direct `add_story()` with an unknown anchor appends silently.** LOW.
   `ExteriorDraft.gd:230-234` falls back to the end of the list when the anchor is not found, while
   the intent refuses the same payload (`:650-653`, the `add_story` branch of `apply_intent`).
   Scenario: BC2.1 passes a stale story id from a previous session and the new story lands at the end
   instead of after the requested one, with no error. Fix: return `&""` for a non-empty unknown
   anchor in the direct method too.

10. **No persistence boundary (skill 01 §5b).** DEFERRED BY THE PROMPT.
   Neither file has `get_save_version()` / `save_state()` / `load_state()`. The prompt defers
   blueprint serialisation, and the report lists this as gap 1. Integrator decision; the report is
   honest about it.

Checked and **not** found: float money (there is no money field; `estimated_cents` is `int` 0),
frozen-signature changes (both files are new, no existing signature touched), unhandled nulls
(`restore(null)` refused at `:753`, `bind`/`unbind` null-safe, an unbound history returns `{}` from
`get_editor_snapshot()` at `:294-296`), unstable ids (`Ids.observe` on every restore, tested after
`Ids.reset()`), broken rollback (a refused intent outside a gesture is restored and re-synced at
`ExteriorDraftHistory.gd:130-136`), tests that assert nothing (all 21 methods use `check_*`; 312
assertions for 21 methods), `print()` in shipping paths (none), `ui/`→`systems/` imports (none; the
architecture suite passes 478/0). ServiceLocator degradation is not applicable: this lane consumes
no late-bound service.

## 6. DESIGN.md seams

**Names and signatures the DESIGN.md handoff table names for this producer — all exact:**

| DESIGN.md seam | Required | Present |
|---|---|---|
| Session exposes | `get_editor_snapshot() -> Dictionary` | `ExteriorDraft.gd:431` (draft) and `ExteriorDraftHistory.gd:293` (session view) |
| Session exposes | `request_editor_action(action: StringName, payload: Dictionary) -> bool` | `ExteriorDraftHistory.gd:148` |
| Session exposes | `editor_state_changed` signal | `ExteriorDraftHistory.gd:21` (0 args; BC1.4's host accepts 0–2) |
| Snapshot fields | `session_mode`, `tab_id`, `tool_id`, `story_id`, `stories`, `selection`, `catalog`, `issues`, `estimated_cents`, `apply_quote`, `can_apply`, `can_undo`, `can_redo`, `dirty` | all fourteen: draft side `ExteriorDraft.gd:431-446` (the first eleven), history side `:293-301` (the last three). Additive `title`, `story_count` are allowed ("Early waves may leave later-wave fields empty", and additive keys break nothing). |
| Session mode values | `studio` / `live_lot` | `ExteriorDraft.gd:51` `SESSION_MODES` |
| Tab ids | `structure, roofs, openings, finishes, details, site, templates` | `:47` `TAB_IDS`, exact order and spelling |
| Core HUD intents | `select_tab, select_tool, select_story, set_property, undo, redo` handled; `save_template, save_and_place, apply_lot, request_close` acknowledged as later-wave | six handled (`ExteriorDraftHistory.gd:108-146`), the later-wave set returns false, which DESIGN.md requires ("Treat unknown actions and malformed payloads as a clean refusal") |
| Local undo, ignored during a gesture, one drag = one operation | | `ExteriorDraftHistory.gd:211-249`, `:153-182` |
| Cancel gesture before a tool switch | | `:29`, `:122` |

**Against DESIGN.md there is no mismatch.** Checked specifically: field names and spelling, the
`Integer` cents type (`estimated_cents` is `int` 0, not a float), the 1–20 story range and the 2.8 m
default, and "Cancel any active gesture before switching tools".

**Cross-check against the consumer in this wave (BC1.4's HUD), because a seam only works if both
sides agree.** BC1.4 is the only other reader of this snapshot today:

- `stories` rows: BC1.2 publishes `story_id` (`ExteriorDraft.gd:843`); BC1.4 reads `id` with a
  `story_id` fallback (`ui/building_creator/building_creator_hud.gd:1171`). **Compatible** — no
  change needed. (An earlier reading of only `:762` looked like a break; the fallback at `:1171`
  settles it.)
- `selection`: BC1.2 publishes identity only, `{kind, id, story_id}`
  (`ExteriorDraft.gd:377`); BC1.4's context panel also reads `label`/`title` and `rows`
  (`ui/building_creator/building_creator_hud.gd:812`, `:827`). **Tolerated, not broken:** the panel
  shows the kind title and no property rows until BC2.1/BC4.5 publish referenced data. BC1.4's
  report already declares every snapshot field optional. Worth one line in BC2.1's brief: add
  `label` and `rows` when `ExteriorAssembly` has something to describe.
- `apply_quote`: BC1.2 always sends `{}` (`ExteriorDraft.gd:442`); BC1.4 guards with
  `is_empty()` — compatible.
- `issues`: always `[]`; BC1.5 produces none either. Compatible.

## 7. Does the report match reality?

**Claims verified true:**

- "Files created" — the three paths exist; "files edited: none" — `git status` shows no modified
  file from this lane.
- "all inside the write grant" — true, including the `.uid` sidecars.
- `check: 257 scripts, 0 parse failures` — reproduced exactly.
- `test_bc12_draft.gd 312 assertions, 0 failures` — reproduced exactly.
- `test_architecture.gd 478 assertions, 0 failures` — reproduced exactly.
- "21 test methods, 312 assertions" — exactly 21 `test_` methods in the file.
- Every acceptance row points to a test that exists, and each one asserts the claimed behaviour
  (checked by reading the test bodies, not just the names).
- "No test compiles a footprint, opens a `.tres`, touches `CommandStack`, `BuildingBlueprint` or a
  scene" — true; the only occurrence of those words is the header comment at line 4.
- "The host's `bind_session()` duck-typing check is satisfied" — true: `get_editor_snapshot`,
  `request_editor_action` and a zero-argument `editor_state_changed` all exist.
- Lane-discipline list — matches `git status` file for file.
- "Reserved buckets (DESIGN.md): per story `roofs`, `openings`, `finishes`, `details`; draft
  `site`" — matches `:53`/`:55`.
- "Height stays in 0.2–8.0 m, thickness in 0.02–1.0 m" — matches `:40-43`.

**Stale, not false** (a sibling landed after BC1.2 measured):

- Full suite: report says `29362 assertions, 0 failures` and `test_bc14_hud.gd 293`; this review
  measured `29363` and `294`, and the tree moved again while the document was written (`294 → 308`,
  suite `29,363 → 29,377`). One assertion more each time. The report's command was almost certainly
  green when it ran; it is not the number this live tree produces.
- First full-suite run in this review failed 3 assertions in two files outside the lane (§4). The
  report cannot be blamed for that (its run was green), but "the suite is green" is not reproducible
  on the first try while another suite runs in the same checkout. The integrator must know.

**Omissions:**

- "Files created" lists two `.uid` sidecars; a third, `tests/test_bc12_draft.gd.uid`, exists and is
  inside the grant. Cosmetic.
- The report's interface section says `get_editor_snapshot()` carries the DESIGN.md fields, but it
  does not say that the `stories` row key is `story_id` and the `selection` carries no display
  rows. Both are the two facts BC1.4/BC2.1 need; they are in §5-6 here.

**Not verifiable by me, and not claimed as false:**

- The measured cost table (3 µs / 15.5 ms / 3.7 ms). The probe was deleted, there is no benchmark
  test in the suite, and the numbers are described as single-run. No test or gate depends on them.
- The windowed boot smoke ("30 frames, 1600×900, recorded in 00:00:11", with the two shutdown leak
  warnings). I did not re-run a windowed capture: it opens a window on the user's desktop and writes
  frames, and this review must not write project files. The claim is plausible and consistent with
  the rest of the wave, but it is not re-verified.
- The earlier sibling parse errors (`ExteriorShapeKernel.gd:510`, `test_bc13_camera.gd:317`) are
  gone from the current tree; both files parse now.

**No false claim was found.** The substantive gaps are the caveats the report does not raise:
feature ids inside a duplicated story (defect 1), the untrimmed title on restore (defect 8) and the
silent unknown anchor in `add_story()` (defect 9).

## 8. Verdict and what to do

**ISSUES (minor).** The implementation is complete, in-lane, correctly typed, correctly id-scoped,
and every acceptance check in the task is genuinely tested. The gates pass: `check.sh` 0,
`test.sh bc12_draft` 0, `test.sh architecture` 0, full suite 0 on retry (first run hit three
contention failures outside this lane).

Before the wave gate:

1. Fix defect 1 (feature ids on `duplicate_story`) or record it as BC3.1's first task. It is the
   only item that will produce wrong data later.
2. Fix defect 2 (one line in `unbind()`), align defect 3's docstring or return value, trim the title
   in `restore()` (defect 8), and refuse an unknown anchor in `add_story()` (defect 9). Each is a
   small change inside the lane.
3. Add a test or raise the two 256-object caps (defect 4), or state why they are unreachable.
4. Ask BC2.1 to publish `selection.label`/`rows` and to route direct edits through a gesture
   (defects 7 and the selection seam).
5. Re-run `scripts/test.sh` alone for the wave gate; the first run above was polluted by a
   concurrent suite.

Nothing in this review requires editing `ExteriorDraft.gd`, `ExteriorDraftHistory.gd` or
`tests/test_bc12_draft.gd` before BC2.1 picks them up; the report's PASS line for the headless gate
is defensible.
