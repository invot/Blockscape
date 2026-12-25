## RB2.5 — HUD: quote and map controls · PASS (lane checks)

- Base b249050b8ef66f0b028868e2f2f8ef4e196c7d1f at `road-building-wave-1-end` (Wave 2 preflight). Godot 4.8.beta3.official.c51ff06e8 via `scripts/godot.sh`. Highest available effort throughout; no reduced-effort exceptions. Read AGENTS.md, skills 10/01/00/08/07, the wave-2 handoff and RB2.1–RB2.4 interfaces, and `RB2.5.prompt.txt`.
- Created `ui/road_building/road_plan_hud.gd` (+ UID), `ui/road_building/road_plan_hud.tscn`, `tests/test_rb2_5_h.gd` (+ UID), `agent-runs/road-building/wave-2/RB2.5.{interface.md,report.md,done}` and `RB2.5.evidence/`.
- Edited only lane H files: `ui/HUDRoot.gd` (mount `RoadPlanHud` in the modal-surface band, `get_road_plan_hud()`, dock it in `layout_for_size`).
- No frozen signature changed. No contract requests; uses only CR-200 seams and existing facades.

### What was built

- **Plan panel** (right edge above the bottom panel, `CardPanel` styling): title with draft state ("No changes" / "1 street planned" / "N streets planned"); north indicator ("N ↑") and live ortho scale ("100 px = N m" from the WorldRefs camera, fallback "— m"); height contour legend ("Contours 1 m · 5 m"); grade legend swatches (Flat 0–3%, Steep 3–8%, Very steep 8%+); ground readout from `TerrainService.road_plan_sample()` showing the sample's `label` ("5.0 m · 10.0%").
- **Independent aids and views**: Grid and Magnets toggles call `ToolService.set_option(&"snap"/&"magnets", …)` and reflect snapshot `grid`/`magnets`; Inspect in 3D and Grade call `road_plan_intent(&"inspect"/&"grade")` and reflect snapshot `inspecting`/`grade`. The mode label says "Map view" or "3D inspection".
- **Local vs whole quote**: "Whole plan" shows the positive `cost_cents` total in whole money plus "120 m · 4.0% grade". "Latest span" shows the last item's price delta ("+§ 3,000"). A full-width line under them shows the latest span's length, worst grade and how many existing roads it touches (count only, no ids). A refused quote shows "Can't apply: <reason>" in red beside the totals and disables Apply.
- **Actions**: Undo/Redo emit `undo`/`redo` and reflect `can_undo`/`can_redo`; Apply plan is enabled only when `dirty` and `reason` is empty (tooltip explains why when disabled); Discard reads "Exit roads" when clean and "Discard plan" when dirty. Every control has real text, a tooltip and `focus_mode = ALL`.
- **Dirty exit prompt**: `exit_pending` opens a full-HUD shade and centred card ("Unsaved road plan", "<N streets> drawn. Keep editing, Apply the plan, or Discard it.", "Nothing is built or charged until you apply the plan.") with Keep editing, Apply plan and Discard. Esc and the modal cancel path keep the draft (`_input`/`_unhandled_input` → `cancel_prompt()` → `road_plan_intent(&"keep")`); the shade stops clicks to the world.
- **Refresh**: listens to `ToolService.road_plan_changed` and `EventBus.tool_options_changed`, and polls the snapshot at 10 Hz for gesture changes. Pure static `build_view()` maps the snapshot to strings and enabled states so the rules are tested without a window.

### Commands and results (isolated APPDATA `build/app-rb2-h`)

| Command | Exit | Assertions | Result |
|---|---:|---:|---|
| `bash scripts/check.sh res://ui/HUDRoot.gd` | 0 | — | 1 script, 0 parse failures |
| `bash scripts/check.sh` | 0 | — | 711 scripts, 0 parse failures |
| `bash scripts/test.sh rb2_5_h` | 0 | 210 | 0 failures |
| `bash scripts/test.sh hud_binding` | 0 | 704 | 0 failures |
| `bash scripts/test.sh architecture` | 0 | 1093 | 0 failures |
| `bash scripts/test.sh contract` | 0 | 712 (404 + 308) | 0 failures; the two invalid-provider errors are the existing negative cases |
| `"$(bash scripts/godot.sh)" --path . --quit-after 120 -- --dev` | 0 | — | windowed Forward+ launch, Vulkan 1.4 on the RX 9060 XT, no errors |

Logs are in `RB2.5.evidence/{check_hudroot,check_all,rb2_5_h,hud_binding,architecture,contract,windowed}.txt`.

Focused coverage (`tests/test_rb2_5_h.gd`, 210 assertions): view-model formatting and disabled rules; panel follows snapshot through the real `ToolService` with a fake plan tool; Grid and Magnets independent through `set_option`; Inspect/Grade intents and mode label; 3D inspect and return keep the same draft total; Undo/Redo reach local history only; ground readout equals the `TerrainService.road_plan_sample()` label; reason/insufficient-funds disables Apply and reports the reason while keeping the draft; dirty switch deferral; prompt Keep/Apply/Discard; Esc via both `_input` and `_unhandled_input`; prompt Apply and direct Apply each publish one command and one history entry; prompt spans the HUD rect; HUDRoot mounts the HUD once in the modal-surface band; panel stays inside 1440×900, 1280×800 and 1113×695 (≈1280×800 at 1.15 UI scale) and clears the bottom panel; all 11 buttons are focusable with text and tooltips; no internal `seg_`/`rn_` ids reach visible text; lane imports no system/data resource.

### Follow-ups and limitations

- **Windowed visual check of the panel and prompt: NOT RUN by this lane.** The plain windowed launch exited 0 but does not open Roads or draw a plan, so it shows only that the HUD mounts and the game starts. The combined RB2.1 board (run by C) draws two streets, rejects funds, toggles grade/inspect, opens the dirty prompt and applies, and covers the real-material appearance and cursor-near-edge behaviour. Headless assertions here cover geometry, visibility, enabled states and intents, not pixels.
- The full headless suite was not run by this lane (C owns the combined gate). At the time lane I reported, two sibling failures existed outside lane H (`rb2_4_r` and `cp23_road_batch`); lane H saw neither in its own filters.
- Residual risk: Esc while the prompt is open is handled in the HUD's `_input` before the world controller, but the real pointer/key path across the SubViewport is not covered by a windowed input capture in this lane; the headless tests drive the handlers directly.
