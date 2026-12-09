class_name OverlayCatalog
extends RefCounted
## The one HUD-side list of overlay ids (P2.3 item 2). The picker, the top-right
## toggles and the Data flyout all read it, so a label or an icon cannot drift
## between three copies.
##
## This is not a provider registry: `OverlayService` owns that, and a feature lane
## owns each provider. An id with no provider is a normal 0.1 state and renders as
## "no data" — never an error (contract §5c).
##
## The eight ids are the six Wave-3 metric overlays — noise, traffic, safety,
## education, land value and pollution — plus grids and zoning, which P0.1/P1.3 draw
## in the world. `TOOLBAR_IDS` is the subset the top-right strip shows, in mock order.

const COMING_SOON := "coming in 0.2"
const NO_DATA := "No data yet"
## How often the picker and the strip re-read which ids have a provider.
const POLL_SECONDS := 0.5
const GROUP_INFO := &"info"
const GROUP_GRIDS := &"grids"

const SPECS := [
	{"id": &"noise", "label": "Noise", "icon": &"ti-wave-sine", "group": GROUP_INFO},
	{"id": &"traffic", "label": "Traffic", "icon": &"ti-road", "group": GROUP_INFO},
	{"id": &"safety", "label": "Safety", "icon": &"ti-shield-check", "group": GROUP_INFO},
	{"id": &"education", "label": "Education", "icon": &"ti-school", "group": GROUP_INFO},
	{"id": &"land_value", "label": "Land value", "icon": &"ti-cash", "group": GROUP_INFO},
	{"id": &"pollution", "label": "Pollution", "icon": &"ti-leaf", "group": GROUP_INFO},
	{"id": &"grids", "label": "Grids", "icon": &"ti-square", "group": GROUP_GRIDS},
	{"id": &"zoning", "label": "Zoning", "icon": &"ti-map-pin", "group": GROUP_INFO},
]

## The six toggles in the top-right strip, in the mock's order. Zoning lives in the
## Data picker only: the strip is the six Wave-3 fields the prompt names. Pollution is
## a picker row for the same reason (F3b): the strip stays six toggles and the bar has
## no width left at 1280 (FU5 F1). `ti-leaf` exists in the icon atlas — `ti-cloud`
## does not, and a missing glyph renders a blank tile.
const TOOLBAR_IDS := [
	&"noise", &"traffic", &"safety", &"education", &"land_value", &"grids"
]


## The spec dictionary for a known id, or {} — callers use this for the icon and the
## default label only; live state always comes from `state()`.
static func spec(id: StringName) -> Dictionary:
	for entry in SPECS:
		if StringName(entry["id"]) == id:
			return entry
	return {}


## Every id the picker offers: the specs in order, then nothing else. A provider
## registered under an unknown id needs the catalogue extended (and CR-019 asks
## OverlayService for a list so this probe becomes unnecessary).
static func picker_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for entry in SPECS:
		out.append(StringName(entry["id"]))
	return out


static func icon_for(id: StringName) -> StringName:
	var entry := spec(id)
	if entry.is_empty():
		return &"ti-square"
	return StringName(entry.get("icon", &"ti-square"))


## The display name. A live provider's own label wins; a known spec keeps its mock
## label; an unknown id is humanised rather than shown raw.
static func label(id: StringName) -> String:
	if OverlayService.has_provider(id):
		return OverlayService.get_label(id)
	var entry := spec(id)
	if not entry.is_empty():
		return String(entry["label"])
	return String(id).capitalize()


## Everything a chip or a row needs, read fresh from `OverlayService`. Never errors:
## no provider simply means `available = false` (contract §5c).
static func state(id: StringName) -> Dictionary:
	var entry := spec(id)
	var available := OverlayService.has_provider(id)
	var group := StringName(entry.get("group", GROUP_INFO)) if not entry.is_empty() else GROUP_INFO
	if available:
		group = OverlayService.get_group(id)
	# Contract §5c lets a provider answer with a drawn canvas instead of a heatmap.
	# The legend must treat that as live data, not as "no data".
	var draws := false
	if available:
		var provider: Object = OverlayService.get_provider(id)
		draws = provider != null and provider.has_method("draw_overlay")
	return {
		"id": id,
		"label": label(id),
		"icon": icon_for(id),
		"group": group,
		"available": available,
		"active": available and OverlayService.is_active(id),
		"has_heatmap": available and OverlayService.get_heatmap(id) != null,
		"draws": draws,
	}


static func states() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in picker_ids():
		out.append(state(id))
	return out


## A short, honest text for a provider with no data yet: the picker, the flyout row
## and the legend all say the same thing.
static func no_data_text(id: StringName) -> String:
	return "%s · no data yet" % label(id)


## Which of `ids` have a provider right now. OverlayService has no registry signal
## (CR-019), so the picker and the strip compare this at POLL_SECONDS.
static func provider_signature(ids: Array) -> String:
	var parts := PackedStringArray()
	for id in ids:
		var overlay_id := StringName(id)
		parts.append("%s:%d" % [String(overlay_id), 1 if OverlayService.has_provider(overlay_id) else 0])
	return ",".join(parts)
