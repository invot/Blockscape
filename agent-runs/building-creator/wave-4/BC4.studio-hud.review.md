# Wave 4 review — Studio workflow and HUD integration (BC4.1 + BC4.5)

Reviewer run, independent of the implementation agents.
Worktree: `D:/projects/Blockscape-creator`, branch `codex/building-creator`, HEAD `1750f08`
plus the uncommitted Wave 4 tree. No commit, no tag, no nested agents.
Original checkout was not touched.

Scope: BC4.1 (Wire every exterior tool into Studio) and BC4.5 (Catalog tabs, swatches and
inspector controls), reviewed **together**, through the real Studio entry and the real
`BuildingStudio.StudioSession` → `BuildingCreatorHudHost` → `BuildingCreatorHud` path.
Review only: the only files written are this report, `BC4.studio-hud.review.done` and three
windowed frames. Throwaway probes lived in `.review-probe/` and were deleted.

Verdict: **NOT READY**. The session-side workflow is solid, but the two lanes did not meet.
BC4.1 publishes the feature catalog under `feature_catalog`; BC4.5 reads `catalog`, so every
Roofs/Openings/Finishes/Details/Site tab is empty in the real Studio. Even with a populated
catalog the armed tool loses its name and controls on a tab switch (`entry_for()` only searches
the active tab), so a key rename alone does not close the gap. Selection actions, swatches,
paint scope and tool state are published or sent under names the other side does not read or
accept. The integrated tree also fails `scripts/test.sh`, overflows the side panel with
a 20-story draft, lays the HUD out in the wrong unit under the project's canvas stretch, and
leaks WASD to the district camera.

---

## 1. How it was run

| Check | Command | Result |
|---|---|---|
| Parse gate | `bash scripts/check.sh` | `check: 316 scripts, 0 parse failures`, exit 0 |
| BC4.1 suite | `bash scripts/test.sh bc41_tools` | 188 assertions, 0 failures, exit 0 |
| BC4.5 suite | `bash scripts/test.sh bc45_catalog` | 167 assertions, 0 failures, exit 0 |
| Studio lifecycle | `bash scripts/test.sh bc21_studio` | 388 assertions, 0 failures, exit 0 |
| HUD shell | `bash scripts/test.sh bc14_hud` | 376 assertions, 0 failures, exit 0 |
| Architecture | `bash scripts/test.sh architecture` | 573 assertions, 0 failures, exit 0 |
| Full suite | `bash scripts/test.sh` | **33 934 assertions, 2 failures, exit 1** |
| Windowed, normal entry | `"$(bash scripts/godot.sh)" --path . res://.review-probe/probe_window.tscn` (probe deleted) | 20-story draft in the real `Main.tscn`, Studio opened by `EventBus.action_requested(&"edit_shell", null)`, 1280×720 / 1600×900 / 1920×1080 frames |

The full-suite failures are the known BC4.2 winding pass, not BC4.1/BC4.5 files:

```
FAIL  test_building_math.gd: test_hip_and_mansard_build_without_downward_faces :: no hip triangle faces down: got 4, want 0
FAIL  test_building_math.gd: test_hip_and_mansard_build_without_downward_faces :: no mansard triangle faces down: got 14, want 0
```

Wave 4 cannot pass its own gate while these stand. BC4.1 predicted this and BC4.2 owns it; it is
not fixed in the integrated tree.

Evidence frames (in this folder):
`BC4.review.compact.png` (1280×720), `BC4.review.base.png` (1600×900, the project canvas),
`BC4.review.wide.png` (1920×1080). All three are the real Studio opened from the real Build
action, not `creator_preview.tscn`.

---

## 2. What actually works (verified)

- **20-story draft with a linked edit.** Block on story 1, 19 × Add floor, `link_stack` over 12
  stories from story 4, then `set_story_height(3.2)` on story 8: 12 stories moved, undo count
  21 → 22 (one entry), one undo restores every height and a second undo unlinks. Headless and
  windowed, both PASS.
- **One edit from every category, through the session.** Structure arc, roof piece, opening,
  wall-field paint, exterior detail and site item: 6 edits → 6 undo entries; one undo removes
  the site item and the rest stays. (`PROBE edits=6 undo_delta=6`.)
- **Tab and selection retention (draft state only).** Selecting the block, then pressing
  Roofs → Details → Finishes → Structure in the real HUD keeps `story_id=story_1` and
  `selected_object_id=block_1`. The armed tool's *presentation* does not survive the same walk;
  see D1b.
