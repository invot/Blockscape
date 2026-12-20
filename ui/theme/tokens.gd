class_name Tokens
extends RefCounted
## Pearl-glass design tokens, transcribed from skills/07-hud-pearl-glass.md §1.
## CSS px == Godot Control units at 100% UI scale. Godot font sizes are integers, so
## the mock's half-pixel sizes are rounded to the nearest whole pixel (noted below).

# --- ink / text -------------------------------------------------------------
const INK_900 := Color("0a2240")
const INK_800 := Color("0f2c4d")
const INK_700 := Color("1c4270")
const TEXT_900 := Color("0f2947")
const TEXT_500 := Color("5b7290")
const TEXT_400 := Color("8ea0b8")

# --- pearl / accents --------------------------------------------------------
const PEARL_0 := Color("ffffff")
const PEARL_50 := Color("f8fafd")
const PEARL_100 := Color("eef3f9")
const PEARL_200 := Color("dfe8f2")
const PEARL_300 := Color("c7d5e5")
const BLUE_600 := Color("2c5ea8")
const BLUE_500 := Color("3d72c4")
const BLUE_100 := Color("dbe6f7")
const GOLD_500 := Color("c79a3d")
const GOLD_100 := Color("f3e6c6")
const GREEN_500 := Color("2f9e63")
const RED_500 := Color("d1495b")
const VIOLET_500 := Color("9457c9")

const LINE := Color(10 / 255.0, 34 / 255.0, 64 / 255.0, 0.10)
const LINE_STRONG := Color(10 / 255.0, 34 / 255.0, 64 / 255.0, 0.20)

# --- radii ------------------------------------------------------------------
const R_LG := 22
const R_MD := 14
const R_SM := 10
const R_PILL := 999

# --- shadows ----------------------------------------------------------------
const SHADOW_FLOAT_A := Color(10 / 255.0, 30 / 255.0, 60 / 255.0, 0.25)  # 0 24px 55px
const SHADOW_FLOAT_B := Color(10 / 255.0, 30 / 255.0, 60 / 255.0, 0.14)  # 0 4px 14px

# --- type (mock size in the comment) ---------------------------------------
const FS_MICRO := 10     # 9.5
const FS_TINY := 11      # 10.5
const FS_CAPTION := 12   # 11.5
const FS_BODY := 13      # 12.5
const FS_LABEL := 14     # 13.5
const FS_TITLE := 15
const FS_HEAD := 16

# --- geometry ---------------------------------------------------------------
## Docked HUD (user decision, supersedes the mock's floating panels): the chrome is
## flush with the screen edges. Corners that touch an edge are square; the one
## corner that faces the world is rounded by DOCK_RADIUS.
const DOCK_RADIUS := 22
## Floating-layout tokens, kept only so in-flight Wave 1 HUD edits still compile.
## Remove once HUDRoot.layout_for_size() uses the docked layout.
const BAR_MAX_WIDTH := 1320
const BAR_MARGIN := 20
const CHIP_TOP := 22
const CHIP_LEFT := 24
const FLYOUT_MARGIN_BOTTOM := 12
const R_BAR := 26
const BAR_PADDING_H := 12
const BAR_PADDING_V := 3
const BAR_GAP := 10

const CHIP_PADDING_H := 16
const CHIP_PADDING_V := 10
const CHIP_DOT := 9

const MINIMAP_SIZE := 68
const MINIMAP_RADIUS := 11
const MINIMAP_RING := 3
const VIEW_BUTTON_SIZE := 24

## Smallest interactive target in the district HUD, in logical pixels.
const HIT_SIZE := 44
const MODE_HEIGHT := HIT_SIZE
const MODE_PADDING_H := 12
const MODE_RADIUS := 12
const MODE_ICON := 21

const STATUS_BORDER := 1
const STATUS_PADDING_LEFT := 14
const STATUS_GAP := 12

