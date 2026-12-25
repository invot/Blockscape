extends Node
## Save/load facade for the whole district. Player saves are `.res` Resources
## (ADR-009); this file never writes JSON and never names a system's fields.
## Contract: skills/01-architecture-contracts.md §5b.
##
## Every stateful system registers a provider under a stable StringName and answers
## get_save_version() / save_state() / load_state(). This facade only moves the
## dictionaries around; the section list and its two rules live in SaveSchema, and
## each provider owns its own fields.
##
##   save_to()    gathers every provider, writes `user://saves/<slot>.res`, and
##                records the sections that had no provider in SaveGame.absent —
##                "no data" and "existed but empty" must stay distinguishable.
##   load_from()  refuses a newer file, upgrades an older one step by step, and
##                replaces the district: a section the file lacks is cleared with {}
##                (contract §5b requires load_state() to tolerate that), so a smaller
##                save never merges into the live city. The undo history is cleared.
##   after load   Ids.observe() runs for every restored entity id, so the next new
##                parcel cannot be handed an id that is already on the map.
##
## Undo history is deliberately not saved. EditorCommand holds live references (a
## parcel, a segment, a heightmap snapshot), and replaying one after a scene reload
## is undefined; a loaded city starts with an empty CommandStack.
##
## The session is dirty from the first committed command until the next successful
## save or load (EventBus.command_committed, contract §3).

## File-format version this build writes. Owned by SaveGame and read here (CR-005),
## so the writer and the migration chain cannot disagree.
const SAVE_VERSION := SaveGame.CURRENT_SAVE_VERSION
## The frozen default argument in save_to()/load_from(); the slot form of the same
## path is SaveSlots.path_for(SaveSlots.DEFAULT_SLOT).
const DEFAULT_PATH := "user://saves/autosave.res"
## The autosave slot id (PLAN §3.2); the same id as SaveSlots.DEFAULT_SLOT.
const AUTOSAVE_SLOT := &"autosave"
## Action id from the HUD game menu (PLAN §3.4): Save as new.
const ACTION_SAVE_AS := &"save_as"

## Minutes between autosaves while the district is playing with unsaved work.
## 0 = off; set from the game/autosave_minutes setting (PLAN §3.2).
var autosave_minutes: int = 5
## Slot last saved to or loaded from; &"" before the first save or load.
var _current_slot: StringName = &""
## Real seconds counted toward the next autosave.
var _autosave_elapsed: float = 0.0
var _providers: Dictionary = {} ## StringName -> Node
var _dirty: bool = false

## Core spine providers. These are autoloads that cannot call register_provider()
## without editing another file, so the core facade registers them once, here, under
## the section ids the save format uses. Every other lane self-registers.
const CORE_PROVIDER_PATHS := {
	&"state": "/root/GameState",
	&"economy": "/root/EconomyManager",
	&"clock": "/root/GameClock",
}

## Settings > Game card ids (ui/flyout/flyout_content.gd). Handling them here means a
## widget only forwards an id; it never needs to know what saving does.
const GAME_ACTION_SAVE := &"save"
const GAME_ACTION_LOAD := &"load"
const GAME_ACTION_QUIT_MENU := &"quit_menu"
const GAME_ACTION_QUIT_DESKTOP := &"quit_desktop"

## The per-provider upgrades the last apply_save() ran: [{"id", "from", "to"}].
## Never saved; it exists so a test (and a future migration report) can tell a
## section that was migrated from one that already matched.
var _provider_migrations: Array[Dictionary] = []
## Unfinished Build work, kept beside the saves and never inside one (CR-091).
var _build_drafts := BuildDraftStore.new()
## Files this session wrote or opened, so they are known to be readable: path -> true.
var _readable_paths: Dictionary = {}
## True while the sections of a save are handed to their providers.
var _restoring := false


func _ready() -> void:
	_register_core_providers()
	ServiceLocator.register(BuildDraftStore.SERVICE_KEY, _build_drafts)
	if not EventBus.command_committed.is_connected(_on_command_committed):
		EventBus.command_committed.connect(_on_command_committed)
	if not EventBus.action_requested.is_connected(_on_action_requested):
		EventBus.action_requested.connect(_on_action_requested)


