**27 copy-ready prompts in seven waves.** Each wave runs at most five Freebuff tasks at once. Every
prompt includes the shared brief, dependencies, a disjoint write grant, tests, acceptance checks and
reporting. Waves 0 and 6 are single serial integrator tasks. Waves 1-5 run five tasks in parallel.

The planner is drawn, generated and adjusted entirely on the player's machine with deterministic
geometry. There is no AI and no network. Its flow follows Cities: Skylines II with the Placemaker mod
(draw an area, get streets and lots, grab anything, commit), using Blockscape's own HUD and art.

## Files

| File | What it is |
|---|---|
| [DESIGN.md](DESIGN.md) | The contract: player decisions, controls, algorithms, schemas, seams, invariants and release scenarios. Read it once before launching. |
| [SPEC.md](SPEC.md) | The original *Community & District Master-Planner Specification*. DESIGN.md §4 lists where the repo overrides it. |
| [prompts/](prompts/) | One `.prompt.txt` per task. |
| [`agent-runs/community-planner/mkcheck.sh`](../../agent-runs/community-planner/mkcheck.sh) | Writes a reviewer prompt for any finished task. |

## Before you start

1. **Finish or park the Building Creator pack first.** CP2.3 (roads), CP2.4 (zoning) and CP4.3
   (zoning and building) write files that Building Creator waves 4-6 also write. Never run a CP wave
   while a BC wave is in flight. Wave 1 here only creates new paths, so it can run between BC waves on
   a clean tree.
2. Start from a clean checkout with green gates. The protocol in `skills/10` §2 applies, with tags
   `planner-wave-<n>-start` and `planner-wave-<n>-end`. Commit or stash the current uncommitted HUD
   work before Wave 0.
3. Run **CP0.1 alone**. It reserves the lane, the `Main.LANE_ROOTS` entry, the ServiceLocator keys,
   the `P` key and every cross-lane seam. That way no mid-wave contract request blocks a later wave.

## Running a wave with Freebuff

1. Make `agent-runs/community-planner/wave-<n>/`.
2. Open one Freebuff chat per prompt in the wave, at most five. Set effort to **Ultra**, check the
   folder chip reads Blockscape / main / Local, and send a short message pointing at the file:
   `Do the task in docs/community-planner/prompts/CP1.3.prompt.txt exactly.`
3. Wait for each `wave-<n>/<id>.done`. Each task writes `<id>.report.md` next to it.
4. **Check:** run `bash agent-runs/community-planner/mkcheck.sh <n> <id>` for each task. Send each
   generated `<id>.check.prompt.txt` to a fresh Freebuff chat, and wait for `<id>.check.done`.
5. **Review and fix:** read the check files. For each real bug, write a short
   `wave-<n>/<id>.fix.prompt.txt` that names the bug, the file and line, and the failing scenario, and
   send it to Freebuff. Fix prompts keep the original task's write grant.
6. **Gate:** the integrator runs `bash scripts/check.sh`, `bash scripts/test.sh` and
   `bash scripts/test.sh architecture`, resolves any contract requests serially, runs the wave's
   windowed check below, commits by explicit path (never `git add -A`) and tags the wave.

## Wave map

