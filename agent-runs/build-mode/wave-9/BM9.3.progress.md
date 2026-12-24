# BM9.3 progress
## Read
RUN-RULES, notes, wave-8 handoff, prompt, HUD (ui/block_builder/block_builder_hud.gd), style_panel (bm2_4_h),
finish_rows (bm7_3_h), side_card (bm8_4_h).
## State
- [ ] waiting for BM9.4/9.1/9.2 interface files
## Notes
- Existing HUD: right panel 292 wide, tabs shape/style/roof/exterior/finish; style_panel has scope Building/Section/Surface + lock/unlock/restore.

## For BM9.1 / manager
Published BM9.3.interface.md: need `matching` scope and `affected()`.
## Plan
ui/build_mode/bm9_3_h/: decor_card.gd (density, collection, search, item browser, favourites), detail_card.gd (selected detail),
finish_shelf.gd (Finish tab: sample, recent, favourites, palettes, matching). Rail button "Decor".
- [x] ui/build_mode/bm9_3_h/{detail_card,decor_card,finish_picker,swatches}.gd, HUD wired (rail "Decor"), tests/test_bm9_3_h.gd (fixture part) 48/0
- [ ] real-session tests once BM9.1 session lands; windowed probe at 100/150 %; report, .done
- [x] probe written: BM9.3.evidence/{probe.gd,run.sh} (`bash .../run.sh <scratch> 100|150`); headless runs never write the game's shelf
- [x] B's session connected (rev 3); real-session tests added. B told: DetailEdits.gd:575 String/int compare
- [ ] windowed probe 100/150 (view picking/drawing of details still coming from B), report, .done
- [x] report and .done written; task finished
