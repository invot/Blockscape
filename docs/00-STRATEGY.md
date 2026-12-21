# Blockscape — Development Strategy

> **Current rule for every game mode**
> Community first, then lots, then buildings. Lots must fit within one community. Buildings only grow on lots or are placed inside lots using a lot design. Internal streets have exclusive frontage whenever present. There are no utilities in gameplay. [Current player and implementation rules](COMMUNITY-FIRST.md) take precedence over this historical plan.

**What this is:** the plan to build the V0.1 slice of the attached design document, structured so that
**up to five agents can work in parallel without colliding**, with a prompt pack (`.md`) you feed in
wave by wave and skill files (`.md`) the agents load on demand instead of bloating `AGENTS.md`.

**What this is not:** the game. Nothing has been implemented. The tree currently contains this plan,
twelve skills, the engine resolver scripts and an empty lane skeleton.

---

## 1. The read on the design doc

Two things in the document are genuinely strong and should be preserved verbatim:

1. **The HUD.** The mock is a coherent, shippable visual system — pearl-glass panels, 8-pip meters,
   three-module bottom bar, context flyout. It has exact tokens, exact radii, exact type sizes. Most
   design docs hand you a mood; this one hands you a stylesheet. We treat it as the source of truth for
   appearance and extract its 68 icons mechanically.
2. **The V0.1 technical spec.** `EditorCommand` / `CommandStack` / `RoadProfile` / `ZoneParcel` /
   `SitePrepCalculator` are the right primitives, with the right properties, in the right places. The
   prompt pack keeps those names.

Three things are wrong or under-specified, and the plan corrects them up front rather than discovering
them in Wave 3:

| Problem | Correction |
|---|---|
| "half-square-mile (~1,320 ft × 1,320 ft)" — 1,320 ft square is **1/16** of a square mile, not half | Canonical district is **400 m × 400 m** (the number the rest of the doc already uses) |
| "Godot 4.8 RC 2", with C# and GDExtension paths | Installed build is **4.8-beta3, standard (no .NET)**; no Mono editor, .NET SDK is 8.0 → **GDScript only, no GDExtension** |
| Three geometry/time claims that are wrong at the API level | `Curve3D` already bakes by arc length; polygon winding needs one definition rather than a camera convention; terrain clamp `0…80 m` makes water impossible |

Full list with evidence in `docs/04-DECISIONS-AND-RISKS.md` §4. Everything is a decision with a
default, not an open question.

## 2. What V0.1 actually is

A **400 m block you can author**, with no citizens:

1. Sculptable terrain with a real earthmoving cost.
2. A road tool whose junctions look deliberate at 45° and 90°.
3. Parcel zoning you can draw, fill from frontage, and de-zone.
4. An exterior building editor with a blueprint library and site-prep pricing.
5. The pearl-glass HUD, bound to live data, with working undo/redo.

**The V0.1 exit test** — one sentence, and the only acceptance criterion that matters:

> A new player can sculpt a hill, lay a T-junction, zone three parcels around it, draft a two-storey
> shop, place it on the graded lot, and undo all of it, without reading anything.

Everything in the doc's V0.2–V0.4 (utilities, metrics, citizens, scenarios) is planned as later waves
with the same shape, because the point of this plan is that the *method* survives the whole roadmap.

## 3. Method: spine first, then five verticals

The single most expensive failure mode in AI-assisted game work is **five agents building five
different ideas of the API**. So:

```
Wave 0   one agent, serially, builds the spine:
         autoloads · command pattern · facades (as stubs) · scene topology · theme · test harness
         ↓
Wave 1   five agents in parallel, one per vertical, all coding against the frozen contract:
         terrain · roads · zoning · buildings · HUD binding
         ↓
Wave 2   three agents where the verticals actually meet:
         interaction/tools · persistence · inspector/overlays
         ↓
Wave 3+  the doc's 0.2 -> 0.4, same recipe, three lanes at a time
```

Why only three lanes after Wave 1? Because that is where the real dependency boundaries are. Fanning
out to five agents on work that shares a dependency graph does not save time — it converts parallel
time into merge debt plus four agents blocked on one. Five is the ceiling, and Wave 1 is the only wave
that legitimately uses it.

The mechanism that makes Wave 1 possible is **stubs behind final signatures**. `TerrainService`
returns `height = 0` in Wave 0 and `RoadService` returns `[]`. Lane Z (zoning) and lane B (buildings)
code against those signatures from hour one; lane T and lane R replace the bodies behind them without
anyone's call site changing. Every lane also writes a test against the *stub* behaviour, so the
degraded path is proven rather than hoped for.

## 4. Waves and gates

| Wave | Version | Agents | Exit gate |
|---|---|---|---|
| 0 | spine | 1 (serial) | `check` + `test` green; windowed greybox with the full HUD chrome; undo/redo correctly disabled on an empty stack |
| 1 | 0.1 | **5** | all lane tests green; terrain + roads + parcels + a placed building coexist |
| 2 | 0.1 | 3 | the V0.1 exit test passes end to end |
| 3 | 0.2 | 3 | a parcel can be without power and the overlay says so |
| 4 | 0.3 | 1, then 2 | 1 200 agents at 60 fps; a citizen card explains its opinion |
| 5 | 0.4 | 3 | 3 scenarios playable to an objective; 60 fps at 1 200 agents |
| 6 | hardening | 2 | clean save/load across a version bump; export runs |

Prompt ids, per-prompt dependencies and acceptance filters live only in
`docs/02-PROMPT-PACK.md` §3 and §11. This table is the version view; one copy, so it cannot drift.

Each wave ends with the integrator gate in `skills/10-agent-lanes-and-handoffs.md` §2 and a tag:
`wave-0-start` … `wave-6-end`. A wave that fails its gate does not start the next one. This is the
only scheduling rule that has to be absolute.

