# Building a neighborhood in Blockscape

**Create a community before you can create a lot. Every lot must fit entirely inside one community. Every building must fit entirely inside its lot.**

Buildings enter a district in exactly two ways. They grow on eligible vacant lots or the player applies a stock or saved design to a lot. A player can also design the building in that lot’s isolated editor and apply the result. The map has no free-standing building tool. These rules apply in every district, including sandboxes with unlimited funds.

## Build your first community

1. Choose **Community → Plan → New**. Rectangle is the simplest way to start. Press **P** in Community mode for the same setup when a road tool is inactive.
2. Pick a community type, target lot dimensions and street layout. The sandbox size is a starting preference. The planner adjusts lot shapes to fit the land.
3. Leave **Grow buildings on vacant lots** on for automatic development, or switch it off to choose every design yourself.
4. Draw an area. Review the streets, lots and price. You can change the boundary, entrances or layout before confirming **Build community**. Streets and lots appear together.
5. Choose **Build → Lot designs** on the map. Pick a thumbnail and click a vacant lot. You can keep picking lots. Press Escape to stop.
6. Select a lot and choose **Edit Lot in Studio**. The district pauses while you work on that lot. Apply the changes to update the district or choose **Save as template** to reuse the design. Closing without applying leaves the site unchanged.

There are no utility connections, source buildings or service grids to manage. Start the clock to let the district develop.

## Community types

| Type | Default lots |
| --- | --- |
| Housing | Residential |
| Commercial | Shops and cafés |
| Office | Commercial sites with office designs for growth |
| Mixed | A mix of homes and shops |
| Public areas | Civic buildings and parks |
| Industrial | Workshops and warehouses |

Explicit custom zones can change the use of a portion of the plan. Streets and lot lines are generated separately from the buildings. A vacant lot can stay open until a compatible design fits.

## How streets and lots fit together

The planner tries to put lots on both sides of each street. It reserves space for yards around the perimeter and uses a short connecting street where the rows need one. Wider sites can fit several parallel rows. Narrow sites may need only one street. The planner compares layouts against your target lot dimensions, so a leftover strip too shallow for a building does not count as another full lot.

The preview shows the lot count and total street length. Try moving an entrance or changing the boundary before you build. An irregular boundary, a fixed road or a custom zone can leave some land open.

**Lots face internal streets whenever the community has any.** An existing road along the boundary can connect the community to the rest of town. It can provide lot frontage only when the community has no internal streets. Footpaths and bicycle paths do not serve as vehicle frontage.

## Save and reuse designs

Choose **Build** on the title screen to work in the isolated studio without a district. Save a template and find it under **Build → Lot designs → My designs** in a district. Saving a template creates no world object. The chosen site supplies its own boundary, frontage and surroundings.

## Rules for changes to the game

- Validate the entire polygon against one community, including concave edges. A center point or a union of nearby communities is insufficient.
- Apply the same ownership checks to manual lots, planner batches, revisions, growth, templates, moves, restores and undo. Never silently invent a community to legalize a player action.
- An occupied site cannot be removed out from under a building. Acknowledging an advisory cannot waive containment.
- Validate a district before replacing the open one on load. Legacy saves with free-standing buildings or unowned land that cannot be matched to an enclosing community are refused. Their files remain unchanged.
- Treat earlier design documents and wave reports that describe free placement or utility hookups as historical.
