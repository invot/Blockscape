# UX4.1 new-player walkthrough — 1280×720

A first-time-player walkthrough of the real `scenes/Main.tscn` at 1280×720, with 30 real
screenshots. Every menu, button, mode switch, setting, toast, prompt, save, load, delete, undo,
palette change, autosave and scenario brief is the real UI. World edits that a pointer gesture
would make (draw a community, draw a lot, place a cottage, place utility sources) call the same
managers the tools call, because synthetic SubViewport drags are not player input.

- **Run:** `"$(bash scripts/godot.sh)" --path . --resolution 1280x720 res://agent-runs/usability/wave-4/UX4.1.walkthrough.tscn`
- **Isolation:** `APPDATA` and `LOCALAPPDATA` pointed at empty temp folders, so `user://` started
  with no saves and no settings.
- **Probe:** `agent-runs/usability/wave-4/UX4.1.walkthrough_probe.gd` (scene wrapper
  `UX4.1.walkthrough.tscn`; a `-s` main-loop script compiles before the autoload globals exist).
- **Log:** `agent-runs/usability/wave-4/UX4.1.walkthrough.log` — `WALKTHROUGH SUMMARY checks=133
  failures=0`, `SHOTS 30`, exit 0. Window `(1280, 720)`, viewport `(1280, 720)`, display `Windows`.
- **Screenshots:** `UX4.1.01-title.png` … `UX4.1.30-scenario-goals.png`, all 1280×720.

## 1. Title → Sandbox, defaults → Create

**Screenshots:** `UX4.1.01-title.png`, `UX4.1.02-sandbox-setup.png`, `UX4.1.03-sandbox-start.png`

The title screen shows **Blockscape**, the tagline, and Sandbox, Scenario, Builder, Quit. Sandbox
opens **New sandbox** with Map size 400 × 400 m, House lots Standard · 18 × 28 m, Biome Meadow ·
Flat, South edge Road with traffic, **Plant gardens on lots automatically** and **Unlimited
funds** both on, **Create sandbox** and **Back**. Create loads the real `Main.tscn`.

What a new player sees on the first frame of the district:

- The view panel (top left), the tool strip (top centre), money and time (top right), the map and
  four mode buttons (bottom left), the catalog (bottom middle) and the status meters (bottom
  right).
- The **Start here** checklist with five steps: Plan a community, Draw lots, Place a building,
  Connect water and power, Press play. None is ticked. Each row has **Show me**; the card has ×
  and **Hide for good**.
- The catalog is open on **Build > Lots** (the free-build sandbox start), with **Build homes**.
- The sandbox guide card says "Start with a street" / **Draw residential street** with **Hide**.

**Finding (open, CR-086):** the guide card and the checklist show two different first moves at
once ("Start with a street" vs "Plan a community"). The checklist's **Show me** is the path this
walkthrough follows; the guide card is hidden by its own **Hide** button.

## 2. Follow the checklist through every step

**Screenshots:** `UX4.1.04-show-me-plan.png` … `UX4.1.12-checklist-done.png`

1. **Show me** on Plan a community switches to Community, opens Community > Plan and arms the
   community planner (`04-show-me-plan.png`). A community named Maple Court is recorded; step 1
   ticks (`05-step1-community.png`).
2. **Show me** on Draw lots opens Community > Lots and arms the lot tool
   (`06-show-me-lots.png`). A 24 × 28 m residential lot is recorded; step 2 ticks.
3. **Show me** on Place a building switches to Build, opens Build > Buildings
   (`07-show-me-building.png`). A stock cottage is placed on the lot; step 3 ticks
   (`08-building-placed.png`).
4. **Show me** on Connect water and power switches to Community, opens Community > Services
   (`09-show-me-services.png`). A substation, water tower and compactor are placed near the lot
   and the building's lot is connected. The lot status reads power, water and sewage all true;
   step 4 ticks (`10-utilities-connected.png`).
5. **Show me** on Press play presses play (`11-show-me-play.png`). Fast-forwarding to the demand
   hour moves residents in: the sim has 2 agents and `GameState.population` is 2 (CR-081).
   Step 5 ticks, the checklist shows "You're set. Explore the other tools any time." and fades
   (`12-checklist-done.png`).

## 3. Check the minimap and the flyout

**Screenshots:** `UX4.1.13-minimap-popover.png`, `UX4.1.14-flyout-terrain.png`

- The minimap draws the lots, the community outline and the building (drawn layers: grid, parcels,
  communities, roads, buildings, frustum). Hovering opens the larger map popover
  (`13-minimap-popover.png`).
- The **Terrain** mode button switches to Terrain; the catalog opens with the drawer title
  **Terrain** and Terrain > Roads shows the road thumbnails (`14-flyout-terrain.png`).

## 4. Make an edit, Esc → Quit to menu → Cancel

**Screenshots:** `UX4.1.15-edit-made.png`, `UX4.1.16-game-menu.png`, `UX4.1.17-unsaved-prompt.png`

A park lot is committed through the command stack; the district is marked unsaved
(`15-edit-made.png`). With no tool armed, **Esc** opens the centred **Game menu** with Resume,
Save, Save as new, Load…, Settings, Quit to menu and Quit to desktop (`16-game-menu.png`). **Quit
to menu** opens the **Unsaved changes** prompt: "You have unsaved changes. Save before you
continue?" with **Save**, **Don't save** and **Cancel** (`17-unsaved-prompt.png`). **Cancel**
closes the prompt and keeps the district open.

