# BC1.1 — Exterior footprint compiler: review

- **Reviewer:** Buffy (Freebuff), read-only review of the working tree
- **Date:** 2026-12-09
- **Task:** `docs/building-creator/prompts/BC1.1.prompt.txt`
- **Agent report:** `agent-runs/building-creator/wave-1/BC1.1.report.md`
- **Product contract:** `docs/building-creator/DESIGN.md`
- **Verdict:** **ISSUES.** Every explicit acceptance test and every headless gate passes, and
  most of the report is accurate. But a 1 cm face-sampling defect merges blocks that are 1 cm
  apart (one block disappears and is not reported), and hides a full wall that is 1.1–9 mm from
  a block. The 1 mm "weld" is also a 1 mm quantization grid, not a tolerance. These must be
  fixed or constrained before BC2.1 consumes the kernel. Details in §6.

Nothing in the project was edited. The only files written by this review are this report and
`BC1.1.check.done`. The probe programs used for the counterexamples live in the system temp folder
(`/tmp/bc11_probe*.gd`), not in the project.

---

## 1. Sources read

- `docs/building-creator/prompts/BC1.1.prompt.txt`
- `agent-runs/building-creator/wave-1/BC1.1.report.md` and `.done`
- `docs/building-creator/DESIGN.md`
- `skills/10-agent-lanes-and-handoffs.md`, `skills/01-architecture-contracts.md`,
  `skills/05-building-editor.md`, `skills/08-testing-and-verification.md`
- `systems/building_editor/ExteriorShapeKernel.gd` (1,201 lines)
- `tests/test_bc11_shape.gd` (530 lines)
- `core/Geom2D.gd`
- `git status --porcelain=v1 -uall`, `git diff --stat`, `git log --oneline -8`
- `BC1.2`–`BC1.5` prompt write grants and report file lists, for attribution

---

## 2. Deliverables from the task

| Task deliverable | Status | Evidence |
|---|---|---|
| Pure XZ footprint compiler using existing geometry helpers | **DONE** | `ExteriorShapeKernel.gd:1-99` (header, purity rule), `:102-268` (`compile`), `:31` `Geom2D` use via `signed_area`/`point_in_polygon`, `:451-542` graph, `:545-645` faces. No state, no node, no Resource. `tests/test_bc11_shape.gd:452-467` checks a repeated call and an untouched input. |
| Stable-ID rectangles and line segments on one story | **DONE** | `block_source` `:270`, `wall_source` `:276`, normalization `:288-390`. The kernel is deliberately one story; elevation is the caller's (`report` §9.1). |
| Clip/union intersecting or edge-adjacent blocks | **DONE for tested cases** | Full-edge adjacency `tests/test_bc11_shape.gd:130-147`; overlap `:309-326`. Review probe: a 2 m block attached halfway along a 10 m edge gives area 48 and a simple 8-vertex loop; a 5×5 corner overlap gives area 49 and a simple loop. **But** a 1 cm separation is mishandled (§6, bug 1). |
| Trace the outer outline with drawn full walls where they complete it | **DONE** | `_classify_faces` `:545-645`, `_cycle_has_closing_wall` `:748-764`; `tests/test_bc11_shape.gd:149-169` (block + three walls), `:342-358` (wall-only ring). |
| Track exterior loops, courtyard loops, disconnected components, source spans | **PARTIAL** | Normal cases: `compile` `:194-264`; tests `:188-242`, `:244-261`, `:342-358`; `spans[].sources` `:900-940`. **Disconnected components are not preserved for a gap below 1 cm:** two 10×4 blocks 0.010 m apart return **one** component, area 40 (one block lost), `is_closed=true`, no issue. See §6, bug 1. |
| Keep coincident edges from producing double walls | **DONE** | One span per node pair `_build_graph` `:451-490`; `sources`/`coincident` `:857-940`; tests `:375-393` (two identical walls = one span) and `:409-424` (wall on a block side = four spans). |
| Handle zero area, point-only touches, intersections, open drafts, stable winding explicitly | **PARTIAL** | Zero area `:491-506`; point contact `:360-373` with `_report_point_contacts` `:1030-1075`; overlap `:309-326`; open corner `:171-186`; winding/start `:469-489` (`_canonical_loop` `:1077-1091`). **Open drafts are missed when a free full wall is within 1 cm of a block:** it is reported as buried, `open_spans=0`, `is_closed=true`, no issue. See §6, bug 1. |
| Half walls/fences independently renderable and never close an envelope | **DONE** | Decorations are separate `_normalize:379`, `_decoration_record`; only blocks/walls enter the graph (`:105-113`); `tests/test_bc11_shape.gd:263-307` proves full walls close 32 m², fence/half walls leave 16 m² and return three decorations. |
| Preserve source IDs through canonical sorting and repeated calls | **DONE** (with a determinism caveat) | IDs kept in `spans[].sources` `:900-940`, `source_summary` `:942-990`, `decorations` `:380-388`; canonical sort `:357-359`; tests `:426-450`, `:452-467`. Caveat: `issues` order is input-order dependent for invalid sources (§6, bug 3). |
| Readable public API and input/output examples in the report | **DONE, with one wrong table row** | API matches `:270-286`, result keys `:238-266`, `_empty_result` `:1185-1201`; examples and tests agree. The `source_summary` row says "per source id" but half walls/fences are absent (§6, bug 4). |
| Independent of BC1.2; value fixtures directly | **DONE** | `tests/test_bc11_shape.gd:1-30` uses only `ExteriorShapeKernel` value constructors; no `ExteriorDraft` import. |
| Write only inside the grant | **DONE** | Git status: the only BC1.1 files are `systems/building_editor/ExteriorShapeKernel.gd` (+`.uid`) and `tests/test_bc11_shape.gd` (+`.uid`). See §4. |
| Run the gates and report real results | **DONE** | All headless gates pass; see §5. |

