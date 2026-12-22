# Blockscape playability report (2026-12-22)

## Update: B1 to B7 fixed

The rest of this report describes the game **before** these fixes. Regression tests are in
`tests/test_playability_fixes.gd`.

| # | What happens now |
|---|---|
| B1 | Scenarios keep their starting buildings, each tied to its lot and centred where the data says. |
| B2 | Scenarios grow, apart from any lot type a scenario turns off. |
| B3 | Business Core's lots sit beside the avenues and are levelled, so all four are buildable. |
| B4 | A release over a HUD panel finishes the drag at the last point on the map. |
| B5 | A road through a lot or building is refused, with the count, while it is still a preview. |
| B6 | The terrain brush leaves roads, buildings and occupied lots at their height. |
| B7 | Removing a street that would leave an occupied lot without one is refused. |

Fixed along the way: bulldozing a building did not free its lot, so nothing could be built there
again.

Changed afterwards:

- **Self-filling is a switch per lot type** (Community > Rules > Self-fill: homes, shops, civic,
  industry). In the sandbox it is the player's choice, saved with the city and undoable. In a
  scenario the scenario decides and the switches cannot be changed.
- **So that waiting no longer wins,** Business Core turns off shop lots and Campus home lots. Other
  lot types still fill themselves.
- **Business Core's** land value and treasury goals count only once the four shops exist.

Still open, seen while checking:

- **Business Core is tight on money:** the § 200,000 floor leaves about § 197,000 for three shops.
  Cafés (§ 52,452) and corner shops (§ 61,790) fit; adding one bakery (§ 119,076) to two cafés does
  not. Bulldozing refunds nothing, so Undo is the only way back.
- Campus's treasury goal and Haven's noise goal still complete without any input.
- A street that only connects a neighbourhood to the edge road, with no homes facing it, can still
  be removed, which cuts the neighbourhood off.
- Road protection was not checked for roads laid by the community planner.
- A scenario saved before this fix still has no starting buildings; start it again.

## Short version

Drawing a community and building in the Block Builder work well. The game around them does not yet:

1. **All three tuned scenarios are broken.** Their starting buildings are refused and nothing ever grows.
2. **A budgeted town can only lose money.** 24 homes pay § 1,087 a month; road upkeep is § 9,662.
3. **The world does not protect what you built.** Roads and hills can be put through houses.
4. **A drag released over the HUD stays live.** With the terrain brush the hill keeps rising.
5. **Nothing is left to do after about 10 to 30 minutes.**

## How this was checked

- Read the input, placement, economy, growth, scenario and HUD code.
- Ran the real game with scripted mouse and keyboard input, in a throwaway profile, on a 400 m
  meadow sandbox with limited funds and on the three tuned scenarios.
- **Not** hand-played, so this cannot judge how controls *feel*.
- **Not** covered: audio, performance, the Fine-tune Studio, planner edit tools, custom zones,
  loans, utilities, larger maps.
- `check.sh` and `test.sh` were not run by this audit. Another process was editing lot generation
  in this checkout, so results reflect that in-progress tree.

Evidence key: **Seen** = reproduced in the running game. **Code** = read from source only.

## 1. Bugs to fix first

