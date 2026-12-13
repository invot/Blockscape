## HV2.1 — The column catalog: report

Written 2026-12-12 by the pack paperwork pass. The original run left no report and no `.done`.

### What the task asked for

- `FlyoutDrawer` keeps its class, signals, `open_with`, `close`, `is_open`; gains
  `set_panel_rect(rect)`, `set_override(content)`, `clear_override()`, `has_override()`; `HUDRoot`
  passes `get_catalog_rect()`.
- Columns: category, sub-category only when there are subs, and the item area (search pill, then
  titled tiles with picture or icon, name and price, horizontal scroll).
- `FlyoutContent.tree_for(mode, context)` for every mode exactly as §2 says: Build (Buildings,
  Props), Community (Plan, Communities, Streets, Lots, Zones, Services, Rules), Terrain (Shape,
  Roads, Water placeholder, Plants), Settings (Game, Graphics, Sound, Music, Difficulty, Controls).
  No Build > Access, no Terrain > Fences.
- The collapse rule enforced by the renderer for any data: a single-child level is not drawn, and no
  label equals its parent's.
- Gating: with no community, every Community category except Plan and all of Build is disabled with
  its reason and a CTA `catalog:goto:community/plan`; Build's sentence changes to "Make a lot first"
  once a community exists without lots; Terrain is never gated.
- Items keep today's action ids plus the `planner:*` actions; nothing in `systems/` changes.
- Expose `CatalogColumn` at `ui/flyout/catalog_column.gd` for Wave 3.

### What is on main

Commit `9f333ba`:

- `ui/flyout/flyout_content.gd` (+296): `tree_for()`, `tree_for_mode()`, the four mode trees, the
  gating reasons and `GOTO_PLAN`.
- `ui/flyout/catalog_tree.gd` (new): the collapse rule and the tree walk.
- `ui/chrome/flyout_drawer.gd` (+398): `set_panel_rect()`, `set_override()`, `clear_override()`,
  `has_override()`, the column layout, the item area and the search.
- `ui/HUDRoot.gd` (drawer context and panel rect), `ui/widgets/catalog_column.gd` (moved to
  `ui/flyout/catalog_column.gd` by Wave 3, which is the §8.3 path).
- Test: `tests/test_hv21_catalog.gd` (292 lines).

### Test

`bash scripts/test.sh hv21_catalog` → `282 assertions, 0 failures`, exit 0 (269 when this report
was first written; the CR-076 follow-up commit `2068f9f` added 13 assertions for the Build placement
item). It checks every mode's tree against the §2
tables; the collapse rule on synthetic trees (single child, repeated label, empty category); no label
repeating its parent in any mode for an empty and a populated context; the three gating states and
the CTA; search filtering; each item's action; and Settings showing no sub-category column.

### Not done, or only partly done

- No screenshot and no windowed record. The prompt asked for a new sandbox (only Community > Plan
  live, Build explaining itself), a drawn and committed circle, the unlock, and Settings > Game with
  no second level.
- No `HV2.1.*.png` exists in `agent-runs/hud-v2/wave-2/`.

### Reviewer check

The `mkcheck.sh` step 4 reviewer check was never run for this task. `bash agent-runs/hud-v2/mkcheck.sh 2 HV2.1` exited 0 and wrote `agent-runs/hud-v2/wave-2/HV2.1.check.prompt.txt`; no reviewer has answered it, so there is no `HV2.1.check.md` or `HV2.1.check.done`.

### Visual check

NOT RUN. The wave-2 folder holds only `wave2.{check,arch,test}.log`.

### Contract requests and known gaps

- Contract requests: none; the §8.3 names are as proposed (`set_panel_rect`, `set_override`,
  `clear_override`, `has_override`, `tree_for`, `CatalogColumn`).
- Known gaps: the windowed catalog pass is missing.
