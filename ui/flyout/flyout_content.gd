class_name FlyoutContent
extends RefCounted
## The flyout as data (P1.5 item 1, skill 07 §6). The drawer renders rows; this file
## decides which rows exist for each mode. Nothing here touches a widget, and the
## only system contact is through WorldRead (services/facades, never imports).
##
## Wave 0.1 content:
##   Build      Roads, Buildings, Studio, Lots, Bulldoze, Lot rules, Detailing + the
##              road-profile sheet (Studio launches the builder; Lots arms its tool)
##   Community  parcel-derived zone groupings, Terraform, Finances/Local laws/HOA
##              (ADR-018: no subdivision/shopping-centre/amenity entity layer)
##   Data       overlay toggles, disabled until a provider registers (Wave 3)
##   Settings   Game tab (Graphics/Sound/Music volume/Difficulty/Save/Load/Quit) plus
##              Calm/Steady/Upbeat music tabs: play a whole set or any single track

## A tool row's action id: the prefix plus the tool's ToolBase.tool_id, so
## `tool_action_id(tool.tool_id)` derives the same string the row sends. The owning
## lane listens on EventBus.action_requested for it, so neither side imports the other
## (the HUD may not preload a systems script; lane Z may not import ui/).
const TOOL_ACTION_PREFIX := "tool:"


static func tool_action_id(tool_id: StringName) -> StringName:
	return StringName(TOOL_ACTION_PREFIX + String(tool_id))


## A launch row's action id: the prefix plus the action the owning lane listens
## for (here `launch:edit_shell`). The HUD strips the prefix; it never needs to
## know the action's meaning.
const LAUNCH_ACTION_PREFIX := "launch:"


static func launch_action_id(action_id: StringName) -> StringName:
	return StringName(LAUNCH_ACTION_PREFIX + String(action_id))


const OVERLAY_SPECS := [
	{"id": &"noise", "label": "Noise", "icon": &"ti-wave-sine"},
	{"id": &"traffic", "label": "Traffic", "icon": &"ti-road"},
	{"id": &"safety", "label": "Safety", "icon": &"ti-shield-check"},
	{"id": &"education", "label": "Education", "icon": &"ti-school"},
	{"id": &"land_value", "label": "Land value", "icon": &"ti-cash"},
	{"id": &"grids", "label": "Grids", "icon": &"ti-square"},
]


# --- entry points -----------------------------------------------------------

static func tabs_for_mode(mode: StringName) -> Array:
	return tabs_for(mode, current_context())


## Pure builder: tests hand it a plain context and get tabs back, with no service
## in the tree and no preload of anything outside ui/.
static func tabs_for(mode: StringName, context: Dictionary) -> Array:
	match mode:
		&"build":
			return build_tabs(context)
		&"data":
			return data_tabs(context)
		&"settings":
			return settings_tabs(context)
	return community_tabs(context)


## Live context, all primitives: every value is safe to duplicate and to assert on.
static func current_context() -> Dictionary:
	var parcel_list := WorldRead.parcels()
	return {
		"road_profiles": WorldRead.road_profiles(),
		"road_profile_catalog": WorldRead.road_profile_catalog(),
		"road_segment_count": WorldRead.road_segments().size(),
		"building_count": WorldRead.building_count(),
		"building_types": WorldRead.building_types(),
		"parcel_count": parcel_list.size(),
		"zones": WorldRead.zone_groupings(parcel_list),
		"overlays": overlay_states(),
		"population": GameState.population,
		"music": music_state(),
	}


## The background-music state as primitives; empty when no player exists yet.
static func music_state() -> Dictionary:
	var player := MusicPlayer.current
	if player == null or not is_instance_valid(player):
		return {}
	return {
		"mode": ["off", "set", "track"][player.get_mode()],
		"energy": String(player.get_energy()),
		"track": player.get_track(),
		"volume": player.get_volume(),
	}


static func overlay_states() -> Array:
	var out: Array = []
	for spec in OVERLAY_SPECS:
		var id: StringName = spec["id"]
		out.append({
			"id": id,
			"label": spec["label"],
			"icon": spec["icon"],
			"available": OverlayService.has_provider(id),
			"active": OverlayService.is_active(id),
		})
	return out


