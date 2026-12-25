class_name FlyoutContent
extends RefCounted
## The flyout as data (P1.5 item 1, skill 07 §6). The drawer renders rows; this file
## decides which rows exist for each mode. Nothing here touches a widget, and the
## only system contact is through WorldRead (services/facades, never imports).
##
## Wave 0.1 content:
##   Build      Buildings, Studio, Bulldoze, Lot rules (Studio launches the builder)
##   Community  parcel-derived zone groupings, Finances/Local laws/HOA;
##              Communities carries the planner and the Lots tile (HV0.1)
##              (ADR-018: no subdivision/shopping-centre/amenity entity layer)
##   Data       overlay toggles from OverlayCatalog, only while a provider is
##              registered (UX2.5: "No overlays yet." when none is); a Budget tab
##              that opens the monthly report (CR-042)
##   Settings   Game tab (display, master/music/SFX volume, difficulty, save/load/quit),
##              Camera and Accessibility controls (UX2.2, PLAN §3.3), the full read-only
##              Controls page, plus Calm/Steady/Upbeat music tabs
##
## UX2.2: the Landscape mode is called Terrain in every visible string. Terrain > Roads
## is the home of open-land roads; Community > Streets is the in-community entry. Lots
## live in Community > Lots; Build only repeats the sandbox shortcuts and names that home.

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


## `auto_fill:<zone>` flips whether that lot type fills itself.
const AUTO_FILL_PREFIX := "auto_fill:"


static func launch_action_id(action_id: StringName) -> StringName:
	return StringName(LAUNCH_ACTION_PREFIX + String(action_id))


## An overlay tile's action id, toggled against OverlayService by the HUD. The sheet
## stays open on an overlay click, unlike a tool row.
const OVERLAY_ACTION_PREFIX := "overlay:"


static func overlay_action_id(overlay_id: StringName) -> StringName:
	return StringName(OVERLAY_ACTION_PREFIX + String(overlay_id))


# --- entry points -----------------------------------------------------------

static func tabs_for_mode(mode: StringName) -> Array:
	return tabs_for(mode, _context_for(mode))


## Pure builder: tests hand it a plain context and get tabs back, with no service
## in the tree and no preload of anything outside ui/.
static func tabs_for(mode: StringName, context: Dictionary) -> Array:
	match mode:
		&"build":
			return build_tabs(context)
		&"landscape":
			return landscape_tabs(context)
		&"data":
			return data_tabs(context)
		&"settings":
			return settings_tabs(context)
	return community_tabs(context)


## Live context, all primitives: every value is safe to duplicate and to assert on.
static func current_context() -> Dictionary:
	return _context_for(&"community")


static func _context_for(mode: StringName) -> Dictionary:
	var parcel_list := WorldRead.parcels()
	return {
		"road_profiles": WorldRead.road_profiles(),
		"road_profile_catalog": WorldRead.road_profile_catalog(),
		"road_picker": WorldRead.road_picker_variants(),
		"road_picked": WorldRead.road_picked_variant(),
		"community_count": WorldRead.community_count(),
		"auto_fill": WorldRead.auto_fill(),
		"free_build": GridManager.lot_size != Vector2.ZERO,
		"community_overviews": CommunityOverview.rows(),
		"road_segment_count": WorldRead.road_segments().size(),
		"building_count": WorldRead.building_count(),
		"building_types": WorldRead.building_types(),
		"user_designs": _saved_designs() if mode == &"build" else {},
		"parcel_count": parcel_list.size(),
		"zones": WorldRead.zone_groupings(parcel_list),
		"overlays": overlay_states(),
		"population": GameState.population,
		"music": music_state(),
		"display": GameSettings.state(),
		"prefs": settings_values(),
		"planner_presets": planner_presets() if mode == &"community" else [],
	}.merged(BuilderPathChoices.context() if mode in [&"build", &"landscape"] else {})


## The planner's presets as primitives (HV2.1 Community > Plan > Presets), reached
## duck-typed through ServiceLocator; empty when no planner is registered.
static func planner_presets() -> Array:
	var session: Object = ServiceLocator.get_service(&"community_planner")
	if session == null or not session.has_method("get_preset_catalog"):
		return []
	var out: Array = []
	var method := &"get_preset_labels" if session.has_method("get_preset_labels") else &"get_preset_catalog"
	for raw in session.call(method):
		if raw is Dictionary:
			var row: Dictionary = raw
			out.append({"id": row.get("id", &""), "label": str(row.get("label", "")), "description": str(row.get("description", ""))})
	return out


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


## One list, shared with the picker and the top-right toggles (OverlayCatalog), so a
## label or an icon cannot drift between the drawer and the strip.
static func overlay_states() -> Array:
	return OverlayCatalog.states()


# --- build ------------------------------------------------------------------

static func build_tabs(context: Dictionary) -> Array:
	var segment_count := int(context.get("road_segment_count", 0))
	var profiles: Array = context.get("road_profiles", [])
	var catalog: Array = context.get("road_profile_catalog", []) as Array
	var building_count := int(context.get("building_count", 0))
	var building_types: Array = context.get("building_types", []) as Array
	var tools_rows: Array = [
		_tile(&"buildings", "Buildings", &"ti-building-community", ConfigSchemas.buildings(building_types)),
		_tile(&"studio", "Builder", &"ti-building-cottage", {}, "Build with blocks", launch_action_id(&"edit_shell")),
		_tool_tile(&"bulldoze", "Bulldoze", &"ti-bulldozer", &"demolish", "Remove roads, lots and buildings; drag to clear a row"),
		_tile(&"lots", "Lot rules", &"ti-crop", ConfigSchemas.lot_tools()),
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
	]
	if int(context.get("community_count", 1)) <= 0:
		tools_rows.insert(0, _note("Lots and buildings go inside a zoned community. Zone one in Community > Communities first."))
	return [
		{"id": &"tools", "label": "Tools", "rows": tools_rows},
	]


# --- landscape --------------------------------------------------------------

const ROAD_PICK_PREFIX := "road_pick:"
const PROP_PICK_PREFIX := "prop_pick:"


## Terrain, roads and props: shaping the land between and around the communities.
static func landscape_tabs(context: Dictionary) -> Array:
	var segment_count := int(context.get("road_segment_count", 0))
	var terrain_rows: Array = [
		_tool_tile(&"terrain_tool", "Shape", &"ti-mountain", &"terrain_brush", "Raise, lower, smooth and flatten the ground"),
		_tool_tile(&"landscape_bulldoze", "Bulldoze", &"ti-bulldozer", &"demolish", "Remove roads and props; drag to clear a row"),
		_stat("Street network", "%d %s" % [segment_count, _plural(segment_count, "segment")]),
	]
	return [
		{"id": &"roads", "label": "Roads", "rows": road_picker_rows(context)},
		{"id": &"terrain", "label": "Terrain", "rows": terrain_rows},
		{"id": &"props", "label": "Props", "rows": prop_rows()},
	]


## One thumbnail per road type and width. Picking one arms the road tool with that
## cross-section; the player then drags the segment on the map. `placement` names
## where the road goes: `&"open_land"` (Terrain > Roads, the home of open-land roads)
## or `&"community"` (Community > Streets, the in-community entry). UX2.2: each tile's
## tooltip says which of the two it lays.
static func road_picker_rows(context: Dictionary, placement: StringName = &"open_land") -> Array:
	var rows: Array = []
	var variants: Array = context.get("road_picker", []) as Array
	var picked := StringName(str(context.get("road_picked", "")))
	var where := (
		"inside this community" if placement == &"community"
		else "on open land, outside communities"
	)
	var description := "Lays this road %s. Click the start and end, or drag to draw." % where
	for raw in variants:
		if not (raw is Dictionary):
			continue
		var variant: Dictionary = raw
		var variant_id := StringName(str(variant.get("id", "")))
		if variant_id == &"":
			continue
		rows.append({
			"kind": &"road_thumb",
			"id": StringName("road:" + String(variant_id)),
			"label": "%s %s" % [str(variant.get("type", "")), str(variant.get("width_label", ""))],
			"variant": variant,
			"active": variant_id == picked,
			"action": StringName(ROAD_PICK_PREFIX + String(variant_id)),
			"description": description,
		})
	if rows.is_empty():
		rows.append(_note("The road lane is not loaded, so there is nothing to pick."))
	return rows


