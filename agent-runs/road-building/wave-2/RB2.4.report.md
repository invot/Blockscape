## RB2.4 — Roads: stage the network and forecast · PASS

- Base b249050b8ef66f0b028868e2f2f8ef4e196c7d1f at `road-building-wave-1-end` (Wave 2 preflight). Godot 4.8.beta3.official.c51ff06e8 via `scripts/godot.sh`. Highest available effort throughout; no reduced-effort exceptions. Read AGENTS.md, skills 10/01/00/08/03, the Wave 2 README section and the Wave 2 handoff.
- Created `systems/roads/RoadDraft.gd`, `systems/roads/RoadDraftCommand.gd` (+ UIDs), `tests/test_rb2_4_r.gd` (+ UID), `agent-runs/road-building/wave-2/{RB2.4.interface.md,this report,RB2.4.done}`.
- Edited `systems/roads/{RoadTool,RoadNetwork,RoadPreview}.gd` under CR-200 / the Wave 2 road grant. No frozen signature changed; no contract request other than the resolved CR-200 seam.
- Final integration fixed two issues found in the combined gate: (1) straight decks keep only two control points, so grading now resamples a straight road onto the graded ground before measuring grade, and a gentle hill with no earthworks still rests the deck on its ground (`test_rb2_4_r` 52 assertions, exit 0); (2) `RoadPreview.show_draft()` skipped the zero-length mesh at drag start, removing `The target vector can't be zero` engine errors (`cp23_road_batch` 262 assertions, exit 0 after applying the staged alley).

### What was built

- `RoadTool.begin_road_plan()` opens a private `RoadDraft` session; `deactivate()` closes it. `road_plan_snapshot()` publishes dirty, can_undo, can_redo, cost_cents (total including grading), reason, revision, length_m, worst_grade_pct, affected_owners, pending_nodes, items, grid and magnets. `road_plan_history(redo)` moves one gesture with its snapshot (splits, IDs, counters and quotes preserved). `road_plan_command()` revalidates every source revision and returns one `RoadDraftCommand` or null.
- Successive strokes plan against the pending graph: a crossing splits the pending street and creates a real four-arm junction, while a high bridge has its own deck clearance (`DECK_CLEARANCE_M = 4.0`) and makes no junction or split. Local IDs stay provisional and consume no `Ids` counters; no network event and no charge is emitted while staging. `RoadNetwork.duplicate_for_dry_run()` and observer copies set `observe_ids = false`.
- Independent `snap` (grid) and `magnets` ToolOptions: beginning a plan defaults grid off and leaves road magnets on unless the player chose otherwise. The ghost matches production road surfaces and junction aprons via `RoadPreview.show_plan()`.
- Stale road, terrain, canvas, parcel, building, cover, relief or curb revisions, a missing network and driveways on an edited road refuse the plan with a clear reason; Apply revalidates and fails without partial publication. `RoadDraftCommand` writes one height patch, publishes the final graph once and refunds/restores exactly on undo/redo.

### Verification (Git Bash, isolated APPDATA under build/)

| Command | Exit | Result |
|---|---:|---|
| `bash scripts/check.sh` | 0 | 711 scripts, 0 parse failures |
| `bash scripts/test.sh rb2_4_r` | 0 | 52 assertions, 0 failures |
| `bash scripts/test.sh road_math` | 0 | 1043 assertions, 0 failures |
| `bash scripts/test.sh cp23_road_batch` | 0 | 262 assertions, 0 failures |
| `bash scripts/test.sh architecture` | 0 | 1093 assertions, 0 failures |
| `bash scripts/test.sh contract` | 0 | 712 assertions, 0 failures |

Focused `test_rb2_4_r.gd` (52 assertions): two pending 90 m streets crossing (single shared degree-4 node, five pending nodes, 180 m, price equals two streets, positive apron trims on all four split roads); no ID consumption, no graph event, no live road and no charge while staging; local undo/redo moves the quote; Apply matches saved IDs, curves and trims exactly with one event/charge, and undo/redo restore states and money; missing source network and stale external node refuse with no command and no partial change; sloped ground grades read-only (height bytes unchanged until Apply), undo restores exact heights, terrain edit stales the plan; high bridge crossing a street stays two segments, four nodes, no crossing dot, with measured arch grade.

### Limitations

- Grading preview follows the same `SiteGrading` profile and terrain patch as production, but the board's visual check covers two flat-ish streets; sloped-deck appearance is covered by tests, not a captured screenshot.