## 5. Save, Save as new, then Load… the first slot

**Screenshots:** `UX4.1.18-saved.png`, `UX4.1.19-save-as-new.png`, `UX4.1.20-load-list.png`,
`UX4.1.21-loaded.png`

- **Save** writes the first free named slot `save-1` and posts "Saved to Sandbox — <time>"
  (`18-saved.png`).
- **Save as new** writes `save-2` and never overwrites `save-1` (`19-save-as-new.png`).
- **Load…** opens **Load game** with both saves newest first (`save-2`, `save-1`), each row with
  **Load** and **Delete** (`20-load-list.png`). Loading the first row loads `save-2`, posts
  "Game loaded" and leaves the district clean (`21-loaded.png`).

## 6. Delete a building and Undo from the toast

**Screenshots:** `UX4.1.22-delete-undo-toast.png`, `UX4.1.23-after-undo.png`

With the Terrace House selected, one **Delete** press removes it at once, clears the selection and
closes the inspector card. The notice reads "Removed Terrace House." with **Undo** and **Show me**
(`22-delete-undo-toast.png`). Pressing **Undo** restores the building under its own id
(`23-after-undo.png`).

**Finding fixed in UX4.1:** before the fix the inspector card for the removed building stayed on
screen next to the "Removed …" notice. `HUDRoot` now clears the selection when the selected
building is removed (`_on_building_removed_selection`), and `tests/test_ux41_release.gd` locks it.

## 7. Switch the palette

**Screenshots:** `UX4.1.24-settings-palette.png`, `UX4.1.25-palette-world.png`

Settings > Accessibility shows **Colour palette** with four choices. Picking the second
("Red-green, green weak") writes `deuteranopia`, and the live minimap palette follows
(`24-settings-palette.png`). Back in the district the zone tints use the new palette
(`25-palette-world.png`).

**Finding (open, CR-083):** at 1280×720 the third Accessibility card (Tips, with **Show tips
again**) is cut off at the right edge of the catalog band. The row's right chevron scrolls it into
view and the button works, but the cut-off card reads as broken.

## 8. Wait for an autosave and see the notice

**Screenshot:** `UX4.1.26-autosaved.png`

The autosave interval is shortened to 2 minutes for the run through the settings hook. With
unsaved work, the autosave tick writes the autosave file, posts **Autosaved**, and keeps the work
marked unsaved (`26-autosaved.png`).

## 9. Close the window with unsaved work and choose Cancel

**Screenshot:** `UX4.1.27-window-close-prompt.png`

The window close request opens the same **Unsaved changes** prompt (`27-window-close-prompt.png`).
**Cancel** closes it, keeps the district open, and the HUD still owns the window close request.

## 10. Start a scenario and read its brief

**Screenshots:** `UX4.1.28-scenario-list.png`, `UX4.1.29-scenario-brief.png`,
`UX4.1.30-scenario-goals.png`

Quit to menu → **Don't save** returns to the title screen. **Scenario** lists the six scenarios
(`28-scenario-list.png`). **Quiet Residential Haven** starts the real `Main.tscn` and opens on its
brief: the name, the story, the goals, the enforced rule ("No industrial zones") and **Start**
(`29-scenario-brief.png`). Play is held in MODAL while the brief is open; the checklist stays
hidden. **Start** closes the brief and resumes play; the goals panel stays top left with
"0 / 2 goals complete", both goal rows with progress bars, and **Brief** and **Scenarios**
(`30-scenario-goals.png`).

## Findings

Fixed in UX4.1:

- The inspector card stayed on screen for a removed building (step 6).
- Player-visible banned text: the headless quit toast, the planner host refusal strings, the
  creator host status line and the gardens checkbox label.
- CR-078: `SaveService` no longer answers player save ids while the HUD owns them; the HUD
  detach/reconnect bridge is gone.
- CR-079: confirmed the accepted §250-per-missing-service hookup fee is in place.
- CR-080: `FlyoutContent.GOTO_SERVICES` exists and the checklist uses it.
- CR-081: `SimService` mirrors the live agent count into `GameState.population` (step 2, step 5:
  agents 2, population 2).

Open (filed in `docs/CONTRACT-REQUESTS.md`):

- **CR-082:** `docs/hud-v2/PROPOSAL.md` still names Landscape and tick-to-acknowledge Review.
- **CR-083:** Settings > Accessibility wide cards clip **Show tips again** at 1280×720 (step 7).
- **CR-084:** removing a prop or a road leaves its inspector card on screen (the building case is
  fixed).
- **CR-085:** `Convex decomposing failed!` prints to stderr four times during the walkthrough
  (planner bind); stderr only, nothing breaks.
- **CR-086:** a new sandbox shows two different first moves at once (step 1).

## Verdict

**PASS.** A new player can go from the title screen to a living district using only on-screen
guidance: the checklist's five **Show me** steps, the minimap, the catalog, the game menu, named
saves, the unsaved prompt, Delete with Undo, the palette, autosave, the window-close prompt and
the scenario brief all work at 1280×720. 133 checks, 0 failures, 30 screenshots.
