# Blockscape

**Plan a block. Shape a neighbourhood.** Blockscape is a relaxed, hands-on town builder for Windows.
Draw a community, lay out its streets and lots, design the buildings yourself or let them grow, then
watch people and traffic move in.

![The Blockscape title screen over a busy city](docs/images/title.jpg)

## Plan a community

Everything starts with a community. Draw its outline, choose where the streets come in and pick a
street pattern. The planner lays out streets and lots and shows the price before you commit. Drag
corners, curve edges, move streets and re-plan as much as you like; nothing costs money until you say so.

Choose **Housing, Commercial, Office, Mixed, Public areas** or **Industrial**, then leave buildings to
grow on empty lots or pick every design yourself.

![A planned community of streets, cul-de-sacs and homes](docs/images/planned-community.jpg)

## Watch it come alive

Homes fill the lots, residents walk the pavements and cars fill the streets. Five status readouts
(Happy, Safety, School, Green and Water) and map overlays show what your town needs next, while the
monthly budget keeps your plans honest.

![A street-level view of a grown neighbourhood with traffic and residents](docs/images/neighbourhood.jpg)

## Design your own buildings

Drag out walls, towers and roofs, place windows and doors one by one, paint every surface and add
porches, gardens, fences and paths. Start from scratch or from a template such as a cottage, brownstone,
corner shop or school. Save your designs and place them on any lot that fits, or export one as an STL
and 3D print it.

![Editing a two-storey brick house in the Block Builder](docs/images/building-editor.jpg)

## Build better roads

Draw curving streets, add turn lanes, upgrade junctions with signals or roundabouts, and run a traffic
test to compare the queues before and after. **Road Workshop** is a free space to experiment.

## Take on a scenario

Untangle a busy market street, fix a choked junction at a mill gate, serve two schools that share one
hill road, or grow a quiet residential haven. Or skip the goals and play **Sandbox**, on maps from
400 m to 1.6 km across.

## Enjoy the view

Switch between morning, midday, golden hour, evening and night, save favourite camera spots and take
pictures without the interface.

![The neighbourhood at golden hour](docs/images/golden-hour.jpg)

## Your first five minutes

1. Choose **Sandbox** on the title screen and press **Create**.
2. Open **Community > Plan**, pick **Rectangle** and drag out an area.
3. Accept an entrance, choose a street pattern, review and commit.
4. Press play and watch buildings appear. Or choose **Build > Lot designs** and place your own.

The **Start here** checklist in the top left walks you through it. More in
[Building a neighbourhood](docs/COMMUNITY-FIRST.md), the
[planner guide](docs/community-planner/PLAYER-GUIDE.md) and [all controls](CONTROLS.md).

## Get it running

Blockscape is built from source. You need Windows, Python 3, Git Bash and **Godot 4.8-beta3**
(standard build) with its export templates.

```powershell
.\build.bat --run
```

This writes `build\blockscape.exe` and starts it. To play straight from the source without exporting,
open the project in Godot and press play.

## For contributors

```bash
bash scripts/check.sh   # parse every script
bash scripts/test.sh    # run the headless tests
```

Start with [AGENTS.md](AGENTS.md) and [the architecture contracts](skills/01-architecture-contracts.md).

## Credits

Music by **Kevin MacLeod** ([incompetech.com](https://incompetech.com)), licensed under
[Creative Commons: By Attribution 4.0](https://creativecommons.org/licenses/by/4.0/). All other asset
sources and licences are listed in [assets/CREDITS.md](assets/CREDITS.md).