# --- build ------------------------------------------------------------------

static func build_tabs(context: Dictionary) -> Array:
	var segment_count := int(context.get("road_segment_count", 0))
	var profiles: Array = context.get("road_profiles", [])
	var catalog: Array = context.get("road_profile_catalog", []) as Array
	var building_count := int(context.get("building_count", 0))
	var building_types: Array = context.get("building_types", []) as Array
	var tools_rows: Array = [
		_tile(&"roads", "Roads", &"ti-road", ConfigSchemas.road_profile(&"", catalog)),
		_tile(&"buildings", "Buildings", &"ti-building-community", ConfigSchemas.buildings(building_types)),
		_tile(&"studio", "Studio", &"ti-building-cottage", {}, "Open the building studio", launch_action_id(&"edit_shell")),
		_tool_tile(&"lots_tool", "Lots", &"ti-square", &"parcel", "Draw, select and erase parcels"),
		_tool_tile(&"bulldoze", "Bulldoze", &"ti-bulldozer", &"demolish", "Remove roads, lots and buildings; drag to clear a row"),
		_tile(&"lots", "Lot rules", &"ti-crop", ConfigSchemas.lot_tools()),
		_tile(&"detailing", "Detailing", &"ti-plant-2", ConfigSchemas.detailing()),
		_stat(
			"Street network",
			"%d %s · %d %s" % [
				segment_count,
				_plural(segment_count, "segment"),
				profiles.size(),
				_plural(profiles.size(), "profile"),
			]
		),
		_stat("Buildings placed", "%d" % building_count),
		_config(
			&"road_profile",
			"Road profile",
			"Lanes, parking and median",
			&"ti-arrows-horizontal",
			ConfigSchemas.road_profile(&"", catalog)
		),
	]
	return [
		{"id": &"tools", "label": "Tools", "rows": tools_rows},
		{"id": &"roads", "label": "Roads", "rows": _road_rows(context)},
	]


static func _road_rows(context: Dictionary) -> Array:
	var rows: Array = []
	var profiles: Array = context.get("road_profiles", [])
	var catalog: Array = context.get("road_profile_catalog", []) as Array
	if profiles.is_empty():
		rows.append(_note("No road profiles yet. Lay a road and its profile appears here."))
	else:
		for profile in profiles:
			if not (profile is Dictionary):
				continue
			var profile_id := StringName(str(profile.get("id", "")))
			if profile_id == &"":
				continue
			var segments := int(profile.get("segments", 0))
			var label := String(profile.get("label", "")).strip_edges()
			rows.append(_tile(
				StringName("profile:" + String(profile_id)),
				label if not label.is_empty() else _title_case(profile_id),
				&"ti-road",
				ConfigSchemas.road_profile(profile_id, catalog),
				"%d %s" % [segments, _plural(segments, "segment")]
			))
	rows.append(_config(
		&"road_profile",
		"Road profile",
		"Lanes, parking and median",
		&"ti-arrows-horizontal",
		ConfigSchemas.road_profile(&"", catalog)
	))
	return rows


# --- community --------------------------------------------------------------

static func community_tabs(context: Dictionary) -> Array:
	var district_rows: Array = [
		_stat("Population", "%d" % int(context.get("population", 0))),
		_stat("Parcels", "%d" % int(context.get("parcel_count", 0))),
		_tile(&"terrain", "Terraform", &"ti-mountain", ConfigSchemas.terrain()),
		_config(
			&"finances",
			"Finances",
			"Budget, taxes and grants",
			&"ti-cash",
			ConfigSchemas.finances()
		),
		_config(
			&"local_laws",
			"Local laws",
			"Noise, setbacks and permits",
			&"ti-gavel",
			ConfigSchemas.local_laws()
		),
		_config(
			&"hoa_rules",
			"HOA rules",
			"Shared standards for the block",
			&"ti-home",
			ConfigSchemas.hoa_rules()
		),
	]
	return [
		{"id": &"district", "label": "District", "rows": district_rows},
		{"id": &"zones", "label": "Zones", "rows": _zone_rows(context)},
	]