static func prop_rows() -> Array:
	var rows: Array = []
	var icons := {&"bench": &"ti-armchair", &"bin": &"ti-trash", &"streetlamp": &"ti-bulb", &"tree": &"ti-tree"}
	for entry in PropCatalog.ENTRIES:
		var prop_id: StringName = entry["id"]
		var row := _tile(
			StringName("prop:" + String(prop_id)),
			str(entry["label"]),
			icons.get(prop_id, &"ti-plant-2"),
			{},
			"Place %s · %s each" % [str(entry["label"]).to_lower(), HudFormat.format_money(int(entry["cost_cents"]))]
		)
		row["plant"] = entry["kind"] == &"tree"
		row["action"] = StringName(PROP_PICK_PREFIX + String(prop_id))
		rows.append(row)
	return rows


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
		# BC6.3 fix (F1): the district's own route to the Allowed Building Pool.
		# The `launch:` prefix lets the HUD forward the approved action id without
		# knowing what it means.
		_tile(
			&"building_pool",
			"Allowed pool",
			&"ti-grid-dots",
			{},
			"Designs automatic growth may build",
			launch_action_id(&"building_pool")
		),
	]
	var community_count := int(context.get("community_count", 0))
	var community_rows: Array = [
		# CP3.5: the planner's tool entry. The tile forwards `tool:community_planner`
		# through the shared tool-tile helper; the planner root answers the action.
		_tool_tile(
			&"community_planner",
			"Plan community",
			&"ti-vector-bezier-2",
			&"community_planner",
			"Draw an area; streets and lots fill in"
		),
		_tool_tile(&"community_zone", "Zone community", &"ti-home-2", &"community", "Drag an area: lots and buildings may only go inside a community"),
		# HV0.1: lots are a Community-scale tool (PROPOSAL.md §8.1), moved here from Build.
		_tool_tile(&"lots_tool", "Lots", &"ti-square", &"parcel", "Draw, select and erase parcels"),
		_stat("Communities", "%d" % community_count),
	]
	if community_count <= 0:
		community_rows.append(_note("No communities yet. Roads and paths can go anywhere; lots and buildings need a community."))
	# CP4.4: one card per committed plan and one per kept draft. The planner's own
	# registry is separate from the zoning communities counted above, so both are shown.
	community_rows.append_array(_community_overview_rows(context))
	return [
		{"id": &"district", "label": "District", "rows": district_rows},
		{"id": &"communities", "label": "Communities", "rows": community_rows},
		{"id": &"zones", "label": "Zones", "rows": _zone_rows(context)},
	]


## CP4.4: Edit/Delete on a committed plan and Resume on a kept draft. The flyout
## signal carries only an action id (frozen), so the community travels in the id — the
## same `prefix:value` convention `music_track:` already uses — and HUDRoot's `launch:`
## relay forwards it unchanged. `community_action_parts()` recovers both halves.
const COMMUNITY_EDIT := &"edit_community"
const COMMUNITY_DELETE := &"delete_community"
const COMMUNITY_RESUME := &"resume_draft"


static func community_action_id(action: StringName, community_id: StringName) -> StringName:
	return StringName("%s:%s" % [String(action), String(community_id)])


static func community_action_parts(bus_action: StringName) -> Dictionary:
	var text := String(bus_action)
	var index := text.find(":")
	if index <= 0 or index >= text.length() - 1:
		return {}
	return {
		"action": StringName(text.substr(0, index)),
		"community_id": StringName(text.substr(index + 1)),
	}


static func _community_overview_rows(context: Dictionary) -> Array:
	var rows: Array = []
	var entries: Variant = context.get("community_overviews", [])
	if not (entries is Array) or (entries as Array).is_empty():
		return rows
	var committed: Array = []
	var drafts: Array = []
	for entry in entries as Array:
		if not entry is Dictionary:
			continue
		if bool((entry as Dictionary).get("is_draft", false)):
			drafts.append(entry)
		else:
			committed.append(entry)
	for entry in committed:
		rows.append(_community_card(entry, false))
	for entry in drafts:
		rows.append(_community_card(entry, true))
	return rows


static func _community_card(entry: Dictionary, is_draft: bool) -> Dictionary:
	var id := StringName(str(entry.get("id", &"")))
	var name := str(entry.get("name", id))
	var actions: Array = []
	if is_draft:
		actions.append({
			"id": launch_action_id(community_action_id(COMMUNITY_RESUME, id)),
			"label": "Resume",
			"primary": true,
		})
	else:
		actions.append({
			"id": launch_action_id(community_action_id(COMMUNITY_EDIT, id)),
			"label": "Edit",
		})
		actions.append({
			"id": launch_action_id(community_action_id(COMMUNITY_DELETE, id)),
			"label": "Delete",
		})
	return {
		"kind": &"card",
		"id": id,
		"title": name if not is_draft else "%s (draft)" % name,
		"description": str(entry.get("summary", "")),
		"actions": actions,
	}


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
	for overlay in context.get("overlays", []):
		if not (overlay is Dictionary):
			continue
		var available := bool(overlay.get("available", false))
		# UX2.5: an overlay with no provider is absent, not a disabled placeholder.
		if not available:
			continue
		var id := StringName(str(overlay.get("id", "")))
		var row := _tile(
			id,
			String(overlay.get("label", "")),
			StringName(str(overlay.get("icon", "ti-square"))),
			{},
			"",
			overlay_action_id(id)
		)
		row["enabled"] = true
		row["active"] = bool(overlay.get("active", false))
		rows.append(row)
	if rows.is_empty():
		rows.append(_note("No overlays yet."))
	return [
		{"id": &"overlays", "label": "Overlays", "rows": rows},
		{"id": &"budget", "label": "Budget", "rows": budget_rows()},
	]


## CR-042: the only player path to the monthly report. The row sends the lane action
## behind the launch prefix, so the HUD forwards it and closes the sheet; the economy
## lane answers on EventBus.action_requested. ui/ never learns the report's shape.
static func budget_rows() -> Array:
	return [
		_tile(
			&"economy_report",
			"Monthly report",
			&"ti-cash",
			{},
			"Revenue, expenses, net and the treasury",
			launch_action_id(&"economy_report")
		),
	]


# --- settings ---------------------------------------------------------------

## Game first, then one tab per music energy set (lowest energy first). The tab
## count and order are frozen: the music tests index the three music tabs.
static func settings_tabs(context: Dictionary = {}) -> Array:
	var music: Dictionary = context.get("music", {})
	var display: Dictionary = context.get("display", {})
	var tabs: Array = [{"id": &"game", "label": "Game", "rows": _game_rows(music, display)}]
	for energy in MusicLibrary.ENERGIES:
		tabs.append({
			"id": StringName("music_" + String(energy)),
			"label": "%s music" % MusicLibrary.energy_label(energy),
			"rows": _music_rows(energy, music),
		})
	return tabs


