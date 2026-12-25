# Blockscape road building implementation plan

**10 waves · 47 copy-ready prompts · 4–5 agents per wave, including the integrator**

Start with [RB0.1, the baseline integrator](prompts/RB0.1.prompt.txt). Waves 0–9 are delivered and merged on `main`. Release closure checks, results and evidence are in [RELEASE.md](../../agent-runs/road-building/RELEASE.md); real user testing stays open for Jared.

**A player should be able to spend an evening just building roads.** From the title screen, open a ready-made district in Road workshop. Draw along a river, pull a new lane off the outside of a bend and run the evening peak. Select a queue to see which turn is holding it up. Try changing the signal or making a branch. Keep the version that works, then play on. In an existing district the same tools respect its budget, occupied lots and saves.

**The first edit should work without a tutorial.** Enter Roads directly over the map with the height of the land visible. Drag for a straight street. Pull its middle to bend it. Drag a plus outside a node along the street to widen it, or away to split off. The preview shows the actual taper, lane direction, length, affected parking and price. A short lane can end at a junction. A branch starts bending at the split marker and continues alongside the receiving lane. Choose **Merge into lane** to taper into it. Grid snap is optional.

| Read | What it settles |
|---|---|
| [Video field notes](FIELD-NOTES.md) | Timestamped observations from all four supplied links and selected videos from each channel. Includes the outside handles at 1:51 and the added Trafficity review. |
| [Surface atlas and geometry brief](SURFACES.md) | The 538 unique SVG candidates, exact example names, connection offsets, curvature, shallow curbs, parking and clean import tests. |
| [Player and simulation playbook](PLAYBOOK.md) | Gesture specification, draft and transaction model, traffic scoring, three challenge briefs and the release test matrix. |
| [Build-mode plan](../build-mode/README.md) · [Community Planner](../community-planner/README.md) | Existing ownership and handoffs for paths, buildings, frontage and adopted roads. |

## Launch order

