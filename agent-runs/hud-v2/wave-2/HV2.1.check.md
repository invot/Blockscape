# HV2.1 reviewer check

Reviewer run 2026-12-13, main at e93d84d then the fix commit, D:\projects\Blockscape. Prompt
(`docs/hud-v2/prompts/HV2.1.prompt.txt`), report, code and suite checked.

**Verdict: PASS** — the first review returned FAIL for one undisclosed write-grant breach and two
undisclosed scope deviations. All three are now recorded in the report, and the changed test's
assertions are unchanged in strength. No code changed for this review.

## Checks run

- `bash scripts/test.sh hv21_catalog` → exit 0, **282 assertions**, 0 failures (269 at the task's
  run; +13 from the later CR-076 fix, outside this task).
- `bash scripts/test.sh test_building_math` was not run in this task; the edited test is covered by
  the architecture and release suites it already ran in (879/0 and 1,166/0 this pass).
- `bash scripts/check.sh` → exit 0, 519 scripts, 0 parse failures.
- `bash scripts/test.sh architecture` → exit 0, 879 assertions, 0 failures.
- The other HUD suites in the same pass: `hv11_regions` 146/0, `hv12_outline_tools` 84/0,
  `hv13_commit_quality` 848/0, `hv14_tools` 17/0, `hv15_preview` 27/0, `hv41_release` 1,166/0, all
  exit 0.
- The full gate was not run in this task (the user runs it separately).

## Gaps from the first review, and their closure

- **Out-of-grant edit of `tests/test_building_math.gd`.** The report now records it as a
  write-grant exception: three setup lines in
  `test_the_studio_tile_opens_a_new_shell_end_to_end`
  (`set_tree(FlyoutContent.tree_for(&"build", …))` and `select_tab(&"my_designs")`), needed
  because the Studio tile moved under Buildings > My designs in the three-column catalog.
  **No assertion changed.** Compared with `9f333ba^`, the same four assertions run (Studio tile
  present, sheet closes, studio layer opens, studio opens) plus the blueprint check; only the
  path to the tile is new. The change does not weaken the test.
- **`CatalogColumn` path deviation.** Recorded: shipped at `ui/widgets/catalog_column.gd`
  (allowed new-file area), moved to the prompt's `ui/flyout/catalog_column.gd` by Wave 3
  (`19b02ea`). The report now says both.
- **`HUDRoot.gd` scope extension.** Recorded: `9f333ba` adds the `catalog:goto:` early return and
  the `planner:` forwarding in `_on_flyout_action` (10 lines) beyond the grant's drawer-context
  and `set_panel_rect` scope. It is HUD-side drawer routing and is needed for the Plan items; it
  is now stated.

## Claims that held (unchanged from the first review)

- Three columns, tab strip, the plan and build tiles, the plan items, the windowed grid with
  `row_height_px`, the scroll range, the four margin cases at 900 × 600 / 1280 × 720 /
  1920 × 1080 / 360 × 800, and the HUD pass-through are delivered and tested.
- The `catalog` enter/exit tone is emitted, the drawer toast and the phone sheet are wired, and
  the build arm and place path is now covered (CR-076 fix `2068f9f`, outside this task).
- No screenshot and no windowed record; the report states NOT RUN.

## Remaining notes (not gaps)

- The catalog has no windowed `--catalog` pass; the report states it.
- The drawer context is computed in `FlyoutContent`; `HUDRoot` only passes it. A later task can
  move it, as the report says.
