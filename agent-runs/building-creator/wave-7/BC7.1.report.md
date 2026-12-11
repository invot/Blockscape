## BC7.1 — Integrator: ship the complete creator: report (re-run)

- Workspace: `D:/projects/Blockscape`, branch `main`, HEAD `f02038d`. No branch, stage, commit,
  push or tag.
- Date: 2026-12-11.
- Supersedes the earlier FAIL report for this prompt. That run delivered the production growth
  provider/facade (`BuildingRoot.place_growth`) and the mounted `RuntimeBakeDistrict`, but its tree
  was red (20 full-suite failures) and three of the four release scenarios were only partly run.
- **Status: PASS.** The headless gates and all four DESIGN.md release scenarios pass in a window on
  the integrated tree. The run found 6 product defects and 2 test-isolation leaks, and fixed them.
- A community-planner Wave 0 was editing this checkout at the same time (`AGENTS.md`,
  `CONTROLS.md`, `docs/CONTRACT-REQUESTS.md`, `skills/**`, `scenes/Main.gd`,
  `tests/test_architecture.gd`, `tests/test_scene.gd`, `tests/test_cp01_baseline.gd`). This run did
  not touch those files. Commit by explicit path.

### 1. Files

Product fixes. These are outside the original BC7.1 grant. The user asked for the remaining work to
be finished, so they were made in integrator mode:

| Path | Change |
|---|---|
| `systems/zoning/ParcelBoundaryEdit.gd` | New blocking `outside_community` issue. Moving or reshaping a lot line can no longer carry the lot outside a zoned community when the district enforces the rule (Sandbox). |
| `systems/building_editor/StudioFeatureTools.gd` | Skybridge: the depth is clamped to the descriptor's own range (0.2–0.4 m), not a blanket 0.5–8 m, and the far anchor (`span`) comes from the wall under the release point. Stairs/ramps need only a split-level pad edge, not a wall, and they preview without one. The arc wall is as tall as its story. New `copy_story_curves()` method. |
| `systems/building_editor/BuildingStudio.gd` | Duplicate Story also copies the story's curved walls and re-anchors the copied glazing on them, as one undo entry. Frame view frames the active story's plane (new `FRAME_TARGET_LIFT`); the ground story frames as before. |
| `systems/building_editor/features/details/details_solver.gd` | `_find_wall` resolves a block's own wall (the edge nearest the anchor, facing outward). Before this, every Studio detail on a block wall fell back to the slab edge with a "Wall … is missing" warning. |

Tests and tooling:

| Path | Change |
|---|---|
| `tests/acceptance/creator_release_acceptance.{gd,tscn,sh}` | New windowed release gate: title screen → Sandbox → all four scenarios. Throwaway `APPDATA`; it removes everything it writes. |
| `tests/acceptance/studio_legacy_acceptance.gd`, `studio_pointer_acceptance.gd` | Mouse mapping applies the root stretch transform, so the drivers pass at any window size. The pointer driver starts its second block at the block's free corner. |
| `tests/test_bc71_release.gd` | +52 assertions: community rule on lot-line edits, skybridge/balcony anchoring, the curve through Duplicate Story, stairs on a pad edge, Frame view on a tall design. |
| `tests/test_bc43_templates.gd` | The published-handle test registers its save for cleanup. Each run used to leave a `bp_bc43_handle_*` template in the user library. |
| `tests/test_bc61_workflows.gd` | `run_all()` removes the user-library files the file creates (a fork, a duplicate, `bc61_plain`). |
| `docs/building-creator/README.md` | Names the Wave 7 windowed gate command. |

### 2. Defects found by the release run, all fixed and pinned by a test

Each fix was checked by swapping the old file back in: the new tests fail 13 times on the old code
(17 with the community check) and pass on the fix.

1. **Lot line could leave the community.** In Sandbox, drawing a lot clips it to communities, but the
   Lots move/reshape tool and the live-lot boundary edit did not check. With the old code a 50 m lot
   widened to 90 m and ended up outside the community.