---

## 3. Acceptance checks from the task

| Acceptance check | Status | Test evidence |
|---|---|---|
| L shape | **DONE** | `tests/test_bc11_shape.gd:107-128`, exact 6-vertex loop, area 56, 7 detail spans, shared edge absent. |
| Two touching blocks | **DONE** | `:130-147`, exact 10×4 rectangle, 6 spans, buried 4 m on each block, 14 m exterior on `blk_a`. |
| Block plus manually closed wing | **DONE** | `:149-169`, one 10×4 outline, area 40, all three wall IDs in `source_ids`. |
| Open corner | **DONE** | `:171-186`, block stays 24 m², two open stubs, `open_wall` reported. |
| Courtyard | **DONE** | `:188-210` (one CW hole, 100−36=64 m², hole owned by the component, 0 orphans); `:212-228` (a chord never fills it); `:230-242` (a free-ended courtyard stub is an open draft). |
| Two structures | **DONE** | `:244-261`, two canonical components at 20 m, areas 16+16, bounds (0,0,24,4). |
| Full / half / fence combinations | **DONE** | `:263-307`, full walls 32 m²; fence and half-wall wings stay 16 m² with three decorations; mixed wing has two open full walls and one decoration. |
| Reordered inputs keep canonical loop order | **DONE for loops** | `:426-450`, forward/reversed/rotated drawings match. The signature is a drawing signature, not the whole result; it omits `issues`, `source_summary`, `components`, `open_spans`, `bounds` (`_drawing_signature` `:77-97`). The report calls it "whole-signature" (`report:173`); that is not accurate. |
| Repeated calls | **DONE** | `:452-467`, identical signature; rects/starts/kinds/size unchanged. |
| Zero area / intersections / point contacts / open drafts / stable winding | **DONE for the listed cases** | `:491-506`, `:309-326`, `:328-340`, `:342-358`, `:360-373`, `:395-407`, `:409-424`, `:469-489`. The near-gap open-draft case is not covered (§6). |
| Coincident edges | **DONE** | `:375-393`, `:409-424`. |
| Integrator reviews test geometry and smokes the Studio entry at the wave gate | **NOT RUN by BC1.1 — correctly handed off** | Report §6 marks Studio entry NOT RUN and gives the exact integrator check. BC1.1 has no scene/UI to view. |