# --- provider registry ------------------------------------------------------


func register_provider(id: StringName, node: Node) -> void:
	if id == &"":
		push_error("SaveService.register_provider(): empty id.")
		return
	if node == null or not is_instance_valid(node):
		push_error("SaveService.register_provider('%s'): null or freed node." % id)
		return
	if not node.has_method("get_save_version") or not node.has_method("save_state") or not node.has_method("load_state"):
		push_error("SaveService.register_provider('%s'): missing get_save_version()/save_state()/load_state()." % id)
		return
	_providers[id] = node


## Pass the provider to guard against a stale _exit_tree() erasing a newer provider
## registered under the same id (CR-030). The one-argument form stays valid and
## removes whatever is registered, so existing callers keep their behaviour.
func unregister_provider(id: StringName, owner: Node = null) -> void:
	if owner != null and _providers.get(id) != owner:
		return
	_providers.erase(id)


func has_provider(id: StringName) -> bool:
	return get_provider(id) != null


func get_provider(id: StringName) -> Node:
	var node: Variant = _providers.get(id)
	if node == null or not is_instance_valid(node):
		return null
	return node as Node


func get_provider_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for key in _providers.keys():
		out.append(key)
	return out


# --- save -------------------------------------------------------------------


## Gather every provider into a SaveGame without touching the disk. Public so a
## test, a future save-list thumbnail, or a dry run can inspect a save first.
func collect_save() -> SaveGame:
	var game := SaveGame.new()
	game.save_version = SAVE_VERSION
	game.created_at = int(Time.get_unix_time_from_system())
	game.build_label = str(Engine.get_version_info().get("string", ""))
	_fill_district_header(game)

	for id in _load_order({}, _providers):
		var provider := get_provider(id)
		if provider == null:
			if _section_service_exists(id):
				# The feature is in the tree but its owner does not implement §5b.
				# Record the gap instead of writing a fake empty section.
				push_warning("SaveService: service '%s' has no save hooks; recorded absent." % id)
			game.absent.append(id)
			continue
		if SaveSchema.is_facade(id) and provider.has_method("is_ready") and not bool(provider.is_ready()):
			# A facade that is in the tree but has no world behind it (RoadService with
			# no RoadRoot) is the same fact as "the feature is not here yet": recording
			# its {} as a real empty section would lose that distinction. Only the two
			# facade sections are judged this way (SaveSchema.FACADE_SECTIONS).
			game.absent.append(id)
			continue
		var state: Variant = provider.save_state()
		if not (state is Dictionary):
			push_warning("SaveService: provider '%s' returned a non-dictionary; recorded absent." % id)
			game.absent.append(id)
			continue
		game.sections[id] = state
		game.provider_versions[id] = int(provider.get_save_version())
	return game


## Write the whole district to `path`.
##
## ResourceSaver truncates the target before it writes, so a crash or a full disk
## mid-save would destroy the previous file. The save goes to `<slot>.tmp.res` first
## and is renamed over the target only when complete; a failed save leaves the old
## file. A slot name cannot contain a dot, so a .tmp.res file is never a slot itself.
func save_to(path: String = DEFAULT_PATH) -> Error:
	var error := _write_save(path, true)
	if error == OK and path == DEFAULT_PATH:
		_current_slot = AUTOSAVE_SLOT
	return error


func save_slot(slot: StringName) -> Error:
	if not SaveSlots.is_valid_slot(slot):
		push_error("SaveService.save_slot('%s'): invalid slot name." % slot)
		return ERR_INVALID_PARAMETER
	var error := _write_save(SaveSlots.path_for(slot), true)
	if error == OK:
		_current_slot = slot
	return error


## Write the AUTOSAVE_SLOT file without clearing the dirty flag (PLAN §3.2).
## Never changes the current slot: the next player Save still updates the slot
## the player last saved to or loaded from.
## A successful autosave posts one info notice; a failed one posts an error notice.
func autosave() -> Error:
	var error := _write_save(SaveSlots.path_for(AUTOSAVE_SLOT), false)
	if error == OK:
		EventBus.notice_posted.emit({"text": "Autosaved", "severity": 0})
	else:
		EventBus.notice_posted.emit({
			"text": "Autosave failed. Your last save is unchanged.",
			"severity": 2,
		})
	return error


