# Bugs reported by the user, 2026-12-24 (their words)

- "there is no way to delete an access point in a community"
- "what are those odd dotted lines when hovering over things?"
- "when building a road, highlight the spot a road would be drawn from before the user even clicks to start building a road segment"
- "moving/editing a road is very confusing. There is no preview and no indication that a node was selected, it doesn't show it moving just after it is moved. It doesn't snap to 45/90 degree angles."
- "when moving a road node point, there are these giant rounded things that appear containing a number. These are not helpful and make no sense. Just show the roads."
- "when you are using the bulldozer, highlight the object you are about to delete. Also, allow the user to select what kind of things they want to delete: props, roads, buildings, zones, etc."

Split: **BM11.6** (lane R + P) = the three road items. **BM11.7** (lane I + P/H) = access points, dotted lines, bulldozer.
Both: reproduce each item in the real window as a player would, through the real menus, BEFORE changing anything, with a picture; again after. Some of it exists in code already (bulldozer `what` option and highlight, Del on an entry, RoadTool draft): if the user did not find or see it, that is the bug.