**Summary:** every acceptance test named in the prompt exists, is non-vacuous and passes. 22 test
methods and 205 assertions were verified by the test run. The gaps are edge cases outside the
named fixtures, not failures of the named fixtures.

---

## 4. Lane discipline

`git status --porcelain=v1 -uall` and `git diff --stat` show these changes. Attribution:

| Path | Status | Owner |
|---|---|---|
| `systems/building_editor/ExteriorShapeKernel.gd` (+`.uid`) | untracked | **BC1.1 grant** |
| `tests/test_bc11_shape.gd` (+`.uid`) | untracked | **BC1.1 grant** |
| `systems/building_editor/ExteriorDraft.gd` (+`.uid`), `ExteriorDraftHistory.gd` (+`.uid`), `tests/test_bc12_draft.gd` (+`.uid`) | untracked | BC1.2 grant |
| `systems/building_editor/StudioCamera.gd` (M), `StudioViewInput.gd` (+`.uid`), `tests/test_bc13_camera.gd` (+`.uid`) | modified/untracked | BC1.3 grant; its report lists the `StudioCamera.gd` edit |
| `ui/HUDRoot.gd` (M), `ui/building_creator/**`, `tests/test_bc14_hud.gd` (+`.uid`) | modified/untracked | BC1.4 grant (`ui/HUDRoot.gd` is named there) |
| `systems/zoning/BuildingLotPolicy.gd` (+`.uid`), `tests/test_bc15_policy.gd` (+`.uid`) | untracked | BC1.5 grant |
| `tests/test_hud_chrome.gd` (M), `ui/chrome/**` (M), `ui/theme/tokens.gd` (M), `ui/vitals/**` (M), `ui/minimap/**` (M), `ui/flyout/flyout_content.gd` (M) | modified | the user's own HUD work, named as such in this review prompt |
| `agent-runs/**`, `docs/building-creator/**` | untracked | report/plan paths, not source edits |

**No file outside BC1.1's grant is attributable to BC1.1.** No change to `project.godot`, `core/`,
`docs/CONTRACT-REQUESTS.md`, `data/`, or another lane's script. The `.uid` sidecars are engine
sidecars for the two granted files, which the grant allows. The report's claim "Nothing outside
the grant was written" (`report:20`) is consistent with the tree.

---

## 5. Gates — commands, real summary lines, exit codes

Run from the repo root on 2026-12-09 against the current working tree:

```text
$ bash scripts/check.sh
check: 257 scripts, 0 parse failures
check.sh: OK (project parse)
exit 0

$ bash scripts/test.sh bc11_shape
test_bc11_shape.gd              205 assertions, 0 failures
tests: 205 assertions, 0 failures
test.sh: OK
exit 0

$ bash scripts/test.sh
test_bc11_shape.gd              205 assertions, 0 failures
tests: 29363 assertions, 0 failures
test.sh: OK
exit 0

$ bash scripts/test.sh architecture
test_architecture.gd            478 assertions, 0 failures
tests: 478 assertions, 0 failures
test.sh: OK
exit 0
```

- The full-suite count is **29,363**, not the report's 29,331 (`report:188`). BC1.5's report says
  29,362. The tree is still being edited by parallel wave tasks, so this is a stale count, not a
  gate failure. The BC1.1 suite itself is exactly 205 assertions, matching the report.
- The full log contains `ERROR:` lines from negative-path tests in other suites (SaveService,
  CommandStack, EconomyManager, JSON parsing, and so on). They are expected test output; the
  runner exits 0 with 0 failures. No failure is attributable to BC1.1.
- Boot check (headless only, run by this review):
  `"$GODOT" --headless --path . --quit-after 120` → **exit 0**, empty stderr. This confirms the
  project boots with the new `class_name` registered. The report's windowed Vulkan boot smoke
  was **not re-run** by this review (it opens a window); the report's PASS there is plausible but
  not independently re-observed.