static func _zone_rows(context: Dictionary) -> Array:
	var rows: Array = []
	var zones: Array = context.get("zones", [])
	if zones.is_empty():
		rows.append(_note("No parcels yet. Zone some land and its groupings appear here."))
		return rows
	for zone in zones:
		if not (zone is Dictionary):
			continue
		var count := int(zone.get("count", 0))
		var area := float(zone.get("area_m2", 0.0))
		rows.append(_stat(
			_title_case(StringName(str(zone.get("id", "unzoned")))),
			"%d %s · %s m²" % [
				count, _plural(count, "parcel"), HudFormat.format_grouped(int(round(area)))
			]
		))
	return rows


# --- data -------------------------------------------------------------------

static func data_tabs(context: Dictionary) -> Array:
	var rows: Array = []
	var any_available := false
	for overlay in context.get("overlays", []):
		if not (overlay is Dictionary):
			continue
		var available := bool(overlay.get("available", false))
		any_available = any_available or available
		var row := _tile(
			StringName(str(overlay.get("id", ""))),
			String(overlay.get("label", "")),
			StringName(str(overlay.get("icon", "ti-square"))),
			{},
			"" if available else "Arrives with the 0.2 metric fields"
		)
		row["enabled"] = available
		rows.append(row)
	if not any_available:
		rows.append(_note(
			"Overlay toggles light up here as soon as their provider registers. "
			+ "Heatmaps arrive with the 0.2 metric fields."
		))
	return [{"id": &"overlays", "label": "Overlays", "rows": rows}]


# --- settings ---------------------------------------------------------------

## Game first, then one tab per music energy set (lowest energy first).
static func settings_tabs(context: Dictionary = {}) -> Array:
	var music: Dictionary = context.get("music", {})
	var tabs: Array = [{"id": &"game", "label": "Game", "rows": _game_rows(music)}]
	for energy in MusicLibrary.ENERGIES:
		tabs.append({
			"id": StringName("music_" + String(energy)),
			"label": "%s music" % MusicLibrary.energy_label(energy),
			"rows": _music_rows(energy, music),
		})
	return tabs


static func _game_rows(music: Dictionary) -> Array:
	return [
		{
			"kind": &"card",
			"title": "Graphics",
			"description": "Quality preset",
			"control": "options",
			"options": ["Low", "Balanced", "High"],
		},
		{
			"kind": &"card",
			"title": "Sound",
			"description": "Ambient audio",
			"control": "check",
		},
		{
			"kind": &"card",
			"id": &"music_volume",
			"title": "Music volume",
			"description": _now_playing_text(music),
			"control": "slider",
			"min": 0.0,
			"max": 1.0,
			"step": 0.05,
			"current": float(music.get("volume", MusicPlayer.DEFAULT_VOLUME)),
		},
		{
			"kind": &"card",
			"title": "Difficulty",
			"description": "Rules pressure",
			"control": "options",
			"options": ["Relaxed", "Standard", "Strict"],
		},
		{
			"kind": &"card",
			"title": "Game",
			"description": "Save, load and leave",
			"actions": [
				{"id": &"save", "label": "Save game", "primary": true},
				{"id": &"load", "label": "Load game"},
				{"id": &"quit_menu", "label": "Quit to menu"},
				{"id": &"quit_desktop", "label": "Quit to desktop"},
			],
		},
	]


## Music action ids. The HUD splits on the colon; titles never contain one.
const MUSIC_SET_PREFIX := "music_set:"
const MUSIC_TRACK_PREFIX := "music_track:"
const MUSIC_SKIP := &"music_skip"
const MUSIC_STOP := &"music_stop"


## Songs per column in a music tab; four fit the drawer without scrolling.
const MUSIC_ROWS_PER_COLUMN := 4