## Shared writer. `clear_dirty` is false for autosave: a background save must not
## make the session look clean (PLAN §3.2).
func _write_save(path: String, clear_dirty: bool) -> Error:
	var game := collect_save()
	var directory_error := SaveSlots.ensure_parent(path)
	if directory_error != OK:
		push_error("SaveService.save_to('%s'): cannot create the save directory (%d)." % [path, directory_error])
		EventBus.save_completed.emit(false)
		return directory_error

	# Keep the .res extension: ResourceSaver picks its writer from the extension.
	var temporary := path.get_basename() + ".tmp.res"
	var error := ResourceSaver.save(game, temporary)
	if error != OK:
		push_error("SaveService.save_to('%s'): ResourceSaver failed (%d)." % [path, error])
		DirAccess.remove_absolute(temporary)
		EventBus.save_completed.emit(false)
		return error

	var kept_error := _keep_refused_save(path)
	if kept_error != OK:
		push_error("SaveService.save_to('%s'): cannot set the unreadable save aside (%d)." % [path, kept_error])
		DirAccess.remove_absolute(temporary)
		EventBus.save_completed.emit(false)
		return kept_error

	var rename_error := DirAccess.rename_absolute(temporary, path)
	if rename_error != OK:
		push_error("SaveService.save_to('%s'): cannot replace the save (%d)." % [path, rename_error])
		DirAccess.remove_absolute(temporary)
		EventBus.save_completed.emit(false)
		return rename_error

	if clear_dirty:
		_dirty = false
	_readable_paths[path] = true
	_build_drafts.note_saved(path, GameState.district_uid)
	EventBus.save_completed.emit(true)
	return OK


## A save this build refuses to open may still be a district the player cares about.
## When a refused load falls back to a new district, the next autosave would replace
## it, so the file moves to a free slot first. It keeps its date and its content.
func _keep_refused_save(path: String) -> Error:
	if _readable_paths.has(path) or path.get_base_dir() != SaveSlots.SAVE_DIR.trim_suffix("/") \
			or not FileAccess.file_exists(path):
		return OK
	var game := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as SaveGame
	if game == null or not _is_refused(game):
		return OK
	var kept := SaveSlots.path_for(next_free_slot())
	var error := DirAccess.rename_absolute(path, kept)
	if error != OK:
		return error
	_build_drafts.note_saved(kept, _district_uid_in(game))
	EventBus.notice_posted.emit({
		"text": "An earlier save here can't be opened by this version. It is kept as a separate save.",
		"severity": 1,
	})
	return OK


## Whether load_from() would turn this file away before touching the district.
func _is_refused(game: SaveGame) -> bool:
	if game.save_version > SAVE_VERSION or SaveMigration.upgrade(game, SAVE_VERSION) != OK:
		return true
	return not _newer_sections(game).is_empty() or not _district_problem(game).is_empty()


# --- load -------------------------------------------------------------------


## Restore the district from `path`. A newer file is refused and an older one is
## migrated in memory. The load replaces the district: a section the file lacks is
## cleared with {} when its provider exists here, and a section with data but no
## provider fails the load instead of being dropped silently.
func load_from(path: String = DEFAULT_PATH) -> Error:
	if not FileAccess.file_exists(path):
		EventBus.save_completed.emit(false)
		return ERR_FILE_NOT_FOUND

	var resource: Resource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	var game := resource as SaveGame
	if game == null:
		push_error("SaveService.load_from('%s'): the file is not a SaveGame." % path)
		EventBus.save_completed.emit(false)
		return ERR_INVALID_DATA

	if game.save_version > SAVE_VERSION:
		push_warning(
			"SaveService.load_from('%s'): save version %d is newer than this build's %d; refused."
			% [path, game.save_version, SAVE_VERSION]
		)
		EventBus.save_completed.emit(false)
		return ERR_FILE_UNRECOGNIZED

	var upgrade := SaveMigration.upgrade(game, SAVE_VERSION)
	if upgrade != OK:
		push_error("SaveService.load_from('%s'): migration failed (%d)." % [path, upgrade])
		EventBus.save_completed.emit(false)
		return upgrade

	var error := apply_save(game)
	if error == OK:
		_readable_paths[path] = true
		_build_drafts.note_saved(path, GameState.district_uid)
	if error == OK and path == DEFAULT_PATH:
		_current_slot = AUTOSAVE_SLOT
	EventBus.save_completed.emit(error == OK)
	return error