| # | Problem | Cause and fix | Evidence |
|---|---|---|---|
| B1 | Every scenario starting building is refused. Campus, Haven and Business Core open with 0 buildings. | `ScenarioService._make_instance` (`systems/scenarios/ScenarioService.gd:609`) sets no `parcel_id`; the community rule rejects it. Assign the lot under each building. | Seen |
| B2 | Nothing grows in scenarios: "The district building pool is empty." | `scenes/Main.gd:136` seeds the growth library for sandbox only. Seed it for scenarios too. | Seen |
| B3 | Business Core needs 4 shops. With the café, only 1 of 4 lots is buildable (2 "too steep", 1 "no road frontage"). Probably unwinnable. | Flatten the lots and give each frontage in the scenario data. | Seen |
| B4 | Release the mouse over a HUD panel and the stroke never ends. Terrain went from 5 m to 29 m in one second with the button up. | `systems/interaction/InteractionController.gd:107` drops all events while the GUI is hovered. Always pass a left release when a stroke or pan is armed. | Seen (terrain). Code (map pan, other drags) |
| B5 | A road can be drawn straight through 24 occupied lots and their houses. | The road tool never checks lots or buildings. Refuse, or offer "demolish N buildings" with the price. ![](playability-shots/road-through-houses.png) | Seen |
| B6 | The terrain brush raises ground under a house (10 m in one stroke). The house stays at height 0 and is buried. | Mask occupied lots and roads out of the brush, or move the building and regrade. | Seen |
| B7 | `Del` removes a street from under occupied lots with no warning; homes keep no frontage. The notice does offer Undo. | Warn or refuse, as community deletion already does. | Seen |
| B8 | A new game does not reset the clock. The second scenario started on day 7, the third on day 19. Speed carries over too. | Nothing calls `GameClock.reset()`. Call it on each new sandbox and scenario. | Seen |
| B9 | The info card of a deleted road stays on screen. | `ui/HUDRoot.gd:2006` tests for `RoadSegment`; the selection is a `RoadInspectTarget`. ![](playability-shots/stale-road-card.png) | Seen |
| B10 | `Ctrl+Z` gets stuck after buildings grow. The community step refuses, stays on top, and every earlier step is unreachable. Two warnings per press. | Drop it from the stack once it cannot be undone, or undo it together with its grown buildings. | Seen |
| B11 | `R`, `,` and `.` do nothing when placing on a lot, which is every normal game. No rotation or "Replace existing" option either. | `PlaceBuildingTool.gd:330` disables them. Either allow flipping the facing, or remove them from `CONTROLS.md` and the in-game key list. | Seen |
| B12 | Difficulty "Rules pressure" does nothing. "Local laws" and "HOA rules" are labelled "(0.1 stubs)" and Apply does nothing. | `ui/HUDRoot.gd:1964` handles only display and audio. Hide these until they work. | Code |
| B13 | Three of the six listed scenarios are stubs with no goals. | Hide `stub: true` entries (`TitleScreen.gd:349`). | Code |

## 2. Game balance and pacing

### Money

![](playability-shots/monthly-report.png)

- Upkeep is § 14.40 per metre per month. A grown home pays about § 45. The community's own
  273 m of street costs § 3,931, 3.6 times what all 24 homes pay. No residential layout breaks even.
- § 5,731 of the bill is the map's free edge avenue. The player did not build it and pays for it.
- A hand-placed Terrace Porch House costs § 132,299, over half the starting money. Grown houses are
  free. At the listed prices, payback runs from about 70 to 200 game years.
- After one such house, 11 of 13 home designs were unaffordable.
- The school (§ 546,385) and library (§ 274,836) cost more than the § 250,000 start. The School
  meter sat at 5 %.
- "Unlimited funds" is ticked by default (`TitleScreen.gd:291`), so most players never see any of this.

**Suggested starting numbers** (to tune, not proven):

| Setting | Now | Try |
|---|---|---|
| Edge avenue upkeep | charged | free |
| Road upkeep per metre per month | § 14.40 | about § 6 |
| Residential property tax per year | 1 % | 3 % |
| Player-placed building price | full construction | about one tenth |

With the first three, the 24-home test town goes from −§ 8,575 to about +§ 1,600 a month.
Offer two clearly named starts, **Creative** and **Town budget**, instead of a checkbox.

### Time

One game hour is 10 s at 1×, so a day is 4 minutes, **a month is 2 hours and a year is 24 hours**.
Top speed is 3×. The monthly report, loans and insolvency are effectively unreachable.
Try a month of 3 to 5 minutes at 1×, with a faster top speed.

### Goals

- 24 lots filled in 7 game days (28 minutes at 1×, 9 at 3×). Growth then idles for good.
- Scenario goals complete themselves. Doing nothing for 6 days finished 2 of 3 in Business Core
  and 1 of 2 in Haven. ![](playability-shots/scenario-business-core.png)

