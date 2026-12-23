## BM1.1 — Draft lifecycle, command boundaries and Wave 1 gate: report

- **Result:** Wave 1 accepted. No defect is left open in a sibling's file that blocks Wave 2.
- **Revision:** tag `build-mode-wave-1-start` (`69cb682`) plus the wave's uncommitted files.
- **Files created:** `core/build_mode/bm1_1_c/BuildDraftStore.gd`, `tests/test_bm1_1_c.gd` (each with its `.uid`), [interface](BM1.1.interface.md), [handoff](WAVE-HANDOFF.md), `BM1.1.evidence/`.
- **Files edited:** `core/GameState.gd`, `core/SaveService.gd`, `scenes/Main.gd`, `scenes/TitleScreen.gd`, `tests/run_tests.gd`, `CONTROLS.md`, `skills/01` (v8, additive), `skills/11`, `docs/CONTRACT-REQUESTS.md`.

### Gates, after the last code edit
| Command | Exit |
|---|---|
| `bash scripts/check.sh` | 0 (605 scripts) |
| `bash scripts/test.sh bm1_1_c` | 0 (128 assertions) |
| `bash scripts/test.sh architecture` | 0 (962) |
| `bash scripts/test.sh` | 0 (67,225 assertions, 0 failures) |
| `godot --path . -- --dev` | ran 25 s until my timeout ended it (124); no script error |

The full suite prints one `SCRIPT ERROR` while the process exits, from `PreviewPipeline.gd:244` (planner, not changed this wave). The siblings' full runs show it too.

### Sibling review
All changed files are inside the prompts' scopes and the handoff grants. BM1.4's Controls page rows (`ui/flyout/flyout_content.gd`) came with the manager's later instruction. I read the draft, gesture, history, Esc and undo code where the parts meet.

### Integrated windowed check
Scripted synthetic input into the real window, one process per phase, throwaway user folder: 52 checks passed, none failed on the final run ([log](BM1.1.evidence/windowed.log), [probe](BM1.1.evidence/gate_probe.gd)). I read the screenshots. Nobody was at the mouse.

| Step | Observed |
|---|---|
| Drag across the toolbar and back | one step, no tool pressed, toolbar fades (`1_drag_over_toolbar.jpg`) |
| Orbit, undo, redo | 60 degrees for 240 px; the plan returns exactly |
| Cancel a second gesture | Esc ends only the drag; `Ctrl+Z` waits while it is held; redo survives |
| Leave Build and return | house, funds and city history unchanged; work restored |
| Quit straight after a step, restart | the last step is back, same plan digest (`4_restored.jpg`) |
| Apply, limited funds | one charge of 6,677,300 cents, one undo entry; held `Ctrl+Z` refunds it once, exactly |
| Apply, unlimited funds | one posted charge and one refund, balance unchanged |

### Trying to break it
| Attempt | Result |
|---|---|
| Real focus loss mid-drag (another window takes focus), left, middle and right button | gesture ends, nothing changes, late release ignored |
| Esc at each level, builder and district | one rung per press; the game menu opens last |
| 12 rapid opens and closes on two houses | city untouched, one draft per house, input returns |
| Demolish a building that has a draft | offered under Templates, Unfinished; undoing the demolition reunites them |
| Load a twin district (same ids and names) with Build open | **Failed first, fixed.** The work stayed with its own district, but Enter then applied it to the twin's house. No player path loads with Build open (the HUD is hidden and its keys are blocked). `Main.gd` now closes Build when a load brings another district |

My first probe run also failed three checks because the probe dragged the house into its own garage, which the builder refuses. I changed the probe, not the game.

### The open risk, settled
Drafts of a district that no save file holds now move to the title screen's builder as free designs. That covers a district never saved, and one whose save was replaced or deleted. The button reads "Build · 1 unfinished" and the design is on the shelf (`8_title.jpg`, `9_title_shelf.jpg`). Checked after quitting to the menu and after a restart. Nothing is deleted.

### Acceptance (headless, `test_bm1_1_c.gd`)
Failed draft and district saves, stale lot, two same-named districts, unknown keys, rejected Apply, one charge with an exact refund in both funds modes: all pass.

### Contract requests
CR-090, CR-091 and CR-092 implemented and moved to Resolved. CR-093 to CR-096 stay open for their waves.

### NOT RUN
- A physical mouse and keyboard, real Alt-Tab and the operating system's own key repeat.
- The `Main.gd` close on load has no headless test; only the windowed probe covers it.
- Building on an empty lot in the window (headless only, BM1.2).

### Known gaps
Listed with owners in the handoff's "For Wave 2" section. None loses work or money.