2. **Skybridge could never be placed from the Studio.** The deck depth was clamped to at least 0.5 m
   against a 0.2–0.4 m rule ("Skybridge depth is limited to 0.20–0.40 m"), and no far anchor was set
   ("The skybridge has no second anchor").
3. **Every Studio detail on a block wall warned "Wall block_x is missing"** and attached to the slab
   edge. The solver looked up walls only among standalone runs.
4. **Stairs/ramps on a split-level pad were refused** with "Point at a wall face on the active story"
   unless a wall was within 1.2 m. That contradicted the tool's own "Point at a split-level pad edge".
5. **Arc walls were always 2.8 m.** On a 4.5 m lobby the curve left a gap and could not take
   storefront glazing ("A 2.60 m opening … is taller than this 2.80 m wall").
6. **Duplicate Story after glazing a curve made the design unsaveable** ("The wall that held this
   opening was removed"). The opening was copied but its curve was not.
7. **Frame view ignored the active story.** On a 20-story design it framed the ground, so the
   isolated top story could not be seen or clicked without manual camera work.

Test isolation: `bc43` and `bc61` leaked designs into `user://blueprints` on every run. The full
suite now leaves the library empty (checked with a fresh `APPDATA`). The developer's real profile
still holds earlier leftovers (`bp_bc43_handle_*`, `bc61_plain`, `bp_*`). They were not deleted:
that is the user's call.

### 3. Headless gates (final tree, fresh APPDATA)

| Command | Result | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 369 scripts, 0 parse failures` | 0 |
| `bash scripts/test.sh bc71_release` | `117 assertions, 0 failures` | 0 |
| `bash scripts/test.sh` | `38,703 assertions, 0 failures` | 0 |
| `bash scripts/test.sh architecture` | `646 assertions, 0 failures` | 0 |

The 20 failures in the earlier report (GameState modes, road profiles, HUD binding) were fixed by
later commits (`53121da`, `5477a05`). The full suite still prints `3 RIDs of type "CanvasItem"` and
`6 ObjectDB instances` leaked at exit, as before. Neither comes from a BC7.1 suite: the focused
`bc71_release` run exits clean.

### 4. Windowed release evidence

Pinned Godot 4.8-beta3, `Vulkan 1.4.359 - Forward+`, AMD Radeon RX 9060 XT. Each run used a fresh
`APPDATA`. The canvas is 1600×900 with `canvas_items` stretch.

| Run | 1280×720 | 1920×1080 |
|---|---|---|
| `creator_release_acceptance` | **200 checks, 0 failures** | 199/0 (before the lobby-height reorder) |
| `studio_legacy_acceptance` | 39/0 | 39/0 |
| `studio_pointer_acceptance` | 41/0 | 41/0 |
| `studio_placement_acceptance` | 43/0 | — |

Screenshots: `shots/bc71_release/01…07*.png` (ignored folder). The release driver starts the real
`TitleScreen.tscn`, presses **Sandbox**, and plays in the resulting district. The community rule is
on, the edge avenue and live lane roots are present, and the street and slope are added through the
live road network and terrain canvas.

1. **First build.** The Build mode button and a real click on the Build sheet's Studio tile open a
   blank Studio. Two mouse-drawn blocks compile to one 6-vertex L. A standalone wall, a half wall and
   a fence share the story. A window is placed, then a mouse resize widens its block to 10 m and the
   window stays placed. Gable roof and finish swatch, each one undo entry; undo/redo restore the exact
   draft. **Save to Library**, reload, reopen at the same price. **Save & Place** on a sloped community
   lot charges exactly the quote, grading included.
2. **Complex build.** A 20-story stepped mixed-use tower. Four podium floors, then the lobby alone is
   raised to 4.5 m. A curved storefront wall as tall as the lobby, with storefront glazing on the
   curve. A split-level pad stepped 1.2 m with stairs. A two-tower shaft to 20 stories; the 21st is
   refused. The top four stories step back. Twelve middle floors link and one layer detaches, leaving
   11 linked. A balcony and a skybridge on story 11. Parking and loading on the site. The design is
   saveable with no issues. At stories 1, 11 and 20: isolation shows only that story, the others stay
   visible but dimmed, and after **Frame view** a real mouse click picks the block on that story.
   Built through a live lot, the district saved and reloaded, and the tower reopened with 20 stories.
   City vs Studio: the heights match (57.97 m both), and the baked roof sits on the Studio footprint
   (24.24 × 12.24 m) at the Studio height.
3. **Live buildings and lots.** A residential, sloped, occupied lot with a storefront and a built
   neighbour. In one edit the block is resized (the quote moves) and the lot line is staged. The
   treasury, city geometry and undo stack stay unchanged while staging. The quote raises
   `zone_mismatch` and the player explicitly overrides it. One apply charges exactly the quote and is
   one undo entry. Building id kept, lot line moved, lock kept, pad graded to the quoted level. One
   undo restores lot, building, lock and ground exactly, with the refund. One redo restores the
   applied state with the same charge. A cancelled second edit changes nothing. Refused: a lot line
   over the neighbour's building, and a lot line past the community edge (fix 1). An outside lot
   change marks the open quote stale, and the old revision cannot apply. An unaffordable apply is
   refused with no spend and no history.
4. **Templates and growth.** The stock storefront is saved as a player template. A duplicated variant
   takes custom openings and a second colorway; the record keeps shared and custom variants and 2+
   colorways. Templates reopens the custom variant and switches to the shared one in metal. The exact
   custom variant/colorway is built on a lot. After save/load the building keeps its exact
   variant/colorway and lot protection, and the pool (3 entries, seed 9091) and growth seed survive.
   Strict growth run twice from the same save chooses the same lots, templates, variants and
   colorways, leaves the manually locked empty lot alone and does not touch the manual building.

Performance (machine-dependent, per the repo's warning guidance; Debug build, vsync on, 30-frame
average after the scene settles):

| View (1280×720) | Buildings | Draw calls | Primitives | Frame time | Bake draw-call estimate |
|---|---:|---:|---:|---:|---:|
| 20-story tower in the city | 2 | 288 | 262,376 | 17.3 ms | 32 |
| District after strict growth | 7 | 418 | 182,615 | 14.8 ms | 240 |

### 5. Interface handoffs

The earlier BC7.1 handoffs are unchanged (`GrowthLibraryProvider`, `BuildingRoot.place_growth`,
`BuildingRegistry.get_bake_district`). Additive only:

- `ParcelBoundaryEdit.CODE_OUTSIDE_COMMUNITY` (`&"outside_community"`, blocking).
- `StudioFeatureTools.copy_story_curves(source_story, target_story) -> bool`, called from
  `StudioSession.duplicate_story()` inside its gesture.
- `BuildingStudio.FRAME_TARGET_LIFT`.
- `DetailsSolver._find_wall(story, source_id, near := Vector2(INF, INF))` (private) also resolves
  block walls.

### 6. Contract requests

None. No frozen signature changed; everything above is additive or private.

### 7. Remaining gaps (not blocking this gate)

- **Setback warnings are not part of normal play.** `LiveLotQuote` accepts `rules.setback_m`, but no
  player path supplies it: the Local laws "Front setback" slider is a 0.1 stub. Scenario 3 overrides
  the warning a player can actually raise (`zone_mismatch`). Wiring the Local laws setback into live
  quotes is a design decision (default 3 m).
- The full-suite RID/ObjectDB leak warnings at exit remain (pre-existing, not BC7.1).
- The developer's real `user://blueprints` holds leftover test designs from earlier runs.

### 8. Verdict

**PASS.** The integration gates and all four windowed release scenarios pass on the integrated
tree.