## The Game tab shape is pinned by tests/test_hud_binding.gd: five rows, "Graphics"
## first, the music slider at index 2, the Game actions last. The display and audio
## controls therefore open the one ConfigSheet (ADR-018) instead of adding cards.
## Their schemas live here, in ui/, so no system import is needed.
static func _game_rows(music: Dictionary, display: Dictionary = {}) -> Array:
	var ui_scale := int(display.get("ui_scale", GameSettings.DEFAULT_UI_SCALE))
	var shadows := str(display.get("shadows", GameSettings.DEFAULT_SHADOWS))
	var aa := str(display.get("antialiasing", GameSettings.DEFAULT_AA))
	return [
		{
			"kind": &"config",
			"id": &"display_settings",
			"title": "Graphics",
			"description": "%s · %s shadows · %s AA" % [
				GameSettings.scale_summary(ui_scale, int(display.get("effective_ui_scale", ui_scale))),
				shadows.capitalize(),
				aa,
			],
			"icon": &"ti-device-desktop",
			"schema": GameSettings.display_schema(display),
		},
		{
			"kind": &"config",
			"id": &"audio_settings",
			"title": "Sound",
			"description": "Master %d %% · SFX %d %%" % [
				roundi(float(display.get("master_volume", GameSettings.DEFAULT_MASTER_VOLUME)) * 100.0),
				roundi(float(display.get("sfx_volume", GameSettings.DEFAULT_SFX_VOLUME)) * 100.0),
			],
			"icon": &"ti-volume",
			"schema": GameSettings.audio_schema(display),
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


## Songs per column in a music tab: three keep the drawer one tile tall and let the
## list run sideways instead.
const MUSIC_ROWS_PER_COLUMN := 3


## Compact: the set's Shuffle/Next/Stop strip heads the first column, the songs
## follow in dense columns of three (the playing one inked), then the CC BY credit.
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




# --- HUD v2 catalog tree (HV2.1, PROPOSAL §2 and §8.3) ----------------------------

## Planner actions a catalog item sends (§8.3). CommunityRoot answers them off the bus.
const PLANNER_NEW_PREFIX := "planner:new:"
const PLANNER_PRESET_PREFIX := "planner:preset:"
const PLANNER_OPEN_PREFIX := "planner:open:"
## The empty item area's call to action: switch to `<mode>` and select `<category>`.
const GOTO_PREFIX := "catalog:goto:"
const GOTO_PLAN := &"catalog:goto:community/plan"
const GOTO_LOTS := &"catalog:goto:community/lots"
const GOTO_HOMES := &"catalog:goto:build/residential"
const LOT_MODE_PREFIX := "lot_mode:"
const STAMP_LOT := &"lot_mode:Stamp"
const RESET_LOT := &"lot_reset_size"

const NEED_COMMUNITY := "Draw a community boundary and an entry first."
const BUILD_NEEDS_COMMUNITY := "Build works on lots, and lots go inside a community."
const BUILD_NEEDS_LOT := "Make a lot first"


static func tree_for_mode(mode: StringName) -> Array:
	return tree_for(mode, _context_for(mode))


## The catalog for a mode, already normalized (CatalogTree). Pure: tests pass a context.
static func tree_for(mode: StringName, context: Dictionary) -> Array:
	var tree: Array = []
	match mode:
		&"build":
			tree = build_tree(context)
		&"landscape":
			tree = terrain_tree(context)
		&"settings":
			tree = settings_tree(context)
		_:
			tree = community_tree(context)
	return CatalogTree.normalize(tree, mode_label_for(mode))


static func mode_label_for(mode: StringName) -> String:
	match mode:
		&"build":
			return "Build"
		&"landscape":
			return "Terrain"
		&"settings":
			return "Settings"
	return "Community"


static func goto_parts(action: StringName) -> Dictionary:
	var text := String(action)
	if not text.begins_with(GOTO_PREFIX):
		return {}
	var path := text.trim_prefix(GOTO_PREFIX).split("/")
	if path.size() != 2:
		return {}
	return {"mode": StringName(path[0]), "category": StringName(path[1])}


static func _gate(category: Dictionary, reason: String, cta_label: String, cta_action: StringName) -> Dictionary:
	category["enabled"] = false
	category["disabled_reason"] = reason
	category["cta"] = {"label": cta_label, "action": cta_action, "text": reason}
	return category


# Build (lot scale): Buildings and Props. Access waits for its system (§2).
static func _saved_designs() -> Dictionary:
	var registry := WorldRead.buildings()
	if registry == null or not registry.has_method("get_saved_designs"):
		return {}
	return registry.call("get_saved_designs")


static func build_tree(context: Dictionary) -> Array:
	var saved: Dictionary = context.get("user_designs", {})
	var all_types: Array = context.get("building_types", [])
	var types := all_types.filter(func(id: Variant) -> bool: return not saved.has(id))
	var buildings_subs: Array = []
	for group in [["residential", "Residential"], ["commercial", "Commercial"], ["civic", "Public"], ["industrial", "Industrial"]]:
		buildings_subs.append({
			"id": StringName(group[0]), "label": group[1],
			"items": _building_items(types, StringName(group[0])),
		})
	if not saved.is_empty():
		buildings_subs.append({
			"id": &"my_designs", "label": "My designs",
			"items": _building_items(saved.keys(), &"saved", saved),
		})
	var design_items := [
		_tile(&"studio", "New building", &"ti-building-cottage", {}, "Place blocks and watch windows, doors and roofs appear", launch_action_id(&"edit_shell")),
		_tile(&"block_templates", "Templates", &"ti-layout-grid", {}, "Reshape and repaint any finished building", launch_action_id(&"block_templates")),
	]
	var props_items := prop_rows().filter(func(row: Dictionary) -> bool: return not bool(row.get("plant", false)))
	var tree: Array = [
		{"id": &"buildings", "label": "Lot designs", "icon": &"ti-building-community", "subs": buildings_subs},
		{"id": &"design", "label": "Build your own", "icon": &"ti-hammer", "items": design_items},
		{"id": &"props", "label": "Props", "icon": &"ti-armchair", "items": props_items},
		fence_category(),
		path_category(context),
	]
	var communities := int(context.get("community_count", 0))
	var lots := int(context.get("parcel_count", 0))
	for category in tree:
		if communities <= 0:
			_gate(category, BUILD_NEEDS_COMMUNITY, "Plan a community", GOTO_PLAN)
		elif lots <= 0:
			_gate(category, BUILD_NEEDS_LOT, "Draw lots", GOTO_LOTS)
	return tree


## CR-076: a Build item arms the placement tool for its design, the way a Terrain item
## arms the brush. `building:<type>` used to carry only a ConfigSchemas sheet, so the
## drawer opened a settings modal and no lane ever heard an action. The building lane
## answers `<prefix><blueprint_id>` off EventBus.action_requested.
const PLACE_BUILDING_ACTION_PREFIX := "tool:place_building:"


static func place_building_action_id(blueprint_id: StringName) -> StringName:
	return StringName(PLACE_BUILDING_ACTION_PREFIX + String(blueprint_id))


## One tile per building type in the group.
const COMMERCIAL_WORDS := ["shop", "store", "office", "cafe", "market", "retail", "commercial", "tower"]
const CIVIC_WORDS := ["school", "church", "library", "hall", "civic", "clinic", "station"]
const DEFAULT_BUILDING_TYPES := [&"house", &"duplex", &"apartment", &"shop"]


static func building_group(type_id: StringName) -> StringName:
	var text := String(type_id).to_lower()
	if text.contains("workshop") or text.contains("warehouse"):
		return &"industrial"
	for word in COMMERCIAL_WORDS:
		if text.contains(word):
			return &"commercial"
	for word in CIVIC_WORDS:
		if text.contains(word):
			return &"civic"
	return &"residential"


static func _building_items(types: Array, group: StringName, titles: Dictionary = {}) -> Array:
	var source: Array = types if not types.is_empty() or group == &"saved" else DEFAULT_BUILDING_TYPES
	var items: Array = []
	for raw in source:
		var type_id := StringName(str(raw))
		if type_id == &"" or (group != &"saved" and building_group(type_id) != group):
			continue
		var name := str(titles.get(type_id, _title_case(type_id).trim_prefix("Stock ")))
		items.append(_tile(
			StringName("building:" + String(type_id)),
			name,
			&"ti-building",
			{},
			"Apply %s to a vacant lot" % name,
			place_building_action_id(type_id)
		))
	return items


# Lots belong to Community in every mode. Each action uses the
# published parcel mode label, so changes in enum order do not affect the HUD.
static func _lot_category(free_build: bool, in_build: bool = false) -> Dictionary:
	var items: Array
	if free_build:
		items = [
			_tile(&"lots_draw", "Stamp", &"ti-layout-grid", {}, "Click for one lot or drag a row. Ctrl+Z undoes the whole row.", STAMP_LOT),
			_tile(&"lots_box", "Rectangle", &"ti-square", {}, "Drag from corner to corner. Click an existing lot to select it.", &"lot_mode:Marquee"),
			_tile(&"lots_move", "Move", &"ti-arrows-horizontal", {}, "Drag a lot to move it.", &"lot_mode:Move"),
			_tile(&"lots_reshape", "Reshape", &"ti-resize", {}, "Drag a corner or edge midpoint to resize a lot.", &"lot_mode:Reshape"),
			_tile(&"lots_frontage", "Frontage", &"ti-road", {}, "Click near a road to fit a lot along its edge.", &"lot_mode:Frontage"),
			_tile(&"lots_polygon", "Polygon", &"ti-vector-bezier-2", {}, "Click corners. Click the first corner again to finish.", &"lot_mode:Polygon"),
			_tile(&"lots_erase", "Erase lots", &"ti-eraser", {}, "Drag across lots to remove them. Ctrl+Z restores them.", &"lot_mode:Erase"),
			_tile(&"lots_reset", "Reset size", &"ti-rotate", {}, "Restore the lot size you chose in Sandbox and clear rotation.", RESET_LOT),
		]
	else:
		items = [
			_tool_tile(&"lots_draw", "Place lot", &"ti-square", &"parcel", "Place a lot or draw its boundary"),
			_tool_tile(&"lots_erase", "Erase", &"ti-eraser", &"demolish", "Remove lots by dragging over them"),
			_tile(&"lots", "Lot rules", &"ti-resize", ConfigSchemas.lot_tools()),
		]
	if in_build:
		# UX2.2: Build only repeats the sandbox shortcuts; Community > Lots is the home.
		for raw in items:
			if not (raw is Dictionary):
				continue
			var item: Dictionary = raw
			var base := str(item.get("description", "")).strip_edges()
			item["description"] = "%s Find lots in Community > Lots." % base if not base.is_empty() else "Find lots in Community > Lots."
	return {"id": &"lots", "label": "Lots", "icon": &"ti-crop", "items": items}


# Community (community scale): Plan first, everything else waits for a community.
static func community_tree(context: Dictionary) -> Array:
	var new_items: Array = []
	for shape in [["polygon", "Polygon", &"ti-vector-bezier-2"], ["rectangle", "Rectangle", &"ti-square"], ["circle", "Circle", &"ti-circle-dot"]]:
		var tile := _tile(StringName("new_" + shape[0]), shape[1], shape[2], {}, "Draw the outline: %s" % String(shape[1]).to_lower())
		tile["action"] = StringName(PLANNER_NEW_PREFIX + shape[0])
		new_items.append(tile)
	var preset_items: Array = []
	for raw in context.get("planner_presets", []) as Array:
		if not (raw is Dictionary):
			continue
		var preset: Dictionary = raw
		var preset_id := StringName(str(preset.get("id", "")))
		if preset_id == &"":
			continue
		var tile := _tile(StringName("preset_" + String(preset_id)), str(preset.get("label", preset_id)), &"ti-layout-grid", {}, str(preset.get("description", "")))
		tile["action"] = StringName(PLANNER_PRESET_PREFIX + String(preset_id))
		preset_items.append(tile)
	var draft_items: Array = []
	var committed_items: Array = []
	for raw in context.get("community_overviews", []) as Array:
		if not (raw is Dictionary):
			continue
		var entry: Dictionary = raw
		if bool(entry.get("is_draft", false)):
			draft_items.append(_community_card(entry, true))
		else:
			committed_items.append(_community_card(entry, false))
	var tree: Array = [
		{"id": &"plan", "label": "Plan", "icon": &"ti-vector-bezier-2", "subs": [
			{"id": &"new", "label": "New", "items": new_items},
			{"id": &"presets", "label": "Presets", "items": preset_items},
			{"id": &"drafts", "label": "Drafts", "items": draft_items},
		]},
		{"id": &"communities", "label": "Communities", "icon": &"ti-home-2", "items": committed_items},
		{"id": &"streets", "label": "Streets", "icon": &"ti-road", "subs": _street_subs(context)},
		_lot_category(bool(context.get("free_build", false))),
		{"id": &"zones", "label": "Zones", "icon": &"ti-map-pin", "items": _zone_items(context)},
		{"id": &"rules", "label": "Rules", "icon": &"ti-gavel", "subs": [
			{"id": &"self_fill", "label": "Self-fill", "items": _auto_fill_tiles(context)},
			{"id": &"district", "label": "District", "items": [
				_config(&"local_laws", "Local laws", "Noise, setbacks and permits", &"ti-gavel", ConfigSchemas.local_laws()),
				_config(&"hoa_rules", "HOA rules", "Shared standards for the block", &"ti-home", ConfigSchemas.hoa_rules()),
				_tile(&"building_pool", "Allowed pool", &"ti-grid-dots", {}, "Designs automatic growth may build", launch_action_id(&"building_pool")),
			]},
		]},
	]
	if int(context.get("community_count", 0)) <= 0:
		for category in tree:
			if StringName(category["id"]) != &"plan":
				_gate(category, NEED_COMMUNITY, "Plan a community", GOTO_PLAN)
	return tree


## One switch per lot type that has designs to fill it (nothing builds a park).
## Zone ids follow ZoneParcel.Zone; the zoning lane answers the action.
const AUTO_FILL_ZONES := [
	["residential", 0, "Homes", &"ti-home"],
	["commercial", 1, "Shops", &"ti-building"],
	["civic", 2, "Civic", &"ti-building-community"],
	["industrial", 3, "Industry", &"ti-hammer"],
]


static func _auto_fill_tiles(context: Dictionary) -> Array:
	var state: Dictionary = context.get("auto_fill", {})
	var off: Array = state.get("off", [])
	var locked := bool(state.get("locked", false))
	var tiles: Array = []
	for row in AUTO_FILL_ZONES:
		var on := not off.has(row[1])
		var hint := "Empty %s lots %s. " % [row[0], "build themselves" if on else "wait for you"]
		hint += "Set by this scenario." if locked else "Click to turn %s." % ("off" if on else "on")
		var tile := _tile(StringName("fill_" + row[0]), "%s: %s" % [row[2], "On" if on else "Off"],
			row[3], {}, hint, StringName(AUTO_FILL_PREFIX + row[0]))
		tile["active"] = on
		tiles.append(tile)
	return tiles


static func _street_subs(context: Dictionary) -> Array:
	var groups := {&"streets": [], &"alleys": [], &"paths": []}
	for row in road_picker_rows(context, &"community"):
		if StringName(str(row.get("kind", ""))) != &"road_thumb":
			continue
		var type_name := str((row.get("variant", {}) as Dictionary).get("type", "")).to_lower()
		var group := &"streets"
		if type_name == "alley":
			group = &"alleys"
		elif type_name.contains("path") or type_name.contains("walk") or type_name.contains("bike"):
			group = &"paths"
		(groups[group] as Array).append(row)
	return [
		{"id": &"street_types", "label": "Roads", "items": groups[&"streets"]},
		{"id": &"alleys", "label": "Alleys", "items": groups[&"alleys"]},
		{"id": &"paths", "label": "Paths", "items": groups[&"paths"]},
	]


static func _zone_items(context: Dictionary) -> Array:
	var items: Array = [
		_tool_tile(&"community_zone", "Paint zones", &"ti-pencil", &"community", "Drag an area to zone it"),
	]
	items.append_array(_zone_rows(context).filter(func(row: Dictionary) -> bool: return StringName(str(row.get("kind", ""))) == &"stat"))
	return items


## The same path choices in Build and Terrain (BM5.4).
static func path_category(context: Dictionary) -> Dictionary:
	var category := {"id": &"paths", "label": "Paths", "icon": &"ti-vector-bezier-2",
		"items": BuilderPathChoices.drawer_items(context)}
	if not bool(context.get("path_tool", true)):
		category["enabled"] = false
		category["disabled_reason"] = BuilderPathChoices.NO_TOOL
	return category


## Fences and garden walls (BM6.3), the same tiles in Build and Terrain. The lane that owns
## the tool answers the action after the prop prefix, which keeps the drawer open.
static func fence_category() -> Dictionary:
	var items: Array = []
	for kind in FenceCatalog.IDS:
		var tile := _tile(StringName("fence:" + String(kind)), str(FenceCatalog.row(kind)["label"]),
			&"ti-square" if FenceCatalog.is_wall(kind) else &"ti-fence", {},
			"%s per m. Drag to draw, or click corners and double-click to finish." % HudFormat.format_money(int(FenceCatalog.row(kind)["cents_per_m"])))
		tile["action"] = StringName("%sfence_pick:%s" % [PROP_PICK_PREFIX, kind])
		items.append(tile)
	for row: Array in [
		[&"fence:gate", "Gate", &"ti-door", "fence_gate", "Click a fence to add a gate, an arch or an opening. Paths make their own."],
		[&"fence:change", "Restyle", &"ti-resize", "fence_change", "Drag a fence up or down to change its height, or click it to give it the chosen style."],
		[&"fence:erase", "Erase", &"ti-eraser", "erase_pick:fences", "Click or drag to remove single sections and gates. Nothing else is touched."],
	]:
		var tile := _tile(row[0], row[1], row[2], {}, row[4])
		tile["action"] = StringName(PROP_PICK_PREFIX + str(row[3]))
		items.append(tile)
	return {"id": &"fences", "label": "Fences", "icon": &"ti-fence", "items": items}


## Climbing plants for fences and garden walls (BM8.4), by BM8.3's ids and names. The
## climber tool answers the action and offers pruning in its options.
const CLIMBER_TILES := [
	[&"ivy", "English ivy"], [&"clematis", "Clematis"], [&"rose", "Climbing rose"],
	[&"wisteria", "Wisteria"], [&"honeysuckle", "Honeysuckle"], [&"grape", "Grapevine"],
]
static func climber_tiles() -> Array:
	return CLIMBER_TILES.map(func(row: Array) -> Dictionary:
		var tile := _tile(StringName("climber:" + String(row[0])), row[1], &"ti-tree", {},
			"Click a fence or garden wall to plant it there")
		tile["action"] = StringName("%sclimber_pick:%s" % [PROP_PICK_PREFIX, row[0]])
		return tile)


# Terrain (map scale): never gated.
const BRUSH_PREFIX := "brush:"
static func terrain_tree(context: Dictionary) -> Array:
	var roads: Array = [
		_tile(&"move_end", "Move", &"ti-arrows-horizontal", {}, "Drag a road end or a junction to a new place", &"launch:road_move"),
		_tile(&"replace", "Replace", &"ti-rotate", {}, "Choose a street type, then replace an existing segment", &"launch:road_replace"),
	]
	var variants := road_picker_rows(context)
	roads.append(variants.pop_front())
	roads.append_array([
		_tile(&"road_entry", "Road entry", &"ti-road", {}, "Click near a dry map edge to bring a street into the district", &"launch:road_entry"),
		_tile(&"path_entry", "Path entry", &"ti-arrows-horizontal", {}, "Click near the border to bring in a footpath", &"launch:path_entry"),
		_tile(&"road_bridge", "Road bridge", &"ti-road", {}, "Choose any road and bridge style in Options, then drag between banks", &"launch:road_bridge"),
		_tile(&"path_bridge", "Footbridge", &"ti-arrows-horizontal", {}, "Choose a footpath or bike path and bridge style in Options", &"launch:path_bridge"),
		_tile(&"road_junction", "Upgrade junction", &"ti-arrows-split", {}, "Pick a junction to add signals, priority or a roundabout", &"launch:road_junction"),
		_tile(&"road_trial", "Traffic test", &"ti-traffic-cone", {}, "Run a sample traffic test, compare before and after, then stop it", &"launch:road_trial"),
	])
	roads.append_array(variants)
	var tree_tile: Array = prop_rows().filter(func(row: Dictionary) -> bool: return bool(row.get("plant", false)))
	tree_tile.insert(1, _tile(&"woodland", "Woodland", &"ti-tree", {}, "Sweep out a mixed forest of oak, maple and fir", &"brush:Woodland"))
	tree_tile.insert(2, _tile(&"evergreens", "Evergreens", &"ti-tree", {}, "Paint a grove of tall conifers", &"brush:Evergreens"))
	tree_tile.insert(3, _tile(&"orchard", "Orchard", &"ti-tree", {}, "Plant flowering trees in rows", &"brush:Orchard"))
	tree_tile.insert(4, _tile(&"flowers", "Mixed planting", &"ti-tree", {}, "Brush patches of flowers and shrubs; stroke again to fill them out", &"brush:Mixed planting"))
	tree_tile.insert(5, _tile(&"clearing", "Clearing", &"ti-eraser", {}, "Restore grass and clear brush planting without moving the ground", &"brush:Clearing"))
	tree_tile.append_array(climber_tiles())
	# First, where they are seen; nothing while every plant has its fence.
	var lost := LostClimberRows.rows()
	for i in lost.size():
		tree_tile.insert(i, lost[i])
	return [
		{"id": &"shape", "label": "Shape", "icon": &"ti-mountain", "items": [
			_tile(&"terrain_raise", "Raise", &"ti-plus", {}, "Drag to raise terrain", &"brush:Raise"),
			_tile(&"terrain_lower", "Lower", &"ti-minus", {}, "Drag to lower terrain", &"brush:Lower"),
			_tile(&"terrain_flatten", "Flatten", &"ti-layout-align-middle", {}, "Level terrain at the starting height", &"brush:Flatten"),
			_tile(&"terrain_smooth", "Smooth", &"ti-wave-sine", {}, "Soften sharp terrain changes", &"brush:Smooth"),
			_tile(&"terrain_cliff", "Cliff", &"ti-mountain", {}, "Draw a high shelf with steep rock faces", &"brush:Cliff"),
			_tile(&"terrain_hills", "Rolling hills", &"ti-wave-sine", {}, "Sweep out soft, uneven hills", &"brush:Rolling hills"),
			_tile(&"terrain_desert", "Desert", &"ti-mountain", {}, "Paint golden dunes with sparse scrub and rocks", &"brush:Desert"),
			_tile(&"terrain_plaza", "Plaza", &"ti-layout-grid", {}, "Level and pave an area at the starting height", &"brush:Plaza"),
			_tile(&"terrain_trail", "Trail", &"ti-road", {}, "Paint a winding dirt trail through planting", &"brush:Trail"),
			_tile(&"terrain_clear", "Grass", &"ti-eraser", {}, "Remove painted surfaces and brush planting", &"brush:Clearing"),
		]},
		{"id": &"roads", "label": "Roads", "icon": &"ti-road", "items": roads},
		path_category(context),
		fence_category(),
		{"id": &"water", "label": "Water", "icon": &"ti-droplet", "items": [
			_tile(&"terrain_water", "Dig water", &"ti-droplet", {}, "Drag to carve a pond or channel", &"brush:Water"),
			_tile(&"terrain_river", "River", &"ti-wave-sine", {}, "Trace a continuous channel with sandy banks", &"brush:River"),
			_tile(&"terrain_lake", "Lake", &"ti-droplet", {}, "Click to carve a lake or drag to extend the shoreline", &"brush:Lake"),
			_tile(&"terrain_beach", "Beach", &"ti-wave-sine", {}, "Brush along the water to form a low sandy shore", &"brush:Beach"),
		]},
		{"id": &"plants", "label": "Plants", "icon": &"ti-tree", "items": tree_tile},
	]


# Settings: eight categories, each straight to its cards (no sub-category column).
static func settings_tree(context: Dictionary) -> Array:
	var music: Dictionary = context.get("music", {})
	var display: Dictionary = context.get("display", {})
	var rows := _game_rows(music, display)
	# A card never repeats its category's label (PROPOSAL §8.3): each says what it holds.
	rows[0]["title"] = "Display"
	rows[1]["title"] = "Volume levels"
	rows[3]["title"] = "Rules pressure"
	rows[3]["description"] = "How strictly rules are enforced"
	rows[4]["title"] = "Save and quit"
	var music_items: Array = [rows[2]]
	for energy in MusicLibrary.ENERGIES:
		var set_rows := _music_rows(energy, music)
		var head: Dictionary = set_rows[0]
		head["title"] = "%s · %s" % [MusicLibrary.energy_label(energy), str(head.get("title", ""))]
		set_rows.pop_back()
		music_items.append_array(set_rows)
	music_items.append(_note(MusicLibrary.ATTRIBUTION))
	var plant_detail := _setting_card(
		BuilderNatureSettings.QUALITY_ID,
		"Plant detail",
		"What is drawn; planting stays as it is",
		"options",
		BuilderNatureSettings.quality_index(),
		BuilderNatureSettings.QUALITY_LABELS.duplicate()
	)
	var still_plants := _setting_card(
		BuilderNatureSettings.MOTION_ID,
		"Reduce motion",
		"Trees and grass barely move; time still runs",
		"check",
		BuilderNatureSettings.reduced_motion()
	)
	return [
		{"id": &"game", "label": "Game", "icon": &"ti-device-floppy", "items": [rows[4], _autosave_row(context)]},
		{"id": &"graphics", "label": "Graphics", "icon": &"ti-device-desktop", "items": [rows[0], plant_detail, still_plants]},
		{"id": &"sound", "label": "Sound", "icon": &"ti-volume", "items": [rows[1]]},
		{"id": &"music", "label": "Music", "icon": &"ti-wave-sine", "items": music_items},
		{"id": &"difficulty", "label": "Difficulty", "icon": &"ti-target-arrow", "items": [rows[3]]},
		{"id": &"controls", "label": "Controls", "icon": &"ti-pointer", "items": controls_rows()},
		{"id": &"camera", "label": "Camera", "icon": &"ti-focus-centered", "items": _camera_rows(context)},
		{"id": &"accessibility", "label": "Accessibility", "icon": &"ti-accessible", "items": _accessibility_rows(context)},
	]


# --- usability settings (UX2.2, PLAN §3.3) ----------------------------------

## Drawer control ids mapped to the frozen PLAN §3.3 keys. The drawer emits a
## check's bool or an option's index; `apply_setting_control` turns it into the
## key's value and writes it through GameSettings.set_value(). The HUD forwards
## every flyout `setting_changed` id here (see the UX2.2 report for the exact
## HUDRoot wiring request).
const SETTING_CONTROL_KEYS := {
	&"camera_edge_pan": GameSettings.KEY_EDGE_PAN,
	&"camera_pan_speed": GameSettings.KEY_PAN_SPEED,
	&"camera_zoom_speed": GameSettings.KEY_ZOOM_SPEED,
	&"camera_invert_orbit": GameSettings.KEY_INVERT_ORBIT,
	&"game_autosave": GameSettings.KEY_AUTOSAVE_MINUTES,
	&"access_palette": GameSettings.KEY_PALETTE,
	&"access_show_tips": GameSettings.KEY_SHOW_TIPS,
}
## The "Show tips again" button. Handling it clears game/tips_seen and turns tips
## back on through GameSettings.reset_tips().
const SETTING_RESET_TIPS := &"settings_reset_tips"
const CAMERA_SPEED_LABELS: Array[String] = ["50 %", "75 %", "100 %", "150 %", "200 %"]
const AUTOSAVE_LABELS: Array[String] = ["Off", "2 minutes", "5 minutes", "10 minutes"]
const PALETTE_LABELS: Array[String] = ["Standard", "Red-green, green weak", "Red-green, red weak", "Blue-yellow"]


## The eight PLAN §3.3 values as a plain dictionary, read from `settings` or the
## live GameSettings node; missing fields fall back to the documented defaults.
static func settings_values(settings: GameSettings = null) -> Dictionary:
	var target: GameSettings = settings
	if target == null or not is_instance_valid(target):
		target = GameSettings.current
	var out: Dictionary = {}
	for key in GameSettings.FROZEN_KEYS:
		var stored: Variant = null
		if target != null and is_instance_valid(target):
			stored = target.get_value(key)
		out[key] = stored if stored != null else _setting_default(key)
	return out


static func _setting_default(key: StringName) -> Variant:
	match key:
		GameSettings.KEY_EDGE_PAN:
			return GameSettings.DEFAULT_EDGE_PAN
		GameSettings.KEY_PAN_SPEED:
			return GameSettings.DEFAULT_PAN_SPEED
		GameSettings.KEY_ZOOM_SPEED:
			return GameSettings.DEFAULT_ZOOM_SPEED
		GameSettings.KEY_INVERT_ORBIT:
			return GameSettings.DEFAULT_INVERT_ORBIT
		GameSettings.KEY_AUTOSAVE_MINUTES:
			return GameSettings.DEFAULT_AUTOSAVE_MINUTES
		GameSettings.KEY_SHOW_TIPS:
			return GameSettings.DEFAULT_SHOW_TIPS
		GameSettings.KEY_TIPS_SEEN:
			return PackedStringArray()
		GameSettings.KEY_PALETTE:
			return GameSettings.DEFAULT_PALETTE
	return null


## The §3.3 key behind a drawer control id, or &"" for an unknown id.
static func setting_key_for(control_id: StringName) -> StringName:
	return StringName(str(SETTING_CONTROL_KEYS.get(control_id, &"")))


## The allowed values for an options control, in the order of its labels.
static func setting_options(control_id: StringName) -> Array:
	var out: Array = []
	match control_id:
		&"camera_pan_speed", &"camera_zoom_speed":
			for value in GameSettings.CAMERA_SPEED_OPTIONS:
				out.append(int(value))
		&"game_autosave":
			for value in GameSettings.AUTOSAVE_OPTIONS:
				out.append(int(value))
		&"access_palette":
			for value in GameSettings.PALETTE_OPTIONS:
				out.append(value)
	return out


static func _raw_index(raw: Variant) -> int:
	if raw is int:
		return int(raw)
	if raw is float:
		return roundi(float(raw))
	return -1


## Turn a drawer control's raw value (bool for a check, option index for an
## options row) into the value GameSettings.set_value() accepts, or null when
## the value is outside the §3.3 table.
static func setting_control_value(control_id: StringName, raw: Variant) -> Variant:
	match control_id:
		&"camera_edge_pan", &"camera_invert_orbit", &"access_show_tips":
			if not (raw is bool):
				return null
			return raw
		&"camera_pan_speed", &"camera_zoom_speed":
			var speed_index := _raw_index(raw)
			if speed_index < 0 or speed_index >= GameSettings.CAMERA_SPEED_OPTIONS.size():
				return null
			return int(GameSettings.CAMERA_SPEED_OPTIONS[speed_index])
		&"game_autosave":
			var autosave_index := _raw_index(raw)
			if autosave_index < 0 or autosave_index >= GameSettings.AUTOSAVE_OPTIONS.size():
				return null
			return int(GameSettings.AUTOSAVE_OPTIONS[autosave_index])
		&"access_palette":
			if raw is int or raw is float:
				var palette_index := _raw_index(raw)
				if palette_index < 0 or palette_index >= GameSettings.PALETTE_OPTIONS.size():
					return null
				return GameSettings.PALETTE_OPTIONS[palette_index]
			if raw is StringName or raw is String:
				var candidate := StringName(str(raw))
				if GameSettings.PALETTE_OPTIONS.has(candidate):
					return candidate
			return null
	return null


## Write one settings control through GameSettings.set_value(). `settings` is a
## test seam; the live HUD uses GameSettings.current.
static func apply_setting_control(control_id: StringName, raw: Variant, settings: GameSettings = null) -> bool:
	# The pivot switches are stored beside GameSettings' keys, not among them.
	if BuilderPivotSettings.KEYS.has(control_id):
		return BuilderPivotSettings.apply(control_id, raw)
	if BuilderNatureSettings.handles(control_id):
		return BuilderNatureSettings.apply(control_id, raw)
	var key := setting_key_for(control_id)
	if key == &"":
		return false
	var value: Variant = setting_control_value(control_id, raw)
	if value == null:
		return false
	var target: GameSettings = settings
	if target == null or not is_instance_valid(target):
		target = GameSettings.current
	if target == null or not is_instance_valid(target):
		return false
	return target.set_value(key, value)


## Handle a settings-card button action. True when the action was a settings
## action this layer owns (the Show tips again button).
static func handle_setting_action(action_id: StringName, settings: GameSettings = null) -> bool:
	if action_id != SETTING_RESET_TIPS:
		return false
	var target: GameSettings = settings
	if target == null or not is_instance_valid(target):
		target = GameSettings.current
	if target == null or not is_instance_valid(target):
		return false
	target.reset_tips()
	return true


## One PREFS value from the context. A context that carries `prefs` is pure (no
## live GameSettings read); a context without it falls back to the live node so
## tree_for_mode() reflects get_value() when the sheet reopens.
static func _pref(context: Dictionary, key: StringName, fallback: Variant) -> Variant:
	var prefs: Variant = context.get("prefs")
	if prefs is Dictionary:
		return (prefs as Dictionary).get(key, fallback)
	var target := GameSettings.current
	if target != null and is_instance_valid(target):
		var stored: Variant = target.get_value(key)
		if stored != null:
			return stored
	return fallback


static func _option_index(options: Variant, value: Variant) -> int:
	if not (options is Array):
		return 0
	var list: Array = options as Array
	for index in list.size():
		if list[index] == value:
			return index
	return 0


static func _setting_card(
	id: StringName,
	title: String,
	description: String,
	control: String,
	current: Variant,
	options: Array = []
) -> Dictionary:
	var row: Dictionary = {
		"kind": &"card",
		"id": id,
		"title": title,
		"description": description,
		"control": control,
		"current": current,
	}
	if not options.is_empty():
		row["options"] = options
	return row


static func _camera_rows(context: Dictionary) -> Array:
	var pan_value: Variant = _pref(context, GameSettings.KEY_PAN_SPEED, GameSettings.DEFAULT_PAN_SPEED)
	var zoom_value: Variant = _pref(context, GameSettings.KEY_ZOOM_SPEED, GameSettings.DEFAULT_ZOOM_SPEED)
	return [
		_setting_card(
			&"camera_edge_pan",
			"Edge pan",
			"Pan when the mouse touches the screen edge",
			"check",
			bool(_pref(context, GameSettings.KEY_EDGE_PAN, GameSettings.DEFAULT_EDGE_PAN))
		),
		_setting_card(
			&"camera_pan_speed",
			"Pan speed",
			"How fast the camera pans across the district",
			"options",
			_option_index(GameSettings.CAMERA_SPEED_OPTIONS, pan_value),
			CAMERA_SPEED_LABELS.duplicate()
		),
		_setting_card(
			&"camera_zoom_speed",
			"Zoom speed",
			"How fast the mouse wheel zooms",
			"options",
			_option_index(GameSettings.CAMERA_SPEED_OPTIONS, zoom_value),
			CAMERA_SPEED_LABELS.duplicate()
		),
		_setting_card(
			&"camera_invert_orbit",
			"Invert orbit",
			"Reverse the mouse drag direction when orbiting",
			"check",
			bool(_pref(context, GameSettings.KEY_INVERT_ORBIT, GameSettings.DEFAULT_INVERT_ORBIT))
		),
		_setting_card(
			&"camera_zoom_pivot",
			"Zoom to pointer",
			"Else the screen centre",
			"check",
			BuilderPivotSettings.read(&"camera_zoom_pivot")
		),
		_setting_card(
			&"camera_orbit_pivot",
			"Orbit at pointer",
			"Else the screen centre",
			"check",
			BuilderPivotSettings.read(&"camera_orbit_pivot")
		),
	]


static func _accessibility_rows(context: Dictionary) -> Array:
	var palette_value: Variant = _pref(context, GameSettings.KEY_PALETTE, GameSettings.DEFAULT_PALETTE)
	return [
		_setting_card(
			&"access_palette",
			"Colour palette",
			"Colours that stay distinct for colour-blind players",
			"options",
			_option_index(GameSettings.PALETTE_OPTIONS, palette_value),
			PALETTE_LABELS.duplicate()
		),
		# One card for both tip actions: a second card ran off the row on a narrow screen.
		_setting_card(
			&"access_show_tips",
			"Show tips",
			"Show first-run tips on the map",
			"check",
			bool(_pref(context, GameSettings.KEY_SHOW_TIPS, GameSettings.DEFAULT_SHOW_TIPS))
		).merged({"actions": [{"id": SETTING_RESET_TIPS, "label": "Show tips again"}]}),
	]


static func _autosave_row(context: Dictionary) -> Dictionary:
	var minutes: Variant = _pref(context, GameSettings.KEY_AUTOSAVE_MINUTES, GameSettings.DEFAULT_AUTOSAVE_MINUTES)
	return _setting_card(
		&"game_autosave",
		"Autosave",
		"Save automatically while you work",
		"options",
		_option_index(GameSettings.AUTOSAVE_OPTIONS, minutes),
		AUTOSAVE_LABELS.duplicate()
	)


# --- controls page (UX2.2, F20) ---------------------------------------------

const CONTROL_GROUPS: Array[StringName] = [&"camera", &"modes", &"editing", &"planner", &"studio"]
## Three dense rows fit the catalog band; the column with a group caption has room
## for two (the caption takes the height of one row, as in the music columns).
const CONTROLS_PER_COLUMN := 3


## The full read-only key map from CONTROLS.md, grouped as Camera, Modes, Editing,
## Planner and Studio. Key text is read from InputMap wherever an action exists,
## so the page cannot drift from project.godot. F12 is listed in developer builds
## only. Each row is `{key, action}`.
static func controls_groups() -> Array:
	return [
		{"id": &"camera", "label": "Camera", "rows": _camera_key_rows()},
		{"id": &"modes", "label": "Modes", "rows": _mode_key_rows()},
		{"id": &"editing", "label": "Editing", "rows": _editing_key_rows()},
		{"id": &"planner", "label": "Planner", "rows": _planner_key_rows()},
		{"id": &"studio", "label": "Studio", "rows": _studio_key_rows()},
	]


static func _key_row(key: String, action: String) -> Dictionary:
	return {"key": key, "action": action}


static func _code_name(code: int) -> String:
	match code:
		KEY_COMMA:
			return ","
		KEY_PERIOD:
			return "."
		KEY_BRACKETLEFT:
			return "["
		KEY_BRACKETRIGHT:
			return "]"
		KEY_UP:
			return "Up"
		KEY_DOWN:
			return "Down"
		KEY_LEFT:
			return "Left"
		KEY_RIGHT:
			return "Right"
	var text := OS.get_keycode_string(code)
	return text if not text.is_empty() else "?"


static func _event_key_code(event: InputEventKey) -> int:
	return event.keycode if event.keycode != 0 else event.physical_keycode


static func _event_label(event: InputEvent) -> String:
	if event is InputEventKey:
		var key := event as InputEventKey
		var parts: Array[String] = []
		if key.ctrl_pressed:
			parts.append("Ctrl")
		if key.shift_pressed:
			parts.append("Shift")
		if key.alt_pressed:
			parts.append("Alt")
		parts.append(_code_name(_event_key_code(key)))
		return "+".join(parts)
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		match mouse.button_index:
			MOUSE_BUTTON_LEFT:
				return "Left mouse button"
			MOUSE_BUTTON_RIGHT:
				return "Right mouse button"
			MOUSE_BUTTON_MIDDLE:
				return "Middle mouse button"
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				return "Mouse wheel"
	return ""


## Every key text bound to an action in InputMap, in binding order.
static func input_action_names(action: StringName) -> Array[String]:
	var names: Array[String] = []
	if not InputMap.has_action(action):
		return names
	for event in InputMap.action_get_events(action):
		var text := _event_label(event)
		if not text.is_empty() and not names.has(text):
			names.append(text)
	return names


## "Ctrl+Z", or "Ctrl+Shift+Z or Ctrl+Y" for an action with two bindings.
static func input_action_label(action: StringName, fallback: String = "") -> String:
	var names := input_action_names(action)
	if names.is_empty():
		return fallback
	return " or ".join(names)


static func _is_arrow_name(name: String) -> bool:
	return name == "Up" or name == "Down" or name == "Left" or name == "Right"


static func _pan_label() -> String:
	var letters: Array[String] = []
	var extras: Array[String] = []
	for action in [&"camera_pan_forward", &"camera_pan_left", &"camera_pan_back", &"camera_pan_right"]:
		var names := input_action_names(StringName(str(action)))
		if names.is_empty():
			continue
		letters.append(names[0])
		for index in range(1, names.size()):
			extras.append(names[index])
	if letters.is_empty():
		return "W A S D"
	var text := " ".join(letters)
	if extras.is_empty():
		return text
	var all_arrows := true
	for extra in extras:
		if not _is_arrow_name(extra):
			all_arrows = false
	if all_arrows:
		return text + " or arrows"
	return text + " or " + " ".join(extras)


static func _mouse_drag_label(action: StringName, fallback: String) -> String:
	if not InputMap.has_action(action):
		return fallback
	for event in InputMap.action_get_events(action):
		if event is InputEventMouseButton:
			match (event as InputEventMouseButton).button_index:
				MOUSE_BUTTON_LEFT:
					return "Left mouse drag"
				MOUSE_BUTTON_RIGHT:
					return "Right mouse drag"
				MOUSE_BUTTON_MIDDLE:
					return "Middle mouse drag"
	return fallback


static func _zoom_label() -> String:
	for action in [&"camera_zoom_in", &"camera_zoom_out"]:
		var action_name := StringName(str(action))
		if not InputMap.has_action(action_name):
			continue
		for event in InputMap.action_get_events(action_name):
			if event is InputEventMouseButton:
				var button := (event as InputEventMouseButton).button_index
				if button == MOUSE_BUTTON_WHEEL_UP or button == MOUSE_BUTTON_WHEEL_DOWN:
					return "Mouse wheel"
	return "Mouse wheel"


## The district and the block builder share these (build mode, Wave 1), so each
## binding is listed once.
static func _camera_key_rows() -> Array:
	var yaw_left := input_action_label(&"camera_yaw_left", "Q")
	var yaw_right := input_action_label(&"camera_yaw_right", "E")
	return [
		_key_row(_pan_label(), "Pan"),
		_key_row("Screen edge", "Pan at the edge"),
		_key_row("%s / %s" % [yaw_left, yaw_right], "Turn 45° left / right"),
		_key_row(_mouse_drag_label(&"camera_orbit", "Middle mouse drag"), "Orbit"),
		_key_row("Left mouse drag", "Drag the map"),
		_key_row(_mouse_drag_label(&"camera_pan_drag", "Right mouse drag"), "Pan"),
		_key_row(_zoom_label(), "Zoom at the cursor"),
		_key_row(input_action_label(&"camera_frame", "F"), "Frame selection"),
		_key_row("Home", "Frame working area / building"),
	]


static func _mode_key_rows() -> Array:
	return [
		_key_row(input_action_label(&"mode_landscape", "1"), "Terrain"),
		_key_row(input_action_label(&"mode_build", "2"), "Build"),
		_key_row(input_action_label(&"mode_community", "3"), "Community"),
		_key_row(input_action_label(&"mode_settings", "4"), "Settings"),
		_key_row(input_action_label(&"mode_cycle", "Tab"), "Cycle modes"),
		_key_row(input_action_label(&"mode_build_last", "B"), "Open Build"),
		_key_row("P", "Planner / road profile"),
	]


static func _editing_key_rows() -> Array:
	var rows: Array = [
		_key_row("Left click", "Use tool"),
		_key_row("Right click", "Cancel stroke"),
		_key_row(input_action_label(&"ui_cancel", "Esc"), "Cancel / close"),
		_key_row(input_action_label(&"undo", "Ctrl+Z"), "Undo"),
		_key_row(input_action_label(&"redo", "Ctrl+Y"), "Redo"),
		_key_row(input_action_label(&"demolish", "Delete"), "Demolish"),
		_key_row(input_action_label(&"grid_snap_toggle", "G"), "Grid snap"),
		_key_row(input_action_label(&"rotate_45", "R"), "Rotate +45°"),
		_key_row(
			"%s / %s" % [input_action_label(&"rotate_neg_15", ","), input_action_label(&"rotate_pos_15", ".")],
			"Rotate −15° / +15°"
		),
		_key_row(input_action_label(&"pause", "Space"), "Pause or resume"),
	]
	if OS.is_debug_build():
		rows.append(_key_row(input_action_label(&"screenshot", "F12"), "Save screenshot"))
	return rows


static func _planner_key_rows() -> Array:
	return [
		_key_row("Left click", "Place / select"),
		_key_row("Left drag on a handle", "Move handle"),
		_key_row("Left drag on ground", "Draw street"),
		_key_row("Double-click", "Close outline"),
		_key_row("Backspace", "Remove last point"),
		_key_row(input_action_label(&"demolish", "Delete"), "Delete item"),
		_key_row("Shift", "Suspend snapping"),
		_key_row("Ctrl", "Constrain 0° / 45° / 90°"),
		_key_row("[ / ]", "Lot brush narrower / wider"),
		_key_row(input_action_label(&"undo", "Ctrl+Z"), "Undo"),
		_key_row(input_action_label(&"redo", "Ctrl+Y"), "Redo"),
		_key_row("Enter", "Go to Review / commit"),
		_key_row(input_action_label(&"ui_cancel", "Esc"), "Cancel gesture, leave step"),
		_key_row("Right click", "Cancel gesture / item menu"),
	]


static func _studio_key_rows() -> Array:
	return [
		_key_row("Left mouse drag", "Draw block or run"),
		_key_row("Drag edge or corner", "Resize block"),
		_key_row("Drag inside a block", "Move block"),
		_key_row("Drag a run's end", "Move run / reshape"),
		_key_row("Run drawing", "Snaps to 45°"),
		_key_row(_mouse_drag_label(&"camera_orbit", "Middle mouse drag"), "Orbit"),
		_key_row(_mouse_drag_label(&"camera_pan_drag", "Right mouse drag"), "Pan"),
		_key_row(_zoom_label(), "Zoom"),
		_key_row(input_action_label(&"camera_frame", "F"), "Frame building"),
		_key_row("T", "Top view"),
		_key_row("O", "3/4 view"),
		_key_row("Shift + click", "Paint wall faces"),
		_key_row("%s / Backspace" % input_action_label(&"demolish", "Delete"), "Delete selection"),
		_key_row(input_action_label(&"undo", "Ctrl+Z"), "Undo slider step"),
		_key_row(input_action_label(&"redo", "Ctrl+Y"), "Redo"),
		_key_row(input_action_label(&"ui_cancel", "Esc"), "Cancel drag / close"),
	]


## The Controls page as dense list columns, one group caption per group. Read-only.
static func controls_rows() -> Array:
	var rows: Array = []
	for raw_group in controls_groups():
		if not (raw_group is Dictionary):
			continue
		var group: Dictionary = raw_group
		var entries: Array = group.get("rows", [])
		var group_id := String(group.get("id", ""))
		var index := 0
		var first_column := true
		while index < entries.size():
			var capacity := CONTROLS_PER_COLUMN - (1 if first_column else 0)
			var column: Array = []
			for _slot in mini(capacity, entries.size() - index):
				var entry: Dictionary = entries[index]
				column.append({
					"id": StringName("key:%s:%d" % [group_id, index]),
					"label": str(entry.get("action", "")),
					"detail": str(entry.get("key", "")),
					"read_only": true,
				})
				index += 1
			var list_row: Dictionary = {"kind": &"list", "items": column}
			if first_column:
				list_row["title"] = str(group.get("label", ""))
				first_column = false
			rows.append(list_row)
	return rows