- **Save and reopen**, on a 1-story shell holding one roof, one paint row and one massing
  curve: `save_to_library()` writes `user://blueprints/<id>.tres`; a new `StudioSession` from
  that file keeps all three (`reopen_roofs=1 reopen_finishes=1 reopen_massing=1`) and the file
  was deleted after the probe. The 20-story draft itself cannot be saved yet: `can_save()` is
  false because stories 2–20 have no closed exterior.
- **Focus and capture.** A HUD tab accepts focus; a click on the catalog chrome starts no
  capture, no gesture, no undo and no city command; a world press captures and opens the stroke;
  Esc cancels the capture **and** the stroke and keeps the Studio open; the dirty-close dialog's
  Esc cancels the close and re-binds the HUD; `close()` restores clock speed 1, district input,
  unbinds the host and leaves `CommandStack` at 0.
- **Ctrl+Z is local.** One draft entry reversed, district stack unchanged.

The implementation is not the problem. The wiring between the two lanes is.

---

## 3. Defects

### D1 (blocker) — the feature catalog never reaches the HUD

**Input**: open Studio from Build (`edit_shell`, null target), click **Roofs**.
**Observed**: the tab shows the empty state, **"Roof tools are not connected yet"**; only
Structure has tiles (5, the BC2.1 rows). Select a roof tool in the session and the top bar says
**TOOL: No tool** and there is no tile for it.

**Code path**:
- `systems/building_editor/BuildingStudio.gd:366` — `snapshot["feature_catalog"] = feature_catalog()`;
  `catalog()` at `:461` stays the BC2.1 shape (5 structure rows, six empty tabs).
- `ui/building_creator/building_creator_hud.gd:940` `_sync_tools()`, `:921` `_sync_tool_state()`,
  `:1181` `_sync_family_filter()`, `:1241` `_sync_tool_panel()` all read
  `_snapshot.get("catalog", {})`. No HUD file mentions `feature_catalog` (grep: 0 hits).

**Measured rows**: `structure catalog=5 feature_catalog=6`; `roofs 0/10`; `openings 0/13`;
`finishes 0/11`; `details 0/10`; `site 0/11`; `templates 0/0`.

**Consequence**: BC4.1's acceptance ("switch across Structure, Roofs, Openings, Finishes,
Exterior Details and Site in one session, make one model change from each") is only reachable by
calling `StudioSession` directly. A player cannot pick a roof, opening, finish, detail or site
item in the shipped UI. The 20-story frame shows a Structure-only catalog.

**Why the lane tests miss it**: `test_bc41_tools` drives `StudioFeatureTools.catalog()` and the
session, never the HUD; `test_bc45_catalog` feeds a fixture `catalog` with all tabs and never
sees a real snapshot.

### D1b (major) — the armed tool loses its name and strip on every tab switch

**Input**: arm **Block** (Structure), then press the **Roofs** tab. The session keeps Block armed
(`tool_owner=structure`, drawing still works).
**Observed**: the top bar flips from **Block** to **No tool**, and the strip changes from
"Block — Drag a rectangle on the active story" to "Pick a tool from the catalog to see its
controls." Pressing any other tab does the same for any tool that tab does not own. Measured:
`CTX label_before=Block`, `CTX hint_before=Block — Drag a rectangle…`, `CTX label_after=No tool`,
`CTX hint_after=Pick a tool from the catalog to see its controls.`, `CTX tool_owner=structure`.

**Code path**: `ui/building_creator/creator_catalog.gd:208 entry_for()` searches only
`entries_for(catalog, tab_id)`, and both `building_creator_hud.gd:921 _sync_tool_state()` and
`:1241 _sync_tool_panel()` call it with `_active_tab`. When no row in the active tab has the
armed id, `_sync_tool_state()` falls to `""` → "No tool" (because `has_any_entries(catalog)` is
true) and `_sync_tool_panel()` applies an empty descriptor.

**Consequence**: BC4.5's acceptance "all feature tabs preserve tool context" is not met, even
with a populated catalog. Merging `feature_catalog` into `catalog` fixes D1 but **not** this: the
lookup must fall back to the row from the tool's own tab. `test_bc45_catalog` misses it because
its fixture `select_tab` handler rewrites `tool_id` to the first row of the new tab.

### D2 (major) — the blocked anchor and its actions are dead in the real UI