## Apply an already-loaded (and upgraded) save. Public for tests and for a future
## "load from a snapshot" path; load_from() is the normal entry point.
func apply_save(game: SaveGame) -> Error:
	if game == null:
		return ERR_INVALID_PARAMETER
	_provider_migrations.clear()
	# Refuse a file a newer provider wrote before touching a single provider. A
	# half-restored district is worse than an untouched one, so the check covers
	# every section up front, not lazily as the loop reaches it.
	var version_error := _check_provider_versions(game)
	if version_error != OK:
		return version_error
	var problem := _district_problem(game)
	if not problem.is_empty():
		EventBus.notice_posted.emit({"text": "Save kept unchanged. " + problem, "severity": 2})
		return ERR_INVALID_DATA
	if ToolService.road_plan_active():
		ToolService.deactivate()
		if ToolService.road_plan_active():
			return ERR_BUSY
	var failures := 0
	_restoring = true

	# Geometry first: parcels and buildings read the terrain height when they restore
	# their meshes, and EXPECTED_SECTIONS puts terrain and roads ahead of them.
	for id in _load_order(game.sections, _providers):
		var provider := get_provider(id)
		if provider == null:
			if game.sections.has(id):
				push_warning("SaveService: section '%s' has data but no provider; skipped." % id)
				failures += 1
			continue
		# A load replaces the district. A section this build owns but the file lacks
		# means "the feature was empty when the player saved", so it is cleared with {}.
		# Contract §5b makes that safe: load_state() tolerates missing keys. Only a
		# missing provider is skipped, because there is nothing here to clear.
		var section: Variant = game.sections.get(id, {})
		if not game.sections.has(id):
			# The file has no state for this feature. Clear it so a smaller save
			# cannot merge into the live district. A provider that cannot accept {}
			# (TerrainCanvas rejects an empty heightmap) is not a load failure: the
			# file carried nothing to restore.
			push_warning("SaveService: section '%s' is absent from this save; clearing." % id)
			var cleared := int(provider.load_state({}))
			if cleared != OK:
				push_warning("SaveService: provider '%s' did not clear (%d)." % [id, cleared])
			continue
		if not (section is Dictionary):
			push_warning("SaveService: section '%s' is not a dictionary; skipped." % id)
			failures += 1
			continue
		# A section older than its live provider goes through the provider's
		# migration seam; newer was refused above, equal needs nothing.
		var section_dictionary := section as Dictionary
		var stored_version := game.get_provider_version(id)
		var live_version := int(provider.get_save_version())
		if stored_version < live_version:
			section_dictionary = _migrate_provider_section(provider, id, stored_version, live_version, section_dictionary)
		var result := int(provider.load_state(section_dictionary))
		if result == OK:
			continue
		if result == ERR_UNAVAILABLE and not _section_has_rows(section as Dictionary):
			# Nothing to restore and the provider cannot take an empty state.
			push_warning("SaveService: provider '%s' cannot load here; the section was empty." % id)
			continue
		push_error("SaveService: provider '%s' failed to load its section (%d)." % [id, result])
		failures += 1
	_restoring = false

	if not GameState.has_district_uid():
		# A save from before district ids: name it after its own content, so opening
		# the same file again finds the same drafts.
		GameState.district_uid = _content_uid(game)
	_observe_entity_ids(game.sections)
	CommandStack.clear()
	# A partial restore is not a clean session: the next save must not pretend the
	# sections that failed were ever written back.
	_dirty = failures > 0
	return OK if failures == 0 else ERR_INVALID_DATA


func load_slot(slot: StringName) -> Error:
	if not SaveSlots.is_valid_slot(slot):
		push_error("SaveService.load_slot('%s'): invalid slot name." % slot)
		return ERR_INVALID_PARAMETER
	var error := load_from(SaveSlots.path_for(slot))
	if error == OK:
		_current_slot = slot
	return error