## 5. Verification philosophy

Three levels, cheapest first, and **every prompt states which levels it owes**:

| Level | Command | Catches |
|---|---|---|
| Parse | `scripts/check.sh` | typos, type errors, missing symbols — seconds |
| Logic | `scripts/test.sh` | geometry, money, determinism, layer violations — under a minute |
| Pixels | windowed run (manual or `--write-movie`) | invisible-from-above winding, z-fighting, HUD legibility |

Headless cannot screenshot (verified: dummy renderer), so "it works" claims about visuals are always
human-checked. That limitation is stated in every visual skill rather than papered over.

Pure functions are the lever: all costing, all polygon work, all grading maths are static functions
taking no scene tree. That is what makes 80 % of this project testable in a headless run.

## 6. Scope discipline: what we cut, on purpose

| Cut | Why | Cost of adding later |
|---|---|---|
| Interior rooms / furniture | the doc already excludes it | high — would change the blueprint schema |
| Gable/hip roofs on concave footprints | roof generation on concave polygons is a week of work for a rare shape | medium, additive |
| 4K/8K textures | irrelevant at a 350 m camera, hurts VRAM and load time | low |
| Day/night cycle | not in the doc's V0.1 | low |
| Bridges/elevation above grade | only useful with a river network | medium |
| Traffic simulation | V0.2, and it needs the road graph stable first | high |
| Crosswalks, signals, stop signs | they only mean something once traffic exists (0.2) | low |
| 6 tuned scenarios | V0.4 tunes 3, stubs 3 | content only |

Every cut is listed again with its trigger in `docs/04-DECISIONS-AND-RISKS.md` §2.

## 7. Top risks, and what we do about them

| Risk | Likelihood | Mitigation baked into the plan |
|---|---|---|
| **Beta engine churn** breaks an API mid-project | medium | pin the binary; `scripts/godot.sh` is the only place a path exists; `4.7-stable` is the documented fallback; adapter layer where the API is new |
| **Five agents collide** on shared files | high if unmanaged | lane ownership table + `tests/test_architecture.gd` + `CONTRACT-REQUESTS.md` + integrator commits |
| **Glass shader** turns into a fill-rate or correctness sink | medium | P0.3 is a 1-day spike with a **mandatory flat fallback**; the HUD must look right without blur |
| **Road junctions** become a two-week rabbit hole | high | the 2D union + morphological closing recipe (skill 03 §4) with a disc fallback on failure; junction quality is gated by tests, not by taste |
| Terrain rebuilds stutter | medium | dirty-chunk rebuild + `flush_dirty()` budget of 4 chunks/frame |
| Agents invent APIs | high | skills name exact signatures; parse gate catches most drift in seconds |
| Scope creep into 0.2 during 0.1 | high | the V0.1 exit test is the only acceptance criterion; everything else is a follow-up note |
| Asset licensing debt | medium | `assets/CREDITS.md` is a test gate, not paperwork |

## 8. Effort model

23 prompts across 7 waves. The realistic shape, if you run one wave per working session:

| Wave | Prompts | Wall time (agent time, not human) |
|---|---|---|
| 0 | 4 serial | 1 long session — this is the slow wave, deliberately |
| 1 | 5 parallel | ~1 session; 5× the output of a serial wave |
| 2 | 3 parallel | ~1 session + integration |
| 3–5 | 3 × 3 | 1 session each |
| 6 | 2 | half a session |

Wave 0 is ~20 % of the prompt count and ~35 % of the value: it is the wave that makes every later
wave parallel. Do not compress it, and do not let an agent "improve" the contract while building it.

## 9. How to use this with me

1. Read `docs/02-PROMPT-PACK.md` §1–2 once (10 minutes) — the preamble and the wave map.
2. Run **P0.1 alone**. Do not parallelise Wave 0.
3. After each wave: run the gate yourself (`scripts/check.sh && scripts/test.sh`), look at the
   windowed build for 60 seconds, then commit.
4. Paste the next wave's prompts. For Wave 1, paste all five in one message so I fan them out.
5. When a prompt fails, send the report back with "P1.2 failed: <output>" — the pack is written so a
   single failing lane can be re-run without disturbing the others.

## 10. Open questions (defaults already chosen)

These do not block anything; each has a default in the docs, and changing one is a small edit:

1. **Engine** — stay on the installed `4.8-beta3`, or install `4.8-stable` when it lands and re-run the
   parse/test gates? *Default: stay on beta3; revisit at Wave 3.*
2. **Assets** — do you want the CC0 kits (Quaternius / Poly Haven / Kenney) imported for Wave 1, or is
   greybox acceptable until Wave 5? *Default: greybox, import at Wave 5, per skill 09 §6.*
3. **Scenario count** — 6 scenarios defined and 3 tuned, or all 6 tuned? *Default: 3 tuned + 3 stubs.*
4. **Save format** — `.tres` Resources (readable, diffable), or compressed `.res` (smaller, opaque)?
   *Default: `.res` for player saves, `.tres` for authored content.*
5. **Target platform** — Windows only for 0.1, or Windows + Linux export presets from day one?
   *Default: Windows now, Linux preset added in P5.3.*
6. **Currency glyph** — keep the `§` from the mock, or use `$`? *Default: keep `§`; it is one token.*

## 11. Definition of done for this plan

- [x] Every prompt names its lane, files, skills, tests and acceptance command.
- [x] Every cross-lane name exists in exactly one place (`skills/01-architecture-contracts.md`).
- [x] No prompt depends on an asset that has not been acquired yet.
- [x] No prompt requires more than 5 concurrent agents, and only Wave 1 uses 5.
- [x] Every "verify" step can actually run on this machine, today, with the installed engine.
