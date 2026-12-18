# UX0.1 — Seams: notices, settings keys, save slots and autosave (report)

- Lane: Integrator · serial (usability wave 0)
- Branch: `main`, worktree: `D:/projects/Blockscape` (no other worktree, no commit/tag/push)
- Files created: `tests/test_ux01_seams.gd` (+ `.uid` sidecar), `agent-runs/usability/wave-0/UX0.1.windowed_notice.png`, `agent-runs/usability/wave-0/UX0.1.windowed_scenario_fallback.png`, `agent-runs/usability/wave-0/UX0.1.windowed_autosave.png`, `agent-runs/usability/wave-0/UX0.1.toast.png`, `agent-runs/usability/wave-0/UX0.1.autosave.png`, `agent-runs/usability/wave-0/UX0.1.fallback.png`, `agent-runs/usability/wave-0/UX0.1.fixed_fallback_1280x720.png`, `agent-runs/usability/wave-0/UX0.1.fixed_fallback_1600x900.png`, `agent-runs/usability/wave-0/UX0.1.fixed_short_toast_1280x720.png`, this report, `agent-runs/usability/wave-0/UX0.1.done`, `agent-runs/usability/wave-0/UX0.1.fix.done`
- Files edited: `core/EventBus.gd`, `core/SaveService.gd`, `ui/chrome/toast_stack.gd` (notice bridge only, plus the width handling for ISSUE-2), `ui/chrome/toast_card.gd` (narrow extra grant: text wrap and a max width for the notice label only), `ui/settings/game_settings.gd`, `scenes/Main.gd` (SCENARIO fallback branch only)
- Files intentionally not edited: `tests/test_architecture.gd` has no EventBus signal list (grant unused); `tests/test_contract.gd` also lists EventBus signals but is outside the grant and unchanged (see Remaining work); `docs/CONTRACT-REQUESTS.md` untouched (integrator owns it).

## Commands run (real results, after the UX0.1 fix)

| Command | Result | Exit |
|---|---|---|
| `bash scripts/check.sh` | `check: 534 scripts, 0 parse failures` / `check.sh: OK (project parse)` | 0 |
| `bash scripts/test.sh ux01_seams` | `test_ux01_seams.gd 356 assertions, 0 failures` / `tests: 356 assertions, 0 failures` / `test.sh: OK` | 0 |
| `bash scripts/test.sh architecture` | `test_architecture.gd 893 assertions, 0 failures` / `tests: 893 assertions, 0 failures` / `test.sh: OK` | 0 |
| Windowed check (real window, isolated `APPDATA`, `--no-title`) | `WINDOWED PASSES=30 FAILURES=0` | 0 |

The full `bash scripts/test.sh` was **not re-run after this fix**. The `tests: 54907 assertions, 0 failures` full-suite run (with `tests/test_cp55_invariants.gd` fuzz taking 4,851,582 ms for 2400 cases) is the pre-fix run recorded by the reviewer in `UX0.1.check.md` §4; the two UX0.1 full-suite sessions in the earlier report (4,671,738 ms and 4,735,306 ms, both exit 0, 54907 assertions) are likewise pre-fix runs. The full suite is slow because the cp55 fuzz alone takes about 80 minutes on this machine.

## What was landed (PLAN §3.1–§3.4)

### 1. EventBus (§3.1) — `core/EventBus.gd`
Added only, nothing re-signed:
```gdscript
signal notice_posted(notice: Dictionary)
signal setting_changed(key: StringName, value: Variant)
```
The existing `toast(severity, message)` still works unchanged.

### 2. Notice bridge — `ui/chrome/toast_stack.gd` (VISIBLE, minimal)
`ToastStack._ready()` connects `EventBus.notice_posted`; `_on_notice_posted(notice)` calls
`push_toast(int(notice.get("severity", 0)), str(notice.get("text", "")))`, so the notice is rendered
by the same 4 s card as a toast. Nothing else in `ui/chrome` was touched; UX1.3 can replace this.

