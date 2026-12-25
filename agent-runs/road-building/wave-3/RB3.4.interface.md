# RB3.4 · Teaching the road map — public interface

Additive under Wave 3 grant `ui/road_building/`, `ui/onboarding/`, `ui/flyout/`, `ui/inspector/`.
No system/data imports; the HUD reads only `ToolService`, `EventBus`, `TerrainService`,
`WorldRefs` and its own UI classes. No frozen signature changed.

## `ui/road_building/road_plan_hud.gd` (`class_name RoadPlanHud`)

New pure view helpers (all static, testable without a window):

- `snap_text(source) -> String` — player label for the winning source:
  `Snap: Road node`, `Snap: Bend anchor`, `Snap: Tangent guide`, `Snap: Grid`,
  `Snap: Road centre`, `Snap: Bend grip`, `Snap: Continue ring`, `Snap: Free draw`.
- `snap_cue(source) -> String` — shape cue beside the label (non-colour cue): `● ◆ ↗ ⊞ ▬ ◉ ○ ✎`.
- `snap_tip(source) -> String` — tooltip sentence for the source.
- `hint_text(snapshot) -> String` — one short contextual line (inspection, refusal reason,
  pending bend/Straighten, empty first step, next road).
- `metrics_text(snapshot) -> String` — local bend grip radius and latest span length.
- `repair_advice(snapshot) -> String` — short repair wording from the refusal reason (tight bend,
  too short, acute join) or a straightenable curve preview.
- `short_span_warning(snapshot) -> String` — empty, or `! Short span: X m...` below 6 m, or
  `! Too short: roads need at least 2 m...` below 2 m.
- `option_row(options, id) -> Dictionary` and `angle_label(row, value) -> String` — reads the
  tool's `angle_step` option (`45°`/`90°`/`Free`).
- `dock_rect(area, panel_size, bottom_inset, grip_screen = Vector2.INF) -> Rect2` — right-edge
  dock that slides to the left edge when the bend grip would sit under the panel/price labels.
- `build_view(snapshot, options = []) -> Dictionary` keeps all Wave 2 keys and adds:
  `free`, `guides`, `guides_relevant`, `snap_source`, `snap_cue`, `snap_text`, `snap_tip`,
  `hint`, `metrics`, `advice`, `warning`, `angle_value`, `angle_text`, `curve_enabled`,
  `straighten_enabled`, `finish_enabled`.

New controls (all `FOCUS_ALL`, visible text and tooltips):

- Toggles: `Free` → `ToolService.set_option(&"free", on)`;
  `Grid` → `set_option(&"snap", on)`; `Road` → `set_option(&"magnets", on)` (the existing
  `get_magnets_button()` still returns it);
  `Guides` → `set_option(&"guides", on)`, visible only while drawing (`guides_relevant`).
- `Angle: 45°/90°/Free` — cycles `ToolService.set_option(&"angle_step", next)`, labelled from the
  active tool's option spec.
- Shape actions `Curve (C)`, `Straighten (S)`, `Finish (Enter)` → `ToolService.road_plan_tool_intent`
  with `&"curve"`, `&"straighten"`, `&"finish"`. Disabled states follow `curve_enabled`,
  `straighten_enabled` (`can_straighten`), `finish_enabled` (`can_finish`).
- Keyboard path in `_input`: `C`, `S`, `Enter`/keypad Enter without Ctrl/Alt/Meta and outside text
  fields call the same public tool intents; Enter on a focused button is left to the button.
- New getters: `get_free_button`, `get_guides_button`, `get_angle_button`, `get_curve_button`,
  `get_straighten_button`, `get_finish_button`, `get_snap_label`, `get_snap_cue`,
  `get_hint_label`, `get_metrics_label`, `get_advice_label`, `get_warning_label`, `get_guide`,
  `get_curve_actions_text`, `reopen_guide()`.

Layout: the panel keeps its right-edge dock and all price/action targets inside the card; dock
now avoids a projected bend grip and clears the bottom/flyout band.

## `ui/onboarding/road_map_guide.gd` (`class_name RoadMapGuide`)

First-run teaching card mounted at the top of the road plan panel.

- `static func should_show(snapshot) -> bool` — true when active, not dismissed this session, not
  dirty, not inspecting and no pending bend.
- `static func step_lines() -> Array[String]` — the four numbered steps (start/bend, middle dot,
  Free/Grid/Angle/Road + Guides, Curve/Straighten/Finish + Esc).
- `static func reset_memory() -> void`, `is_dismissed() -> bool`, `dismiss_for_session() -> void`.
- `refresh(snapshot)`, `dismiss()`, `get_dismiss_button() -> Button`, `get_steps() -> Array[String]`.
- Signal `dismissed`. The "Got it" button hides the card for the rest of the session; the HUD's
  `reopen_guide()` brings it back.

## `ui/road_building/road_plan_hud.tscn`

Unchanged: still attaches `res://ui/road_building/road_plan_hud.gd`. All new nodes are built in
code inside the existing panel; tests `test_rb3_4_h.gd` and `test_rb2_5_h.gd` confirm discovery
and compatibility.