# --- slots and autosave -----------------------------------------------------


## Every valid save slot in `user://saves`, newest first. Reads only the district
## header stored at the top of the file; no section is applied.
func list_slots() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var directory := DirAccess.open(SaveSlots.SAVE_DIR)
	if directory == null:
		return rows
	for file_name in directory.get_files():
		if not file_name.ends_with(SaveSlots.EXTENSION):
			continue
		var slot := StringName(file_name.get_basename())
		if not SaveSlots.is_valid_slot(slot):
			continue
		var path := SaveSlots.path_for(slot)
		var modified := int(FileAccess.get_modified_time(path))
		var district := ""
		var loaded: Resource = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		var game := loaded as SaveGame
		if game != null:
			district = game.district_name
			if modified <= 0:
				modified = int(game.created_at)
		if district.is_empty():
			district = String(slot)
		var is_autosave := slot == AUTOSAVE_SLOT
		var label := "Autosave"
		if not is_autosave:
			var time_text := _format_save_time(modified)
			label = district if time_text.is_empty() else "%s — %s" % [district, time_text]
		rows.append({
			"slot": slot,
			"label": label,
			"district": district,
			"modified_unix": modified,
			"autosave": is_autosave,
		})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_time := int(a.get("modified_unix", 0))
		var b_time := int(b.get("modified_unix", 0))
		if a_time != b_time:
			return a_time > b_time
		return String(a.get("slot", "")) < String(b.get("slot", ""))
	)
	# Two saves in one minute would read the same; the later ones are numbered.
	var seen := {}
	for index in range(rows.size() - 1, -1, -1):
		var label := str(rows[index]["label"])
		seen[label] = int(seen.get(label, 0)) + 1
		if int(seen[label]) > 1:
			rows[index]["label"] = "%s (%d)" % [label, int(seen[label])]
	return rows


func delete_slot(slot: StringName) -> Error:
	if not SaveSlots.is_valid_slot(slot):
		return ERR_INVALID_PARAMETER
	var error := SaveSlots.delete_slot(slot)
	if error == OK and _current_slot == slot:
		_current_slot = &""
	return error


## The first `save-N` slot that has no file yet.
func next_free_slot() -> StringName:
	var index := 1
	while true:
		var candidate := StringName("save-%d" % index)
		if not FileAccess.file_exists(SaveSlots.path_for(candidate)):
			return candidate
		index += 1
	return &""


## True when at least one save slot exists.
func has_any_save() -> bool:
	return not list_slots().is_empty()


## The slot last saved to or loaded from; &"" for a new game.
func get_current_slot() -> StringName:
	return _current_slot


# --- autosave timer ---------------------------------------------------------


## Real-time timer: counts while PLAYING and dirty, pauses while an armed tool is
## live, and never runs headless (tests drive autosave_tick() instead).
func _process(delta: float) -> void:
	if DisplayServer.get_name() == "headless":
		return
	_advance_autosave(delta)


## Test hook: drive the autosave timer without waiting real minutes.
func autosave_tick(seconds: float) -> void:
	_advance_autosave(seconds)


func _advance_autosave(seconds: float) -> void:
	if seconds <= 0.0:
		return
	if autosave_minutes <= 0 or not _dirty or GameState.play_state != GameState.PlayState.PLAYING:
		_autosave_elapsed = 0.0
		return
	var tool: ToolBase = ToolService.get_active_tool()
	if tool != null and tool.is_armed():
		return
	_autosave_elapsed += seconds
	if _autosave_elapsed < float(autosave_minutes) * 60.0:
		return
	_autosave_elapsed = 0.0
	autosave()


# --- session state ----------------------------------------------------------

## True while a load is under way: the sections come one after another, so a provider that
## misses something of another one waits for the end before it calls it gone (CR-103).
func is_restoring() -> bool:
	return _restoring


## True when a command has been committed since the last save or load.
func is_dirty() -> bool:
	return _dirty