| Wave | Agents | Start and resume |
|---|---:|---|
| [Wave 0 · Baseline and texture proof](#wave-0-baseline-and-texture-proof) | 4 | [RB0.1](prompts/RB0.1.prompt.txt) |
| [Wave 1 · Roads at street level](#wave-1-roads-at-street-level) | 5 | [RB1.1](prompts/RB1.1.prompt.txt) |
| [Wave 2 · Top-down planning and safe drafts](#wave-2-top-down-planning-and-safe-drafts) | 5 | [RB2.1](prompts/RB2.1.prompt.txt) |
| [Wave 3 · Curves that follow the hand](#wave-3-curves-that-follow-the-hand) | 4 | [RB3.1](prompts/RB3.1.prompt.txt) |
| [Wave 4 · Add a lane or peel it away](#wave-4-add-a-lane-or-peel-it-away) | 5 | [RB4.1](prompts/RB4.1.prompt.txt) |
| [Wave 5 · Streets beside occupied lots](#wave-5-streets-beside-occupied-lots) | 5 | [RB5.1](prompts/RB5.1.prompt.txt) |
| [Wave 6 · Upgrade an intersection in place](#wave-6-upgrade-an-intersection-in-place) | 5 | [RB6.1](prompts/RB6.1.prompt.txt) |
| [Wave 7 · Try the rush hour](#wave-7-try-the-rush-hour) | 5 | [RB7.1](prompts/RB7.1.prompt.txt) |
| [Wave 8 · A roads-only evening](#wave-8-a-roads-only-evening) | 4 | [RB8.1](prompts/RB8.1.prompt.txt) |
| [Wave 9 · Release and regression](#wave-9-release-and-regression) | 5 | [RB9.1](prompts/RB9.1.prompt.txt) |

Each wave section links to its plain-text assignments. Open the **C** prompt first, launch the other listed roles after its preflight, then resume the same C to integrate. **C/S** means the scenario assignment from [P5.1](../02-PROMPT-PACK.md). It is distinct from C.

## How to run the project

1. **Use maximum effort.** Set every task, integration, review, fix and retest to **max / ultra**, or the highest available equivalent. Only a genuinely trivial mechanical step may use lower effort. Record the reason. Follow [AGENTS.md](../../AGENTS.md) local-first routing. Effort does not authorize switching models. Use the local model's highest supported effort and report unsupported controls accurately.
2. **Start clean.** Use the accepted district revision, with this pack available. Keep other work intact. Do not race build-mode writers, stash their changes or commit their work. For a new wave verify `git status --porcelain`, the last accepted end tag at HEAD, the previous gate report and the resolved engine. Run the parse and full test gates before launching siblings. Record the starting SHA and tag `road-building-wave-N-start`. Check an existing tag before a retry and never force it.
3. **Use one owner per path.** C writes `agent-runs/road-building/wave-N/WAVE-HANDOFF.md` with exact grants, order, public records, fixture shapes and known blockers. C counts toward the **five parallel agents maximum**. No nested agents or overlapping waves. A smaller runtime may schedule lanes in batches. If only four sessions are available, run C and three independent owners first, then use a freed slot for the remaining owner. Keep C available throughout. Use the same owners for fixes. Never start extra reviewers alongside a full wave.
4. **Respect the contracts.** Read [lanes](../../skills/10-agent-lanes-and-handoffs.md) first and last, the [frozen API](../../skills/01-architecture-contracts.md) before editing, [engine rules](../../skills/00-engine-and-cli.md) and [verification](../../skills/08-testing-and-verification.md). Resolve uncovered paths before editing. The owner implements its facade. C alone records requests serially in [CONTRACT-REQUESTS.md](../CONTRACT-REQUESTS.md) with the next free ID, compatibility, callers, fallback and tests. Preserve frozen signatures. Approve additive seams before relying on them. Keep `core/` and `project.godot` with C.
5. **Finish the follow-ups.** The discovering agent performs and verifies every in-scope suggested next step, review fix and newly exposed regression. For another lane, send a reproducible case to C. C routes it to the owner and verifies the fix in the same wave. If a missing owner is needed, finish an active slot before scheduling a bounded repair under that lane's grant. Stay within five concurrent agents. Never close with a list of doable suggestions. A genuine external blocker keeps the gate open.
6. **Collect evidence.** Each lane publishes `RBn.k.interface.md` as soon as another lane can use it. Test on agreed fixtures while a provider is pending, then replace fakes for integration. Keep `RBn.k.report.md`, `RBn.k.evidence/` and a final one-line `RBn.k.done` in the wave folder. Record scope, actual commands, exits, assertion counts, captures, issues, follow-up dispositions and limitations. A missing or failed check is never PASS. Coordinate one windowed run at a time on scratch saves.
7. **Test the whole wave, commit it, then advance automatically.** C verifies every prompt and real cross-lane path on the combined tree. Run each focused filter again, the commands below and the wave's windowed exercise. Fix every failure, replace stale evidence and rerun the affected checks and whole gate. C writes `WAVE-GATE.md` with the starting revision and evidence before staging. Stage only reviewed wave paths and their required UID/import files. Inspect the staged diff, commit the wave, verify the end tag and clean status. The next wave starts only from that commit. Keep a failed wave open and keep working on recoverable failures. Never push or publish as part of this pack.

### Integration commands

Run from the root in Git Bash. Resolve the engine exclusively through `scripts/godot.sh`. Substitute the wave number for N. The per-prompt filters and visual exercise are additional gates.

```bash
bash scripts/check.sh
bash scripts/test.sh
bash scripts/test.sh architecture
bash scripts/test.sh contract
"$(bash scripts/godot.sh)" --path . -- --dev
```

Require exit 0 and a nonzero assertion count for each test invocation. Review the actual windowed result and undo. Only after the combined checks pass, stage the explicit reviewed paths with `git add -- <paths>`. Then run each command in order, stopping on failure.

```bash
git diff --cached --check
git diff --cached --stat
git diff --cached
git commit -m "road building wave N: accepted milestone"
git tag road-building-wave-N-end
git rev-parse HEAD
git rev-parse road-building-wave-N-end
git status --porcelain
```

Use the actual milestone in the subject. The two hashes must agree. Record the commit by end tag and in the handoff to the next wave. Avoid an extra bookkeeping change after the commit. If a commit succeeds but tagging fails, verify and tag that same commit on recovery.

## Starting points in this checkout

The research baseline was `cae99c1` with further build-mode edits in progress. Reinspect the accepted tree at RB0.1. Expect these details to change as other waves land.

| Existing behavior | Consequence for this plan |
|---|---|
| [RoadTool](../../systems/roads/RoadTool.gd) already offers Straight, Curve, Move end, Replace, Bridge and Map entry. It combines grid and road snapping and uses Shift for bulge adjustment. | Retain existing actions and saved profiles. Separate placement aids and make the bend directly draggable. Preserve user-selected settings on migration. |
| [RoadNetwork](../../systems/roads/RoadNetwork.gd) has preview planning, splits, revisioning, snapshots and a 45° ordinary join rule. [RoadSegment](../../data/RoadSegment.gd) stores sampled points and path-specific handles. | Extend the existing graph. Keep curve intent apart from tessellation and path metadata. Use dedicated shallow divergence geometry. |
| [RoadProfile](../../data/RoadProfile.gd) owns widths, a 0.15 m curb and lane count limits. [RoadProfileLibrary](../../systems/roads/RoadProfileLibrary.gd) defines built-ins. | The observed default street is 15.6 m wide including parking and sidewalks. Adding 3.4 m exceeds the observed 16.8 m cap. Show a legal parking conversion or a different location. A one-way ramp also needs real directed semantics. |
| [RoadMeshBuilder](../../systems/roads/RoadMeshBuilder.gd), [junction builder](../../systems/roads/RoadIntersectionBuilder.gd) and [road shader](../../systems/roads/road_surface.gdshader) already drape, trim and paint roads. [SitePreview](../../systems/building_editor/features/site/SitePreview.gd) draws separate stall pads. | Keep useful geometry and use one source of paint per patch. Check both curbside and off-street parking, path heights, site previews and placed buildings. |
| [TrafficSim](../../systems/mobility/TrafficSim.gd) models aggregate delay, [LaneGraph](../../systems/mobility/LaneGraph.gd) represents travel directions, and [StreetCircuit](../../systems/roads/StreetCircuit.gd) drives independent decorative loops. | Reuse routing and add a deterministic test mode for real queues. In a traffic test the visible line must come from the measured traffic. Never score decorative car density. |
| [ScenarioLibrary](../../systems/scenarios/ScenarioLibrary.gd) loads authored data. [Scenario tests](../../tests/test_scenarios.gd) pin the six original entries. | Extend the catalogue and preserve the original IDs and tests. Keep authored content separate from Resource-backed player saves. |

## Wave assignments

### Wave 0 Baseline and texture proof

Know which parts of the current district can be reused and demonstrate that Godot can display the supplied paint, paving and symbols.

C records the accepted build-mode state first. A supplies the visual sample, R identifies every surface producer, V measures the difference between vehicle decoration and actual route demand. Freeze the comparison fixtures before production work.

| Prompt | Lane | Assignment |
|---|---|---|
| [RB0.1](prompts/RB0.1.prompt.txt) | C | Capture the baseline and contracts |
| [RB0.2](prompts/RB0.2.prompt.txt) | A | Prove the standalone art in Godot |
| [RB0.3](prompts/RB0.3.prompt.txt) | R | Map every road and path producer |
| [RB0.4](prompts/RB0.4.prompt.txt) | V | Trace demand and traffic display |

**Windowed gate** — Open a saved district, draw and undo a road beside a path, inspect an existing junction, place parking and replay the same starting network. Compare the isolated test swatches to the supplied pieces. Record existing defects separately from regressions.

### Wave 1 Roads at street level

Replace raised-looking slabs and duplicated procedural paint with continuous, thin SVG-based roads, paths, sidewalks and parking across district and site views.

A publishes a tested recipe table first. R and B consume the same table. T and R agree on contact samples, terrain clearance and edge masks. C tests the combined scene and preserves authored surface semantics.

| Prompt | Lane | Assignment |
|---|---|---|
| [RB1.1](prompts/RB1.1.prompt.txt) | C | Verify a common surface contract |
| [RB1.2](prompts/RB1.2.prompt.txt) | A | Build the texture catalogue and masks |
| [RB1.3](prompts/RB1.3.prompt.txt) | R | Lay textured ribbons and curb returns |
| [RB1.4](prompts/RB1.4.prompt.txt) | T | Support the thin surface on slopes |
| [RB1.5](prompts/RB1.5.prompt.txt) | B | Match site stalls and paths to the street |

**Windowed gate** — Drive the SURFACES.md acceptance board through map-like overhead, oblique and street-height views. Follow a pedestrian path onto a sidewalk, move a driveway, park a car, alter the terrain and undo. Repeat with the original source folder unavailable to the game.

### Wave 2 Top-down planning and safe drafts

Selecting Roads opens a readable terrain map. Draw several streets, see the total, inspect the draft in 3D, and apply or discard it as one operation.

C settles draft lifetime and history with R before I binds the camera and H binds the actions. T provides elevation and grade data. Keep the planner and building editor's history ownership intact.

| Prompt | Lane | Assignment |
|---|---|---|
| [RB2.1](prompts/RB2.1.prompt.txt) | C | Own the draft lifecycle and transaction |
| [RB2.2](prompts/RB2.2.prompt.txt) | I | Switch projection and preserve input |
| [RB2.3](prompts/RB2.3.prompt.txt) | T | Show landform, water and grade |
| [RB2.4](prompts/RB2.4.prompt.txt) | R | Stage the road network and forecast |
| [RB2.5](prompts/RB2.5.prompt.txt) | H | Put the quote and map controls in reach |

**Windowed gate** — Start from a paused angled camera with an existing overlay. Enter Roads over a steep shoreline. Draw two streets, switch views, undo and redo one stroke, discard, then repeat and Apply. Check one charge, exact undo and restoration of camera, time and overlays.

### Wave 3 Curves that follow the hand

A first-time player can follow a shoreline, straighten an awkward bend and align the next block without a modifier tutorial.

R publishes curve evaluation and editable anchors. I owns pick order, modifiers and capture, H explains the winning snap. C handles persistence and combined gesture tests.

| Prompt | Lane | Assignment |
|---|---|---|
| [RB3.1](prompts/RB3.1.prompt.txt) | C | Protect geometry identity and history |
| [RB3.2](prompts/RB3.2.prompt.txt) | R | Fit and reshape continuous streets |
| [RB3.3](prompts/RB3.3.prompt.txt) | I | Separate free drawing from snapping |
| [RB3.4](prompts/RB3.4.prompt.txt) | H | Teach drawing on the map |

**Windowed gate** — Trace a shoreline without a grid. Drag a bend, append an S, snap the next end to an existing street, toggle grid for a side road, move the original bend, undo and reload. Check the silhouettes at two zoom levels.

### Wave 4 Add a lane or peel it away

An outside plus adds a lane on either side. It can continue, end or branch. The bend begins at the split marker. At a compatible road, Continue beside adds a full lane by default. Only Merge into lane creates a taper into an existing lane.

C and R agree on directed state and station remapping. V proves reachability. I resolves the gesture using R candidates and H draws the handles and alternatives. Safely block affected occupied sites until Wave 5 validates each dependency.

| Prompt | Lane | Assignment |
|---|---|---|
| [RB4.1](prompts/RB4.1.prompt.txt) | C | Make lane edits atomic |
| [RB4.2](prompts/RB4.2.prompt.txt) | R | Model tapers, exits and rejoining |
| [RB4.3](prompts/RB4.3.prompt.txt) | V | Route one-way branches and merges |
| [RB4.4](prompts/RB4.4.prompt.txt) | I | Make outside grips easy to hit |
| [RB4.5](prompts/RB4.5.prompt.txt) | H | Preview what the lane will change |

**Windowed gate** — Run the 120 m example in both directions. Shorten and widen a lane, then branch at 62 m. Check the approach stays parallel through the marker. First accept Continue beside and follow two independent lanes downstream. Repeat with Merge into lane and verify one inward arrow, a narrowing strip and one downstream lane. Repeat using clicks on a bend. Check routes, cost, undo, redo and reload for both choices.

### Wave 5 Streets beside occupied lots

Widen, convert parking or branch beside real sites while protecting homes, sidewalks, community streets and saved access.

R supplies interval and bay deltas first. Z checks the parcel, B checks each site, and P checks adoption and revision references. C enforces a combined decision and rollback. Reuse Wave 4's disclosure and action surface.

| Prompt | Lane | Assignment |
|---|---|---|
| [RB5.1](prompts/RB5.1.prompt.txt) | C | Coordinate a district-wide road change |
| [RB5.2](prompts/RB5.2.prompt.txt) | R | Turn parking into a usable lane |
| [RB5.3](prompts/RB5.3.prompt.txt) | Z | Keep frontage and access valid |
| [RB5.4](prompts/RB5.4.prompt.txt) | B | Preserve entrances and site parking |
| [RB5.5](prompts/RB5.5.prompt.txt) | P | Keep planner streets revisable |

**Windowed gate** — Upgrade a street with a driveway, accessible stall, locked entrance and community entry. Shorten the proposal to save a bay, approve a legal conversion and inspect the resulting parking count, path, entrance and frontage. Undo, reload and revise the community.

### Wave 6 Upgrade an intersection in place

Start from a working automatic crossing. Change priority, assign turns, tune signals, move a stop line or trade a junction for a compact roundabout.

R provides candidate arms, movement IDs and crossings. V validates turn legality and phase conflicts. I and H expose the shared edit. C verifies that changing topology preserves unrelated manually authored movements and occupied sites.

| Prompt | Lane | Assignment |
|---|---|---|
| [RB6.1](prompts/RB6.1.prompt.txt) | C | Make junction upgrades reversible |
| [RB6.2](prompts/RB6.2.prompt.txt) | R | Rebuild the junction without redrawing arms |
| [RB6.3](prompts/RB6.3.prompt.txt) | V | Give turn rules real consequences |
| [RB6.4](prompts/RB6.4.prompt.txt) | I | Pick and move junction details |
| [RB6.5](prompts/RB6.5.prompt.txt) | H | Make turns and phases readable |

**Windowed gate** — Convert a busy four-way to signals, add a protected left turn, move the stop line, inspect a crossing and swap to a roundabout. Try a too-small ring. Compare routing, undo and reload. Repeat on a skew T with an existing turn ban.

### Wave 7 Try the rush hour

Run the same traffic against the current and proposed layout. Follow a queue to its cause, change the draft and replay without changing the city.

V publishes deterministic results and display samples. C/S supplies the test schedule and run lifecycle. R renders measured traffic and H links the result to the map. C isolates live state and gates replay correctness.

| Prompt | Lane | Assignment |
|---|---|---|
| [RB7.1](prompts/RB7.1.prompt.txt) | C | Isolate the test from the district |
| [RB7.2](prompts/RB7.2.prompt.txt) | V | Measure queues and spillback |
| [RB7.3](prompts/RB7.3.prompt.txt) | R | Show the actual traffic test |
| [RB7.4](prompts/RB7.4.prompt.txt) | H | Let the player find the cause |
| [RB7.5](prompts/RB7.5.prompt.txt) | C/S | Schedule repeatable test trips |

**Windowed gate** — Run an identical morning peak twice, inspect the worst queue and its downstream exit, change a phase, replay at fast speed, compare, restore the earlier draft and cancel. Check the live district, time and balance are unchanged.

### Wave 8 A roads-only evening

Enter a free workshop or choose three replayable traffic problems from the existing catalogue. No zoning or unrelated progression gates stand between the player and a road.

C/S owns challenge content and the scenario panel under the P5.1 grant. H owns menu entry and hints outside that panel. V balances each schedule. C verifies completion, recovery and saves through the normal district flow.

| Prompt | Lane | Assignment |
|---|---|---|
| [RB8.1](prompts/RB8.1.prompt.txt) | C | Keep workshop, records and city saves separate |
| [RB8.2](prompts/RB8.2.prompt.txt) | C/S | Build the workshop and three challenges |
| [RB8.3](prompts/RB8.3.prompt.txt) | V | Prove multiple solutions per challenge |
| [RB8.4](prompts/RB8.4.prompt.txt) | H | Open directly into road play |

**Windowed gate** — Start from the title screen. Build freely and save, enter each challenge, watch its losing baseline, try two different winning strategies, undo, retry and continue in free build. Confirm none of the original scenarios changed.

### Wave 9 Release and regression

Verify the entire road-building experience on the accepted integrated district and resolve every issue surfaced by the run.

C schedules serial windowed checks and owns the compatibility matrix. R profiles geometry, V audits simulation, I checks real inputs and H reviews visual hierarchy and discoverability. Return findings to their owners within the same gate.

| Prompt | Lane | Assignment |
|---|---|---|
| [RB9.1](prompts/RB9.1.prompt.txt) | C | Run the complete release gate |
| [RB9.2](prompts/RB9.2.prompt.txt) | R | Stress curved geometry and surface coverage |
| [RB9.3](prompts/RB9.3.prompt.txt) | V | Audit traffic accuracy and replay cost |
| [RB9.4](prompts/RB9.4.prompt.txt) | I | Test input across modes and displays |
| [RB9.5](prompts/RB9.5.prompt.txt) | H | Review first use and visual clarity |

**Windowed gate** — Complete the first minute and the full PLAYBOOK acceptance matrix on the integrated build. Repeat a saved legacy district edit, all three challenges, a workshop reload and an unmodified ordinary scenario. Compare new captures with the baseline and recheck the clean export.

## Release decision

Use the [acceptance matrix](PLAYBOOK.md#5-acceptance-beyond-the-unit-suite) and [surface board](SURFACES.md#acceptance-board). Record the exact tested commits and any genuine limitations in the release handoff. A green parser alone cannot certify a playable intersection. The last wave also needs its own tested commit and verified end tag.