- The Studio-entry smoke remains the integrator's check; BC1.1 has no visual feature to view.

---

## 6. Real bugs

### 6.1 HIGH — the 1 cm face sample can land in a neighbouring block, so a block or wall is silently swallowed

Root cause: `_cycle_sample` (`ExteriorShapeKernel.gd:724-746`) always offsets the midpoint of the
longest half-edge by `SAMPLE_OFFSET = 0.01` (`:62`). `_classify_faces` then tests that point with
`_point_in_any_block` (`:604`, `:1149-1157`, boundary inclusive) and sets
`solid[index] = 1 if (in_block or walled)` (`:610`). The sample is never checked to lie inside the
face it is meant to classify. For the unbounded face of a block, and for the zero-area two-edge
face of a free-standing wall, the 1 cm offset can jump into a different block.

Reproduced with a scratch program (no project edits). All inputs are ordinary value dictionaries.

```text
Two 10 x 4 blocks, second at y = 4.0 + gap:
gap 0.002  -> area=40.0  components=1  loops=1  closed=true  issues=[]
gap 0.009  -> area=40.0  components=1  loops=1  closed=true  issues=[]
gap 0.010  -> area=40.0  components=1  loops=1  closed=true  issues=[]
gap 0.011  -> area=79.999995 components=2 loops=2 closed=true issues=[]

A 4 m full wall 0.6 mm to 9 mm south of a 4 x 4 block:
offset 0.0011 -> area=16.0 loops=1 closed=true open=0  summary[wall].buried=4.0
offset 0.005  -> area=16.0 loops=1 closed=true open=0  summary[wall].buried=4.0
offset 0.009  -> area=16.0 loops=1 closed=true open=0  summary[wall].buried=4.0
offset 0.011  -> area=16.0 loops=1 closed=false open=1 summary[wall].open=4.0
```

Failure scenarios:

1. **A 1 cm gap between two shells loses a whole block.** The result has one component, area 40,
   and `is_closed = true` with no issue. The DESIGN says "Keep disconnected components as distinct
   exterior polygons on the same story when valid" and "Commit only valid exterior geometry." The
   kernel reports a shell that is missing a 40 m² block as closed, so a consumer using `is_closed`
   as the commit gate will commit it.
2. **A free-standing full wall 1.1–9 mm from a block is reported as buried.** It is not in
   `open_spans`, has `source_summary.buried_length = 4.0`, and leaves `is_closed = true`. A garden
   wall or a wall drawn with free-angle placement next to a house simply disappears, and the
   player gets no warning.

The report's known gap 5 (`BC1.1.report.md:255-257`) mentions a "pocket narrower than about 2 cm"
and says it is "not reachable on the 0.25 m structural grid". That wording does not cover a whole
lost block, and the "not reachable" claim is an assumption: `RECT2` values are arbitrary floats,
the kernel does not snap, and `STRUCTURAL_GRID` is only published. A caller can pass 4.010. The
DESIGN also keeps existing free-angle geometry editable. This is a real, reachable defect.

