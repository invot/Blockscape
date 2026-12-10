# BC1.3 — Camera and gesture routing: review

- Reviewer run: 2026-12-09, working tree at `2c82725` + wave-1 uncommitted work.
- Inputs read: `docs/building-creator/prompts/BC1.3.prompt.txt`, `agent-runs/building-creator/wave-1/BC1.3.report.md`,
  `docs/building-creator/DESIGN.md`, `skills/10-agent-lanes-and-handoffs.md`,
  `skills/01-architecture-contracts.md`, `skills/05-building-editor.md`,
  `skills/08-testing-and-verification.md`, `skills/11-tools-and-input.md`,
  `systems/building_editor/StudioCamera.gd`, `systems/building_editor/StudioViewInput.gd`,
  `tests/test_bc13_camera.gd`, `systems/building_editor/BuildingStudio.gd`, `BuildingStudio.tscn`,
  the four sibling prompts, and `git status`/`git diff` (read-only).
- No project file was edited. The only files this run writes are this one and
  `BC1.3.check.done`.

## 1. Deliverables and acceptance checks

| # | Requirement | Verdict | Evidence |
|---|---|---|---|
| 1 | Extend `StudioCamera`, keep existing callers | **DONE** | `orbit()` `StudioCamera.gd:45`, `zoom_by()` `:51`, `apply()` `:56`, `set_cutaway()` `:64` keep their names and parameters. The diff only adds methods and moves the near-plane body into `_update_near_plane()` `:234`. Old path driven through `BuildingStudio._gui_input` at `tests/test_bc13_camera.gd:505`. |
| 2 | Studio-only input router adapter | **DONE** | `StudioViewInput.gd:1` (`extends Node`), constructed and bound by the session only. `BuildingStudio.gd`/`.tscn` unmodified. |
| 3 | Left reserved for tool gestures; middle orbit; right pan; wheel zoom | **DONE** | `StudioViewInput.gd:39-45` owns the buttons; `:270-280` dispatches TOOL/ORBIT/PAN; `:308` wheel. Test: `tests/test_bc13_camera.gd:194` asserts left never changes yaw, pitch or distance. |
| 4 | Frame, top view, oblique view | **DONE** | `request_frame()` `:370`, `top_view()` `:375`, `oblique_view()` `:382`; keys F/T/O `:46-48`. Test `:384`. |
| 5 | Predictable pointer anchor under zoom | **DONE** | `zoom_by_at()` `StudioCamera.gd:125` dollies, measures the two plane hits and shifts the target twice. Test asserts the anchor to 2 mm (`tests/test_bc13_camera.gd:147`). |
| 6 | Viewport-local coordinates to the selected story plane with the actual SubViewport camera | **DONE** | `StudioCamera.screen_to_plane()` `:88` uses `project_ray_origin/normal` inside the camera's own viewport; `StudioViewInput.host_to_viewport()` `:182` maps the stretched host rect to `_viewport.size`; `screen_to_plane()` `:201` feeds the story plane. Tests `:59` and `:444` (640×360 host over a 1280×720 SubViewport). |
| 7 | No hit for parallel or behind-camera intersection | **DONE** | `ray_plane_hit()` `:98-116` returns `hit=false` with `parallel`/`behind`/`invalid_ray`; no-hit keys are uniform. Test `:100`. |
| 8 | Cancel capture on focus loss | **DONE** | `NOTIFICATION_APPLICATION_FOCUS_OUT` `:422`, `Window.focus_exited` `:70/:430`, idempotent `cancel_capture()` `:360`. Test `:303`, `:317`. |
| 9 | Cancel capture on modal open | **PARTIAL** | `set_modal_open(true)` `:163` cancels at once (tested `:326`), and `GameState.MODAL` blocks new input. But an auto-detected exclusive `Window` only cancels on the next press/wheel/key (`:263`, `:308`, `:325`); pointer motion skips the window scan (`:289`) and the release path checks nothing (`:262`). See B1. |
| 10 | GUI consumption before world actions | **DONE (one branch untested)** | `_panel_owns_pointer()` `:484` (explicit block, host rect, hovered Control rule at `gui_owns()` `:146`); refuses press, wheel and camera captures. Test `:270` covers the explicit block and the host rect; test `:608` unit-tests `gui_owns()`, but no test makes a real `Panel` hovered, so the `gui_get_hovered_control()` branch at `:492` is not exercised headlessly. Hover is not gated — see B2. |
| 11 | Preserve the district camera controls | **DONE** | `systems/interaction/RTSCamera3D.gd` and `project.godot` are unmodified (`git status`). Test `:505` asserts `camera_orbit`/`camera_pan_drag`/`camera_zoom_in` exist and `RTSCamera3D.set_view/zoom_by/frame_position` still answer. |
| 12 | Expose the methods BC2.1 needs without editing `BuildingStudio` or adding global actions | **DONE** | Public surface matches the report's handoff list: `bind/unbind/is_bound/set_active/set_listening/set_story_plane_y`, pointer reads `:201-219`, commands `:370-405`. No `InputMap.` or `is_action_*` in the router; `project.godot` untouched. Verified by `tests/test_bc13_camera.gd:653`. |
| 13 | Tests cover ray-plane, no-hit, ownership, cancellation | **DONE** | 13 test methods, 214 assertions, 0 failures (`bash scripts/test.sh bc13_camera`, exit 0). |
| 14 | Old Studio orbit through its existing call path | **DONE** | `tests/test_bc13_camera.gd:505` builds `BuildingStudio.tscn`, calls `studio._gui_input(...)` with a left press + motion and a wheel, and checks yaw and distance. |
| 15 | Headless gates | **DONE** | See §3. |
| 16 | Windowed check | **NOT RE-RUN by this review** | Evidence exists: `shots/acceptance_studio.png`, `_places.png`, `_undo.png` (Dec 9 03:42) and `tests/acceptance/studio_placement_acceptance.sh` says "43 checks". Re-run it when the gate is otherwise idle: `bash tests/acceptance/studio_placement_acceptance.sh`. |