**Input**: place a window on the south wall of a 12 × 4 block, then add a crossing block
`Rect2(4, -1, 4, 2)` over the wall (the BC3.2 detached fixture).
**Observed**: the assembly reports the real issue
`Story 1: The wall is split here; this opening's centre is no longer on a wall face.` The context
panel says **"Pick a block or a wall to see its properties."**; there is no "Blocked anchor"
note, no **Reattach anchor**, no **Remove opening**. The HUD intent for the action fails with
"That action is not available right now."

**Code path**:
- `ui/building_creator/building_creator_hud.gd:1108` reads `selection.anchor_blocked` and
  `:1128` reads `selection.actions`. The HUD emits `selection_action` at `:1361`.
- `systems/building_editor/BuildingStudio.gd:376` `request_editor_action()` has no
  `selection_action` branch; it falls through to `ExteriorDraftHistory.apply_intent()`, which
  rejects an unknown action. `BuildingCreatorHudHost.submit()` (`:162`) turns that false into the
  status line.
- `systems/building_editor/StudioSelection.gd:describe()` returns only block/component/story
  rows; it never writes `anchor_blocked`, `anchor_reason` or `actions`. There is also no
  `opening` selection kind: `pick()` only returns handle/block/component, so a window can never
  be the selected object (`selection_keys=[]`, `describe_opening={}`).
- The recovery row that BC4.1 does publish never appears either: `StudioFeatureTools._detached_openings()`
  (`:1647`) counts stored rows whose `state` is `"detached"`, but `_evaluate_rows` only writes
  `state` into a copy. The stored row stays `"placed"`, so `context_rows()` emitted
  `feature_context=[]` for a genuinely split opening. `recover_anchors` itself works when called
  (`submit_recover_anchors=PASS`) — nothing offers it.

### D3 (major) — swatch and paint-scope intents are refused

**Input**: Finishes tab, press a finish swatch, then a paint-scope chip.
**Observed**: both submissions return false; the host shows "That action is not available right
now." Painting always applies to `face`.

**Code path**:
- `ui/building_creator/creator_panel_controls.gd:479` emits `set_property {property: "finish"}`,
  `:485` emits `set_property {property: "paint_scope"}`.
- `BuildingStudio.gd:718 _apply_setting_intent()` handles only `roof`, `facade`,
  `wall_thickness`/`thickness`, `lot`/`lot_id`. The fallback is `features.has_control(...)`.
- `StudioFeatureTools._rows_for_tool()` (`:282`) and `_defaults_for()` (`:301`) have **no
  `TAB_FINISHES` branch**, and `FacadeCatalog.tool_rows(TAB_FINISHES)` publishes no `controls`,
  so no finish tool ever publishes `finish` or `paint_scope`. `_paint_request()` (`:889`) reads
  `_controls.get("scope", face)`, which is therefore always `face`.

Measured: `hud_swatches=[]`, `submit_finish=FAIL`, `submit_paint_scope=FAIL`.

### D4 (major) — tool state and hint are never published

**Input**: pick the Exterior Details tool on a story with no wall face; look at the strip.
**Observed**: the strip has no state line at all, and with Block armed it says **Ready** even
with 19 blocking issues in a 20-story draft. (Headless on the Finishes tab the state text was
empty, because no tool row exists; the windowed Block case shows the false "Ready".)

`BuildingStudio.get_editor_snapshot()` (`:344`) publishes no `tool_state` and no `tool_hint`;
`BuildingCreatorHud._tool_state()` (`:1268`) falls back to `invalid_reason` / `blocked_reason`,
which are also absent. BC4.1 has `features.get_refusal()` and `feature_issues`, but they are not
mapped. Measured: `snapshot_has_tool_state=false`, `snapshot_has_tool_hint=false`,
`tool_state_missing=Ready`.

### D5 (major) — BC4.1's context rows are published but never rendered

`snapshot["feature_context"]` carries the stack summary, split levels, the anchor-recovery row
and roof alternatives with `action` / `payload`. No HUD code reads `feature_context` (grep: 0
hits in `ui/`); `_sync_context()` (`:1061`) renders only `selection.rows`, `anchor_blocked`,
`selection.actions` and `issues`. So a linked-stack detach or a roof-profile alternative has no
visible control, even though BC4.1 wrote the data for it (its own test asserts the row shape).

The same is true of `settings`, `feature_controls`, `feature_issues` and `massing`: published on
every snapshot, read by no HUD file. In particular `feature_controls` / `settings.controls` hold
the session's current control values, while `CreatorPanelControls` re-renders from each catalog
row's `default`; after D1 is fixed the panel would still show defaults rather than the session's
values.

