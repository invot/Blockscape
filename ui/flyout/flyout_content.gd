class_name FlyoutContent
extends RefCounted
## The flyout as data (P1.5 item 1, skill 07 §6). The drawer renders rows; this file
## decides which rows exist for each mode. Nothing here touches a widget, and the
## only system contact is through WorldRead (services/facades, never imports).
##
## Wave 0.1 content:
##   Build      Buildings, Studio, Bulldoze, Lot rules (Studio launches the builder)
##   Community  parcel-derived zone groupings, Terraform, Finances/Local laws/HOA;
##              Communities carries the planner and the Lots tile (HV0.1)
##              (ADR-018: no subdivision/shopping-centre/amenity entity layer)
##   Data       overlay toggles from OverlayCatalog, disabled until a provider registers;
##              a Budget tab that opens the monthly report (CR-042)
##   Settings   Game tab (display, master/music/SFX volume, difficulty, save/load/quit)
##              plus Calm/Steady/Upbeat music tabs: play a whole set or any single track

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
		"free_build": GridManager.lot_size != Vector2.ZERO,
		"community_overviews": CommunityOverview.rows(),
		"road_segment_count": WorldRead.road_segments().size(),
		"building_count": WorldRead.building_count(),
		"building_types": WorldRead.building_types(),
		"parcel_count": parcel_list.size(),
		"zones": WorldRead.zone_groupings(parcel_list),
		"overlays": overlay_states(),
		"population": GameState.population,
		"music": music_state(),
		"display": GameSettings.state(),
		"planner_presets": planner_presets() if mode == &"community" else [],
	}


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
		_tile(&"studio", "Studio", &"ti-building-cottage", {}, "Open the building studio", launch_action_id(&"edit_shell")),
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
		_tool_tile(&"terrain_tool", "Terraform", &"ti-mountain", &"terrain_brush", "Raise, lower, smooth and flatten the ground"),
		_tool_tile(&"landscape_bulldoze", "Bulldoze", &"ti-bulldozer", &"demolish", "Remove roads and props; drag to clear a row"),
		_stat("Street network", "%d %s" % [segment_count, _plural(segment_count, "segment")]),
	]
	return [
		{"id": &"roads", "label": "Roads", "rows": road_picker_rows(context)},
		{"id": &"terrain", "label": "Terrain", "rows": terrain_rows},
		{"id": &"props", "label": "Props", "rows": prop_rows()},
	]


## One thumbnail per road type and width. Picking one arms the road tool with that
## cross-section; the player then drags the segment on the map.
static func road_picker_rows(context: Dictionary) -> Array:
	var rows: Array = []
	var variants: Array = context.get("road_picker", []) as Array
	var picked := StringName(str(context.get("road_picked", "")))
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
	var any_available := false
	for overlay in context.get("overlays", []):
		if not (overlay is Dictionary):
			continue
		var id := StringName(str(overlay.get("id", "")))
		var available := bool(overlay.get("available", false))
		any_available = any_available or available
		var row := _tile(
			id,
			String(overlay.get("label", "")),
			StringName(str(overlay.get("icon", "ti-square"))),
			{},
			"" if available else OverlayCatalog.NO_DATA,
			overlay_action_id(id)
		)
		row["enabled"] = available
		row["active"] = bool(overlay.get("active", false))
		rows.append(row)
	if not any_available:
		rows.append(_note(
			"Overlay toggles light up here as soon as their provider registers. "
			+ "Heatmaps arrive with the 0.2 metric fields."
		))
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
			return "Terraform"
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
static func build_tree(context: Dictionary) -> Array:
	var types: Array = context.get("building_types", []) as Array
	var buildings_subs: Array = []
	for group in [["residential", "Residential"], ["commercial", "Commercial"], ["civic", "Civic"]]:
		buildings_subs.append({
			"id": StringName(group[0]), "label": group[1],
			"items": _building_items(types, StringName(group[0])),
		})
	buildings_subs.append({
		"id": &"my_designs", "label": "My designs",
		"items": [_tile(&"studio", "New design", &"ti-building-cottage", {}, "Open the building studio", launch_action_id(&"edit_shell"))],
	})
	var props_items := prop_rows().filter(func(row: Dictionary) -> bool: return not bool(row.get("plant", false)))
	var tree: Array = [
		{"id": &"buildings", "label": "Buildings", "icon": &"ti-building-community", "subs": buildings_subs},
		{"id": &"props", "label": "Props", "icon": &"ti-armchair", "items": props_items},
	]
	if context.get("free_build", false):
		tree.insert(1, _lot_category(true))
		return tree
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
	for word in COMMERCIAL_WORDS:
		if text.contains(word):
			return &"commercial"
	for word in CIVIC_WORDS:
		if text.contains(word):
			return &"civic"
	return &"residential"


static func _building_items(types: Array, group: StringName) -> Array:
	var source: Array = types if not types.is_empty() else DEFAULT_BUILDING_TYPES
	var items: Array = []
	for raw in source:
		var type_id := StringName(str(raw))
		if type_id == &"" or building_group(type_id) != group:
			continue
		var name := _title_case(type_id).trim_prefix("Stock ")
		items.append(_tile(
			StringName("building:" + String(type_id)),
			name,
			&"ti-building",
			{},
			"Place %s" % name,
			place_building_action_id(type_id)
		))
	return items


