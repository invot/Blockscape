# HV2.1 reviewer check

Reviewer run 2026-12-13, main at 2068f9f, D:\projects\Blockscape. I checked the prompt
(`docs/hud-v2/prompts/HV2.1.prompt.txt`), the report, the delivered code at `9f333ba` and the
current suite. I did not change any project file. The later CR-076 fix (commit `2068f9f`) is
out of scope for this review; it accounts for the suite moving from 269 to 282 assertions.

**Verdict: FAIL** — the catalog is delivered and its trees, collapse rule and gating hold, but
the task edited a legacy test outside its write grant and did not record it. The prompt names
`ui/flyout/catalog_column.gd`; the file shipped under `ui/widgets/` and only moved in Wave 3.

## Checks run

- `bash scripts/test.sh hv21_catalog` → exit 0, **282 assertions**, 0 failures. At the task's
  commit the pack's own log records **269 assertions, 0 failures**
  (`agent-runs/hud-v2/wave-2/wave2.test.log`).
- `bash scripts/check.sh` → exit 0 (519 scripts, 0 parse failures).
- `bash scripts/test.sh architecture` → exit 0, 879 assertions, 0 failures.
- Full gate `bash scripts/test.sh`: started; the long cp55 suite was still running when this
  review ended, so no full-gate result is recorded here.

## Claims that held

- `FlyoutDrawer` keeps its class, signals, `open_with`, `close` and `is_open`, and adds
  `set_panel_rect`, `set_override`, `clear_override` and `has_override`
  (`ui/chrome/flyout_drawer.gd:186-219`). `HUDRoot.layout_for_size` calls
  `_flyout.set_panel_rect(_catalog_rect)` (`ui/HUDRoot.gd:654`).
- `FlyoutContent.tree_for(mode, context)` builds all four modes
  (`ui/flyout/flyout_content.gd:704-717`), with every §2 table asserted in
  `tests/test_hv21_catalog.gd:68-116`: Build (Buildings with Residential/Commercial/Civic/My
  designs and the Studio tile, Props, no Access), Community (Plan New/Presets/Drafts,
  Communities, Streets with Roads/Alleys/Paths, Lots Draw/Erase/Lot rules, Zones, Services,
  Rules), Terrain (Shape, Roads, Water placeholder, Plants), Settings (six categories straight
  to cards, no sub column).
- The collapse rule lives once in `CatalogTree.normalize` (`ui/flyout/catalog_tree.gd:19`) and
  is tested on synthetic trees: a single child folds, a repeated label folds, an empty category
  goes, and a disabled category stays (`tests/test_hv21_catalog.gd:121-165`).
- No label repeats its parent in any mode, for an empty and a populated context
  (`tests/test_hv21_catalog.gd:168-181`).
- Gating: with no community every Community category except Plan is disabled with its reason
  and a `catalog:goto:community/plan` CTA, and the whole of Build is disabled; with a community
  and no lots Build says "Make a lot first"; Terrain is never gated
  (`tests/test_hv21_catalog.gd:185-202`; `flyout_content.gd:766-770`, `844-856`).
- The CTA switches mode and selects Plan (`tests/test_hv21_catalog.gd:250-270`), search filters
  the item area, and an item sends its action (`tests/test_hv21_catalog.gd:273-292`).
- Items keep the action ids the prompt lists: `tool:<id>` (Lots Draw/Erase, Services Utilities,
  Shape, Zone), `road_pick:`, `prop_pick:`, `launch:`, and config rows (Rules, Lot rules,
  Settings cards). Confirmed in `flyout_content.gd` and the tree tests.
- Nothing in `systems/` changes in `9f333ba`; the report says so and the commit stat confirms
  it.
- Settings draws no sub-category column and an override hides the catalog
  (`tests/test_hv21_catalog.gd:295-315`).

## Claims that did not hold, or gaps

- **Write grant: `tests/test_building_math.gd` was edited and not recorded.** The prompt lists
  16 legacy test files that may change; `test_building_math.gd` is not one of them. `9f333ba`
  adds three lines to `test_the_studio_tile_opens_a_new_shell_end_to_end` (set the new tree and
  select `my_designs`). The change was needed to keep that test green, but the write grant says
  "update a legacy test only where it asserts the layout or behaviour this task deliberately
  changes; say which assertion changed and why in the report". The report's file list and its
  test section do not mention it; only the commit message does ("test.sh green after the
  building_math fix"). This is an undisclosed file outside the grant.
- **`CatalogColumn` did not ship at the prompt's path.** The prompt says "Expose `CatalogColumn`
  (`ui/flyout/catalog_column.gd`) for the planner in Wave 3". `9f333ba` created
  `ui/widgets/catalog_column.gd` (the grant allows "new files under `ui/widgets/`"), and Wave 3
  moved it to `ui/flyout/catalog_column.gd` (`19b02ea`). The requirement is satisfied now; at
  this task's delivery the named path did not exist.
- **The `HUDRoot.gd` change is slightly wider than the grant.** The grant allows "the drawer
  context and the `set_panel_rect` call only". The commit also adds the `catalog:goto:` and
  `planner:` forwarding in `_on_flyout_action` (`9f333ba` diff, +10 lines). The Plan items need
  it, and it is HUD-side drawer routing, but it is not the two named things.
- **No windowed pass.** The prompt asks for a new sandbox, the gated Build catalog, a circle
  community committed, the unlock and Settings > Game. The report states NOT RUN and no
  `HV2.1.*.png` exists.
- The suite does not assert the drawer keeps a category's selection across a re-open or the
  horizontal scroll of the item row; neither is in the prompt's test list, so it is recorded as
  depth, not a gap.

## What must change for PASS

1. Record the `tests/test_building_math.gd` change in the report as a grant exception with the
   assertion that changed and why (or revert it and let the integrator take the edit). The
   prompt's rule for legacy tests is explicit.
2. Record the `CatalogColumn` path deviation (now resolved by Wave 3) and the `_on_flyout_action`
   scope in the report, so the handoff matches what shipped.
