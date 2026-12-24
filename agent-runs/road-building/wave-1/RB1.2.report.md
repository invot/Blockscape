## RB1.2 — Surface catalogue and masks · PASS

Baseline a4fca002da42f213f36fdd8826a86c1b256bfc6a at road-building-wave-0-end. Godot 4.8.beta3.official.c51ff06e8. Maximum available effort including verification, no reduced-effort exceptions. Local Bionic first. The first prompt returned no final text. A second review recommended testing alpha dilation and immutable recipe records. No separate local effort control was verified.

- Created assets/road_building/{SurfaceRecipes.gd,surface_table.gd,offline/bake_surfaces.gd} with UIDs, offline/.gdignore and pages/rb_*.png (71 pages and matching imports). Added tests/test_rb1_2_a.gd and UID, RB1.2.interface.md, this report, RB1.2.evidence/{contact_sheet.gd,pages.png} and RB1.2.done. Edited assets/CREDITS.md. No contract requests.
- [Interface and rebuild instructions](RB1.2.interface.md) document coverage and unsupported direct keys. Two consecutive offline bakes returned 0 and all 72 SHA-256 comparisons matched, including the table. The baker was then moved under offline/.gdignore to exclude the converter from the game. The 44-unit one-way source replaces a similarly named parking variant. The single-lane add/end sources have exterior lines only.
- Tests exercise every imported key, unique basenames, coverage and mipmaps, fallback components, source ports, taper handedness, disjoint junction and sidewalk pixels, island and lawn holes, curbside phase, painted gaps, extruded colors, arrows and eighth-scale EV and access symbols.

### Verification

An early shared run caught an unsupported mip accessor in this test and concurrent RoadMeshBuilder edits. The test now reads imported mip byte ranges. R repaired the reported parking_runs and curb typing errors. Final Git Bash results below used a fresh archive of the accepted revision plus lane A in build/rb1-a-clean with isolated APPDATA. All 172 files compared under assets/road_building, the ledger and test with UID matched the tested tree byte for byte. Logs are in that scratch tree under build/ra-*.log. C owns the combined gate.

| Command | Exit | Result |
|---|---|---|
| Godot --headless --path . --import | 0 | clean import |
| bash scripts/check.sh | 0 | 694 scripts, 0 parse failures |
| bash scripts/test.sh rb1_2_a | 0 | 556 assertions, 0 failures |
| bash scripts/test.sh assets_credits | 0 | 27 assertions, 0 failures |
| bash scripts/test.sh architecture | 0 | 1,082 assertions, 0 failures |
| bash scripts/test.sh contract | 0 | 709 assertions, 0 failures |
| bash scripts/test.sh | 0 | 91,895 assertions, 0 failures. Engine allocator diagnostics at shutdown |
| Godot --path . --quit-after 90 -- --dev | 0 | windowed Forward+ launch |
| Godot --path . tests/acceptance/road_building/rb1/board.tscn -- --dev | 0 | windowed district, driveway relocation, parked traffic, terrain stroke, undo and reload |

All engine invocations resolved through scripts/godot.sh. Windowed checks ran on the shared development tree. [Contact sheet](RB1.2.evidence/pages.png) shows alpha cuts in teal, separate walk and road layers, both angled bay orientations, perpendicular bays and hatch placement. Reviewed C’s scratch export captures with OneDrive unset and a scratch user profile. The original art was untouched. Overhead tapers held the correct edge, the island showed grass, oblique crossings retained gaps, and low views showed speckled sidewalk, bay dividers and gravel up to the walk. The early site preview still had plain pads before B integration. This lane verifies the underlying pages. C repeats the combined board with final producers.

Source ownership and redistribution terms were not documented in the supplied package. The ledger limits the artwork to local project use pending clearance.
