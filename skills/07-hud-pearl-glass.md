# 07 — HUD & Pearl Glass

Owner lane: **H**. Files: `ui/**`, `assets/fonts/**`, `assets/icons/**`.
The attached `suburbia-game.html` is the **visual source of truth**; where the design doc's prose
disagrees with the mock, the mock wins for appearance and the doc wins for behaviour.

## 1. Exact tokens (extracted from the mock, do not eyeball these)

`ui/theme/tokens.gd`:

```gdscript
class_name Tokens
extends RefCounted

const INK_900   := Color("0a2240")
const INK_800   := Color("0f2c4d")
const INK_700   := Color("1c4270")
const TEXT_900  := Color("0f2947")
const TEXT_500  := Color("5b7290")
const TEXT_400  := Color("8ea0b8")
const PEARL_0   := Color("ffffff")
const PEARL_50  := Color("f8fafd")
const PEARL_100 := Color("eef3f9")
const PEARL_200 := Color("dfe8f2")
const PEARL_300 := Color("c7d5e5")
const BLUE_600  := Color("2c5ea8")
const BLUE_500  := Color("3d72c4")
const BLUE_100  := Color("dbe6f7")
const GOLD_500  := Color("c79a3d")
const GOLD_100  := Color("f3e6c6")
const GREEN_500 := Color("2f9e63")
const RED_500   := Color("d1495b")
const VIOLET_500:= Color("9457c9")
const LINE        := Color(10/255.0, 34/255.0, 64/255.0, 0.10)
const LINE_STRONG := Color(10/255.0, 34/255.0, 64/255.0, 0.20)

const R_LG := 22
const R_MD := 14
const R_SM := 10
const R_BAR := 26
const R_PILL := 999

const SHADOW_FLOAT_A := Color(10/255.0, 30/255.0, 60/255.0, 0.25)   # 0 24px 55px
const SHADOW_FLOAT_B := Color(10/255.0, 30/255.0, 60/255.0, 0.14)   # 0 4px 14px
```

Metre→pixel does not exist here: **CSS px == Godot Control units at 100 % UI scale.**

### Geometry (mock values, verbatim)

