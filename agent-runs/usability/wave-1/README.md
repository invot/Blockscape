# Usability wave 1 — closure

Closed 2026-12-19 on `main` (working tree from wave start commit `76be4de`).

- Tasks: UX1.1 game menu and save safety; UX1.2 input and tools; UX1.3 notices; UX1.4 player
  messages; UX1.5 utility status.
- Checks: all five second-round checks are OK (`UX1.1.check.done` … `UX1.5.check.done` = OK).
- Stale lane artifacts cleared: `UX1.2.done`, `UX1.4.done` and `UX1.4.fix.done` are set to PASS;
  `UX1.1.report.md` figures refreshed (17 tests, 291 assertions; `hud_binding` 665/0) and the old
  `hud_binding` failure note removed; the two stale `UX1.4.fixed_*_1280x720.png` screenshots were
  deleted and `UX1.4.report.md` points at `UX1.4.check.md` §2 for the passing windowed re-run.
- Wave-close follow-ups from the UX1.1 check:
  - `ui/menu/save_list_panel.gd`: `get_row_detail()` returns `""` while the Autosave row shows its
    delete-confirm row.
  - `ui/HUDRoot.gd` and `scenes/TitleScreen.gd`: a failed `delete_slot()` posts the error notice
    `Could not delete that save. The file may be locked or read-only. Close other apps using it,
    then try again.` (severity 2).
  - `scenes/Main.gd:128`: the failed-load notice reads `No saved game could be loaded. Try another
    save or start a new game.`
  - Covered by `tests/test_ux11_game_menu.gd` (17 tests, 291 assertions).
- Integration windowed check (real 1280x720 window, real `scenes/Main.tscn` + live HUD):
  **92 checks, 0 failures, exit 0**. Confirmed end to end: Esc opens the Game menu and Esc closes
  it; the quit prompt appears and Cancel/Save work (Save writes a named slot, then the app quits);
  right-drag pans the camera and keeps the armed road tool and live stroke; Delete removes a
  building at once and the card's Undo restores it; a building that lost its power and water
  sources shows `Not connected` rows and the `Connect water and power` action. Screenshots:
  `UX1.integration_game_menu_1280x720.png`, `UX1.integration_right_drag_1280x720.png`,
  `UX1.integration_delete_undo_1280x720.png`, `UX1.integration_not_connected_1280x720.png`,
  `UX1.integration_quit_prompt_1280x720.png`. The temporary driver scripts were deleted.
- Contract requests: `CR-078` stays open; `CR-079` stays accepted (`docs/CONTRACT-REQUESTS.md`).
- Gates (ahead of the wave commit):
  - `bash scripts/check.sh` — `check: 542 scripts, 0 parse failures`, `check.sh: OK (project parse)`, exit 0.
  - `bash scripts/test.sh architecture` — `test_architecture.gd 899 assertions, 0 failures`, exit 0.
  - `bash scripts/test.sh` (full suite) — 114 test files, `tests: 55940 assertions, 0 failures`, `test.sh: OK`, exit 0 (cp55 fuzz: 2400 cases in 3443117 ms).
- Tags: `usability-wave-1-end`; `usability-wave-2-start` on the same commit.
