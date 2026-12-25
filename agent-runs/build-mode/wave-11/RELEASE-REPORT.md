# Build mode: what you have now

All waves are done and the automatic checks pass. Nobody has played it by hand yet: it was tried by scripts that click and type in the running game.

## Your six bugs
1. **Access points can be deleted.** Click the point in the Access step: it turns gold and gets a card with Delete. The `Del` key and undo work too, also in a community that is already built.
2. **The dotted lines** no longer appear when the mouse just rests on things.
3. **Roads show where they start** before the first click, with a marker.
4. **Moving a road is visible.** Choose Move, drag a white dot (or click, move, click). The road follows live, at 45 or 90 degree angles, or Free. Hold `Shift` to place it freely.
5. **The round things with numbers are gone.** You only see the roads.
6. **The bulldozer marks in red what it will delete**, and you choose the kind: everything, plants, props, fences, paths, roads, buildings, zoned lots or communities. A whole community needs a second click.

## Also new
- **Roads look like the earlier version again** and keep the functions of the road pack.
- **Roads are now a plan first.** You draw as much as you like; nothing is built or paid until you press Apply plan.
- **Faster.** Opening a save with 300 houses takes about 5 seconds instead of 11. Placing or undoing a house in such a town takes about a tenth of a second instead of a third. A town with 300 gardens runs at about 90 pictures a second instead of 60 on this computer.
- **People take real ways:** through doors, steps and gates, not through rails.
- Decks over a standing fence or path, garages in planted gardens and shops wall to wall work and survive saving.

## How to try it
Start the game from the Godot editor, or in Git Bash in the project folder with `"$(bash scripts/godot.sh)" --path .`

1. Terrain, Roads: draw two streets that meet, press Apply plan. Choose Move and drag the junction.
2. Community: draw an area, add an access point, delete it, press `Ctrl+Z`.
3. Build: place a house, open it, add a porch, a garden, a path and a decoration, then Apply.
4. Bulldoze: rest the mouse on things and try the different kinds.
5. Save in the menu, load, press play and watch people walk.

`F9` hides the interface, `F12` takes a picture. All keys are in `CONTROLS.md`.

## Known limits
- Letting go of the Raise tool beside a road takes about a third of a second, twice as long as before the road pack.
- Changing single lanes, upgrading junctions and traffic trials exist in the code but have no button. Three scenario texts still mention them.
- On very steep, very short streets the road looks uneven.
- At 1280 x 720 with 150 % size the road plan covers part of the top buttons while it is open.
- A decorated house needs about 1.6 GB of memory. Most of that growth came before this last wave; the cause is not known.
- Not tested by anyone: sounds by ear, switching windows with Alt+Tab, an exported game.

## Decisions for you
1. **Your old district** (the autosave the game refuses to open) can be rescued with all 14 buildings; this was shown on a copy. 11 of them would get new lots without a street of their own. Your file is untouched, and there is a backup. Do you want a real repair for it?
2. **Lanes, junction upgrades and traffic trials:** give them buttons, or take them out of the scenario texts?
3. **A street behind a row of houses** counts as their street if it is within 6 metres, so the front street may then be deleted. Keep it that way?
4. Left as they are, for your taste: strength of the wind, lit windows at night, cars and crossings, how far people walk, a fence across the automatic path to the door.
