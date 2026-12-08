# 01 — System Map & Runtime

How the pieces fit, what runs at what rate, and where state lives. **API details are not here** —
they are frozen in `skills/01-architecture-contracts.md`. This file is the map; that file is the law.

## 1. Module map

```
                         ┌─────────────────────────────┐
   ui/  (lane H, I, S)   │ HUD · flyout · inspector    │  presentation only
                         └──────────────┬──────────────┘
                                        │ signals, service reads
                         ┌──────────────▼──────────────┐
   systems/ (T R Z B M U V S I) │ authoring + simulation     │
                         │  terrain · roads · parcels  │
                         │  buildings · metrics · sim  │
                         └──────────────┬──────────────┘
                                        │ calls, commits
                         ┌──────────────▼──────────────┐
   core/ (lane C)        │ commands · economy · grid   │  services & maths
                         │ clock · selection · tools   │
                         └──────────────┬──────────────┘
                                        │ reads
                         ┌──────────────▼──────────────┐
   data/                 │ Resources: profiles, parcels│  serialisable truth
                         │ blueprints, agents, configs │
                         └─────────────────────────────┘
```

Dependency direction is strictly downward. The arrow from `ui/` to `systems/` does not exist —
that is the rule `tests/test_architecture.gd` enforces.

## 2. Single source of truth

| State | Owner | Everyone else |
|---|---|---|
| Time, speed | `GameClock` | listens to `hour_changed` / `sim_tick` |
| Treasury | `EconomyManager` | never keeps a local copy |
| Heights | `TerrainCanvas` (via `TerrainService`) | samples, never caches past a revision bump |
| Road graph | `RoadNetwork` (via `RoadService`) | queries, caches on `road_network_changed` |
| Parcels | `ParcelManager` (locator `&"parcels"`) | reads, never mutates |
| Placed buildings | `BuildingRegistry` (locator `&"buildings"`) | reads |
| Selection / hover | `SelectionService` | listens |
| Active tool + options | `ToolService` | renders `get_option_specs()` |
| Overlays on/off | `OverlayService` | listens |
| Agents | `AgentTable` (locator `&"sim"`) | reads aggregates |

**Rule:** if two modules hold the same number, one of them is a cache and must carry the revision it
was computed from (`get_revision()`). A cache without a revision is a bug that appears three waves
later as "the number is stale until I move the camera".

## 3. Five loops

| Loop | Rate | Where | Work |
|---|---|---|---|
| **Input** | event-driven | `InteractionController` (inside `WorldViewport`) | raycast → tool → hover pick (throttled 30 Hz) |
| **Edit** | per gesture | any `ToolBase` | build one `EditorCommand`, commit via `CommandStack` |
| **Sim** | 20 Hz fixed | `GameClock` -> `sim_tick` | clock advance, utility flow, traffic (0.2+), agents (0.3+) |
| **Render** | 60 fps | engine | `MultiMesh` transforms, glass blur (only when dirty) |
| **HUD refresh** | 10 Hz + signals | `ui/` | meters, treasury, date, minimap |

Nothing in `ui/` runs in `_process`. HUD widgets update on signals or on a 10 Hz timer; a widget that
redraws every frame is a bug in review.

The rates are **real-time**. A speed multiplier changes how much game time each 20 Hz step advances
(18 s × speed), never the step rate, so Tier A's 2 Hz / every-10-ticks cadence stays 2 Hz at 3x and
the performance budgets do not move with the speed setting.

### Sim tick ordering (fixed, do not reorder)

```
1. GameClock advances (respecting speed; paused = no advance)
2. utilities settle      (0.2+)   — needs the network as built
3. traffic step          (0.2+)   — reads the road graph only, never utilities
4. agents step           (0.3+)   — needs metrics + routes
5. economy tick          (0.4)    — taxes/maintenance accrue per in-game hour
6. emit hour_changed     (last, so every system has already updated)
```

Economy last is deliberate: an hourly tax tick must see the hour's activity, not the previous hour's.

## 4. The edit loop (why undo works)

```
pointer gesture
   └─> ToolBase builds a command with a *before* snapshot and a cost
        └─> CommandStack.commit(cmd)
             ├─ cmd.execute()      -> mutate world + EconomyManager.deduct()
             ├─ push onto undo stack, clear redo
             └─ emit command_committed / stack_changed
                  ├─ HUD updates the treasury + undo button
                  ├─ ParcelManager/RoadNetwork mark caches dirty
                  └─ SaveService marks the session dirty
```

Consequences the prompts rely on:

- A tool never writes to a service directly. If it does, undo cannot see it.
- A command never emits its own signals. The stack does, after success.
- A refused command (`execute() == false`) leaves *no* trace: no stack entry, no signal, no money moved.

## 5. The three seams that stay stubs during Wave 1

Wave 1 runs five lanes in parallel against a spine that does not yet have their neighbours.
That works because three facades are **defined but deliberately dumb** in Wave 0:

| Facade | Wave 0 behaviour | Replaced in |
|---|---|---|
| `TerrainService` | `height = 0`, analytic ray/plane hit | P1.1 |
| `RoadService` | empty arrays, `{}` from queries | P1.2 |
| `ServiceLocator.get_service(&"parcels")` | `null` | P1.3 |

Every lane writes at least one test against the *stub* behaviour (empty roads, flat terrain, null
service) so the degradation path is proven, not assumed. That single habit is why five agents can
work without a dependency-ordered queue.

## 6. Startup / shutdown order

```
_ready:  EventBus -> GameClock -> GameState -> EconomyManager -> GridManager
         -> CommandStack -> SelectionService -> ToolService -> OverlayService
         -> ServiceLocator -> SaveService -> TerrainService -> RoadService
Main:    build World, camera, HUD; register scene-owned services (lane roots self-register);
         then load the scenario (if any)
_exit:   services unregister from ServiceLocator; workers joined; timers stopped
```

A service that registers in `_ready()` must unregister in `_exit_tree()`, or the next scene reload
in the same process (tests do this constantly) reads a dangling node.

## 7. Memory and scale envelope (0.1)

| Thing | Count | Representation |
|---|---|---|
| Terrain chunks | 64 | `MeshInstance3D` + `ArrayMesh` |
| Road segments | ≤ 600 | data + one merged mesh per material |
| Parcels | ≤ 800 | `Resource` + one overlay mesh |
| Buildings | ≤ 1 500 | `Resource` (instance) + one mesh per blueprint type |
| Props | ≤ 4 000 | `MultiMesh` |
| Agents (0.3) | 200–1 200 visible | `MultiMesh` |
| Nodes total | < 3 000 | the point of the whole design |

## 8. What is deliberately absent in 0.1

No interiors, no furniture, no citizens, no traffic simulation, no scenarios, no audio mix, no
day/night cycle, no save thumbnails, no mod support, no multiplayer, no localisation. Every one of
those is a later wave or a documented non-goal (`docs/04-DECISIONS-AND-RISKS.md` §5).

## 9. Verify

```bash
scripts/test.sh architecture     # the module map is enforced, not documented
scripts/test.sh contract         # sources of truth are registered and reachable
```
