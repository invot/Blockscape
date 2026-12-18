**Usability pack: fifteen prompts in five waves.** The contract is [PLAN.md](PLAN.md). §3 is frozen
for the pack, and §1 maps every audit finding (F1–F21) to the task that fixes it. Waves 0 and 4 are
single serial tasks. Waves 1 and 2 run five tasks in parallel, and wave 3 runs three. Every task in a
wave has its own write grant, and no two grants overlap.

## Running a wave with Freebuff

The procedure is the same as the Community Planner pack's. Every chat, including checkers and fixers,
runs at **Ultra** effort.

1. Tag `usability-wave-<n>-start`. Make `agent-runs/usability/wave-<n>/`.
2. Open one Freebuff chat per prompt in the wave, at most five at once. Set the effort slider to
   **Ultra** and check that the folder chip reads Blockscape / main / Local. Then send a short
   message: `Do the task in docs/usability/prompts/UX1.3.prompt.txt exactly. Start every command with
   cd /d/projects/Blockscape.`
3. Wait for each `wave-<n>/<id>.done`. Each task writes `<id>.report.md` next to it.
4. **Check:** run `bash agent-runs/usability/mkcheck.sh <n> <id>` for each task. Send each generated
   `<id>.check.prompt.txt` to a fresh Ultra chat, and wait for `<id>.check.done`.
5. **Fix:** for each check that says ISSUES, write `wave-<n>/<id>.fix.prompt.txt`. Name the bug, the
   file and line, and the failing scenario. Keep the original task's write grant. Send it to a fresh
   Ultra chat, then re-run the check.
6. **Gate:** run `bash scripts/check.sh`, `bash scripts/test.sh` and
   `bash scripts/test.sh architecture`, and all three must exit 0. Run the wave's windowed check
   below. Commit by explicit path (never `git add -A`) and tag `usability-wave-<n>-end`.

Freebuff opens new chats in `D:/projects/Blockscape-creator`. Every prompt carries the checkout rule,
which keeps the work on `main` in `D:/projects/Blockscape`.

## Wave map

| Wave | Prompt | Lane | Gate before the next wave |
|---|---|---|---|
| 0 | [UX0.1 Seams: notices, settings keys, save slots and autosave](prompts/UX0.1.prompt.txt) | Integrator · serial | Every PLAN §3 seam exists and is tested. A `notice_posted` message shows as a plain toast. Autosave writes after 5 minutes of unsaved play. |
| 1 | [UX1.1 Game menu and save safety](prompts/UX1.1.prompt.txt) | H (+ scenes) | All five pass. Esc opens the game menu. Quit, Load and window close ask before discarding work. Save slots are listed. Right-drag pans and keeps the tool. Delete is instant with Undo. Toasts can be dismissed, paused, opened and replayed. No error message shows a code or "not ready". A building with no power or water says so and offers to connect. |
| 1 | [UX1.2 Mouse, Esc, Delete and camera settings](prompts/UX1.2.prompt.txt) | I | |
| 1 | [UX1.3 Notices: dismiss, Undo, Show me, history](prompts/UX1.3.prompt.txt) | H · toasts | |
| 1 | [UX1.4 Messages in player words](prompts/UX1.4.prompt.txt) | R, Z, T, B, I · props, S · scenarios | |
| 1 | [UX1.5 Utility status on buildings](prompts/UX1.5.prompt.txt) | U + B · BuildingInstance | |
| 2 | [UX2.1 Readable chrome: labels, keys, meters, clock](prompts/UX2.1.prompt.txt) | H · chrome | All five pass. Every visible mode name is Terrain. Every button names its key. Meters show numbers. Settings has Controls, Camera, Accessibility and Autosave. Commit needs no ticks. The minimap shows the district. No "coming in" text remains. |
| 2 | [UX2.2 Catalog names, Controls page, new settings](prompts/UX2.2.prompt.txt) | H · flyout content | |
| 2 | [UX2.3 Planner review and tips](prompts/UX2.3.prompt.txt) | H · ui/community | |
| 2 | [UX2.4 A useful minimap](prompts/UX2.4.prompt.txt) | H · minimap | |
| 2 | [UX2.5 Hide the unfinished, colour-blind overlays](prompts/UX2.5.prompt.txt) | H · inspector, overlays, creator | |
| 3 | [UX3.1 Getting-started checklist](prompts/UX3.1.prompt.txt) | H (+ Main) | All three pass. A new player can reach a placed, connected building by following the checklist alone. Zone tints follow the palette. A scenario opens on its brief. |
| 3 | [UX3.2 Colour-blind zone tints in the world](prompts/UX3.2.prompt.txt) | P · preview, Z | |
| 3 | [UX3.3 Scenario brief and goals](prompts/UX3.3.prompt.txt) | ui/scenario | |
| 4 | [UX4.1 Release: invariants, docs, new-player walkthrough](prompts/UX4.1.prompt.txt) | Integrator · serial | All gates are green. CONTROLS.md, the README and CHANGELOG match the game. The walkthrough runs with screenshots. |

## Windowed checks per wave

- **Wave 0:** post a notice from the debugger console and see it as a toast. Set autosave to 2
  minutes with a test override, make an edit, wait, and see `autosave.res` change and "Autosaved"
  appear.
- **Wave 1:** Esc with no tool armed opens the menu. Make an edit, then Quit to menu: the prompt
  appears, and Cancel keeps you in the district. Close the window with unsaved work: the prompt
  appears. Right-drag pans with the road tool still armed. Delete a building: it goes at once, and
  Undo brings it back. Place a building on an unconnected lot: the inspector says "Not connected", and
  the action connects it.
- **Wave 2:** at 1280×720 and 1920×1080, hover every top and bottom button and read its label and
  key. Meters show numbers. Commit a planned community without ticking anything. The minimap shows
  roads and lots, and a click on it moves the camera.
- **Wave 3:** run a new sandbox as a first-time player using only the checklist. Switch the palette
  and see zones and overlays change. Start each scenario and read its brief.
- **Wave 4:** run the full walkthrough in UX4.1.

## Lane notes

- `ui/HUDRoot.gd` and `ui/HUDRoot.tscn` have one owner per wave. UX1.1 owns them in wave 1, UX2.1 in
  wave 2 and UX3.1 in wave 3. Other tasks mount nothing new on the HUD root.
- `ui/flyout/flyout_content.gd` belongs to UX2.2 alone. Wave 1 tasks do not edit it.
- `scenes/Main.gd` is edited by UX0.1, UX1.1 (the Load branch only) and UX3.1, in different waves.
- The integrator is the only writer of `docs/CONTRACT-REQUESTS.md` during a wave.
