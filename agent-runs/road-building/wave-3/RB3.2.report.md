## RB3.2 — Roads: fit and reshape continuous streets · PASS (lane checks)

- Base 000e2444b11d582c36b3dd3a7d1ec7ab9857509b at `road-building-wave-2-end` (Wave 3 preflight). Godot 4.8.beta3.official.c51ff06e8 via `scripts/godot.sh`. Highest available effort throughout; no reduced-effort exceptions. Read AGENTS.md, skills 10/01/00/08/03, Wave 2 gate and interfaces, PLAYBOOK.md §2–3, FIELD-NOTES.md and RB3.2.prompt.txt.
- Created `systems/roads/RoadCurve.gd` (+ UID), `tests/test_rb3_2_r.gd` (+ UID), `agent-runs/road-building/wave-3/{RB3.2.interface.md,this report,RB3.2.done}` and `RB3.2.evidence/`.
- Edited only lane R files: `systems/roads/{RoadTool,RoadNetwork,RoadDraft}.gd` and `data/RoadSegment.gd`. `data/RoadNode.gd` needed no change. No frozen signature changed. No contract request; additive core seam for C listed in the interface.

### What was built

- **Authored curve model.** `RoadSegment` gains optional `curve_version = 1`, `curve_knots`, `curve_corners` and `curve_tangents`; legacy segments stay version 0 with the old save keys exactly. `RoadCurve` evaluates a tangent-continuous cubic Hermite through the knots (controlled corners, endpoint/chained tangent overrides) and adaptively subdivides to 5 cm plan tolerance (curved spans every ≤4 m, straight spans two points). `control_points` remains the single canonical derived polyline for render, crossing, trim, cost, UV and save; preview and commit use the same sample.
- **Validation.** `RoadCurve.validate` refuses zero spans, cusps/folds, self-overlap, inner-edge reversal for the road half-width (tight curb), and short spans. `validate_knots` refuses near-singular grips. Invalid preview/move keeps the last editable grip/curve and reports the repair sentence.
- **Editable anchors.** Authored curves expose each knot; legacy curves expose simplified anchors (or path handles). `move_anchor` moves one authored knot and resamples, or edits only the neighbouring legacy span so every control point outside it stays byte-identical (legacy paths move just their grip point to keep widths/handles aligned). `straighten` restores the chord.
- **Graph integration.** `RoadNetwork.plan_placement` takes an additive trailing `curve` dictionary and publishes `authored/curve_*` rows; `plan_curve_edit` builds an existing-segment edit plan; `apply_plan` handles `curve_edit` in place (keeps IDs/nodes/profiles, updates cells and UV origins) and copies authored fields to new segments; crossing splits and `split_segment` preserve authored knots on both halves (synthetic 8 m knot spacing keeps curvature) with exact sliced points and UV continuity; a high bridge crossing an authored curve leaves it untouched with no junction. Capture/load round-trips authored fields, keeps legacy key sets and loads missing/unknown versions as legacy.
- **Tool gestures.** `RoadTool` keeps click-click and drag straight roads and the legacy Curve + Shift bulge. A midpoint bend grip shows on armed Straight previews (`get_bend_grip`/`get_curve_grips`); press-drag bends through the grip and release stages one step. New `Through` mode (appended at index 6) is Start → Through → End click-only. `curve_intent` exposes `curve/straighten/corner/finish/cancel`; `pick_anchor/get_anchor_near/begin_anchor_drag/drag_anchor/finish_anchor_drag/cancel_anchor_drag` expose existing-road anchor editing; chained spans preserve arrival tangents at shared nodes. Options add `guides` and `free`; snapshot adds `guides`, `free`, `snap_source`, `curve`, `can_straighten`, `can_finish`, `bend_grip`, `grips`. Wave 2 draft history, staging, Apply/undo/redo and grading remain intact; `RoadDraft._grade` keeps authored knot heights on the graded ground.

### Commands and results (Git Bash, APPDATA under build/app-rb3-r)

| Command | Exit | Assertions | Result |
|---|---:|---:|---|
| `bash scripts/check.sh` | 0 | — | 713 scripts, 0 parse failures |
| `bash scripts/test.sh rb3_2_r` | 0 | 204 | 0 failures |
| `bash scripts/test.sh road_math` | 0 | 1043 | 0 failures |
| `bash scripts/test.sh rb2_4_r` | 0 | 52 | 0 failures |
| `bash scripts/test.sh cp23_road_batch` | 0 | 262 | 0 failures |
| `bash scripts/test.sh bm5_1_r` | 0 | 3769 | 0 failures |
| `bash scripts/test.sh rb1_3_r` | 0 | 173 | 0 failures |
| `bash scripts/test.sh save` | 0 | 170 | 0 failures |
| `bash scripts/test.sh architecture` | 0 | 1095 | 0 failures |
| `bash scripts/test.sh contract` | 0 | 712 | 0 failures |
| `"$(bash scripts/godot.sh)" --path . --quit-after 120 -- --dev` | 0 | — | windowed launch, no script/window errors |

Focused `test_rb3_2_r.gd` (204 assertions): quarter turn (adaptive deviation ≤5 cm, tangent continuity, simple, wide-street validation, winding); S/inflection and controlled corner (smooth vs corner tangent break); near-straight + straighten; reversed span/cusp/self-crossing/tight inner curb/near-singular refusal; Through-mode tool flow (preview matches staged and built curve within 5 cm, one priced draft step, local undo/redo, one district Apply with exact charge/undo/redo, asphalt winding faces up, authored save/load round-trip, legacy load without curve keys); bend grip drag (grip at midpoint, bend preview, invalid drag keeps last grip, one staged step, local undo/redo) plus `curve`/`corner`/`straighten`/`finish`/`cancel` intents; authored anchor move staged as one step with local and district undo, cancel keeps accepted points, out-of-bounds move refused; legacy curve edit keeps old save keys, exposes anchors and leaves every point outside the edited span identical with exact undo; split preserves authored pieces, length ±0.05 m, continued UV origin, inspectable/resampled spline and cost; high bridge crossing leaves the authored curve byte-identical with no junction; 45° authored join accepted and 30° refused; chained through-point spans preserve the arrival tangent at the shared node.

### Contracts, follow-ups and limitations

- No frozen signature changed; no new contract request. Additive fields/methods and save keys are documented in `RB3.2.interface.md`. Additive core seam requested from C: `ToolService.road_plan_tool_intent(action)` forwarding to `RoadTool.curve_intent`; snapshot already passes the new keys.
- Lane R has no `agent-runs` board of its own; the combined Wave 3 windowed shoreline/S/grid/reload exercise is owned by RB3.1 (C) and NOT RUN here (plain windowed `--dev` launch ran, exit 0).
- Full headless suite is C's combined gate, not run here; the focused and regression filters above all pass. Curve fitting is a cubic Hermite through knots (not a global least-squares fit); the adaptive plan meets the 5 cm deviation tolerance and preview equals commit exactly.
