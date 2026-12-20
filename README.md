# Blockscape

Blockscape is a district builder: one 400 m × 400 m city block that you author from the ground up.
You sculpt the terrain, lay roads, zone lots, design buildings, connect utilities and watch the
district's citizens, traffic, budgets and civic metrics react.

The game is written in strongly typed GDScript for **Godot 4.8-beta3** (standard build, no C#).
It targets Windows. It is in development: development waves 0 to 6 and the usability pack (waves 0
to 4) are in the tree. There is no shipped binary (see [Export](#export)).

## Run it

You need Git Bash and the pinned engine. `scripts/godot.sh` finds the engine; no code
hardcodes an engine path.

```bash
# Print the engine path that will be used
bash scripts/godot.sh

# Play (the window stays open until you close it)
"$(bash scripts/godot.sh)" --path .

# Boot, render 60 frames and exit. This is the form used for smoke checks.
"$(bash scripts/godot.sh)" --path . --quit-after 60
```

The main scene is `res://scenes/Main.tscn`. Godot engine flags go before `--`; user arguments go
after it.

## Test it

The exit code is the gate. `scripts/test.sh` prints `tests: N assertions, 0 failures` and exits 0
only when the suite ran and passed. The first run of a fresh checkout also builds Godot's class
cache, which takes about 10 seconds.

```bash
# Parse every script (seconds)
bash scripts/check.sh

# Run every headless test
bash scripts/test.sh

# Run one test file by name fragment
bash scripts/test.sh assets_credits
bash scripts/test.sh architecture
```

The asset ledger is a build gate: `tests/test_assets_credits.gd` walks `assets/` and fails when a
file has no credit row in `assets/CREDITS.md` or its pack's own `CREDITS.md`.

Headless tests prove logic. They cannot render pixels, so visual checks use a windowed run or
`--write-movie`. The wave reports record which visual checks ran and which did not.

## What is in the tree

| Path | What it owns |
|---|---|
| `core/` | Autoloads: event bus, clock, state, money (int cents), grid, undo stack, selection, tools, overlays, save service |
| `data/` | Resources and content: parcels, roads, buildings, scenarios, schedules, sentiment curves |
| `systems/` | Terrain, roads, zoning, building editor, interaction, utilities, metrics, mobility, simulation, scenarios, economy |
| `ui/` | Pearl-glass HUD, flyout, inspector, minimap, settings, scenario and economy cards |
| `scenes/` | `Main.tscn` and its world shell |
| `assets/` | Fonts, Tabler icons, generated road textures, audio (licensing ledger inside) |
| `music/` | Bundled music (CC-BY-4.0, attribution required) |
| `scripts/` | Engine resolver and the gates: `check.sh`, `test.sh`, `godot.sh` |
| `tests/` | Headless suite, one file per lane or feature |
| `docs/` | Strategy, architecture, prompt pack, decisions and the contract-request inbox |
| `skills/` | The rules each lane must follow, one file per topic |
| `agent-runs/` | Wave history: prompts, reports, reviews and probe scripts |

`agent-runs/` is the wave history source. It holds the prompt, the agent report and the review for
each prompt of each wave. An empty `agent-runs/.gdignore` stops Godot from importing and parsing
the folder; it is documentation, not game code. Waves 0 and 1 ran before this folder existed, so
their record is the git history and `docs/02-PROMPT-PACK.md` §4–5.

## Wave history

| Wave | Date | What landed | Record |
|---|---|---|---|
| 0 | 2026-12-08 | Engine pin, 13 autoloads, command stack, facades, world shell and camera, pearl-glass HUD chrome | `docs/02` §4, git history |
| 1 | 2026-12-08 | Terrain, roads, zoning, building editor, HUD binding | git history, `docs/02` §5 |
| 2 | 2026-12-08 | Interaction and tool framework, save/load, inspector, overlays, minimap | `agent-runs/wave2/` |
| 3 | 2026-12-08 | Utilities, metrics fields, mobility and traffic flow | `agent-runs/wave3/` |
| 4 | 2026-12-08 | Statistical agents, visible crowds, sentiment and the citizen card | `agent-runs/wave4/` |
| 5 | 2026-12-09 | Six scenarios, municipal economy, settings, performance pass, audio hooks, export presets | `agent-runs/wave5/` |
| 6 | 2026-12-09 | Test hardening (P6.1) and this documentation set (P6.2) | `agent-runs/wave6/` |
| Usability 0–4 | 2026-12-17 to 2026-12-20 | Game menu and save safety, notices, plain messages, readable chrome, catalog and settings, planner review and tips, minimap, getting-started checklist, colour-blind zone tints, scenario brief, release invariants | `agent-runs/usability/` |

The last recorded gate before the usability pack (wave 5) was **22,264 assertions, 0 failures**. The
usability wave 3 full gate ran **62,314 assertions, 0 failures**
(`agent-runs/usability/wave-3/gate/full-test.log`); the wave 4 close-out runs the full suite again.
Run `bash scripts/test.sh` for the current number. `CHANGELOG.md` has one entry per wave and one
for the usability pack.

Cross-lane API changes are tracked in `docs/CONTRACT-REQUESTS.md`. At the usability pack close-out,
the file has 23 entries under `## Open` and 61 under `## Resolved` (the CR-000 format example is
excluded). An entry under `## Open` is still a request; `## Resolved` holds closed entries with
their resolution. The contract version is v1.

## Known limitations

These are taken from the wave reports. Each one is a real gap, not a disclaimer.

- **No playable export.** The 4.8-beta3 export templates are not installed on this machine, so
  the export command fails and no binary is shipped. `export_presets.cfg` has Windows and Linux
  presets. See [Export](#export).
- **No human hand-driven play-through is recorded.** The usability release walkthrough drives the
  real UI at 1280×720 from the title screen to a living district and saves 30 screenshots
  (`agent-runs/usability/wave-4/UX4.1.walkthrough.md`), but it makes world edits through the same
  managers the tools call, not pointer drags. Clicking a walking citizen and judging overlay
  colours over the greybox remain unplayed by a human.
- **A citizen cannot be picked with the mouse.** No pick tier exists for agents. The citizen card
  opens when a citizen selection is published; the Follow action works.
- **Art is greybox.** No CC0 model kits are imported. Crowd bodies are capsules and billboards;
  road surfaces are generated textures.
- **Pollution is in the overlay dropdown only.** Its provider is registered and the field draws on
  the map, but the top-right strip has six toggles and no room for a seventh at 1280×720.
- **Scenarios enforce only the `no_industrial` constraint.** `max_road_segments` is authored data,
  not enforced. Starting a scenario clears the district by design.
- **Utility demand is attached by the utility tool, not by a building.** A newly placed building
  draws no power, water or sewage until its lot is connected. The inspector says "Not connected"
  for each missing service and offers **Connect water and power**; placing a utility source and
  line by hand is free.
- **Insolvency is published, not applied.** The economy publishes a 60 % service level and shows
  it in the report, but no other system reduces its output yet.
- **Agents walk straight lines.** They do not follow the sidewalk graph. There are no vehicles,
  signals or crosswalks; those are 0.2 scope by design.
- **Save limits.** Undo history is not saved, and a load clears it. Saves are named slots
  (`save-1`, `save-2`, …) plus a separate autosave slot; **Save** writes the current slot or the
  first free one, **Save as new** always adds a slot, and **Load…** lists them with **Load** and
  **Delete**. Autosave runs every 5 minutes by default while there are unsaved changes (Off, 2, 5
  or 10 minutes in **Settings > Game**). Quit to menu, Quit to desktop, Load… and closing the window
  ask **Save / Don't save / Cancel** when there is unsaved work. Continue on the title screen loads
  the newest save.
- **Audio was not listened to.** The cues are generated placeholders (CC0). Tests count playback
  and check the players, not the mix. Bundled music is CC-BY-4.0, the one licence outside the
  CC0/MIT/OFL rule for assets, and it needs attribution.
- **Performance numbers are narrow.** They come from an empty district and a synthetic reference
  block: about 1.8 ms per frame with V-sync off and 260 draw calls. 1,200 walkers were seen only
  in the Tier B developer harness, not in the shipped scene. Terrain-paint frame time is not
  measured.
- **Windows only, no gamepad, no localisation, no mod support.** These are V0.1 non-goals in
  `docs/04-DECISIONS-AND-RISKS.md` §2.

## Export

The presets are ready; the templates are not. This command needs the 4.8-beta3 export templates:

```bash
"$(bash scripts/godot.sh)" --headless --path . --export-release "Windows Desktop" build/blockscape.exe
```

On this machine it exits 1 with `No export template found at the expected path:
.../export_templates/4.8.beta3/windows_debug_x86_64.exe`. **No `build/blockscape.exe` exists.**
Install the 4.8-beta3 templates for the pinned engine, run the command again, and the preset writes
`build/blockscape.exe` (git-ignored). A Linux preset is also defined; it is untested. Do not claim a
release build until the command exits 0 and the binary launches.

## Documentation

- `CONTROLS.md` — the player key map, notices, saving and settings.
- `CHANGELOG.md` — one entry per wave and one for the usability pack.
- `docs/usability/PLAN.md` — the usability pack contract and the status of findings F1–F21.
- `agent-runs/usability/` — wave reports, screenshots and the release walkthrough.
- `assets/CREDITS.md` — every asset's source and licence. `assets/audio/CREDITS.md` covers the
  audio pack.
- `skills/01-architecture-contracts.md` — the frozen cross-lane API. Read it before any edit.
- `docs/04-DECISIONS-AND-RISKS.md` — decisions, risks and what the design document gets wrong.
- `docs/CONTRACT-REQUESTS.md` — requested changes to the frozen API.
- `skills/10-agent-lanes-and-handoffs.md` — lane ownership, wave protocol and the report template.
