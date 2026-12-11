# 10 — Agent Lanes, Handoffs & Wave Protocol

This is the skill an agent reads **first** and **last** in any parallel wave.

## 1. Lanes and file ownership

An agent may write only inside its lane's paths. Everything else is read-only, even if it is one
character.

| Lane | Key | Owns (write) | May read |
|---|---|---|---|
| Core | `C` | `core/`, `project.godot` (autoloads + input; **settings keys** only for P5.3), `tests/run_tests.gd`, `tests/TestCase.gd`, `tests/test_architecture.gd` | all |
| Terrain | `T` | `systems/terrain/`, `data/TerrainConfig.gd` | core, data |
| Roads | `R` | `systems/roads/`, `data/RoadProfile.gd`, `data/RoadNode.gd`, `data/RoadSegment.gd` | core, data |
| Zoning | `Z` | `systems/zoning/`, `data/ZoneParcel.gd` | core, data, RoadService facade |
| Building | `B` | `systems/building_editor/`, `data/WallSegment.gd`, `data/FloorData.gd`, `data/BuildingBlueprint.gd`, `data/BuildingInstance.gd` | core, data, TerrainService facade |
| HUD | `H` | `ui/**` (except the exceptions below), `assets/fonts/`, `assets/icons/` | core, data, service APIs via `ServiceLocator` — **never** `import` a systems script |
| Interaction | `I` | `systems/interaction/`, `ui/ToolOptionsBar.tscn`, `ui/CursorToolbar.tscn` | core, data, tool APIs |
| Metrics | `M` | `systems/metrics/`, `data/MetricConfig.gd` | core, facades |
| Utilities | `U` | `systems/utilities/`, `data/UtilityConfig.gd` | core, facades |
| Mobility | `V` | `systems/mobility/` | core, facades |
| Simulation | `S1` `S2` `S3` | `systems/sim/tier_a/` + `SimService.gd` (S1) · `systems/sim/tier_b/` (S2) · `systems/sim/sentiment/` (S3) · `data/AgentProfile.gd`, `data/Household.gd`, `data/ScheduleTable.gd`, `ui/CitizenCard.tscn` | core, facades |
| Assets | `A` | `assets/**` (except fonts/icons), `assets/CREDITS.md` | — |
| Planner | `P` | `data/community/**`, `systems/community/**` (geometry, generation, editing, pipeline, preview, site, commit and the session files — see `skills/12`), `tests/test_cp*.gd` | core, data, facades via `ServiceLocator` |

Exceptions to `H`'s ownership of `ui/**`, all assigned in the prompt that writes them:
`ui/ToolOptionsBar.tscn` + `ui/CursorToolbar.tscn` (lane `I`, P2.1), `ui/CitizenCard.tscn` (lane
`S3`, P4.3), `ui/scenario/**` (P5.1), `ui/economy/**` (P5.2), `ui/community/**` (lane `H`, CP1.5).
Everything else under `ui/` is `H`'s.

`data/` is shared by design: a data file belongs to the lane whose system consumes it, and each
prompt's Writes line names it. A **new** shared Resource that no prompt names needs a
CONTRACT-REQUEST — do not drop a new file into `data/` and hope.

Lane `S` splits into three sub-lanes in Wave 4. The split is **by path**, so the one-owner rule still
holds: S1 owns `tier_a/` and `SimService.gd`, S2 owns `tier_b/`, S3 owns `sentiment/`. P4.1 runs
first because S2 and S3 consume the `AgentTable` it defines; S2 and S3 then run together.

Two rules that resolve 90 % of collisions:

1. **The lane that owns the facade implements it.** `TerrainService` is lane T's file from Wave 1
   on, even though Wave 0 wrote the stub.
2. **Shared UI is owned by H, not by the lane that needs a button.** If lane Z wants a density
   slider in the flyout, it exposes a `ToolOption` — H renders it. Lane Z does not open `ui/`.

## 2. Wave protocol

### Pre-flight (the integrator, once per wave)

```bash
git status --porcelain          # must be clean
scripts/check.sh && scripts/test.sh
git tag wave-<n>-start
```

Then paste the wave's prompt for each lane into a separate agent, all at once, in this order:
facades first if the wave changes them, otherwise all in parallel.

### Per-agent brief (every prompt already contains this)