# Sandbox places a link to the same tools in Build. Each action uses the
# published parcel mode label, so changes in enum order do not affect the HUD.
static func _lot_category(free_build: bool) -> Dictionary:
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
		{"id": &"services", "label": "Services", "icon": &"ti-bulb", "items": [
			_tool_tile(&"utility_tool", "Water and power", &"ti-bulb", &"utility", "Run water and power lines"),
		]},
		{"id": &"rules", "label": "Rules", "icon": &"ti-gavel", "items": [
			_config(&"local_laws", "Local laws", "Noise, setbacks and permits", &"ti-gavel", ConfigSchemas.local_laws()),
			_config(&"hoa_rules", "HOA rules", "Shared standards for the block", &"ti-home", ConfigSchemas.hoa_rules()),
			_tile(&"building_pool", "Allowed pool", &"ti-grid-dots", {}, "Designs automatic growth may build", launch_action_id(&"building_pool")),
		]},
	]
	if int(context.get("community_count", 0)) <= 0:
		for category in tree:
			if context.get("free_build", false) and category["id"] in [&"lots", &"streets", &"zones"]:
				continue
			if StringName(category["id"]) != &"plan":
				_gate(category, NEED_COMMUNITY, "Plan a community", GOTO_PLAN)
	return tree


static func _street_subs(context: Dictionary) -> Array:
	var groups := {&"streets": [], &"alleys": [], &"paths": []}
	for row in road_picker_rows(context):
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


# Terrain (map scale): never gated. Fences wait for their system (§2).
const BRUSH_PREFIX := "brush:"
static func terrain_tree(context: Dictionary) -> Array:
	var roads: Array = [
		_tile(&"move_end", "Move end", &"ti-arrows-horizontal", {}, "Drag the end of a road to reposition it", &"launch:road_move"),
		_tile(&"replace", "Replace", &"ti-rotate", {}, "Choose a street type, then replace an existing segment", &"launch:road_replace"),
	]
	roads.append_array(road_picker_rows(context))
	var tree_tile: Array = prop_rows().filter(func(row: Dictionary) -> bool: return bool(row.get("plant", false)))
	return [
		{"id": &"shape", "label": "Shape", "icon": &"ti-mountain", "items": [
			_tile(&"terrain_raise", "Raise", &"ti-plus", {}, "Drag to raise terrain", &"brush:Raise"),
			_tile(&"terrain_lower", "Lower", &"ti-minus", {}, "Drag to lower terrain", &"brush:Lower"),
			_tile(&"terrain_flatten", "Flatten", &"ti-layout-align-middle", {}, "Level terrain at the starting height", &"brush:Flatten"),
			_tile(&"terrain_smooth", "Smooth", &"ti-wave-sine", {}, "Soften sharp terrain changes", &"brush:Smooth"),
		]},
		{"id": &"roads", "label": "Roads", "icon": &"ti-road", "items": roads},
		{"id": &"water", "label": "Water", "icon": &"ti-droplet", "items": [_tile(&"terrain_water", "Dig water", &"ti-droplet", {}, "Drag to carve a pond or channel", &"brush:Water")]},
		{"id": &"plants", "label": "Plants", "icon": &"ti-tree", "items": tree_tile},
	]


# Settings: six categories, each straight to its cards (no sub-category column).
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
	return [
		{"id": &"game", "label": "Game", "icon": &"ti-device-floppy", "items": [rows[4]]},
		{"id": &"graphics", "label": "Graphics", "icon": &"ti-device-desktop", "items": [rows[0]]},
		{"id": &"sound", "label": "Sound", "icon": &"ti-volume", "items": [rows[1]]},
		{"id": &"music", "label": "Music", "icon": &"ti-wave-sine", "items": music_items},
		{"id": &"difficulty", "label": "Difficulty", "icon": &"ti-target-arrow", "items": [rows[3]]},
		{"id": &"controls", "label": "Controls", "icon": &"ti-pointer", "items": controls_rows()},
	]


## The read-only key map (CONTROLS.md), as dense lists of three.
const KEY_MAP := [
	["1 · 2 · 3 · 4", "Terraform, Build, Community, Settings"],
	["Tab", "Cycle the modes"],
	["W A S D", "Pan"],
	["Q / E", "Turn 45°"],
	["Wheel", "Zoom"],
	["F", "Frame the selection"],
	["Esc", "Cancel, then put the tool away"],
	["Ctrl+Z", "Undo"],
	["Ctrl+Y", "Redo"],
	["Del", "Demolish the selection"],
	["G", "Grid snap"],
	["Space", "Pause or resume"],
]


static func controls_rows() -> Array:
	var rows: Array = []
	var column: Array = []
	for pair in KEY_MAP:
		column.append({"id": StringName("key:" + String(pair[0])), "label": pair[1], "detail": pair[0], "read_only": true})
		if column.size() == MUSIC_ROWS_PER_COLUMN:
			rows.append({"kind": &"list", "items": column})
			column = []
	if not column.is_empty():
		rows.append({"kind": &"list", "items": column})
	return rows