| Element | Spec |
|---|---|
| Bottom panel | **HUD v2 (2026-12-12)**: one height, `Tokens.BOTTOM_PANEL_H` (124), every corner square, docked to the bottom edge. `BottomBar` (map + mode column) at the left, `StatusPanel` (meters) at the right, the catalog rect between them (`HUDRoot.get_catalog_rect()`) |
| Mini-map | `Tokens.MAP_SIZE` 140 × 140, radius `MAP_RADIUS` 14, inset ring `3` white 0.6; map only, no buttons |
| View panel | **HUD v2**: top-left corner; breadcrumb `District › <community>`, overlay dropdown, legend chip and the camera buttons (`TOP_BUTTON` 28); row height `TOP_STRIP_H` 40, padding `TOP_PAD_H 12` / `TOP_PAD_V 5`, gap `TOP_GAP 6` |
| Mode column | **HUD v2**: vertical, right of the map; buttons `MODE_COLUMN_W` 120 wide, gap `MODE_COLUMN_GAP` 4, icon + label (Build, Community, Terrain, Settings); active `INK_900` bg, white text. Clicking the active mode closes the catalog |
| Status panel | **HUD v2**: bottom-right end; the five vertical pip columns with icons beneath, padding `STATUS_PANEL_PAD_H` 14; whole-map scope, no trend arrows |
| Money panel | **HUD v2**: top-right corner; treasury (whole §), monthly net, `Pending: § … (Plan)` while a plan is quoted, date, clock, pause/play/fast. Clicking the treasury sends `launch:economy_report` |
| Tool strip | **HUD v2**: top centre, never under its neighbours (drops under the row when there is no room); Select, Sample, Bulldoze, Undo, Redo, grid toggle + increment popover. Replaces `UtilityBar` |
| Vitals | 5 meters; 8 pips of `8 × 8`, gap `3`, radius `2`; icon `16`; label `10`/700, width `50` |
| Toasts | **HUD v2**: right edge, `TOAST_WIDTH` 320, newest at the bottom, rising from `TOAST_GAP` 8 above the bottom panel. (The district status chip is retired; the view panel's breadcrumb replaces it) |
| Catalog | **HUD v2**: fills the catalog rect. Columns left to right: category, sub-category, items (Sims 4 build panel). `CatalogColumn` (`ui/flyout/catalog_column.gd`): width 128, rows 19 high, gap 1, caption font; disabled rows at alpha 0.45. A level with one child is not drawn and no label repeats its parent (`CatalogTree.normalize`) |
| Planner in the catalog | **HUD v2**: while the planner is open the catalog shows `PlannerCatalog`: steps column, tools column (hidden with fewer than two tools), then the step's options. Review adds `PlannerReviewCard` (width 300) at the right edge above the bottom panel |
| Content row | padding `2 20 20`, gap `10` |
| Tool tile | `92 × 82`, radius `10`, icon `20`, font `11`, gap `7`; selected `INK_900` bg, white |
| Setting card | width `230`, padding `12 14`, radius `10` |
| Modal | `min(480, vw-40)`, radius `22`; head `18 20 10`; body `6 20 8`; actions `14 20 20` |
| Sheen | top `0`, left/right `6 %`, height `2`, gradient pink→blue→violet→pink, alpha `0.7` |
| Transitions | `160 ms` ease for flyout opacity/`translateY(10 → 0)`; `150 ms` for buttons |

## 2. Typography

| Use | Font | Sizes |
|---|---|---|
| Display, badges, mode buttons, tiles | **Fredoka** (variable, weights 400–700) | 11, 12, 13.5, 14, 15, 16 |
| Numeric tables, treasury, inspector rows | **Inter** (variable) | 9.5, 10.5, 11.5, 12.5 |

- Vendor the files: `assets/fonts/Fredoka-Variable.ttf`, `assets/fonts/Inter-Variable.ttf`
  (SIL OFL — see `skills/09-assets-and-pipeline.md` §5 for the credits ledger).
- Weight via `FontVariation`: `variation_opentype = {"wght": 600}`. One file, six weights, no
  per-weight downloads.
- Letter spacing (the mock's `letter-spacing: 1.4px`) has no Label property — use a `FontVariation`
  with `spacing_glyph = 1.4`. Do not fake tracking with spaces.
- **Uppercase is done in code** (`text.to_upper()`); Godot has no `text-transform`.
- If a font file is missing, fall back to `ThemeDB.fallback_font` **and keep going** — a missing
  font must never be a crash. Log once.

## 3. Layout tree

**Docked layout (user decision, 2026-12-08; supersedes the mock's floating cards).** Persistent
chrome is attached to the screen edges and corners to give the world the space the margins used to
take. A panel squares every corner that touches a screen edge and rounds only the corner facing the
world, with `Tokens.DOCK_RADIUS` (22) via `GlassPanel.set_corner_radii(tl, tr, br, bl)`. Transient
surfaces (toasts, modal, inspector card, cursor toolbar) still float.

**HUD v2 layout (2026-12-12; `docs/hud-v2/PROPOSAL.md` §1, §8.2; supersedes the tree below
it).** Each region has one job. The top row is view (left), tools (centre), money and time (right);
the bottom panel is map and modes (left), catalog (middle), status (right).

```
HUDRoot (Control, full rect, mouse_filter = IGNORE)
├─ ViewPanel                 top-left corner: breadcrumb, overlay dropdown, legend chip, camera buttons
│  └─ OverlayPicker          docked under the view panel when the dropdown is open
├─ ToolStrip                 top centre: Select, Sample, Bulldoze │ Undo, Redo │ grid
├─ GridIncrementPopover      under the tool strip's right end
├─ MoneyPanel                top-right corner: treasury, monthly net, Pending, date, clock, speed
├─ ToastStack                right edge, rising from just above the bottom panel
├─ FlyoutDrawer              the catalog rect between BottomBar and StatusPanel
│  ├─ CatalogColumn ×≤2      category, sub-category (collapsed when a level has one child)
│  ├─ items                  tiles, cards or presets
│  └─ override               PlannerCatalog while the Community Planner is open
├─ ToolOptionsBar            docks above `get_tool_bar_anchor()` when a tool is active
├─ BottomBar                 bottom-left: MiniMapModule (`Tokens.MAP_SIZE`) + ModeSwitcherModule (vertical)
├─ StatusPanel               bottom-right: VitalsModule (five pip columns)
├─ InspectorCard             floats near the selection
├─ CommunityPlannerHud      planner overlays: hint strip on the catalog's top edge, tips, menus;
│  └─ PlannerReviewCard     right edge above the bottom panel, Review step only
└─ ModalHost                 one modal at a time
```

The cursor toolbar and the district status chip are retired. The superseded docked tree (2026-12-08)
follows for history.

```
HUDRoot, 2026-12-08 (Control, full rect, mouse_filter = IGNORE)
├─ DistrictStatusChip        docked top-left corner at (0, 0); bottom-right corner round
├─ UtilityBar                docked top-right corner; bottom-left corner round (overlays, grid snap, undo/redo)
├─ ToastStack                top-centre, 24 from top
├─ FlyoutDrawer              full width, directly on top of the bar (no gap), square corners
├─ ToolOptionsBar            above the flyout when a tool is active
├─ BottomBar                 docked full width to the bottom edge, square corners
│  ├─ MiniMapModule          minimap + 2×2 view controls + play/speed
│  ├─ ModeSwitcherModule     Community | Build | Data | Settings
│  └─ VitalsModule           5 pip meters + treasury + date/time
├─ CursorToolbar             follows the pointer in Build mode
├─ InspectorCard             floats near the selection
└─ ModalHost                 one modal at a time
```

**Compact layout (user decision, 2026-12-10; supersedes the §1 spacing values).** Less white
space everywhere; `ui/theme/tokens.gd` is the source of truth for the numbers.

- Bottom bar is one 34 px row (40 px with padding). Mode buttons show icon + label only, no
  uppercase sub-caption. The minimap (68 px) rises out of the bar's top edge; the drawer's content
  band starts right of it and `ToolOptionsBar` docks above it.
- Vitals are five short vertical pip meters side by side, icon beneath each; the label and value
  live in the tooltip. No "Treasury" caption.
- Drawer: tabs sit beside the title; the content band is two 31 px rows. Tiles (icon beside label),
  stats (label + value on one line) and config rows (title + description on one line) stack two
  per column; cards put their control beside the title.
- Tool options bar: title, options ("label control") and costs on one line, wrapping only when
  the screen is too narrow.
- `TOOL_TILE_*` tokens remain for the building creator's swatch tiles; the drawer uses `ROW_TILE_*`.

`HUDRoot.mouse_filter = IGNORE` and every panel `STOP` on its own background so clicks reach the
camera between panels. This is the difference between a HUD and a shield.

Modes (HUD v2): **Build, Community, Terrain, Settings** on `1`-`4`, in that order. Data is not a
mode; overlays live in the view panel's dropdown.

## 4. Glass, done for real

> The shipped shader (`ui/theme/shaders/glass_panel.gdshader`) replaces `corner_radius` with
> `uniform vec4 corner_radii` (top-left, top-right, bottom-right, bottom-left) so docked panels can
> square their edge corners (§3). Set it through `GlassPanel.set_corner_radii()`, never directly.

Godot's `Control` has no `backdrop-filter`. The world already lives in a `SubViewport`
(contract §10), so:

```
WorldViewport (SubViewport)
      │  get_texture()
      ▼
BlurChain: SubViewport A (1/4 res) --separable gaussian 9-tap--> SubViewport B (1/4 res)
      │  texture
      ▼
GlassPanel (ColorRect + ShaderMaterial, samples the blurred texture)
```

- Two passes, 1/4 resolution, 9 taps each: ~0.15 ms at 1440p. A 1/8 "wide" second pass is optional
  for the bar's 55 px shadow region.
- Update the blur only when the camera moved or the world changed (a `dirty` flag); a static camera
  at 1× speed needs one blur per few frames, not 144.
- **`GlassPanel` = `PanelContainer` with a transparent `StyleBoxFlat` that carries only the shadow**
  (`shadow_size 24`, `shadow_offset (0, 8)`, `SHADOW_FLOAT_A`, radius matches) **+ one `ColorRect`
  child** with the shader drawing background, sheen, 1 px inner border and the rounded mask.
  Splitting them this way keeps the drop shadow visible outside the rounded rect while the blur
  stays clipped inside it.

```glsl
shader_type canvas_item;
render_mode blend_mix;

uniform sampler2D blur_tex : filter_linear, repeat_disable;
uniform vec2 rect_size = vec2(320.0, 96.0);
uniform float corner_radius = 22.0;
uniform vec4 pearl_top    : source_color = vec4(1.000, 1.000, 1.000, 0.94);
uniform vec4 pearl_bottom : source_color = vec4(0.925, 0.949, 0.976, 0.90);
uniform float blur_mix = 0.85;
uniform float blur_amount : hint_range(0.0, 1.0) = 1.0;   // 0 = flat fallback
uniform float sheen_strength = 0.55;
uniform vec4 tint : source_color = vec4(1.0);

float sd_round_box(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + vec2(r);
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 px = UV * rect_size;
	float d = sd_round_box(px - rect_size * 0.5, rect_size * 0.5, corner_radius);
	float mask = 1.0 - smoothstep(-1.0, 1.0, d);
	if (mask <= 0.002) { discard; }

	vec3 pearl = mix(pearl_top.rgb, pearl_bottom.rgb, UV.y) * tint.rgb;
	vec3 backdrop = texture(blur_tex, SCREEN_UV).rgb;
	vec3 col = mix(pearl, backdrop, blur_mix * blur_amount * (1.0 - pearl_top.a * 0.45));

	// 2 px specular band along the top edge, inset from the corners like the mock's .sheen
	float band = 1.0 - smoothstep(0.0, 2.0, px.y);
	col += band * sheen_strength * 0.05 * vec3(1.0, 0.88, 0.95);

	// 1 px inner border, brighter than the fill
	float border = smoothstep(-1.5, -0.5, d) * (1.0 - smoothstep(-0.5, 0.5, d));
	col = mix(col, vec3(1.0), border * 0.55);

	COLOR = vec4(col, mix(pearl_top.a, pearl_bottom.a, UV.y) * mask);
}
```

`blur_amount` is the fallback switch: `GlassPanel` sets it to `0.0` when no blur texture is bound,
and the shader then outputs the flat pearl gradient. Sampling a *null* sampler does not produce a
fallback — the uniform does.

- `rect_size` is pushed from `GlassPanel._notification(NOTIFICATION_RESIZED)`.
- `SCREEN_UV` is in **2D canvas space**; if the project uses `stretch/mode = canvas_items` the canvas
  is already scaled, so add a `uniform float ui_scale` and sample `SCREEN_UV * ui_scale` — verify
  this in the P0.3 spike at 100 %, 125 % and 150 % UI scale.
- **Fallback is mandatory.** If `blur_tex` is null (headless, low-end, shader compile failure), the
  shader outputs the flat pearl gradient. The HUD must look correct, just un-blurred. Test it.

## 5. Widgets to build once

| Widget | Contract |
|---|---|
| `PipMeter` | `value: float` 0…1, `color: Color`, `segments: int = 8`; `_draw()` with `draw_rect`, no child nodes |
| `ToolTile` | 92 × 82 tile: icon, label, `selected`; emits `pressed(id)` |
| `SettingCard` | title, description, and one control row (toggle / slider / value) |
| `ChipGroup` | single- or multi-select chips with optional per-option icon |
| `DualRangeControl` | two handles on one stepped track (the mock's `range-dual-squares`, the GDD's dual-knob sheets); `lo`/`hi` values, emits `changed(lo, hi)`, never crosses the handles |
| `SearchField` | pill input with a leading icon; emits `changed(text)` debounced 120 ms |
| `GlassPanel` | the shader host + shadow stylebox |
| `ScrollRow` | horizontal scroll with snap, no scrollbar chrome |

## 6. Data binding rules

- The HUD **reads** through services and signals; it never mutates game state directly. A button
  emits an intent (`EventBus.tool_activated`, `EventBus.ui_mode_changed`, `EconomyManager.deduct`).
- `EconomyManager.funds_changed` -> format cents to `§ 13,166,522` (space after the sign, comma
  groups) in **one** helper, `ui/format.gd`. The mock shows `§13,166,522` in the modal and
  `§ 13,166,522` in the bar; use the spaced form everywhere and note the mock's inconsistency.
- Cash-flow delta shows `+28,150/mo` with a `+`/`−` and a colour (`GREEN_500`/`RED_500`).
- Meters animate to new values over 220 ms; do not snap.
- The flyout is a **generic renderer**: a tab is a list of `ToolTile`, `SettingCard` or `ConfigSheet`
  rows described by data. Adding a tool must not require editing the flyout.
- Search filters the active tab's item list, case-insensitive substring, and shows the mock's empty
  state ("No tools match “…”").

## 7. Mini-map

Draw it, do not render it: a `Control._draw()` at 12 Hz using `RoadService.get_segments()` and
`ServiceLocator.get_service(&"parcels").get_parcels()`.

- Parcel polygons in zone colours at 0.7 alpha; road centrelines at 1.5 px `PEARL_300`; terrain
  contour every 5 m at 0.25 alpha (from `TerrainService.sample_height_grid`).
- Camera frustum: `camera.project_ray_origin/normal` at the four viewport corners, intersect the
  `Y = 0` plane, map to mini-map space, draw a `GOLD_500` 1.5 px quad.
- Click/drag the mini-map to move the camera. Nothing else.

## 8. Tests (`tests/test_hud.gd`, headless where possible)

1. `format_money(13166522_00)` -> `"§ 13,166,522"`; negative and zero cases.
2. `format_delta(-281500_00)` -> `"−281,500/mo"`.
3. `PipMeter` with `value = 0.82`, `segments = 8` reports 7 filled pips (floor semantics, matching
   the mock's `(v/100)*8 > i`).
4. `SearchField` debounce emits once for 5 fast keystrokes.
5. Flyout builds a `ToolTile` grid from a data array with no `preload` of any system.
6. `GlassPanel` with a null `blur_tex` still draws (assert `_draw` ran and no shader error was
   logged — capture via `push_error` spy or just assert the node is visible).
7. Layer test: no file under `ui/` contains `res://systems/`.

## 9. Verify

```bash
scripts/check.sh res://ui/HUDRoot.gd
scripts/test.sh hud
```

Windowed, at 1280 × 720, 1920 × 1080 and 2560 × 1440:
- bar spans the full width, flush with the bottom edge; the drawer sits directly on it;
- chip and utility bar sit flush in their corners and never overlap the flyout;
- glass reads as frosted (not flat white) and the sheen is visible on the top edge;
- clicking between panels still orbits the camera;
- the fallback path (rename `blur_tex` to a bad path) still renders a usable HUD.