Suggested fix (owner's choice): validate that the sample lies inside its face; for
`cycle_area <= 0` (unbounded/degenerate face) force air; or test a source midpoint for burial
instead of a fixed offset. Add regressions for a 10 mm block gap (two components, area ≈80,
closed), a 9 mm gap (two components), and a free wall 9 mm from a block (one open span, not
buried).

### 6.2 MEDIUM — the "1 mm weld" is a 1 mm quantization grid, not a tolerance

`WELD_TOLERANCE = 0.001` (`:56`), but `_node_index` (`:528-542`) keys nodes with
`roundi(point.x / 0.001)` and `roundi(point.y / 0.001)`. Two points 0.0004 m apart can round to
different cells; two points 0.0009 m apart can also round to different cells. `_split_points`
uses a true distance test (`:492-526`), so the two mechanisms disagree.

Reproduced with a four-wall 4 × 4 ring, east wall at `x = 4.0 + offset`:

```text
offset 0.0006 -> closed=false, loops=0, issues=open_wall:e, open_wall:s, no_envelope
offset 0.0004 -> closed=true,  loops=1, area=16.0016002655
```

Failure scenario: two drawn wall ends 0.6 mm apart (imported or free-angle geometry) are reported
as an open shell with `open_wall` and `no_envelope`, although the published 1 mm weld should close
it; at 0.4 mm the ring closes but takes one endpoint's coordinates, so the area is 0.0016 m² too
large. Two blocks 0.6 mm apart are also not welded (they are merged by the 1 cm sampling bug, which
masks the weld bug but gives the wrong result). The report's "welded at 1 mm" (`report:36`) is not
true in practice. Fix: use a neighbour-cell search (or snap each node to a shared representative)
and use the same tolerance for splitting and attribution; add a 0.6 mm and a 0.4 mm regression.

### 6.3 LOW — `issues` order depends on input order for invalid sources

`_normalize` iterates the raw `sources` at `:290` and appends `zero_area_block`,
`zero_length_wall`, `unknown_source_kind`, `bad_source` and `missing_source_id` immediately. The
canonical sort happens later at `:357-359`, and `compile` never sorts `issues`.

Reproduced:

```text
compile([z_bad, a_bad]) -> zero_area_block:z_bad, zero_area_block:a_bad
compile([a_bad, z_bad]) -> zero_area_block:a_bad, zero_area_block:z_bad
```

Failure scenario: two compiles of the same invalid geometry return different `issues` arrays, so a
snapshot diff or a HUD issue list changes for identical input. The report's "same result in any
input order" (`report:26`) is false for this case; the drawing signature test (`:426-450`) does not
compare `issues`. Fix: sort `issues` canonically (code, target_id, reason) before returning, or
emit normalization issues after the canonical sort; add a reversed-invalid-source test.

### 6.4 LOW — `source_summary` omits half walls and fences

`_summarize_sources(blocks, walls, ...)` is called at `:231`; the function (`:942-949`) seeds only
blocks and walls. Decorations are built at `:379` but never added. Reproduced with a block and a
fence: `source_summary.keys()` is `[&"b"]` and `has(&"f")` is false.

Failure scenario: `source_summary[&"fence_1"]` is null; a BC2.1 adapter that looks up every source
for provenance can null-deref or drop the fence, although the kernel promises "per source id"
(`report:93`). Fix: seed decorations with `kind`, `length`/`open_length` (and keep
`closes_envelope = false`), or document the exclusion clearly and point consumers at
`decorations`.

### 6.5 LOW — duplicate `open_wall` issues for one wall split by a crossing

`_open_spans` (`:992-1027`) appends one issue per open span, with the wall's id as `target_id`
(`:1023-1025`). Reproduced with two crossing walls: `open_wall:x1` twice, `open_wall:x2` twice,
`open_spans = 4`. Failure scenario: the HUD shows the same wall warning twice because the crossing
split it into two free-ended pieces. Fix: dedupe by source id, or emit one issue per source with
all free spans.

### 6.6 LOW/REPORT — the determinism test is not a whole-result comparison

`_drawing_signature` (`tests/test_bc11_shape.gd:77-97`) includes `area`, `is_closed`, loops, spans
and decorations. It omits `issues`, `source_summary`, `components`, `open_spans` and `bounds`. The
report calls it a "whole-signature comparison" (`report:173`). Failure scenario: the test stays
green while bug 6.3 flips `issues`, and the report's claim of full order-independence is not
pinned by the suite. Fix: compare the whole result (or at least sort and compare `issues`), and
describe the test accurately.

### 6.7 Notes, not bugs

- `source_summary.open_length` is geometric air-air length, not "unfinished work": a courtyard
  chord has `open_length = 6` while `open_spans = []` and `is_closed = true`. Consumers must use
  `open_spans`/`issues` for the commit state, not `open_length > 0`. The report does not define
  this difference; the API doc should. (No acceptance test pins the distinction.)
- No float money, no JSON save path, no `print()`, no unfrozen signature, no autoload or
  ServiceLocator key, and no `data/` Resource was introduced. Null handling in `_normalize`,
  `_as_vector2`, `_bounds_of`, `_containing_component` and the empty result is guarded.
- The internal `SourceEdge`/`EdgeSpan` classes are read-only in practice and are not part of the
  public API. The kernel is pure and has no state.

---

## 7. DESIGN.md seam check

| DESIGN seam | Kernel result | Match? |
|---|---|---|
| Geometry queries return exterior loops, courtyard loops, derived source-edge mappings, structured issues | `exterior_loops`, `courtyard_loops`, `spans[].sources` (`id`, `kind`, `side`, `t0`, `t1`), `issues` (`:238-266`, `:900-940`) | **Yes.** DESIGN does not prescribe different field names. `components` and `source_summary` are additions. |
| Issue record: stable code, severity advisory/blocking, player-readable reason, target identity | `{code, severity, reason, target_id}` (`:1180-1183`); severity is `&"advisory"` / `&"blocking"` | **Yes.** `target_id` is `&""` when no entity exists (point/unattributed), which is allowed by "if available". |
| Plan XZ, story-local elevation, stable IDs | XZ only; no elevation field; block/segment IDs preserved | **Yes for a one-story kernel.** BC2.1 must add the story-local elevation and story identity; the kernel does not claim them. |
| Derived wall identity for openings/attachments | `sources[].side` (0–3) and `t0..t1`; no separate StringName per derived block wall | **Boundary note, not a defect.** BC2.1 must define a composite key (for example `block_id:side`) for anchors. The mapping is deterministic. |
| Commit only valid exterior geometry | `is_closed` is the gate (`:253-260`) | **Undermined by bug 6.1:** a shell missing a 10×4 block is `is_closed = true`. Fix before BC2.1. |
| Courtyard remains open to the sky | Block-only courtyard pass `_block_courtyards:647-668`; wall chords never fill `_classify_faces:608-610`; test `:212-228` | **Yes.** The wall-only square inside a courtyard is a documented gap (§9.3); it stays air. |
| Half walls/fences never define an envelope | Decorations never enter the graph (`:105-113`, `:379`); `closes_envelope = false` | **Yes.** |
| HUD snapshot fields (`tab_id`, `story_id`, `issues`, …) | BC1.1 produces no snapshot; BC1.2/BC1.4 own it | **Not applicable.** No snapshot field is renamed or removed. |
| No new autoload / ServiceLocator key / `data/` Resource / input action | None introduced | **Yes.** `test_architecture` passes 478/0. |

No frozen signature, autoload, facade, `project.godot` key or `data/` type was changed. No
`docs/CONTRACT-REQUESTS.md` entry is needed. The report's "Contract requests: None" is correct.

**Seam mismatches to list:** only the `is_closed`/DISIGN commit-gate weakness from bug 6.1, and
the `source_summary` "per source id" doc error. Names/signatures otherwise match.

---

## 8. Report claims vs reality

### Accurate

- File list: 1,201-line kernel, 530-line test, 22 test methods, 205 assertions. Verified with
  `wc -l`, `grep -c '^func test_'`, and the 205-assertion test run.
- `check.sh`: 257 scripts, 0 parse failures; `test.sh bc11_shape`: 205/0; `architecture`: 478/0.
- Public API table, result keys, component fields, source-entry fields, issue codes and constants
  match the code (`:270-286`, `:238-266`, `:1180-1183`).
- Input/output examples: L shape (area 56, 7 spans), wing (area 40), courtyard (area 64, exact CW
  hole) match the tests and the code.
- "The shared edge is interior and is not a span", "a chord never fills a courtyard", "a half
  wall/fence never closes", "a wall inside a block is buried", "two identical walls are one span",
  "the block plus wing's block side is buried" — all match the code and tests.
- "Nothing outside the grant was written" — consistent with git attribution.
- The boot smoke command and the Studio-entry handoff are honest; Studio entry is NOT RUN with a
  precise integrator check.
- Known gaps 1–4 and 6–9 are accurate. Gap 5 is a partial disclosure (see below).

### False or overstated

1. **`report:26` — "Two calls with the same geometry return the same result in any input order."**
   False for `issues` with invalid sources; reversed input flips the issue order (§6.3). The
   drawing (loops/spans/area) is order-independent; the whole result is not.
2. **`report:36` — "welded at 1 mm".** False in practice at 0.6 mm; `_node_index` is a 1 mm
   quantization grid, and 0.4 mm gaps weld with coordinate drift (§6.2).
3. **`report:93` — `source_summary` "per source id".** False for half walls and fences; only
   blocks and walls are seeded (§6.4).
4. **`report:173` — "whole-signature comparison".** False; `_drawing_signature` omits `issues`,
   `source_summary`, `components`, `open_spans` and `bounds` (§6.6).
5. **`report:255-257` — known gap 5 understates the sample offset.** It says a "pocket narrower
   than about 2 cm could be misclassified" and "not reachable on the 0.25 m structural grid".
   The actual result is worse: two 10×4 blocks 1 cm apart become one component with area 40 (one
   block lost) and `is_closed=true`; a full wall 1.1–9 mm from a block is buried. The kernel
   accepts arbitrary floats and does not snap, so the grid argument is not a guarantee (§6.1).
6. **`report:188` — full suite 29,331 assertions.** The current run is 29,363 (BC1.5's report says
   29,362). This is a stale count from the parallel wave, not a false claim at the time; record
   the current number.

### `.done` verdict

`BC1.1.done` says `PASS`. That is consistent with "completed implementation and passing headless
gates": every named acceptance test passes and all three headless gates exit 0. It is **not** a
clean bill of health for the kernel: the high-severity near-gap defect is outside the named
fixtures, and the report's known gap 5 does not describe its consequence. The wave gate should not
consume this kernel in BC2.1 until bug 6.1 is fixed or the kernel rejects inputs closer than
2 cm with a blocking issue.

---

## 9. Windowed check

- The report's boot smoke (`GODOT_BIN=...; "$GODOT_BIN" --path . --quit-after 120`) is **not
  re-run** by this review. A headless boot (`--headless --path . --quit-after 120`) exits **0**
  with empty stderr, which confirms the class registers and the project boots.
- The Studio-entry smoke is correctly **NOT RUN** by BC1.1: this is a pure geometry kernel with
  no scene, HUD or Studio wiring. The integrator's exact check is in report §6: open the game,
  enter the existing Build/Studio entry, open a stock shell, orbit the camera, and confirm the
  shell renders and can be cancelled without a script error. The kernel is consumed by BC2.1, not
  by the current Studio.

---

## 10. Required actions before the wave gate

1. **Fix the 1 cm face-sampling defect (blocking).** Validate the sample is inside its face, force
   the unbounded/degenerate face to air (or test source midpoints for burial), and add regressions:
   - two 10×4 blocks 0.010 m apart → two components, area ≈80.0, closed;
   - a 4 m full wall 0.009 m from a 4×4 block → one open span, not buried;
   - a wall 0.011 m from a block → still open (control).
2. **Fix or constrain the weld.** Use a true 1 mm neighbour search (or snap nodes to a shared
   representative), keep `_split_points` and `_attribute` on the same tolerance, and test a 0.6 mm
   wall gap (closed) and a 0.4 mm gap (closed, area 16.0).
3. **Sort `issues` canonically** and add a reversed-invalid-source test; then the "any input order"
   claim is true.
4. **Include decorations in `source_summary`** (or fix the report/API doc) and **dedupe
   `open_wall` issues** by source id.
5. **Update the report:** "whole-signature" → "drawing signature"; source_summary scope; weld
   wording; full-suite count; expand known gap 5 to the observed two-block/near-wall cases.
6. **Re-run the gates** (`check.sh`, `test.sh`, `test.sh architecture`) after the fixes, then the
   integrator's windowed Studio smoke at the wave gate.

The report's core geometry (L, touching blocks, wing, courtyard, point contact, coincidence,
winding and canonical loops) is sound. The fixes above are in `systems/building_editor/` and
`tests/`, inside the same BC1.1 grant; no contract request is needed.