### D6 (major) — the side panel leaves the screen on a 20-story draft

**Input**: 20 stories (one block on story 1, 19 added), 38 blocking issues, any window size.
**Observed**: `_side_panel` min-height is 1415 px and `Control.size` cannot be smaller than its
minimum, so `layout_for_size()`'s 608 / 788 / 968 px (viewport height − 112) is ignored.
Physical rects (scale applied):

| Window | Side panel physical | Bottom edge |
|---|---|---|
| 1280×720 | y 76.8, h 1145.6 | 1222 (502 px off screen) |
| 1600×900 | y 96, h 1415 | 1511 (611 px off screen) |
| 1920×1080 | y 115.2, h 1698 | 1813 (733 px off screen) |

`_build_side_panel()` (`:666`) puts every issue into an unbounded `_issues_box` (`:696`); the
panel has no outer ScrollContainer. The screenshot shows the issue list running off the bottom,
and the last story rows and the Save / Save & Place buttons are unreachable. BC4.5's layout test
uses 3 stories and no issues, so `bounds.encloses(rect)` passes there.

### D7 (major) — HUD layout uses physical pixels under a scaled canvas

**Input**: resize the window away from 1600×900.
**Observed**: at 1280×720 the HUD is drawn at 0.8 scale, so it occupies only 1024×576 of the
window and leaves the bottom-right empty. At 1920×1080 it is drawn at 1.2 scale: the top bar is
2265 px wide, the side panel starts at x 1900, the catalog bottom is 1276 — all off screen. At
1600×900 it is 1:1 and correct.

**Code path**: `project.godot` uses `window/stretch/mode="canvas_items"` with a 1600×900 base.
`BuildingCreatorHudHost._on_viewport_resized()` (`:229`) passes
`get_viewport().get_visible_rect().size` (the physical window size) to
`BuildingCreatorHud.layout_for_size()` (`:266`), which positions panels in those pixels; the
canvas then scales them by `window / 1600×900`. Measured `get_final_transform().get_scale()`:
0.8 at 1280, 1.0 at 1600, 1.2 at 1920.

`test_bc45_catalog` calls `layout_for_size()` directly, and `creator_preview.tscn` sets
`content_scale_size` to the requested layout, so neither ever sees the transform. The BC4.5
screenshots are therefore correct for the preview and wrong for the game.

### D8 (minor) — the legacy Studio column stays on screen beside the HUD

With the HUD bound (`hud_bound=PASS`), `chrome_title_visible=false` and
`chrome_hint_visible=false`, but `chrome_panel_visible=true`: the left column (Lot, Story,
Height, Add floor/Duplicate/Delete floor, Snap, Thickness, Roof, Facade, Cutaway, Isolate, View,
Delete selected) is still drawn over the viewport and duplicates the context panel's **Delete
selected**. `_chrome` holds four blocks — `Title`, `Hint`, the fallback cost block
(`BuildingStudio.gd:1848`) and the actions block — but **not** `%PanelBox`; `_set_chrome_visible()`
(`:1225`) therefore never hides the column. The comment above it says the fallback group "must
not double" the HUD. Visible in all three frames.

### D9 (minor) — the district camera leaks WASD while Studio is open

**Input**: open Studio, hold W (`camera_pan_forward`) for 14 frames.
**Observed**: the district camera moves **19.378 m** behind the Studio. The session pauses the
clock and blocks the district viewport, but `RTSCamera3D._process()`
(`systems/interaction/RTSCamera3D.gd:43`) polls pan every frame with only a `MODAL` guard;
`BuildingStudio.close()` does not save or restore the district camera, so DESIGN's "leaving
restores … camera" is not met. Reproduced deterministically in the windowed probe
(`camera_leak=FAIL`).

### D10 (gate) — the integrated tree is red

`scripts/test.sh` exits 1 on the two `test_building_math` assertions above. Everything in
Wave 4's own suites passes; the wave gate does not.

---

## 4. Snapshot publication vs HUD consumption

