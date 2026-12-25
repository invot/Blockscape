# Road surfaces · Wave 1

Clean a4fca002da42f213f36fdd8826a86c1b256bfc6a equals Wave 0 end. Godot 4.8.beta3.official.c51ff06e8. Preflight parse 693, full 91339 assertions, both exit 0. Use build/app-rb1-<lane> APPDATA. No writes to other checkouts. Maximum available effort including review and retests. One windowed run at a time, coordinate with C.

Each owner has only tests/test_rb1_<number>_<lowercase lane>.gd and their RB1.<number>.{interface.md,report.md,evidence/,done} here plus the following production grants and necessary sidecars.

1. C owns tests/acceptance/road_building/rb1/, handoff and gate. C alone approves any additive contracts serially in docs/CONTRACT-REQUESTS.md and skills/01-architecture-contracts.md. No core adapter planned.
2. A owns assets/road_building/ production recipes, derivatives and bake tooling plus assets/CREDITS.md. Publish tested resolver first, including source name, texture, masks, transform/repeat, mip behavior and key. Keep Wave 0 proof untouched. Source terms unknown, document distribution limits.
3. R owns systems/roads/ road, intersection, path, parking, traffic contact, surface shader and build_mode surface producers plus data/RoadProfile.gd band support. While A prepares recipes publish contact/edge assumptions for T. Use A after its test.
4. T owns systems/terrain/ bed, cover, height sampling, invalidation and data/TerrainConfig.gd support settings. Agree with R before implementation.
5. B owns systems/building_editor/ site and parking producers including features/site/, ExteriorAssembly.gd and block/site builders. Use tested A recipes.

A and R first, T and B in free slots. Report any missing grants before edits. No sibling delegation, commits or pushes.

Use rb0/district.gd Mill approach SaveGame, horizontal +X street, right +Z, XZ metres, 0.15 m ordinary curb, flush cuts, ≤0.02 m contact error. For site items use world.details.stalls with typed polygon corners, actual type and angle. Compare slope through path, private gravel, straight to S, both taper sides, driveway/car, 45/90 and accessible bays, T, skew, offset and ring per SURFACES.md. Preserve bridge and water. R owns footprint limits, render tops and paint selection for district/ghost/scenario/community/legacy/bridges and paths, T supplies bed and cover without recursive draws. B owns site polygons, contact and recipe selection in previews and placed lots. Each producer uses A opacity and zoom variants, one depth writer per patch. Publish inspection instructions for real material and contact tests to C.