## The per-provider upgrades the last apply_save() ran, in load order:
## [{"id": StringName, "from": int, "to": int}]. Empty when every section matched
## its provider's version, and when the load was refused before it began.
func get_last_migrations() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in _provider_migrations:
		out.append((entry as Dictionary).duplicate(true))
	return out


func mark_clean() -> void:
	_dirty = false


## Settings > Game cards, handled by id so a widget never imports this service.
## Returns false for an action this build cannot perform (quit needs the P5.x menu
## scene), so a caller can toast honestly. Quit never terminates the process from a
## signal: a stray action id must not end a test run or an editor session.
func request_game_action(action_id: StringName, path: String = DEFAULT_PATH) -> bool:
	match action_id:
		GAME_ACTION_SAVE:
			return save_to(path) == OK
		GAME_ACTION_LOAD:
			return load_from(path) == OK
		GAME_ACTION_QUIT_MENU, GAME_ACTION_QUIT_DESKTOP:
			push_warning(
				"SaveService.request_game_action('%s'): the menu scene is P5.x; ignored."
				% action_id
			)
			return false
	return false


# --- internals --------------------------------------------------------------


func _register_core_providers() -> void:
	for raw_id in CORE_PROVIDER_PATHS.keys():
		var id := StringName(str(raw_id))
		if get_provider(id) != null:
			continue
		var node := get_node_or_null(String(CORE_PROVIDER_PATHS[raw_id]))
		if node == null:
			continue
		if not node.has_method("get_save_version") or not node.has_method("save_state") or not node.has_method("load_state"):
			continue
		register_provider(id, node)


## Expected sections first, then every id the file or the live registry adds, in
## sorted order. A load passes both, so a provider registered after the save was
## written is cleared too — the load scope must not be narrower than the save scope.
func _load_order(file_sections: Dictionary, live_providers: Dictionary = {}) -> Array[StringName]:
	var out: Array[StringName] = []
	for raw_id in SaveSchema.SECTIONS:
		var id := StringName(str(raw_id))
		if not out.has(id):
			out.append(id)
	var extras: Array[StringName] = []
	for source in [file_sections, live_providers]:
		for raw_id in (source as Dictionary).keys():
			var id := StringName(str(raw_id))
			if not out.has(id) and not extras.has(id):
				extras.append(id)
	extras.sort()
	out.append_array(extras)
	return out


## Compares every section the file carries with the live provider's
## get_save_version(). Newer than this build -> ERR_FILE_UNRECOGNIZED and no
## section is applied; older is fine and is migrated in apply_save(). A section
## with no version entry (0) counts as older: the identity hook runs and logs it.
func _check_provider_versions(game: SaveGame) -> Error:
	var newer := _newer_sections(game)
	for id in newer:
		push_error(
			"SaveService: section '%s' was written by provider version %d, but this build's provider is version %d; the save is refused."
			% [id, game.get_provider_version(id), int(get_provider(id).get_save_version())]
		)
	return OK if newer.is_empty() else ERR_FILE_UNRECOGNIZED


func _newer_sections(game: SaveGame) -> Array[StringName]:
	var out: Array[StringName] = []
	for id in _load_order(game.sections, _providers):
		var provider := get_provider(id)
		if provider != null and game.sections.has(id) \
				and game.get_provider_version(id) > int(provider.get_save_version()):
			out.append(id)
	return out


## Why the district rules refuse this file, or an empty text.
func _district_problem(game: SaveGame) -> String:
	var district := get_provider(&"buildings")
	if district == null or not district.has_method("district_load_problem"):
		return ""
	return str(district.call("district_load_problem", game.sections))


## The district a file belongs to, read without opening it.
func _district_uid_in(game: SaveGame) -> String:
	var state: Variant = game.sections.get(&"state", {})
	var stored := str((state as Dictionary).get("district_uid", "")) if state is Dictionary else ""
	return stored if stored.length() == 32 and stored.is_valid_hex_number() else _content_uid(game)


## A save from before district ids is named after its own content.
func _content_uid(game: SaveGame) -> String:
	return BuildDraftStore.digest([game.created_at, game.sections]).left(32)


