# Road building Wave 1 · PASS

Baseline a4fca002da42f213f36fdd8826a86c1b256bfc6a, road-building-wave-1-start. Accepted revision identified by road-building-wave-1-end. All five lane reports passed. Reviewed the shared recipe resolver, actual materials, terrain and street contact, site previews and placed lots. No unresolved contract requests or frozen signature edits.

Godot 4.8.beta3.official.c51ff06e8 resolved by scripts/godot.sh. Git Bash with scratch saves. All commands exited 0. The combined parse covered 701 scripts. The full suite ran 92,705 assertions, zero failures. Production and test files matched the hashes recorded before the gate. Staging review subsequently removed one trailing blank line in test_rb1_2_a.gd. Verified the whitespace-only diff and reran all 556 affected assertions successfully.

| scripts/test.sh filter | Assertions |
|---|---:|
| rb1_1_c | 202 |
| rb1_2_a | 556 |
| rb1_3_r | 173 |
| rb1_4_t | 71 |
| rb1_5_b | 355 |
| assets_credits | 27 |
| road_math | 1043 |
| terrain_math | 190 |
| building_lot_fit | 45 |
| bm5_1_r | 3769 |
| architecture | 1084 |
| contract | 709 |
| bc52 | 443 |
| bm5_2_t | 214 |
| bc34_site | 776 |
| bc42_assembly | 202 |
| bc54_runtime | 202 |
| building_math | 428 |

Windowed --dev, integrated board, clean Windows release, and separate release board all passed. [Acceptance evidence](RB1.1.report.md) includes the export procedure and source and release captures. The road and grading commands each undid once with exact state restoration. The moved driveway remained above grade and reloaded in its original position. Asset distribution rights are undocumented. Existing teardown warnings are tracked in the baseline. User-authorized remote push and verification are handled by the coordinator after tagging.