### 3. SaveService (§3.2) — `core/SaveService.gd`
```gdscript
const AUTOSAVE_SLOT := &"autosave"          # == SaveSlots.DEFAULT_SLOT; file stays autosave.res
const ACTION_SAVE_AS := &"save_as"
var autosave_minutes: int = 5               # 0 = off; set from game/autosave_minutes
func list_slots() -> Array[Dictionary]      # newest first
func delete_slot(slot: StringName) -> Error
func next_free_slot() -> StringName         # "save-1", "save-2", …
func has_any_save() -> bool
func get_current_slot() -> StringName       # &"" before the first save/load
func autosave() -> Error                    # writes AUTOSAVE_SLOT; keeps is_dirty() true; never changes current slot
func autosave_tick(seconds: float) -> void  # test hook that drives the same timer path
```
- `list_slots()` reads only the `SaveGame` district header with `ResourceLoader.CACHE_MODE_IGNORE`
  (no section is applied). Row keys are exactly `slot: StringName`, `label: String`, `district: String`,
  `modified_unix: int`, `autosave: bool`. `modified_unix` is the file's modified time; a missing header
  falls back to the slot file name and modified time. The autosave row's `label` is `"Autosave"`; a
  named row is `"<district> — YYYY-MM-DD HH:MM"` in the player's **local** time: `_format_save_time()` adds the system time-zone bias in minutes from `Time.get_time_zone_from_system().get("bias", 0)` (`local = unix + bias * 60`) before calling `Time.get_datetime_string_from_unix_time(..., true)` (ISSUE-3). `modified_unix` stays the true Unix timestamp and rows still sort by it.
  Ties sort by slot name; rows are newest first by `modified_unix`.
- `next_free_slot()` returns the first `save-N` whose file does not exist.
- `delete_slot()` validates through `SaveSlots.is_valid_slot()` and delegates to
  `SaveSlots.delete_slot()`; deleting the current slot clears `get_current_slot()` to `&""`.
- `save_slot()`/`load_slot()` set the current slot on success. `save_to()`/`load_from()` with the
  default path set it to `AUTOSAVE_SLOT`. `autosave()` writes `AUTOSAVE_SLOT` and **never changes the
  current slot** (ISSUE-1: the next player Save still updates the named slot), keeps `is_dirty()` true,
  emits `EventBus.save_completed(ok)` through the shared writer, and posts
  `notice_posted({"text": "Autosaved", "severity": 0})` on success or
  `notice_posted({"text": "Autosave failed. Your last save is unchanged.", "severity": 2})` on failure.