const PIP_SIZE := 8
const PIP_GAP := 3
const PIP_RADIUS := 2
const PIP_LABEL_WIDTH := 50
## Compact vertical vitals meter (user decision 2026-12-10): eight short pips
## stacked bottom-up, the icon beneath, label + value in the tooltip.
## HUD v2: the meters fill the bottom panel's right block, so they are taller.
const VPIP_WIDTH := 18
const VPIP_HEIGHT := 4
const VPIP_GAP := 2
const VITAL_ICON := 16

## Docked drawer: square corners (HUDRoot also squares them on every layout).
const FLYOUT_RADIUS := 0
const FLYOUT_HEAD_PAD_H := 14
const FLYOUT_HEAD_PAD_TOP := 6
const FLYOUT_HEAD_PAD_BOTTOM := 6
const TAB_ROW_PAD_TOP := 2
const TAB_ROW_PAD_BOTTOM := 6
const TAB_GAP := 4
const TAB_PILL_PAD_H := 10
const TAB_PILL_PAD_V := 3
const CONTENT_ROW_PAD_H := 14
const CONTENT_ROW_PAD_BOTTOM := 8
const CONTENT_GAP := 4
## The drawer's content band: two compact rows (tiles, stats, config rows) stack
## in one column, so the band is two of them plus the gap.
const CONTENT_ROW_H := HIT_SIZE
const CONTENT_BAND_H := CONTENT_ROW_H * 2 + CONTENT_GAP

const TOOL_TILE_W := 92
const TOOL_TILE_H := 82
const TOOL_TILE_RADIUS := 10
const TOOL_TILE_ICON := 20
const TOOL_TILE_GAP := 7
## The drawer's compact tile: icon beside the label, one content row tall. The
## TOOL_TILE_* tokens above stay for the building creator's swatch tiles.
const ROW_TILE_MIN_W := CONTENT_BAND_H
const ROW_TILE_ICON := 32
const ROW_TILE_PAD_H := 10

const SETTING_CARD_WIDTH := 230
const SETTING_CARD_PAD_H := 10
const SETTING_CARD_PAD_V := 6

const MODAL_WIDTH := 480
const MODAL_RADIUS := 22
const MODAL_HEAD_PAD_H := 16
const MODAL_HEAD_PAD_TOP := 12
const MODAL_HEAD_PAD_BOTTOM := 6
const MODAL_BODY_PAD_H := 16
const MODAL_BODY_PAD_TOP := 2
const MODAL_BODY_PAD_BOTTOM := 6
const MODAL_ACTIONS_PAD_H := 16
const MODAL_ACTIONS_PAD_TOP := 8
const MODAL_ACTIONS_PAD_BOTTOM := 12

const SEARCH_MAX_WIDTH := 220
const SEARCH_HEIGHT := HIT_SIZE
const CLOSE_BUTTON_SIZE := HIT_SIZE
const CLOSE_BUTTON_RADIUS := 8

const SHEEN_HEIGHT := 2
const SHEEN_INSET := 0.06
const SHEEN_ALPHA := 0.7

# --- HUD v2 regions (docs/hud-v2/PROPOSAL.md §1, §8.2) ------------------------
## One bottom panel height: the minimap and the mode column on the left, the catalog
## area in the middle, the status meters on the right.
const BOTTOM_PANEL_H := CONTENT_BAND_H + 6
const BOTTOM_PAD := 3
const MAP_SIZE := CONTENT_BAND_H
const MAP_RADIUS := 14
const MODE_COLUMN_W := 86
const MODE_COLUMN_GAP := CONTENT_GAP
const STATUS_PANEL_PAD_H := 6
## Top strips: view (left), tools (centre), money and time (right).
const TOP_STRIP_H := 40
const TOP_PAD_H := 12
const TOP_PAD_V := 5
const TOP_BUTTON := HIT_SIZE
const TOP_GAP := 4
const TOAST_WIDTH := 320
const TOAST_GAP := 8
## Every region keeps this much world between itself and its neighbour.
const REGION_GAP := 8

const TRANSITION_FLYOUT := 0.16
const TRANSITION_BUTTON := 0.15