## The per-provider upgrade seam (contract §5b: the provider owns its fields, so
## it owns the step). A provider that bumps get_save_version() answers
## `migrate_state(from_version: int, section: Dictionary) -> Dictionary`; this
## facade never reads a section's keys. Without that method the section passes
## through unchanged — logged and recorded, because applying an old section as if
## it matched is exactly the failure this seam exists to catch.
func _migrate_provider_section(
	provider: Node, id: StringName, from_version: int, to_version: int, section: Dictionary
) -> Dictionary:
	var migrated: Variant = section
	if provider.has_method("migrate_state"):
		migrated = provider.call("migrate_state", from_version, section)
		if migrated is Dictionary:
			push_warning(
				"SaveService: section '%s' migrated from provider version %d to %d by its provider."
				% [id, from_version, to_version]
			)
		else:
			push_error(
				"SaveService: provider '%s' migrate_state(%d) did not return a dictionary; using the section unchanged."
				% [id, from_version]
			)
			migrated = section
	else:
		push_warning(
			"SaveService: section '%s' is provider version %d, this build's provider is %d; no migrate_state() is registered, passing it through unchanged."
			% [id, from_version, to_version]
		)
	_provider_migrations.append({"id": id, "from": from_version, "to": to_version})
	return migrated as Dictionary


func _section_service_exists(id: StringName) -> bool:
	var key := SaveSchema.service_key(id)
	if key == &"":
		return false
	return ServiceLocator.has_service(key)


## Does the section hold any entity row? Distinguishes an empty road graph ({} or
## {"nodes": [], "segments": []}) from one with content the provider cannot take.
func _section_has_rows(section: Dictionary) -> bool:
	for key in SaveSchema.ENTITY_ROW_KEYS:
		var rows: Variant = section.get(key)
		if rows is Array and not (rows as Array).is_empty():
			return true
	return false


## Belt and braces after a load: a provider is supposed to call Ids.observe() for
## every id it restores, but one that forgets would let Ids.next() hand out a loaded
## id again and silently overwrite an entity. The sweep costs one pass per section.
func _observe_entity_ids(sections: Dictionary) -> void:
	for raw_id in sections.keys():
		var section: Variant = sections[raw_id]
		if not (section is Dictionary):
			continue
		for key in SaveSchema.ENTITY_ROW_KEYS:
			var rows: Variant = (section as Dictionary).get(key)
			if not (rows is Array):
				continue
			for row in rows:
				if not (row is Dictionary):
					continue
				var raw := str((row as Dictionary).get("id", ""))
				if raw.is_empty():
					continue
				Ids.observe(StringName(raw))


func _fill_district_header(game: SaveGame) -> void:
	var state := get_node_or_null("/root/GameState")
	if state == null:
		return
	game.district_name = str(state.get("district_name"))
	game.scenario_id = StringName(str(state.get("scenario_id")))
	game.founded_year = int(state.get("founded_year"))


func _on_command_committed(_cmd: EditorCommand) -> void:
	_dirty = true


## CR-078: while the district HUD is live it owns the player save, load and quit ids
## on EventBus.action_requested. SaveService still answers them when no HUD is
## mounted (core-only runs), so no HUD needs to detach the bus listener.
var player_actions_owned_by_hud: bool = false


func _on_action_requested(action_id: StringName, _target: Object) -> void:
	if player_actions_owned_by_hud and action_id in [
		ACTION_SAVE_AS, GAME_ACTION_SAVE, GAME_ACTION_LOAD, GAME_ACTION_QUIT_MENU, GAME_ACTION_QUIT_DESKTOP
	]:
		return
	match action_id:
		ACTION_SAVE_AS:
			save_slot(next_free_slot())
		GAME_ACTION_SAVE, GAME_ACTION_LOAD, GAME_ACTION_QUIT_MENU, GAME_ACTION_QUIT_DESKTOP:
			request_game_action(action_id)


func _format_save_time(unix: int) -> String:
	if unix <= 0:
		return ""
	# get_datetime_string_from_unix_time() always formats UTC; shift by the
	# system time-zone bias (minutes) so the label shows the player's local time.
	var bias := int(Time.get_time_zone_from_system().get("bias", 0))
	var text := Time.get_datetime_string_from_unix_time(unix + bias * 60, true)
	return text.substr(0, 16) if text.length() >= 16 else text