Nothing in the write grant is missing. No acceptance item is MISSING.

## 2. Lane discipline

`git status --porcelain` (read-only) and attribution by each prompt's write grant:

| Path | Owner | In grant? |
|---|---|---|
| `M systems/building_editor/StudioCamera.gd` | BC1.3 | yes |
| `?? systems/building_editor/StudioViewInput.gd` (+`.uid`) | BC1.3 | yes |
| `?? tests/test_bc13_camera.gd` (+`.uid`) | BC1.3 | yes |
| `M ui/HUDRoot.gd`; `?? ui/building_creator/**` | BC1.4 (`ui/HUDRoot.gd`, `ui/HUDRoot.tscn`, `ui/building_creator/**`) | — |
| `?? systems/zoning/BuildingLotPolicy.gd` (+`.uid`), `tests/test_bc15_policy.gd` (+`.uid`) | BC1.5 | — |
| `?? systems/building_editor/ExteriorShapeKernel.gd` (+`.uid`), `tests/test_bc11_shape.gd` (+`.uid`) | BC1.1 | — |
| `?? systems/building_editor/ExteriorDraft.gd`, `ExteriorDraftHistory.gd` (+`.uid`), `tests/test_bc12_draft.gd` (+`.uid`) | BC1.2 | — |
| `M ui/chrome/**`, `ui/theme/tokens.gd`, `ui/vitals/**`, `ui/minimap/**`, `ui/flyout/flyout_content.gd`, `tests/test_hud_chrome.gd` | the user's HUD work (stated in the review prompt) | — |
| `?? docs/building-creator/`, `?? agent-runs/building-creator/**` | prompt pack and wave reports, not a code lane | — |

**Result: clean.** No file outside BC1.3's grant can be attributed to BC1.3. The three
named paths plus their `.uid` sidecars are the whole of its footprint. `BuildingStudio.gd`,
`BuildingStudio.tscn`, `project.godot`, `RTSCamera3D.gd` and `docs/CONTRACT-REQUESTS.md` are
unchanged.

## 3. Commands (real output, from the repo root)

| Command | Exit | Observed summary |
|---|---|---|
| `bash scripts/check.sh` | **0** | `check: 257 scripts, 0 parse failures` / `check.sh: OK (project parse)` |
| `bash scripts/test.sh bc13_camera` | **0** | `test_bc13_camera.gd 214 assertions, 0 failures` / `tests: 214 assertions, 0 failures` |
| `bash scripts/test.sh` (run 1) | **1** | `tests: 29363 assertions, 1 failures` — `FAIL test_assets_credits.gd: test_a_new_pack_ledger_is_honoured :: a new pack file is refused until its own ledger names it` |
| `bash scripts/test.sh assets_credits` | **0** | `test_assets_credits.gd 27 assertions, 0 failures` |
| `bash scripts/test.sh` (run 2) | **0** | `tests: 29363 assertions, 0 failures` / `test.sh: OK` |
| `bash scripts/test.sh architecture` | **0** | `test_architecture.gd 478 assertions, 0 failures` / `tests: 478 assertions, 0 failures` |