- `EventBus.action_requested(&"save_as", target)` writes `next_free_slot()` via `save_slot()` and so
  emits `save_completed(ok)` once. The existing `save`/`load`/`quit_menu`/`quit_desktop` ids keep
  their old meaning (the `save` action still writes `save_to(DEFAULT_PATH)`, as `tests/test_save.gd`
  pins; the named-player-slot Save logic belongs to UX1.1's game menu per PLAN §3.2/§3.4).
- Autosave timer: `_process(delta)` returns immediately when `DisplayServer.get_name() == "headless"`.
  Otherwise `_advance_autosave(seconds)` counts real seconds only while
  `GameState.play_state == GameState.PlayState.PLAYING` and `is_dirty()` is true; while
  `ToolService.get_active_tool()` exists and `is_armed()` is true it skips the tick without resetting
  the accumulated count; when not playing or not dirty the count resets; at
  `autosave_minutes * 60` seconds it resets and calls `autosave()`. `autosave_minutes = 0` never
  writes. `autosave()` uses the shared writer with `clear_dirty = false`, so `is_dirty()` stays true
  and the next timer period can save again.

### 4. GameSettings (§3.3) — `ui/settings/game_settings.gd`
Same `user://settings.cfg`, still load-modify-save so `[display]`, `[audio]`, `[music]` survive.
New sections `[controls]`, `[game]`, `[access]` with the eight frozen keys:

| Key | Default | Allowed |
|---|---|---|
| `controls/edge_pan` | `true` | bool |
| `controls/pan_speed` | `100` | 50, 75, 100, 150, 200 |
| `controls/zoom_speed` | `100` | 50, 75, 100, 150, 200 |
| `controls/invert_orbit` | `false` | bool |
| `game/autosave_minutes` | `5` | 0, 2, 5, 10 |
| `game/show_tips` | `true` | bool |
| `game/tips_seen` | `PackedStringArray()` | PackedStringArray |
| `access/palette` | `&"standard"` | standard, deuteranopia, protanopia, tritanopia |

Interface handoff:
```gdscript
const FROZEN_KEYS: Array[StringName]
func get_value(key: StringName) -> Variant          # null for an unknown key
func set_value(key: StringName, value: Variant) -> bool  # rejects bad type/value, saves, emits
func reset_tips() -> void                           # clears tips_seen, show_tips = true, saves, emits both
static func palette_colors(palette: StringName) -> Dictionary
```
- `load_settings()` reads the new keys with per-key validation/fallback, calls `apply()`, pushes
  `game/autosave_minutes` into `SaveService.autosave_minutes`, then emits
  `EventBus.setting_changed(key, value)` once for each of the 8 keys. `set_value()` rejects an
  unknown key, wrong type, or value outside the table (no save, no emit, old value kept); an
  accepted value saves, pushes `autosave_minutes` if that key changed, and emits once. `reset_tips()`
  saves and emits `game/tips_seen` and `game/show_tips`.
- `palette_colors()` is `static` (callable as `GameSettings.palette_colors(id)` or on the live
  instance) and returns a fresh `Dictionary` with keys `residential`, `commercial`, `civic`, `park`,
  `ramp_low`, `ramp_mid`, `ramp_high`. An unknown palette falls back to `standard`.
- No settings UI was built (UX2.2).

### 5. Scenario fallback — `scenes/Main.gd` (VISIBLE)
In `_apply_launch`'s `LaunchOptions.Kind.SCENARIO` branch, when
`scenarios.call("start_scenario", id)` returns false, the sandbox fallback still runs and
`EventBus.notice_posted.emit({"text": "That scenario could not be loaded, so a sandbox opened instead.", "severity": 1})` is posted (warning). No other branch was changed.

### 6. Unsaved-state seam check (item 7, no rule change)
`SaveService._dirty` is set true only by `EventBus.command_committed` (`_on_command_committed`);
it turns false after a successful `save_to()`/`save_slot()` (shared writer with `clear_dirty = true`)
and after a successful `load_from()`/`load_slot()` (`apply_save` sets `_dirty = failures > 0`, so a
clean load clears it and a partial load stays dirty). A failed save leaves it unchanged. `autosave()`
uses `clear_dirty = false`, so it leaves `is_dirty()` true. Confirmed by
`test_is_dirty_turns_true_on_commit_and_false_after_save_or_load` and the autosave tests; rules were
not modified.

## Palette colours and exact sources

### `standard` (today's colours, copied verbatim)
Zone colours from `ui/world_read.gd` `ZONE_COLORS`:
- `residential` `#a9c6e8` — `ui/world_read.gd:21`
- `commercial` `#e8d3a0` — `ui/world_read.gd:22`
- `park` `#b7dcb9` — `ui/world_read.gd:25`
- `civic` `#c9d4e0` — `ui/world_read.gd:27`

Overlay ramp colours from `systems/utilities/UtilityOverlay.gd` (the three opaque low/mid/high status stops):
- `ramp_low` `#3fae6b` — `systems/utilities/UtilityOverlay.gd:27` `COLOR_OK`
- `ramp_mid` `#e0a32e` — `systems/utilities/UtilityOverlay.gd:28` `COLOR_STRAINED`
- `ramp_high` `#d1495b` — `systems/utilities/UtilityOverlay.gd:29` `COLOR_OUT`

Other overlay sources inspected (as required by the clarification):
- `systems/mobility/TrafficOverlayProvider.gd:27-29` has `GREEN Color(0.22, 0.74, 0.36, 0.72)`,
  `AMBER Color(0.96, 0.72, 0.16, 0.72)`, `RED Color(0.88, 0.24, 0.22, 0.72)` — the same green/amber/red
  roles with a 0.72 heatmap alpha. It was not used as the standard ramp because the ramp API is
  opaque `Color` stops shared with zone colours, and `UtilityOverlay` is the only exact three-stop
  opaque low/mid/high ramp in `systems/`.
- `systems/metrics/MetricOverlayProvider.gd` defines no literal colours: it takes `spec["ramp"]`
  (`:16`, `:30-32`) and interpolates it (`:115-124`). Those ramps are the four-stop
  `MetricConfig.RAMP_NOISE` (`data/MetricConfig.gd:100-105`), `RAMP_TRAFFIC` (`:108-113`),
  `RAMP_POLLUTION` (`:115-120`), `RAMP_SAFETY` (`:122-126`), `RAMP_EDUCATION` (`:128-132`) and
  `RAMP_LAND_VALUE` (`:134-139`). They are field-specific diverging/sequential LUTs, not a shared
  low/mid/high standard, so no single one is "today's overlay ramp colour" to copy.

### Other three palettes (chosen to stay distinguishable for that colour-vision type)
- `deuteranopia`: residential `#56b4e9`, commercial `#e69f00`, civic `#cc79a7`, park `#009e73`,
  ramp_low `#0072b2`, ramp_mid `#f0e442`, ramp_high `#d55e00`. Source: `ui/settings/game_settings.gd:68`
  `const PALETTE_DEUTERANOPIA`. Uses the Okabe-Ito colour-blind-safe set (blue/orange/pink/green
  zones; blue → yellow → vermillion ramp).
- `protanopia`: residential `#0072b2`, commercial `#e69f00`, civic `#cc79a7`, park `#009e73`,
  ramp_low `#56b4e9`, ramp_mid `#f0e442`, ramp_high `#d55e00`. Source: `ui/settings/game_settings.gd:79`
  `const PALETTE_PROTANOPIA`. Same Okabe-Ito safe families re-assigned so the dark blue is the main
  zone and the ramp starts light (protanopia darkens reds; lightness carries the cue).
- `tritanopia`: residential `#cc6677`, commercial `#ddcc77`, civic `#332288`, park `#117733`,
  ramp_low `#88ccee`, ramp_mid `#e69f00`, ramp_high `#882255`. Source: `ui/settings/game_settings.gd:91`
  `const PALETTE_TRITANOPIA`. An authored set that avoids blue/green and yellow/pink pairs, with a
  light → medium → dark ramp (cyan → orange → wine).
- All seven colours are distinct inside each palette; the palette tests check this and that every
  non-standard palette differs from `standard` at all seven keys.

## Tests added — `tests/test_ux01_seams.gd` (356 assertions, 0 failures)
- Both new signals exist with the frozen names/arguments; emitting them reaches typed callables.
- `ToastStack` turns `notice_posted` into a toast with text and severity (default 0, 1 warn, 2 error)
  while `EventBus.toast` still works.
- `list_slots()` returns rows with all five §3.2 keys, newest first, reads the district header, and
  labels the autosave row `"Autosave"`; `has_any_save()` is true after a save.
- `next_free_slot()` skips used `save-N` names.
- `EventBus.action_requested(&"save_as", null)` writes the next free slot, emits `save_completed(true)`
  once, and sets the current slot.
- `delete_slot()` removes the file, reports `ERR_FILE_NOT_FOUND` for a missing slot and
  `ERR_INVALID_PARAMETER` for an invalid/traversal name.
- `get_current_slot()` follows `save_slot`/`load_slot`, clears when the current slot is deleted, and
  `save_to`/`load_from` with the default path set `AUTOSAVE_SLOT`; `AUTOSAVE_SLOT == SaveSlots.DEFAULT_SLOT`.
- ISSUE-1: an autosave leaves `get_current_slot() == &""` when no named slot was saved or loaded yet,
  and keeps the named slot current after `save_slot()`; the autosave test also saves a named slot first
  and asserts the autosave keeps it current.
- ISSUE-3: the named-slot labels (older and newer row) end with the local time computed from the row's
  `modified_unix` plus the system bias, so the test passes in any timezone.
- `is_dirty()` turns true on the first committed command and false after a successful save and load.
- Autosave hook: does not write when clean, when `MODAL`, or while a tool is armed (the armed tick is
  skipped and earlier counted seconds are kept); writes at 2 minutes while dirty, `PLAYING` and
  unarmed; leaves `is_dirty()` true; posts one `{"text": "Autosaved", "severity": 0}` notice and
  `save_completed(true)`; 1 minute also works when set directly on `SaveService.autosave_minutes`;
  `autosave_minutes = 0` never writes and posts nothing.
- Every §3.3 key: defaults after load, `setting_changed` emitted once per key on load and once per
  accepted `set_value`, bad values rejected with no emit and no state change, round-trip through a
  throwaway `settings.cfg`, `SaveService.autosave_minutes` pushed on load and change, and unrelated
  `[music]` survives a later save; `reset_tips()` clears `tips_seen`, sets `show_tips` true, emits
  both keys and persists.
- `palette_colors()` returns all seven keys for all four palettes with seven distinct colours, the
  exact standard values, and every non-standard key differs from standard.
- `Main._apply_launch` with a failing scenario service starts the sandbox and posts the warning
  notice with the exact frozen text and severity 1.
- Tests use `session_slot()` (process id) for named slots and back up/restore any existing
  `autosave.res` and the previous `SaveService.autosave_minutes`/`GameState.play_state`.

## Visual / windowed evidence
Two windowed checks ran before this fix through `scripts/godot.sh`; both exited 0. They produced the
pre-fix screenshots showing the defect (`UX0.1.fallback.png`, `UX0.1.windowed_scenario_fallback.png`).

**Run A (real Main scene, 1600x900, isolated `APPDATA`, `--no-title`)** — screenshots
`UX0.1.windowed_notice.png`, `UX0.1.windowed_scenario_fallback.png`, `UX0.1.windowed_autosave.png`:
- `notice_posted` from code appears as the "Hello" pill bottom-right;
- a missing scenario id opens the sandbox and shows the fallback warning toast (the pre-existing raw
  `ScenarioService` error toast "Scenario '<id>' is not in th…" is still above it; UX1.4 owns that
  wording);
- real 2-minute timer (`SaveService.autosave_minutes = 2`, 119,857 ms wait) writes
  `user://saves/autosave.res`, posts the "Autosaved" toast, and leaves `is_dirty()` true.

**Run B (HUDRoot.tscn at 1280x720, isolated `APPDATA`, temporary `-s` bootstrap + body script in
this folder, both deleted after the run)** — screenshots `UX0.1.toast.png`, `UX0.1.autosave.png`,
`UX0.1.fallback.png`; log `WINDOWED PASSES=15 FAILURES=0`, `WINDOWED_EXIT=0`:
- `DisplayServer.get_name() == "Windows"`, window 1280x720; `notice_posted({"text": "Hello"})`
  appears as an info toast;
- `SaveService.autosave_minutes = 2`, a committed probe command makes the session dirty; the timer
  is advanced to 119 s with `SaveService.autosave_tick(119.0)` (no file yet), then the real windowed
  `_process()` crosses the 120 s threshold 1.0 s later: `user://saves/autosave.res` appears, the
  "Autosaved" toast shows, and `is_dirty()` stays true;
- a failing `start_scenario` fallback posts the warning toast with severity 1;
- a `-s` script cannot reference autoload names at compile time (the first attempt failed with
  "Identifier not found: EventBus"); loading the body script after one frame fixed it.

**Fixed (ISSUE-2) — post-fix windowed run:** a real window (`Vulkan / Forward+`, `DisplayServer` not
headless), real `scenes/Main.tscn`, isolated `APPDATA`, `--no-title`, window sizes 1280x720 and
1600x900; temporary bootstrap/body driver scripts in this folder were deleted after the run. Log:
`WINDOWED PASSES=30 FAILURES=0`, exit 0. Screenshots:
- `UX0.1.fixed_fallback_1280x720.png` and `UX0.1.fixed_fallback_1600x900.png`: the warning
  "That scenario could not be loaded, so a sandbox opened instead." is fully visible, wrapped over
  two lines in a 320x46 pill at the right edge just above the bottom panel; the card ends inside the
  stack and the stack ends inside the window (card right edge ≤ stack right edge; label not clipped,
  `get_message()` equals the frozen string, warning tone and icon kept).
- `UX0.1.fixed_short_toast_1280x720.png`: `{"text": "Hello"}` is still a compact one-line pill
  (82x28, right-aligned, one line).
The fix wraps the label only when the single line is wider than the cap (268 px label / 320 px pill
from `Tokens.TOAST_WIDTH`), with the cap passed from `ToastStack` as `min(Tokens.TOAST_WIDTH,
stack width)`; short strings stay one line.

## Clarification / discrepancy notes
1. `tests/test_architecture.gd` has no EventBus signal list; its grant was not used. The new signals
   live in `core/EventBus.gd` and their seam tests live in `tests/test_ux01_seams.gd`.
2. Autosave check value (corrected, ISSUE-4a): the corrected prompt
   (`docs/usability/prompts/UX0.1.prompt.txt:96`) asks for `SaveService.autosave_minutes` to be
   forced to **2** minutes for the windowed check (the README value; the setting itself allows
   0, 2, 5, 10). The settings path and the windowed check used 2. The unit test also sets
   `SaveService.autosave_minutes = 1` directly to prove any positive value works, and
   `GameSettings.set_value(&"game/autosave_minutes", 1)` correctly rejects 1.
3. Standard palette sources are listed with file and line above. `standard` values are exact copies
   of today's zone colours and UtilityOverlay status colours.
4. `save_completed` is the existing `EventBus.save_completed(ok: bool)`; it is emitted by the shared
   SaveService writer on named-slot saves and by `autosave()` (success or failure). Autosave still
   does not clear `is_dirty()`.

## Findings closed / partially closed (PLAN §1)
- **F2** — SaveService seams landed: named slots, list/delete/next-free/current slot, autosave timer
  and notices, `save_as` action. UI/title-screen consumers remain for **UX1.1**.
- **F12** (scenario part) — a failed scenario load now posts the warning notice instead of quietly
  becoming a sandbox. The building power/water "Not connected" part remains **UX1.5**.
- **F18** (settings key part) — `controls/edge_pan`, `pan_speed`, `zoom_speed`, `invert_orbit` exist
  with defaults and `setting_changed`. Camera consumption remains **UX1.2**, UI **UX2.2**.
- **F19** (settings key part) — camera speeds, invert orbit, colour palette, show tips, tips seen and
  autosave interval keys exist with validation and palette colours. Settings UI remains **UX2.2**;
  palette consumers remain **UX2.4 / UX2.5 / UX3.2**.

## Contract requests
None. Every frozen name/signature/key/action id in PLAN §3.1–§3.4 was implemented as written; no
shared API outside §3 was changed. `docs/CONTRACT-REQUESTS.md` was not edited.

## Known gaps / remaining work
- `tests/test_contract.gd` keeps its own `EVENTBUS_SIGNALS` map (outside this grant); it only checks
  the signals it lists, so the new signals do not fail it. The integrator may add `notice_posted` and
  `setting_changed` there at integration; this is not a contract request.
- The existing Settings > Game "save" action still calls `save_to(DEFAULT_PATH)` (pinned by
  `tests/test_save.gd`); UX1.1 must implement the player Save rule (current slot or next free slot)
  and title-screen Continue from `list_slots()`.
- `ToastStack` renders notices as plain toasts only; UX1.3 owns dismiss, Undo/Show me, history and
  sticky error behaviour.
- `ScenarioService.start_scenario` still emits its own raw "Scenario '<id>' is not in th…" toast
  before Main's fallback warning; choosing player words for that message is UX1.4's work.
- The UI scale, audio and music paths were not changed; no settings UI was added.