| Snapshot key | Producer | HUD reads it | Effect |
|---|---|---|---|
| `catalog` | BC2.1 | yes (5 structure rows) | only Structure is usable |
| `feature_catalog` | BC4.1 `:366` | **no** | all six feature tabs empty (D1) |
| `tool_state` / `tool_hint` | **nobody** | yes | never renders (D4) |
| `selection.rows` | BC2.1 | yes | block/wall rows work |
| `selection.anchor_blocked` / `anchor_reason` | **nobody** | yes | blocked-anchor UI dead (D2) |
| `selection.actions` | **nobody** | yes | reattach/remove dead (D2) |
| `feature_context` | BC4.1 `:367` | **no** | linked/split/anchor/roof alternatives invisible (D5) |
| `feature_controls` | BC4.1 `:368` | **no** | live control values never shown (D5) |
| `feature_issues` | BC4.1 `:369` | **no** | only `issues` reaches the panel |
| `settings` (CR-053) | BC4.1 `:862` | **no** | the inspector is built from `catalog` instead |
| `massing` | BC4.1 `:370` | **no** | no stack/pad summary |

HUD intents against the real session:

| Intent | Session answer |
|---|---|
| `select_tab`, `select_tool`, `select_story`, `undo`, `redo`, `delete_selection`, `frame_view`, `top_view`, `oblique_view`, `request_close`, `save_template`, `save_and_place` | accepted |
| `set_property roof/facade/thickness/lot` | accepted |
| `set_property finish` | refused (D3) |
| `set_property paint_scope` | refused (D3) |
| `selection_action` | refused (D2) |
| `feature_action` | accepted, but nothing in the HUD ever sends it |
| `apply_lot` | always false in Studio (fine; only live mode uses it) |

Separate from intent names: the tool label and strip are resolved from the **active tab's** rows
only (`CreatorCatalog.entry_for`), so a tool that belongs to another tab reads as "No tool" even
when the snapshot carries it — D1b.

---

## 5. Layout contrast (measured, real entry)

`layout_for_size()` values at the three window sizes; physical = value × canvas scale.

| Viewport | Top bar | Side panel | Catalog | Canvas scale | Physically inside? |
|---|---|---|---|---|---|
| 1280×720 | 16,16 1248×64 | 944,96 320×1432 | 16,482 760×222 | 0.8 | panels yes, but only 80 % of the window is used |
| 1600×900 | 16,16 1568×64 | 1264,96 320×1415 | 16,662 760×222 | 1.0 | side panel no (bottom 1511) |
| 1920×1080 | 16,16 1888×64 | 1584,96 320×1415 | 16,842 760×222 | 1.2 | no (right 2265, bottom 1276/1698) |

The compact and wide frames show the consequence: compact is a small HUD in a large window,
wide loses the right-hand panels and the top-bar actions, and both lose the bottom of the
context panel with 20 stories.

---

## 6. Reproduce

1. **D1/D4/D5**: run the game, press Build → Studio, click Roofs. Expect 10 roof rows; see the
   empty state. Select a roof through `StudioSession.select_tool(&"gable")`: the top bar reads
   "No tool".
2. **D1b**: arm Block on Structure, then press Roofs. The top bar reads "No tool" and the
   strip loses the Block hint although Block still draws on the view.
2. **D2**: draw a 12 × 4 block, place a window at its south wall centre, then add a crossing
   block over the wall. The issue list shows the split warning; the context panel shows no
   anchor note and no action.
3. **D3**: Finishes tab, press any swatch; the status line says the action is not available.
4. **D6/D7**: add 19 floors and resize the window to 1280×720 and 1920×1080; compare the frames
   in this folder.
5. **D9**: with Studio open, hold W for half a second, close Studio; the district camera has
   moved.

---

## 7. Not checked

- The windowed `run_tests.gd -- studio` lifecycle sweep was not re-run; BC4.1 recorded 388/0 and
  this review used the real scene instead.
- Gamepad input, touch, and a real mouse (all input in the probe is synthetic and pushed to the
  viewport; the hover-ownership rule reads the real hovered control).
- Live-lot apply (`apply_lot`), templates and variants — BC5/BC6 scope.
- Visual quality of the mesh outputs; only the frames listed above were inspected.

---

## 8. Files written by this review

- `agent-runs/building-creator/wave-4/BC4.studio-hud.review.md` (this file)
- `agent-runs/building-creator/wave-4/BC4.studio-hud.review.done`
- `agent-runs/building-creator/wave-4/BC4.review.compact.png`, `BC4.review.base.png`,
  `BC4.review.wide.png`

No product file was edited. My probe files (2 scripts, 1 scene, 3 shots) were deleted from
`.review-probe/`. A foreign `.review-probe/bc4_assembly_probe.gd` (header: "BC4.assembly.review
probe", timestamp 03:23) appeared in that folder after my cleanup; it is another reviewer's
file and was left untouched. The saved blueprint from the save/reopen probe was deleted from
`user://blueprints` through `BlueprintLibrary.delete_user()`.
