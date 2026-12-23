# BM2.4 report (lane H): style selection and customization

## Revision
`build-mode-wave-2-start` plus this wave's uncommitted files.

## Files
- `ui/block_builder/block_builder_hud.gd`: Style tab, Wave 1 controls hidden on a design with a family, panel as tall as its content, readable icons on dark buttons, no draft line or Discard at baseline, Delete on "Unfinished" (second press confirms), one Shuffle at a time.
- `ui/build_mode/bm2_4_h/style_panel.gd` (new): scope switch, ten family cards (drawn sample house, swatch or house mark as fallback; name always shown), hover preview, choice rows with state in words, per-row lock and back-to-automatic, Shuffle, Customize, Match selection, Lock, Unlock, Restore automatic. The padlock is an inline SVG, so no new asset file.
- `tests/test_bm2_4_h.gd` (new): fixture with automatic, hand-set, locked and hidden rows, then the real `BlockSession`.
- No older test changed by this task. `assets/icons/build-mode/` is unused.

## Commands (APPDATA in scratch)
| Command | Exit |
|---|---|
| `bash scripts/check.sh` (620 scripts) | 0 |
| `bash scripts/test.sh bm2_4_h` (80 assertions) | 0 |
| `bash scripts/test.sh bm1_4_h` (75) | 0 |
| `bash scripts/test.sh architecture` (983) | 0 |
| `bash scripts/test.sh assets_credits` (27) | 0 |
| `bash scripts/test.sh` (73442 assertions, 0 failures) | 0 |

An earlier full run had 7 failures: 6 were BM2.2's in-flight private access (since fixed), 1 was my first padlock SVG lacking a credit row (file removed).

## Observed (scripted windowed runs, synthetic input, real providers; not a human at the mouse)
`BM2.4.evidence/`: `run.sh`, `style_probe.gd`, screenshots.
- 1280x720 and 1920x1080: panel inside the view, clear of the top bar and status line; ten cards with sample houses.
- Real clicks: apply Victorian, lock trim, pick a wall material, Shuffle twice (two steps), one Ctrl+Z (one step), surface scope and a wall click (zoomed in).
- Save, new, reload: family, overrides, seed and rules equal. Resize to 3 storeys kept the family.
- `sheet.jpg`: small, medium and tall box in all ten styles. Set through the session, not drawn by mouse. Styles read as distinct.
- `old_look.jpg`: standing Wave 1 cottage keeps its look and controls; "Apply changes" icon is readable.
- 1920x1080 captures predate the padlock change.

## NOT RUN
- Close inspection of entrances and foundations in every style (`sheet.jpg` is too distant).
- Mouse-drawn boxes per style, `-- --dev` hand play, 2560x1440, interface scale 150 %, title-screen builder, real hover preview screenshot (preview calls are covered by the test).

## Cross-lane finding (owner BM2.2, `BlockBuilder.gd`)
In Surface scope a click near the middle of a wall often hits that side's resize handle, which starts a resize and selects no surface. On a new 6 x 6 m house at the opening camera distance, four wall and roof-edge clicks all did this; after zooming in it works. Suggested fix: in surface scope, a handle press released without movement should select the bay behind it (or hide the side handles in that scope).

## Interface examples
```gdscript
request_action(&"set_family", {"value": &"victorian", "scope": &"building"})
request_action(&"choose", {"field": "lights", "value": &"", "state": "off", "scope": &"part"})
preview_action(&"set_family", {...}) / clear_preview()   # card and swatch hover
request_action(&"discard_draft", {"value": &"draft:design:kept-..."})
```

## Contract requests
None.

## Open risks
- Material options list the family's materials then every paint, so the Finish tab scrolls.
- Cards are drawn one per frame the first time the panel opens.

## Polish (manager review)
Shorter cards: all ten names are on whole words and all ten cards show at 1280x720. A list the screen cuts off shows "Scroll for more" (6 of 10 cards at 150 % UI scale). `720_1_style.jpg` (replaced), `720_150pct_style.jpg`, `fit_probe.gd`; `check.sh` 0, `bm2_4_h` 0. The full suite was not rerun after this change; the 150 % item under NOT RUN is now covered for the Style tab only.