Suggestions, cheapest first:

1. Make every goal require a player action, and check it starts unmet.
2. Add a short goal chain to the sandbox (10 homes, a shop, a park, 100 residents) with a grant each.
3. Show demand for homes, shops and work, and let growth follow it.
4. Let happy lots upgrade to bigger designs, and unlock civic buildings by population.
5. Give each low meter one action: "School 5 % · Add a library near these homes".

## 3. Making building easier

| Change | Why |
|---|---|
| Show the price on every catalog tile; grey out what you cannot afford, with the reason | Today the price appears only after hovering a lot |
| While a design is armed, tint every lot it fits green | Lots that fit are found by trial and error. ![](playability-shots/placement-preview.png) |
| Draw the real model as the ghost, outline the target lot, put price and refusal reason at the cursor | The preview is a small pale box and the text is far away in the bottom bar |
| Accept warnings with a button or a second click | Today the only way is "Press Y", told in a passing notice (`PlaceBuildingTool.gd:272`) |
| Start drawing as soon as a shape is picked; keep type, lot size and layout in the bottom bar | The dialog asks you to confirm the shape you just chose ("Rectangle", then "Draw rectangle") |
| Add **Demolish** to the building card | It offers only Edit and Relocate |
| Offer "Delete community and its N buildings", with Undo | Today it refuses one building at a time and shows an internal id (`lot 'block_32d3c3d6/lot_0'`) |
| Close or dock the info card when a tool is armed | It floats over the area being worked on |

## 4. HUD and text

- **Green** and **Quiet** use the same leaf icon (`ui/vitals/vitals_module.gd:65`), and the meters have
  no visible names.
- Small text is 11 to 13 px on the 1600×900 base, about 13 to 16 px at 1080p. Microsoft's
  [guideline](https://learn.microsoft.com/en-us/xbox/accessibility/xbox-accessibility-guidelines/101)
  for PC is at least 18 px at 1080p.
- "Zoning" with a dimmed Low–High legend shows when no overlay is on.
- `CONTROLS.md` is stale: the builder keys are now `V` select, `B` block, `L`, `U`, `O` tower and
  `G` garden, and the fifth meter is Quiet, not Water.

## 5. Design rules to hold to

The research was a set of web search summaries, not full reading, and solid sources on placement
design are thin.

- **Always show system status.** It is the first of Nielsen's heuristics, which
  [NN/g](https://www.nngroup.com/articles/usability-heuristics-applied-video-games/) applies to games.
- **Show what blocks a placement, not only that it is blocked.** Players
  [complain](https://forums.crateentertainment.com/t/building-grid-valid-placement-elevation/115749)
  when the whole footprint lights up and the culprit is unclear.
- **Do the sums for the player.** Show cost and effect before the click (a
  [Civilization VII developer post](https://civilization.2k.com/civ-vii/from-the-devs/developing-settlements/)
  raises the same pain).
- **Money must carry consequences, but be readable.** Cities: Skylines II
  [removed subsidies and raised upkeep](https://www.paradoxinteractive.com/games/cities-skylines-ii/news/dev-diary-economy-part-two)
  so choices mattered. That works only when income can cover good play.
- **Keep a no-pressure mode that is a good toy**, as
  [Tiny Glade](https://www.pcgamer.com/au/games/city-builder/tiny-glade-review/) does.

## 6. Suggested order

1. **Scenarios:** B1, B2, B3, B13. Small changes, and a whole menu starts working.
2. **Protect the world:** B4 to B7, then B8 to B10.
3. **Economy and clock:** the table in section 2, then re-run a 90-day town.
4. **Building ease:** prices on tiles, lot highlighting, ghost, warning button.
5. **Reasons to keep playing:** goal chain, demand, upgrades.
6. **Cleanup:** B11, B12, section 4.

Add one test per bug. B1 and B2 in particular should have failed a "start each scenario" test.