- lane key, wave number, prompt id;
- the two or three skills to read;
- the files you may create/edit;
- the acceptance command;
- "do not edit project.godot, core/, or another lane's files; append to
  `docs/CONTRACT-REQUESTS.md` instead".

### While running

- Agents commit nothing. The integrator commits per wave.
- An agent that finishes early does **not** pick up another lane's work. It writes its report and
  stops. Two agents in one lane is how files get clobbered.
- Blocked agent: write the blocker in the report, leave the tree compiling
  (`scripts/check.sh` must pass), and stop. A broken tree blocks four other agents.

### Integration gate (the integrator, once per wave)

```bash
scripts/check.sh
scripts/test.sh
scripts/test.sh architecture
# resolve CONTRACT-REQUESTS.md in one serial pass
# windowed smoke: the wave's feature visible, undo works
git add -A && git commit -m "wave <n>: <lanes>"
git tag wave-<n>-end
```

Gate failures are fixed **by the integrator or by re-running that lane with a bug report** — never by
patching around the failure in another lane.

## 3. `docs/CONTRACT-REQUESTS.md`

The only sanctioned way to touch a frozen signature. Format in contract §11. The integrator resolves
open CRs at the end of the wave, bumps `# v1` -> `# v2` at the top of
`skills/01-architecture-contracts.md`, and updates every call site in the same commit.

## 4. Report template (paste this at the end of every prompt run)

```markdown
## P1.2 — Roads: report
- Files created: <list>
- Files edited: <list>          (must all be in lane R)
- Tests added: <list>, all passing
- Commands run: scripts/check.sh (0), scripts/test.sh road_math (0)
- Visual check: windowed — <what you saw> (or: NOT RUN, because <reason>)
- Contract requests: CR-00X or "none"
- Known gaps: <honest list>
```

An agent that reports "done" without the command outputs has not finished. An agent that says
"tests pass" without having run them is worse than one that says "not run".

## 5. Review checklist (integrator, per lane)

- [ ] every file is inside the lane;
- [ ] no `ui/` -> `systems/` import; no `data/` -> `systems/` import;
- [ ] every new public function is typed;
- [ ] no `print()` outside `--dev` guards;
- [ ] no `float` money, no `JSON` save path;
- [ ] the lane's new tests exist, pass, and would fail if the feature were removed;
- [ ] the tool (if any) exposes `get_option_specs()` and the UI needed **zero** edits;
- [ ] undo reverses the change exactly once;
- [ ] the report lists real command output.

## 6. Model routing (per the project's `AGENTS.md`)

The pack is written to be runnable by local agents first. Escalate per the routing skill, not by
default:

| Prompt kind | Tier |
|---|---|
| scaffold, HUD widgets, CRUD-ish systems, tests, docs, CSS/theme work | **Tier 1 local** |
| road junction geometry, terrain volume maths, undo/replay determinism, save migration | **Tier 3** if a local attempt failed twice (name the failure) |
| a whole wave's implementation already specified here | **Tier 4** only if local agents are unavailable |

The prompt pack itself is the "precise spec" that §5 of the routing skill requires before any Tier 4
call. Escalating without a failing local attempt is a routing violation, not initiative.

## 7. Failure modes seen in practice

| Symptom | Cause | Fix |
|---|---|---|
| "my tests pass" but the tree is broken | agent tested its file only, not the suite | gate runs the full suite; report must show exit codes |
| two agents edited `project.godot` | both needed an autoload | autoloads are frozen in Wave 0; use `ServiceLocator` |
| merge conflict in `ui/` | a system lane "just added a button" | the system exposes a `ToolOption`; H renders it |
| undo undoes twice | command applied the cost in the tool *and* in `execute()` | cost lives only in `execute()` |
| geometry invisible from above | winding flipped (usually a hand-rolled `cross(...).y > 0`, which is backwards in Godot) | `Geom2D.ensure_upward()` + `Geom2D.faces_up()` first-triangle assert |
| frame time spikes every 10 ticks | Tier A work on the main thread | worker thread + accumulator (skill 06) |
| entities drift after reload | ids rebuilt from positions | `core/ids.gd`, stable ids, tested round-trip |

## 8. Verify

```bash
scripts/check.sh && scripts/test.sh && scripts/test.sh architecture
git status --porcelain          # integrator: expect only your own lane's files before committing
```
