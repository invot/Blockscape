**HUD v2: nine prompts in five waves.** The contract is [PROPOSAL.md](PROPOSAL.md) (§8 is frozen
for the pack). Waves 0, 2, 3 and 4 are single serial tasks. Wave 1 runs five tasks in parallel with
disjoint write grants.

Run each wave the same way as the Community Planner pack (`docs/community-planner/README.md`,
"Running a wave with Freebuff"). Use `bash agent-runs/hud-v2/mkcheck.sh <wave> <id>` for the
reviewer prompts, tag `hud-v2-wave-<n>-start` / `-end`, and commit by explicit path.

## Wave map

| Wave | Prompt | Lane | Gate before the next wave |
|---|---|---|---|
| 0 | [HV0.1 Mode order, keys, Community authoring, community-first step gate](prompts/HV0.1.prompt.txt) | Integrator · serial | Keys 1-4 are Build, Community, Terrain, Settings. The lot tool works in Community. Planner steps after Access need an entry. |
| 1 | [HV1.1 HUD regions](prompts/HV1.1.prompt.txt) | H | All five pass. Regions docked at three resolutions. Rectangle and circle outlines draw. No sliver lots, grouped advisories. No floating cursor toolbar. Labels readable. |
| 1 | [HV1.2 Polygon, rectangle and circle outline tools](prompts/HV1.2.prompt.txt) | P · area editing | |
| 1 | [HV1.3 Sliver lots, grouped advisories, no internal ids](prompts/HV1.3.prompt.txt) | P · lots and commit | |
| 1 | [HV1.4 Tool strip support, retire the cursor toolbar](prompts/HV1.4.prompt.txt) | I | |
| 1 | [HV1.5 Planner labels and lot preview](prompts/HV1.5.prompt.txt) | P · preview | |
| 2 | [HV2.1 Column catalog, collapse rule, gating](prompts/HV2.1.prompt.txt) | H · serial | Every mode's tree matches PROPOSAL §2. A new sandbox shows only Community > Plan live. |
| 3 | [HV3.1 Planner in the columns, pending quote, grouped review](prompts/HV3.1.prompt.txt) | H · serial | The full plan-to-commit flow runs inside the catalog. |
| 4 | [HV4.1 Release: invariants, docs, walkthrough](prompts/HV4.1.prompt.txt) | Integrator · serial | All gates green, walkthrough screenshots, save and reload identical. |

## Not in this pack

World fences (Terrain), driveways and sidewalks (Build > Access), and water need their own systems
and design first. The catalog does not show those categories until they exist, except Water, which
shows a one-line placeholder.