## Compact: the set's Shuffle/Next/Stop strip heads the first column, the songs
## follow in dense columns of four (the playing one inked), then the CC BY credit.
static func _music_rows(energy: StringName, music: Dictionary) -> Array:
	var mode := String(music.get("mode", "off"))
	var playing_track := String(music.get("track", "")) if mode != "off" else ""
	var set_active := mode == "set" and StringName(String(music.get("energy", ""))) == energy
	var titles := MusicLibrary.tracks_for(energy)
	var total := 0
	for title in titles:
		total += MusicLibrary.length_of(title)
	var controls: Array = [{
		"id": StringName(MUSIC_SET_PREFIX + String(energy)),
		"label": "Shuffle",
		"active": set_active,
	}]
	if mode != "off":
		controls.append({"id": MUSIC_SKIP, "label": "Next"})
		controls.append({"id": MUSIC_STOP, "label": "Stop"})
	# The first column opens with the caption and the set strip, which take the
	# height of one song row, so it holds one song fewer than the rest.
	var rows: Array = []
	var column: Array = []
	var room := MUSIC_ROWS_PER_COLUMN - 1
	for title in titles:
		column.append({
			"id": StringName(MUSIC_TRACK_PREFIX + title),
			"label": title,
			"detail": MusicLibrary.format_length(MusicLibrary.length_of(title)),
			"active": title == playing_track,
		})
		if column.size() == room:
			rows.append({"kind": &"list", "items": column})
			column = []
			room = MUSIC_ROWS_PER_COLUMN
	if not column.is_empty() or rows.is_empty():
		rows.append({"kind": &"list", "items": column})
	var head: Dictionary = rows[0]
	head["title"] = "%d songs · %d min%s" % [
		titles.size(), roundi(total / 60.0), " · shuffling" if set_active else ""
	]
	head["controls"] = controls
	rows.append(_note(MusicLibrary.ATTRIBUTION))
	return rows


static func _now_playing_text(music: Dictionary) -> String:
	var mode := String(music.get("mode", "off"))
	var track := String(music.get("track", ""))
	if music.is_empty() or mode == "off" or track.is_empty():
		return "Music off"
	if mode == "track":
		return "%s (looped)" % track
	return "%s · %s set" % [
		track, MusicLibrary.energy_label(StringName(String(music.get("energy", ""))))
	]


# --- row helpers ------------------------------------------------------------

static func _tile(
	id: StringName,
	label: String,
	icon: StringName,
	schema: Dictionary = {},
	description: String = "",
	action: StringName = &""
) -> Dictionary:
	var row := {"kind": &"tile", "id": id, "label": label, "icon": icon, "enabled": true}
	if not schema.is_empty():
		row["schema"] = schema
	if not description.is_empty():
		row["description"] = description
	if action != &"":
		row["action"] = action
	return row


## A tile that arms a lane tool. The action name and its prefix live here, so the one
## row that uses it never spells the id out.
static func _tool_tile(
	id: StringName,
	label: String,
	icon: StringName,
	tool_id: StringName,
	description: String
) -> Dictionary:
	return _tile(id, label, icon, {}, description, tool_action_id(tool_id))


static func _stat(label: String, value: String, tone: int = 0) -> Dictionary:
	return {"kind": &"stat", "label": label, "value": value, "tone": tone}


static func _note(text: String) -> Dictionary:
	return {"kind": &"note", "text": text}


static func _config(
	id: StringName, title: String, description: String, icon: StringName, schema: Dictionary
) -> Dictionary:
	return {
		"kind": &"config",
		"id": id,
		"title": title,
		"description": description,
		"icon": icon,
		"schema": schema,
	}


static func _plural(count: int, singular: String) -> String:
	return singular if count == 1 else singular + "s"


## Zone and profile ids are data (`residential`, `main_street`); show them the way
## the mock capitalises labels, without keeping a second lookup table of names.
static func _title_case(id: StringName) -> String:
	var text := String(id).replace("_", " ").strip_edges()
	if text.is_empty():
		return "Unzoned"
	var words := text.split(" ", false)
	var out: Array[String] = []
	for word in words:
		out.append(word.substr(0, 1).to_upper() + word.substr(1))
	return " ".join(out)