The single failure is **not BC1.3's** and is a shared-tree artefact, not a code defect:
`tests/test_assets_credits.gd:99-127` writes a probe pack into the shared
`res://assets/_ledger_probe` and asserts it is uncredited before writing its ledger. Most likely
cause: another lane's `scripts/test.sh` ran at the same time (five lanes share this tree during
the wave), so one process saw another's probe ledger. The evidence proves the test is not stable
while the tree is shared, and that it is clean when it runs alone — it does not prove the
concurrency. The integrator gate is serial (skills/10 §2), so this does not block the wave; the
probe should move to `user://` or be serialised if parallel full-suite runs stay the norm.

`test_architecture.gd` is 478 assertions, not the 477 in the report's command table.

## 4. Real bugs and gaps

Priority: B1 is the only defect on an explicit acceptance item. B2, B3 and B5 are BC2.1 traps.
B4 is a disclosed product change. N1 is test brittleness.

### B1 — an auto-detected modal does not cancel a live capture (medium)

`systems/building_editor/StudioViewInput.gd:262` handles the release before any modality test;
`:289` passes `scan_windows = false` for motion; `:507` is the only window scan.

Failure scenario: a `ConfirmationDialog` owned by another system opens during a left drag. The
release goes to the dialog (GUI), so the router keeps `Capture.TOOL`. When the dialog closes, the
next motion resumes the old stroke and its release commits it once. If the release does reach the
router, it commits while the dialog is still up. `set_modal_open(true)` is safe — the session must
call it, and the report says so — but the report also lists "a visible exclusive dialog" as a
cancellation trigger, which is not true at open time.

Suggested fix (not mine to make): in `_release()` (or before it at `:262`), when
`_modal_now(true)` and `_capture == Capture.TOOL`, call `cancel_capture(&"modal")`, return `true`
and do not emit RELEASE.

### B2 — `get_pointer_hit()` ignores GUI, modal and active state (low/medium trap)

`StudioViewInput.gd:208-211`; the same is true of the public `screen_to_plane()` `:201`.

Failure scenario: BC2.1 draws its hover preview and dimension readout from `get_pointer_hit()`
while a flyout is open. `_pointer` keeps updating over the panel (`:287`), so the preview shows
through the flyout. The report tells the session to apply `gui_owns()` itself, so this is a trap
rather than a broken claim, but the router could expose a `get_gui_pointer_hit()` or gate the
helper on `_gui_blocked`.

### B3 — `is_bound()` does not validate the host (low)

`StudioViewInput.gd:98-99` returns true with a freed `_host`; `host_to_viewport()` `:182-186`
tests `_host == null`, which a freed instance is not.

Failure scenario: the session frees the Studio view Control without `unbind()` and keeps the
router alive; the next pointer event errors with "previously freed instance" in
`host_to_viewport()`. Narrow, because the intended mount (router as a child of the host) frees the
router with the host. `is_instance_valid(_host)` in `is_bound()` would close it.

### B4 — `MAX_DISTANCE` 60 → 400 changes the existing wheel path (low, disclosed)

`StudioCamera.gd:18`, used by `zoom_by()` `:52`. The old Studio wheel now zooms out 6.7× farther.
The task says to preserve existing callers; this keeps the signature and the method, but not the
range. The report discloses it and gives the framing reason: the 200 × 250 ft lot plus a 20-storey
shell needs ~149 m at the scene's fov 50 (56.26 m half-diagonal × 1.12 / sin 25°), or ~104 m in the
test rig's default 75° fov. Accept or ask for a separate frame cap; it is a product call, not a
contract break.

### B5 — `bind()` keeps stale session flags (low)

`bind()` `:70-96` resets host, viewport, camera, pointer and the listening flag through `unbind()`,
but not `_gui_blocked` `:153`, `_modal_open` `:163` or `_active` `:112`.

Failure scenario: a session closes with a flyout open (`set_gui_blocked(true)`), keeps the router
and rebinds it for the next Studio session; every press and wheel is refused until the new session
clears the flag. Reset the three flags in `bind()`, or document that every mount sets them.

### N1 — the source-scan test is a text match (note)

