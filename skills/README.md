# Blockscape — Skill Index

Skills are the project's long-form technical memory. `AGENTS.md` stays short and points here;
each prompt in `docs/02-PROMPT-PACK.md` names the **two or three** skills its lane needs.

**Rule: read your skills before writing code, not after.** A prompt that says `skills: 03` means
read `skills/03-*.md` in full before the first edit, and re-read the "Verify" section before
reporting done.

## The set

| # | Skill | Read it when you touch |
|---|-------|------------------------|
| 00 | [Engine & CLI](00-engine-and-cli.md) | anything — the pin, the commands, GDScript style, verified gotchas |
| 01 | [Architecture & Contracts](01-architecture-contracts.md) | any new file; all autoload APIs, signals, command pattern, lane rules |
| 02 | [Terrain](02-terrain.md) | `systems/terrain/`, heightmap, sculpting, water, site prep |
| 03 | [Roads & Geometry](03-roads-geometry.md) | `systems/roads/`, splines, cross-sections, junctions, meshes |
| 04 | [Zoning & Parcels](04-zoning-parcels.md) | `systems/zoning/`, polygons, frontage fill, overlays |
| 05 | [Building Editor](05-building-editor.md) | `systems/building_editor/`, walls, roofs, blueprints, placement |
| 06 | [Simulation & Agents](06-simulation-agents.md) | `systems/sim/`, crowds, schedules, sentiment, multimesh |
| 07 | [HUD & Pearl Glass](07-hud-pearl-glass.md) | `ui/`, theme, glass shader, exact tokens from the mock |
| 08 | [Testing & Verification](08-testing-and-verification.md) | `tests/`, anything you claim works |
| 09 | [Assets & Pipeline](09-assets-and-pipeline.md) | `assets/`, imports, CC0 sourcing, licensing ledger |
| 10 | [Agent Lanes & Handoffs](10-agent-lanes-and-handoffs.md) | the start and end of every parallel wave |
| 11 | [Tools & Input](11-tools-and-input.md) | `systems/interaction/`, placement, cursors, ghosts, raycasts |
| 12 | [Community Planner](12-community-planner.md) | `systems/community/`, `data/community/`, plan geometry, seams |

## How skills stay small

- One topic per file. If a skill passes ~200 lines, split it, don't pad it.
- Facts, paths, signatures and gotchas only. No motivation, no restating the GDD.
- Every skill ends with a **Verify** block: the exact command that proves the skill's claims
  still hold on the pinned engine. Re-run it when you edit the skill.
- Anything engine-version-specific carries the probe date it was verified against.

## Where the truth lives

| Question | Authoritative file |
|---|---|
| What are we building, in what order, and why? | `docs/00-STRATEGY.md` |
| What exactly is the API between lanes? | `skills/01-architecture-contracts.md` |
| Which prompt do I run next, and what does it own? | `docs/02-PROMPT-PACK.md` |
| How do five agents work at once without colliding? | `docs/03-AGENT-PLAYBOOK.md` |
| Why is the engine pinned / why GDScript / why no Terrain3D? | `docs/04-DECISIONS-AND-RISKS.md` |
| What did the design doc get wrong? | `docs/04-DECISIONS-AND-RISKS.md` §4 |