| Wave | Tasks | Gate before the next wave |
| --- | --- | --- |
| [0. Reservations](#wave-0) | 1, serial | Gates green. CRs resolved. The game boots without the planner scene. |
| [1. Kernels](#wave-1) | 5 | All five kernels pass their tests. The fake-session HUD shows windowed. |
| [2. Spine](#wave-2) | 5 | `P` in Community mode opens the planner. A fixture plan previews over the terrain with a live quote. The alley profile draws. Parcel batches round-trip. |
| [3. Hands-on editing](#wave-3) | 5 | Draw an area, accept an entry, pick a pattern, drag a street, place lots by hand, add alleys and a gap, carve a zone. All six HUD steps are live. |
| [4. Commit and world fit](#wave-4) | 5 | Release scenario 1 commits, undoes and redoes exactly. A house on an alley lot faces its garage to the alley. A second community snaps to the first. Presets apply. |
| [5. Revise, feel and proof](#wave-5) | 5 | Scenario 4 revises safely. Guides and labels feel smooth. Performance budgets are reported. The QA fuzz passes. |
| [6. Release](#wave-6) | 1, serial | All four release scenarios pass through the normal UI, plus save and reload. |

<a id="wave-0"></a>

## Wave 0 - Reservations

| Prompt | Owner | Requires |
| --- | --- | --- |
| [CP0.1 Reserve the planner lane, keys and seams](prompts/CP0.1.prompt.txt) | Integrator · serial | Clean baseline |

<a id="wave-1"></a>

## Wave 1 - Kernels

All five are independent and share only the schemas in DESIGN.md.

| Prompt | Owner | Requires |
| --- | --- | --- |
| [CP1.1 Community plan data model and save format](prompts/CP1.1.prompt.txt) | P · plan data | CP0.1 |
| [CP1.2 Arc-edge boundary kernel, clamping and snapping](prompts/CP1.2.prompt.txt) | P · geometry | CP0.1 |
| [CP1.3 Deterministic street network synthesis](prompts/CP1.3.prompt.txt) | P · streets | CP0.1 |
| [CP1.4 Block extraction, gap-free lot tiling and re-flow](prompts/CP1.4.prompt.txt) | P · lots | CP0.1 |
| [CP1.5 Community Planner HUD shell](prompts/CP1.5.prompt.txt) | H | CP0.1 |

<a id="wave-2"></a>

## Wave 2 - Spine

CP2.1 and CP2.2 meet at the preview pipeline seam: the session loads the pipeline by path, and the
tests use a fake.

| Prompt | Owner | Requires |
| --- | --- | --- |
| [CP2.1 Planner root, tool, session, history and registry](prompts/CP2.1.prompt.txt) | P · session | CP1.1, CP1.2, CP1.5 seam |
| [CP2.2 Preview pipeline, blueprint overlay and live quote](prompts/CP2.2.prompt.txt) | P · preview | CP1.1-CP1.4 |
| [CP2.3 Road batch planning, alley profile and draft sampler](prompts/CP2.3.prompt.txt) | R | CP0.1 |
| [CP2.4 Community lot fields, parcel batches and overlay styling](prompts/CP2.4.prompt.txt) | Z | CP0.1 |
| [CP2.5 Custom zone carving and zone layouts](prompts/CP2.5.prompt.txt) | P · zones | CP1.2, CP1.4 |

<a id="wave-3"></a>

## Wave 3 - Hands-on editing

Editing modules plug into the session's `EDIT_MODULE_PATHS`, so none of these prompts edit the session.
CP3.3 owns the lot kernel this wave, and CP3.4 reports kernel changes instead of making them.

| Prompt | Owner | Requires |
| --- | --- | --- |
| [CP3.1 Draw and sculpt the area, entries and zone shapes](prompts/CP3.1.prompt.txt) | P · area editing | CP2.1, CP1.2 |
| [CP3.2 Drag, draw and reshape streets with the angle guard](prompts/CP3.2.prompt.txt) | P · street editing | CP2.1, CP2.2, CP1.3 |
| [CP3.3 Lot brush, lot lines, merge, split and freeform lots](prompts/CP3.3.prompt.txt) | P · lot editing | CP2.1, CP2.2, CP1.4 |
| [CP3.4 Gaps, walk-throughs, rear alleys and garages](prompts/CP3.4.prompt.txt) | P · gaps and alleys | CP2.1, CP2.2, CP1.4, CP2.3 |
| [CP3.5 Planner panels wired to the live session](prompts/CP3.5.prompt.txt) | H | CP1.5, CP2.1, CP2.2 |

<a id="wave-4"></a>

## Wave 4 - Commit and world fit

CP4.3 has an approved dual grant (Z and B). Check the Building Creator BC6.2 report first: if growth
staging has not landed, CP4.3 leaves the growth hook ready and reports it as pending.

| Prompt | Owner | Requires |
| --- | --- | --- |
| [CP4.1 Validation gates and the atomic commit command](prompts/CP4.1.prompt.txt) | P · commit | Waves 1-3 |
| [CP4.2 Existing roads, external links and neighbouring communities](prompts/CP4.2.prompt.txt) | P · site | Waves 1-3 |
| [CP4.3 Lot access, garage orientation and growth rules](prompts/CP4.3.prompt.txt) | Z + B · lot access | CP2.4, Wave 3 |
| [CP4.4 Review, commit confirmation, drafts and community overview](prompts/CP4.4.prompt.txt) | H | CP3.5 |
| [CP4.5 Original starter presets](prompts/CP4.5.prompt.txt) | P · presets | Waves 1-3 |

<a id="wave-5"></a>

## Wave 5 - Revise, feel and proof

CP5.5 writes tests only. It reports bugs to their owning prompt ids, and you turn them into fix
prompts before Wave 6.

| Prompt | Owner | Requires |
| --- | --- | --- |
| [CP5.1 Revise and delete committed communities, drafts and protection](prompts/CP5.1.prompt.txt) | P · revise | Wave 4 |
| [CP5.2 Snapping guides, dimensions, magnetism and motion](prompts/CP5.2.prompt.txt) | P · feel | Wave 4 |
| [CP5.3 Incremental regeneration and threading hardening](prompts/CP5.3.prompt.txt) | P · performance | Wave 4 |
| [CP5.4 HUD polish, onboarding and player docs](prompts/CP5.4.prompt.txt) | H | Wave 4 |
| [CP5.5 Cross-system invariants, fuzzing and save safety](prompts/CP5.5.prompt.txt) | QA | Wave 4 |

<a id="wave-6"></a>

## Wave 6 - Release

| Prompt | Owner | Requires |
| --- | --- | --- |
| [CP6.1 Ship the planner through normal entry points](prompts/CP6.1.prompt.txt) | Integrator · serial | CP5.1-CP5.5 and their fixes |

## What the player gets

- **Area:** click points, close the shape, curve any edge with one handle (true arcs, clamped so they
  never fold), and snap to roads and neighbouring communities.
- **Access:** suggested road entries appear where the area meets existing streets. Bike and walk
  entries can be added too.
- **Streets:** Grid, Curving, Courts or Mixed, with four big sliders, Vary and presets. Every
  junction is 45 degrees or more. Every node and street can be dragged, drawn or deleted.
- **Lots:** they tile every frontage edge to edge. The lot brush, lot-line drags, merge and split,
  and freeform lots all re-flow the neighbours live, and manual lots stay pinned.
- **Gaps and alleys:** green gaps, walk-throughs and easements, plus rear alleys per block or
  everywhere. Alley lots default to garages facing the alley.
- **Zones:** residential, commercial, park and civic, each with its own layout.
- **Commit:** one exact quote, one charge and one undo entry. Revisions protect built lots.