`tests/test_bc13_camera.gd:653-663` uses `source.contains("InputMap.")`. A future comment that
writes `InputMap.` would fail the test without a binding. It is not vacuous, but it is brittle.
No action needed now.

### Checked and clean

- No float money, no money path, no `JSON` save, no `print()` in the new files.
- No frozen signature, signal, autoload, facade or ServiceLocator key changed.
- No `ui/` ↔ `systems/` import; the architecture test is green.
- The router emits `capture_cancelled(reason, tool_capture)` exactly once per live capture and
  exposes `is_capturing()` for the session's undo gate.

## 5. DESIGN.md seams

DESIGN.md names no camera or router signature. The four behavioural constraints that apply all
match:

1. "Middle-drag orbits, right-drag pans, and the wheel zooms" — `StudioViewInput.gd:43-45`, `:270-280`.
2. "Expose frame selection and top/oblique view controls" — `:370-387`, keys F/T/O.
3. "Escape cancels a gesture first, then leaves the tool" — `handle_key()` `:329` returns `false`
   when no capture is live, so `BuildingStudio._unhandled_input` still closes the Studio.
4. "Keep hover and pointer motion local to the viewport controller" — the router has no hover
   signal; hover is a pull API (`get_pointer_hit()`), which stays inside the viewport controller.

The "Studio input and HUD" seam in DESIGN.md (`bind_session`, `get_editor_snapshot`,
`request_editor_action`, `editor_state_changed`, key `&"building_creator_hud"`) belongs to BC1.4
and BC2.1. BC1.3 produces no snapshot field and no HUD name, so there is nothing to mismatch.

**Mismatches: none.**

## 6. Do the report's claims match reality?

Verified true: file list and untouched list; no InputMap action; no `BuildingStudio` edit; the
`reason` strings; the 400 m rationale against the 500 m far plane (`BuildingStudio.tscn:84`); the
router ownership table; the mount contract (the `BuildingStudio` root is `mouse_filter = 0`, the
`SubViewportContainer` is `2`/IGNORE); the gate numbers in §3; the windowed screenshots exist.
The report follows `skills/10 §4` (files, tests, real command output, visual evidence, contract
requests, remaining work).

False or inaccurate:

- **R1 — "`test_architecture.gd 477 assertions`"** — actual **478** (report contradicts itself: it
   also writes "architecture 478/0" later).
- **R2 — "`29362 assertions, 0 failures`"** — actual **29363** on both runs. "0 failures"
  reproduces, but only when no other lane's suite is running (see §3).
- **R3 — "12 test methods"** — actual **13** (`tests/test_bc13_camera.gd:59,100,147,194,270,303,384,444,505,577,608,631,653`).
  `test_the_host_side_panel_is_gui_not_world` is missing from the report's list.
- **R4 — every `StudioCamera` line reference is 3 lines stale**: `get_view_size` `:72` not `:69`,
   `screen_to_plane` `:88` not `:85`, `ray_plane_hit` `:98` not `:95`, `zoom_by_at` `:125` not
   `:122`, `pan_by_screen` `:148` not `:145`, `frame_aabb` `:159` not `:156`, `frame_rect` `:170`
   not `:167`, `frame_points` `:178` not `:175`, `top_view`/`oblique_view` `:188/:194` not
   `:185/:191`, `set_orbit` `:201` not `:198`.
- **R5 — "Cancellation ... a visible exclusive dialog"** — overstated (B1). The dialog blocks the
  next press/wheel/key and cancels then; it does not cancel at open, and the release path never
  checks.

Not verifiable by this review: the "parallel-lane gate history" narrative and the 43/43 windowed
result. The screenshots and the script's "43 checks" comment are present; the run was not repeated.

## 7. Verdict

**Implementation: acceptable for the wave gate.** Every deliverable is present, every headless
gate passes from a clean, idle tree, the existing Studio call path is preserved, and no lane file
was touched. The router's maths and state machine are tested to a good standard.

**Report: needs the numbers and line map fixed and one overstatement removed** (R1–R5).

**Honest gaps:** B1 (auto-detected modal), B2 (ungated hover helper), B3 (freed-host guard), B5
(stale session flags). None blocks BC2.1, but BC2.1 should call `set_modal_open(true)` for every
dialog it shows, apply `gui_owns()` before drawing hover, and set the three flags after `bind()`.

Status for the integrator: **ISSUES (non-blocking)** — no code defect that fails a gate; the
remaining work is B1 plus the report corrections, then the integrated windowed check.
