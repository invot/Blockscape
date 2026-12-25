class_name BuildingRoot
extends Node3D
## Lane B's optional root, installed by Main when the scene exists. It owns the
## registry (ServiceLocator &"buildings" + save provider), the display root, the
## builders' lazy handoff into PlaceBuildingTool, and the inspector's Relocate
## action, which re-arms that same tool for one move.
##
## `edit_shell` and BC6.1's `edit_live_lot` both open the Block Builder: on the named
## or selected building, for the selected vacant lot, or on the current free design.
## A lot or standing building is shown among its neighbours, and nothing is charged
## until Build here / Apply changes. open_live_lot() still opens the detailed Studio
## for callers that ask for it by name.
##
## Both are created on first open, so the default scene has no second Camera3D and
## no extra viewport until a player asks for a builder.

const BuildingLinkService := preload("res://systems/building_editor/build_mode/bm6_1_b/BuildingLinkService.gd")
const STUDIO_SCENE := "res://systems/building_editor/BuildingStudio.tscn"
const STUDIO_LAYER := 30
## The Build sheet's "Templates" tile: the block builder with its shelf open.
const BLOCK_TEMPLATES_ACTION := &"block_templates"
## CR-061: the two late-bound growth seams. ParcelRoot mounts its runner before
## this root exists, so the runner looks these up at cycle time; registration here
## is enough. The facade is this node, and every call resolves the live registry
## and parcel manager again instead of capturing them at startup.
const GROWTH_LIBRARY_KEY := &"building_library"
const GROWTH_PLACEMENT_KEY := &"building_placement"
## CR-076: a Build > Buildings catalog item names its design on the bus, so ui/ still
## imports no system; the item action is FlyoutContent.place_building_action_id().
const PLACE_BUILDING_ACTION_PREFIX := "tool:place_building:"
## A finished step reaches the disk within this many seconds.
const DRAFT_DELAY := 1.0

## The production `building_library` endpoint. It is a thin instance wrapper over
## the existing static template library, so growth reads the same saved and stock
## rows the Templates tab reads. It keeps no session or selection state.
class GrowthLibraryProvider extends RefCounted:
	func list_templates() -> Array[Dictionary]:
		return BlueprintLibrary.list_templates()

	func resolve_template(
		template_id: StringName,
		variant_id: StringName = &"",
		colorway_id: StringName = &""
	) -> Dictionary:
		if StockBlueprints.DESIGNS.has(template_id) and variant_id == &"" and colorway_id == &"":
			var stock := StockBlueprints.find(template_id)
			return {"ok": true, "template_id": template_id, "blueprint": stock, "shell_cents": stock.calculate_base_cost()}
		return BlueprintLibrary.resolve_template(template_id, variant_id, colorway_id)

var registry: BuildingRegistry = null
var place_tool: PlaceBuildingTool = null
## Doors that follow paths, for path edits and the inspector (BM6.1).
var _links: BuildingLinkService = null

var _display: Node3D = null
var _studio_layer: CanvasLayer = null
var _studio: Control = null
var _growth_library: Object = null
var _builder_layer: CanvasLayer = null
var _builder: BlockBuilder = null
var _standing: BlockBuilder.StandingGround = null
## The last new design, with its undo history. BlockDraftBook keeps it on disk too.
var _draft: BlockSession = null
var _drafts := BlockDraftBook.new()
var _draft_timer: Timer = null
## The free design "Build it" handed to the placement tool: {blueprint_id}.
var _placing: Dictionary = {}
## Advisory codes the player has been shown for the pending "Apply changes".
var _apply_warning_revision := -1
var _site_status_queued := false
var _answered_facts := 0 ## what the lot's last answer with a step was about


func _ready() -> void:
	_display = _resolve_display()
	registry = BuildingRegistry.new()
	registry.name = "BuildingRegistry"
	add_child(registry)
	registry.setup(_display)
	_drafts.registry = registry
	_links = BuildingLinkService.new(registry, func() -> BlockSession:
		return _builder.session if _builder != null and is_instance_valid(_builder) and _builder.is_open() else null)
	ServiceLocator.register(BuildingLinkService.KEY, _links)
	_standing = BlockBuilder.StandingGround.new()
	_standing.name = "StandingGround"
	_standing.registry = registry
	add_child(_standing)
	_draft_timer = Timer.new()
	_draft_timer.one_shot = true
	_draft_timer.wait_time = DRAFT_DELAY
	_draft_timer.timeout.connect(_keep_open_draft)
	add_child(_draft_timer)
	_register_growth_services()
	# The Build sheet's "New building" tile and the inspector's "Edit Shell in
	# Builder" action share edit_shell; a null target opens a free design.
	EventBus.action_requested.connect(_on_action_requested)
	EventBus.building_placed.connect(_on_building_placed)


func _exit_tree() -> void:
	_keep_open_draft()
	if _links != null:
		ServiceLocator.unregister(BuildingLinkService.KEY, _links)
		_links = null
	if EventBus.building_placed.is_connected(_on_building_placed):
		EventBus.building_placed.disconnect(_on_building_placed)
	if EventBus.action_requested.is_connected(_on_action_requested):
		EventBus.action_requested.disconnect(_on_action_requested)
	if _growth_library != null:
		ServiceLocator.unregister(GROWTH_LIBRARY_KEY, _growth_library)
		_growth_library = null
	ServiceLocator.unregister(GROWTH_PLACEMENT_KEY, self)
	_set_district_input_blocked(false)


func _on_action_requested(action_id: StringName, target: Object) -> void:
	var action_text := String(action_id)
	if action_text.begins_with(PLACE_BUILDING_ACTION_PREFIX):
		var lots := ServiceLocator.get_service(&"parcels") as ParcelManager
		if lots != null and lots.enforce_communities and (lots.get_community_count() == 0 or lots.get_count() == 0):
			EventBus.toast.emit(1, "Create a community first. Pick a design for one of its vacant lots.")
			return
		# The catalog tile arms the tool for its own design, the same tool the Studio's
		# Save & Place hands over. An id with no shell behind it keeps the default.
		var blueprint := BlueprintLibrary.load_blueprint(
			StringName(action_text.trim_prefix(PLACE_BUILDING_ACTION_PREFIX))
		)
		if blueprint != null:
			activate_place_tool(blueprint)
		else:
			EventBus.toast.emit(1, "This lot template is unavailable.")
		return
	if action_id == &"demolish":
		# The Bulldoze tool (or an inspector) names a placed building: this lane removes it.
		if target is BuildingInstance and registry != null and registry.has((target as BuildingInstance).id):
			CommandStack.commit(BuildingProperty.demolish(registry, target as BuildingInstance))
		return
	if action_id == &"relocate":
		# The inspector's Relocate: arm the placement tool for one move. Nothing is
		# demolished here; confirm runs RelocateBuildingCommand, Esc leaves the shell.
		var moving := target as BuildingInstance
		if moving != null and registry != null:
			relocate(moving)
		return
	if action_id == BLOCK_TEMPLATES_ACTION:
		var shelf := open_builder()
		if shelf != null:
			_draft.templates_open = true
			_draft.changed.emit()
		return
	# "Edit on lot" and "Edit Shell" are one thing: the block builder, where it stands.
	if action_id != &"edit_shell" and action_id != &"edit_live_lot":
		return
	if target != null and not _is_live_target(target):
		return
	# A named building or lot, else whatever is selected, else a free design.
	var subject := target if target != null else _selected_live_target()
	if subject is ZoneParcel:
		var lot := subject as ZoneParcel
		var ids := lot.get_building_ids()
		if not ids.is_empty() and registry != null and registry.has(ids[0]):
			subject = registry.get_primary(ids[0])
		else:
			open_builder(null, lot.id)
			return
	open_builder(subject as BuildingInstance)


# --- block builder ----------------------------------------------------------


## Open the Block Builder: on a placed building (reshaped where it stands), or on
## the current free design, optionally destined for a lot. `standalone` is the title
## screen's Builder, which has no district to build into. Null when it cannot open.
func open_builder(instance: BuildingInstance = null, lot_id: StringName = &"", standalone: bool = false) -> BlockBuilder:
	var builder := _ensure_builder()
	if builder == null:
		return null
	# A garage opens with the house it belongs to.
	var chosen := instance
	if instance != null and registry != null and registry.get_primary(instance.id) != null:
		instance = registry.get_primary(instance.id)
	# What is open now goes to disk before another session looks for its own draft.
	builder.close()
	_placing = {}
	var session: BlockSession = null
	if instance != null and instance.blueprint != null:
		session = _open_standing(instance)
		if session == null:
			return null
		if chosen != instance:
			var key: Variant = session.lot_parts.instances.find_key(chosen.id)
			if key != null:
				session.select_structure(key)
	else:
		session = _open_new(lot_id, standalone)
	_apply_warning_revision = -1
	if not session.site.is_empty():
		_refresh_site_status(session)
	builder.open(session, get_display_root() if not session.site.is_empty() else null)
	_set_district_input_blocked(true)
	return builder


## A standing building, with the unfinished changes made to it since it was last built.
func _open_standing(instance: BuildingInstance) -> BlockSession:
	var session := _new_session()
	if not session.load_blueprint(instance.blueprint, true):
		return null
	session.mode = &"edit"
	session.instance_id = instance.id
	var beside: Array[BuildingInstance] = []
	if registry != null:
		beside = registry.get_accessories(instance.id)
	if _stands_in_district(instance) or not beside.is_empty():
		session.site = BlockLotSite.for_instance(instance)
	for member in beside:
		if not session.open_accessory(member.blueprint, member.id, BlockLotSite.for_instance(member)):
			EventBus.toast.emit(1, "%s can't be opened as blocks. Nothing on this lot was changed." % member.blueprint.name)
			return null
	session.mark_opened(instance.blueprint)
	_drafts.attach(session, BlockDraftBook.scope_for(false), "instance:%s" % instance.id,
		BlockDraftBook.instance_digest(instance))
	_drafts.recover(session)
	return session


## A new design: this lot's own draft, else the one in hand, else a starter house.
func _open_new(lot_id: StringName, standalone: bool) -> BlockSession:
	var scope := BlockDraftBook.scope_for(standalone)
	var subject := BlockDraftBook.FREE if lot_id == &"" else "lot:%s" % lot_id
	var digest := "" if lot_id == &"" else BlockDraftBook.lot_digest(lot_id)
	if _draft != null and _draft.draft_scope != scope:
		_draft = null
	var same := _draft != null and _draft.draft_subject == subject and _draft.draft_digest == digest
	if not same:
		if _draft != null and _draft.draft_subject == subject:
			_draft = null # The lot itself changed; what was drawn for it is set aside below.
		if _draft == null or _drafts.has_draft(scope, subject):
			var fresh := _new_session()
			_drafts.attach(fresh, scope, subject, digest)
			if _drafts.recover(fresh) == &"stale" and _draft != null:
				var note := fresh.recovery
				_draft.mark_clean()
				_drafts.attach(_draft, scope, subject, digest)
				_draft.recovery = note
			else:
				_draft = fresh
		else:
			# The design in hand moves on to this lot; what was kept elsewhere stays there.
			_draft.mark_clean()
			_drafts.attach(_draft, scope, subject, digest)
	_draft.lot_id = lot_id
	_draft.templates_open = false
	_draft.standalone = standalone
	_site_on_lot(_draft)
	return _draft


## The open builder, or null before the first open.
func get_builder() -> BlockBuilder:
	return _builder


func _new_session() -> BlockSession:
	var session := BlockSession.new()
	# Weak: a session holding itself through its own signals would never be freed.
	var held: WeakRef = weakref(session)
	session.build_requested.connect(func() -> void: _on_builder_build(held.get_ref()))
	session.save_requested.connect(func() -> void: _on_builder_save(held.get_ref()))
	session.advanced_requested.connect(func() -> void: _on_builder_advanced(held.get_ref()))
	session.plan_changed.connect(func() -> void: _on_plan_changed(held.get_ref()))
	session.step_made.connect(func() -> void: _queue_draft(held.get_ref()))
	session.replacing.connect(func() -> void: _drafts.set_aside(held.get_ref()))
	session.discard_requested.connect(func(id: StringName) -> void: _on_discard(held.get_ref(), id))
	return session


func _ensure_builder() -> BlockBuilder:
	if _builder != null and is_instance_valid(_builder):
		return _builder
	_builder_layer = CanvasLayer.new()
	_builder_layer.name = "BlockBuilderLayer"
	_builder_layer.layer = STUDIO_LAYER
	_studio_host().add_child(_builder_layer)
	_builder = BlockBuilder.new()
	_builder.name = "BlockBuilder"
	_builder.standing = _standing
	_builder_layer.add_child(_builder)
	_builder.closed.connect(_on_builder_closed)
	return _builder


func _on_builder_closed() -> void:
	_set_district_input_blocked(false)
	var session := _builder.session
	if session != null and session.mode == &"edit" and session.dirty and not BuilderPathChoices.leaving_for_tool:
		EventBus.toast.emit(0, "Your changes are kept but not applied. Edit this building again to go on.")


# --- drafts -----------------------------------------------------------------


func _queue_draft(session: BlockSession) -> void:
	if session == null or session.draft_subject.is_empty():
		return
	session.draft_state = &"pending"
	if _draft_timer != null and _draft_timer.is_inside_tree() and _draft_timer.is_stopped():
		_draft_timer.start()


func _keep_open_draft() -> void:
	if _builder != null and is_instance_valid(_builder) and _builder.is_open():
		_drafts.keep(_builder.session)


func _on_discard(session: BlockSession, id: StringName) -> void:
	if id != &"":
		_drafts.forget_row(session, id)
		session.changed.emit()
		return
	_drafts.forget(session)


## The work is in the district now: no draft, and nothing left to keep.
func _finish_draft(session: BlockSession) -> void:
	_drafts.forget(session)
	session.mark_clean()


func _on_building_placed(id: StringName) -> void:
	var placed := registry.get_instance(id) if registry != null and not _placing.is_empty() else null
	if placed == null or placed.blueprint_id != _placing["blueprint_id"]:
		return
	_placing = {}
	if _draft != null:
		_finish_draft(_draft)


## Keep the design in My designs. Only a design made of blocks is ever replaced, and
## only by the session that saved or opened it; anything else gets a copy (CR-090).
func _on_builder_save(session: BlockSession) -> bool:
	_finish_typing()
	var blueprint := session.blueprint()
	if blueprint == null:
		session.say("Add a block first.", &"warning")
		return false
	var id := session.library_id()
	var copied := false
	match BlueprintLibrary.would_replace(id) if id != &"" else &"":
		&"plain":
			if not session.save_rebuild_accepted:
				session.save_rebuild_accepted = true
				session.say("This design was not made of blocks. Saving rebuilds its windows and doors. Save again to accept.", &"warning")
				return false
		&"stock", &"authored", &"unreadable":
			id = &""
			copied = true
	if id == &"":
		# A standing building keeps its own id; its design in the library is another thing.
		id = blueprint.id if session.mode != &"edit" and BlueprintLibrary.would_replace(blueprint.id) == &"" \
			else BlueprintLibrary.fresh_id()
		copied = copied or session.mode == &"edit"
	blueprint.id = id
	if BlueprintLibrary.save_user(blueprint) != OK:
		session.say("This design couldn't be saved.", &"error")
		return false
	session.note_saved(id)
	session.say("Saved to My designs as a new design." if copied else "Saved to My designs.", &"success")
	return true


## A design built for the first time also joins My designs. One already there is only
## changed by Save, so building a variation leaves the original reusable.
func _keep_first_copy(session: BlockSession, blueprint: BuildingBlueprint) -> void:
	if session.library_id() == &"" and BlueprintLibrary.would_replace(blueprint.id) == &"" \
			and BlueprintLibrary.save_user(blueprint) == OK:
		session.note_saved(blueprint.id)


func _finish_typing() -> void:
	if _builder != null and is_instance_valid(_builder):
		_builder.finish_typing()


## "Build here" puts a design on its lot, "Apply changes" reshapes the standing one,
## and "Build it" (no lot chosen) arms the placement tool.
func _on_builder_build(session: BlockSession) -> void:
	_finish_typing()
	var blueprint := session.blueprint()
	var status := session.build_status(blueprint)
	if not status["ok"]:
		session.say(status["reason"], &"warning")
		return
	if session.mode == &"edit":
		if _commit_on_site(session, blueprint, "Apply"):
			_finish_draft(session)
			_builder.close()
		return
	if not session.site.is_empty():
		if _commit_on_site(session, blueprint, "Build"):
			session.select_structure(BlockSession.Detached.MAIN)
			_keep_first_copy(session, session.blueprint())
			_finish_draft(session)
			_builder.close()
		return
	var lots := ServiceLocator.get_service(&"parcels") as ParcelManager
	if lots != null and lots.enforce_communities and (lots.get_community_count() == 0 or lots.get_count() == 0):
		# Nowhere to put it yet: stay here rather than arm a tool that can only refuse.
		session.say("Draw a community and a lot to place it. This design is kept.", &"warning")
		return
	_keep_first_copy(session, blueprint)
	_builder.close()
	if activate_place_tool(blueprint):
		_placing = {"blueprint_id": blueprint.id}
	else:
		EventBus.toast.emit(1, "Placing isn't available right now.")


## A building can be shown where it stands only in the real district.
func _stands_in_district(instance: BuildingInstance) -> bool:
	return WorldRefs.current != null and registry != null and registry.has(instance.id)


## A design opened from a lot is built on that lot, in sight of its neighbours.
func _site_on_lot(session: BlockSession) -> void:
	session.select_structure(BlockSession.Detached.MAIN)
	session.site = {}
	session.site_status = {}
	session.site_provider = Callable()
	if session.lot_id == &"" or WorldRefs.current == null or session.standalone:
		return
	var shown := session.blueprint()
	if shown == null:
		return
	session.site_provider = BlockLotSite.for_lot.bind(session.lot_id, registry)
	session.site = session.site_provider.call(shown)
	if session.site.is_empty():
		session.site_provider = Callable()


## The lot's answer goes out with the step itself, so the HUD is laid out once for both. At the
## end of the frame it is asked again only if the action went on after its step.
func _on_plan_changed(session: BlockSession) -> void:
	_refresh_site_status(session)
	_answered_facts = _site_facts(session)
	_queue_site_status(session)


func _queue_site_status(session: BlockSession) -> void:
	if not _site_status_queued and not session.site.is_empty():
		_site_status_queued = true
		_look_again.call_deferred(session)


func _look_again(session: BlockSession) -> void:
	_site_status_queued = false
	if _site_facts(session) != _answered_facts:
		_refresh_site_status(session)


## What the answer depends on and an action can still change after its step.
func _site_facts(session: BlockSession) -> int:
	var lot := session.lot_parts
	return hash([session.get_instance_id(), session.plan.get_instance_id(), session.mode, session.dirty, session.standalone,
		session.instance_id, session.lot_id, session.site, lot.active, lot.others, lot.main_site, lot.sites, lot.instances, registry.get_revision()])


## The running price and whether the lot takes it, for the builder's HUD.
func _refresh_site_status(session: BlockSession) -> void:
	_site_status_queued = false
	if session.site.is_empty():
		return
	var blueprint := session.blueprint()
	var status := session.build_status(blueprint)
	if not status["ok"]:
		session.set_site_status({"charge_cents": 0, "text": status["reason"],
			"status": &"ok" if session.applied_state() == &"same" else &"blocked"})
		return
	var request := BlockLotSite.request(session, blueprint, registry)
	if not request.is_empty():
		var quote := BuildingProperty.quote(request)
		var shown := BlockLotSite.status(quote)
		if not session.lot_parts.is_alone():
			shown["structures"] = BlockLotSite.problems(session, request, quote)
		session.set_site_status(shown)


## One undoable transaction through the same quote the lot tools use. Warnings are
## accepted by pressing the button a second time.
func _commit_on_site(session: BlockSession, blueprint: BuildingBlueprint, verb: String) -> bool:
	if session.mode == &"edit":
		if not session.dirty:
			return true
		var kind := _standing_kind(session)
		if kind == &"authored":
			session.say(session.build_status(blueprint)["reason"], &"warning")
			return false
		if kind == &"plain" and not session.apply_rebuild_accepted:
			session.apply_rebuild_accepted = true
			session.say("This building was not made of blocks. Applying rebuilds its windows and doors. %s again to accept." % verb, &"warning")
			return false
	if session.site.is_empty():
		# A building edited without the district view still keeps its walls in place.
		var standing := registry.get_instance(session.instance_id) if registry != null else null
		if standing != null and standing.blueprint != null:
			session.site = BlockLotSite.for_instance(standing)
	var request := BlockLotSite.request(session, blueprint, registry)
	if request.is_empty():
		session.say("That building is no longer there.", &"error")
		return false
	var quote := BuildingProperty.quote(request)
	var warnings: Array = quote.get("unacknowledged", [])
	if bool(quote.get("ok", false)) and not warnings.is_empty():
		var revision := int(quote.get("issue_revision", -1))
		if revision != _apply_warning_revision:
			_apply_warning_revision = revision
			var lines := PackedStringArray()
			for issue: Dictionary in warnings:
				lines.append(str(issue.get("reason", "")))
			session.say("%s %s again to accept." % [" ".join(lines), verb], &"warning")
			return false
		var codes: Array[StringName] = []
		for issue: Dictionary in warnings:
			codes.append(StringName(str(issue.get("code", ""))))
		request["acknowledged"] = codes
		request["acknowledged_revision"] = revision
		quote = BuildingProperty.quote(request)
	if not bool(quote.get("affordable", true)):
		session.say("Not enough funds for this.", &"error")
		return false
	if not bool(quote.get("ok", false)) or not bool(quote.get("can_apply", false)):
		var reason := str(quote.get("reason", ""))
		session.say(reason if not reason.is_empty() else "This doesn't fit here.", &"error")
		return false
	if bool(quote.get("is_noop", false)):
		return true
	if not CommandStack.commit(BuildingProperty.command(request)):
		session.say("This couldn't be built.", &"error")
		return false
	return true


## The standing shells as they are now, not as they were when the session opened: the
## most delicate kind among those this Apply replaces.
func _standing_kind(session: BlockSession) -> StringName:
	var standing := registry.get_instance(session.instance_id) if registry != null else null
	if standing != null and standing.blueprint != null:
		session.source_kind = BlueprintLibrary.shell_kind(standing.blueprint)
	if session.lot_parts.is_alone():
		return session.source_kind
	var found := &"blocks"
	for row in session.structures():
		var shell := registry.get_instance(row["instance_id"]) if registry != null else null
		if shell == null or not row["changed"]:
			continue
		var kind := BlueprintLibrary.shell_kind(shell.blueprint)
		if kind == &"authored" or found == &"blocks":
			found = kind
	return found


## The detailed Studio for rooms, fixtures and exact walls.
func _on_builder_advanced(session: BlockSession) -> void:
	var instance := registry.get_instance(session.active_instance()) if registry != null and session.mode == &"edit" else null
	if session.dirty and not session.lot_parts.is_alone():
		session.say("Apply or undo your changes before fine-tuning.", &"warning")
		return
	var blueprint := session.untouched_original()
	if blueprint == null:
		blueprint = session.blueprint()
	if instance != null and BlueprintLibrary.shell_kind(instance.blueprint) == &"authored":
		# The original opens; changes made here in blocks stay behind as a draft.
		blueprint = instance.blueprint.duplicate_blueprint()
	elif instance != null and session.dirty:
		session.say("Apply or undo your changes before fine-tuning.", &"warning")
		return
	elif instance != null and instance.blueprint.has_authoring():
		# An untouched creator design opens with its detailed record, not without it.
		blueprint = instance.blueprint.duplicate_blueprint()
	if instance != null and _has_live_lot(instance):
		_builder.close()
		open_live_lot(instance)
	elif blueprint != null:
		var alone := session.standalone
		_builder.close()
		var studio := open_studio(blueprint)
		if alone and studio != null:
			studio.set("standalone", true)
			studio.visibility_changed.connect(
				func() -> void: _builder.visibility_changed.emit(), CONNECT_ONE_SHOT)


## Open (or re-show) the isolated builder viewport. Safe to call before any
## building exists; the studio edits its own copy of the shell.
func open_studio(blueprint: BuildingBlueprint = null) -> Control:
	var studio := _ensure_studio()
	if studio == null:
		return null
	studio.call("open", blueprint)
	_on_studio_visibility_changed()
	return studio


## Instantiate the scene once, without opening a session. A live lot uses this so
## it never starts a throwaway blank Studio first.
func _ensure_studio() -> Control:
	if _studio != null and is_instance_valid(_studio):
		return _studio
	if not ResourceLoader.exists(STUDIO_SCENE):
		push_warning("BuildingRoot: %s is missing; the studio cannot open." % STUDIO_SCENE)
		return null
	var packed := load(STUDIO_SCENE) as PackedScene
	if packed == null:
		push_warning("BuildingRoot: %s is not a PackedScene." % STUDIO_SCENE)
		return null
	_studio = packed.instantiate() as Control
	if _studio == null:
		push_warning("BuildingRoot: studio scene did not instantiate a Control.")
		return null
	if _studio.has_signal("place_requested"):
		_studio.connect("place_requested", Callable(self, "_on_place_requested"))
	_studio.visibility_changed.connect(_on_studio_visibility_changed)
	# Park it until a session opens: a present but empty overlay must not eat clicks.
	_studio.visible = false

	var host := _studio_host()
	_studio_layer = CanvasLayer.new()
	_studio_layer.name = "BuildingStudioLayer"
	_studio_layer.layer = STUDIO_LAYER
	host.add_child(_studio_layer)
	_studio_layer.add_child(_studio)
	return _studio


## Open the same scene as a live-lot session for a parcel or a placed building.
## Returns the context so a caller (an acceptance harness, a test) can drive it;
## null when the target has no lot, the parcels service is missing or the scene
## cannot open. The city is untouched until the context applies.
func open_live_lot(target: Object) -> StudioLotContext:
	if not _is_live_target(target):
		return null
	var parcels := ServiceLocator.get_service(&"parcels")
	if parcels == null:
		# Without a lot manager there is nothing to stage against; stay honest and
		# keep the isolated Studio available.
		EventBus.toast.emit(1, "The district has no lot manager yet.")
		return null
	var studio := _ensure_studio()
	if studio == null:
		return null
	if parcels is ParcelManager and parcels.enforce_communities:
		var lot := target as ZoneParcel
		if target is BuildingInstance:
			lot = parcels.get_parcel(target.parcel_id)
		if not parcels.accepts_site(lot) or parcels.get_parcel(lot.id) != lot:
			EventBus.toast.emit(1, "Select a lot inside a community to edit it.")
			return null
	var context: Variant = studio.call("open_live_lot", target, registry)
	if context is StudioLotContext:
		_on_studio_visibility_changed()
		return context as StudioLotContext
	return null


func _is_live_target(target: Object) -> bool:
	return target is ZoneParcel or target is BuildingInstance


func _selected_live_target() -> Object:
	var selected := SelectionService.get_selected()
	if _is_live_target(selected):
		return selected
	return null


## True when the placed shell has a real district lot to edit. An off-lot shell
## keeps the isolated Studio path, which is still the only way to author it.
func _has_live_lot(instance: BuildingInstance) -> bool:
	if instance == null:
		return false
	var parcels := ServiceLocator.get_service(&"parcels")
	if parcels == null:
		return false
	if instance.parcel_id != &"" and parcels.has_method("get_parcel"):
		if parcels.call("get_parcel", instance.parcel_id) is ZoneParcel:
			return true
	if parcels.has_method("get_parcels_for_building"):
		var lots: Variant = parcels.call("get_parcels_for_building", instance.id)
		if lots is Array and not (lots as Array).is_empty():
			return true
	return false


## True while the Studio covers the district and the district viewport takes no
## input of its own.
func is_district_input_blocked() -> bool:
	var district := get_viewport()
	return district is SubViewport and (district as SubViewport).gui_disable_input


## The live lot needs the registry display root and the district camera. Kept
## behind one accessor so the Studio never reaches into another lane's nodes.
func get_display_root() -> Node3D:
	return _display if _display != null else self


## The one Studio scene, once it has been mounted. Null before the first open.
func get_studio() -> Control:
	return _studio


func make_place_tool(blueprint: BuildingBlueprint = null) -> PlaceBuildingTool:
	if place_tool != null and is_instance_valid(place_tool):
		# Never free the tool the service still holds active: ToolService would keep a
		# dangling reference until the next get_active_tool() cleared it.
		if ToolService.get_active_tool() == place_tool:
			ToolService.deactivate()
		place_tool.free()
	place_tool = PlaceBuildingTool.new(blueprint, registry, _display if _display != null else self)
	place_tool.name = "PlaceBuildingTool"
	add_child(place_tool)
	return place_tool


func activate_place_tool(blueprint: BuildingBlueprint = null) -> bool:
	var tool := make_place_tool(blueprint)
	return ToolService.activate_tool(tool)


## The inspector's Relocate action (B2). Arms the placement tool with the building's
## own blueprint and rotation; the move costs only its destination and is one undo
## entry. Like activate_place_tool(), it does not change the mode on its own.
func relocate(instance: BuildingInstance) -> bool:
	if instance == null or instance.blueprint == null:
		return false
	if registry == null or not registry.has(instance.id):
		EventBus.toast.emit(1, "That building is no longer there.")
		return false
	var tool := make_place_tool(instance.blueprint)
	if not tool.begin_relocate(instance):
		return false
	if not ToolService.activate_tool(tool):
		EventBus.toast.emit(1, "Relocate isn't available right now.")
		return false
	return true


func _on_place_requested(blueprint: BuildingBlueprint) -> void:
	activate_place_tool(blueprint)


# --- CR-061 growth placement facade -----------------------------------------

## Register the two late-bound services the district growth runner consumes.
## ParcelRoot mounts the runner first; this registration happens later in the same
## scene startup, and the runner re-reads the keys on every cycle.
func _register_growth_services() -> void:
	_growth_library = GrowthLibraryProvider.new()
	ServiceLocator.register(GROWTH_LIBRARY_KEY, _growth_library)
	ServiceLocator.register(GROWTH_PLACEMENT_KEY, self)


## Execute one already-planned growth request on the live district. The runner has
## checked the lot and road snapshot once; this facade resolves the live services,
## re-checks both, runs the strict lot policy again, and only then inserts.
##
## It is deliberately not an undo command: growth is free, it never charges the
## treasury, never pushes a history entry, never marks the lot as manual protection
## and never emits a toast. A refusal returns a typed result to the runner.
func place_growth(request: Dictionary) -> Dictionary:
	var parcel_id := StringName(str(request.get("parcel_id", "")))
	if parcel_id == &"":
		return _growth_refusal(&"bad_request", "The growth request names no lot.")
	var manager_object: Object = ServiceLocator.get_service(&"parcels")
	var registry_object: Object = ServiceLocator.get_service(&"buildings")
	if not (manager_object is ParcelManager) or not (registry_object is BuildingRegistry):
		return _growth_refusal(&"service_missing", "The district lot or building service is not available.")
	var manager: ParcelManager = manager_object as ParcelManager
	var registry: BuildingRegistry = registry_object as BuildingRegistry
	var parcel := manager.get_parcel(parcel_id)
	if not manager.accepts_site(parcel):
		return _growth_refusal(&"stale_target", "The target lot is gone.")
	if parcel.is_locked() or not parcel.get_protected_building_ids().is_empty():
		return _growth_refusal(&"protected", "The lot is protected against automatic growth.")
	if not parcel.get_building_ids().is_empty():
		return _growth_refusal(&"occupied", "The target lot is already occupied.")
	var current_revision := manager.get_parcel_revision(parcel_id)
	if current_revision != int(request.get("parcel_revision", -1)):
		return _growth_refusal(&"stale_target", "The lot changed after the growth plan.")

	var blueprint_value: Variant = request.get("blueprint", null)
	if not (blueprint_value is BuildingBlueprint):
		return _growth_refusal(&"invalid_blueprint", "The growth request carries no resolved design.")
	var blueprint: BuildingBlueprint = blueprint_value as BuildingBlueprint
	if not blueprint.validate():
		return _growth_refusal(&"invalid_blueprint", "The resolved design is not valid.")
	if not _growth_identity_matches(blueprint, request):
		return _growth_refusal(&"variant_mismatch", "The resolved design does not match the selected variant and colorway.")
	var transform_value: Variant = request.get("placement_transform", null)
	if not (transform_value is Transform3D):
		return _growth_refusal(&"missing_transform", "The request has no placement transform.")
	var placement: Transform3D = transform_value as Transform3D
	if not _growth_transform_is_finite(placement):
		return _growth_refusal(&"bad_transform", "The placement transform is not finite.")

	var shells := _growth_shells(request)
	if shells.is_empty():
		return _growth_refusal(&"invalid_geometry", "The growth request carries no shell outline.")
	var body_outside := _growth_body_outside(blueprint, placement, shells[0])
	if body_outside > 0:
		return _growth_refusal(&"outline_mismatch", "The resolved body does not fit the requested outline.")

	var roads := _growth_roads_snapshot()
	if not _growth_roads_match(request, roads):
		return _growth_refusal(&"road_stale", "The road network changed after the growth plan.")

	var site := _growth_site(request)
	var neighbors := _growth_neighbors(manager, registry, parcel_id)
	var policy_request := {
		BuildingLotPolicy.KEY_RULES: _growth_rules(request),
		BuildingLotPolicy.KEY_USE_TAG: StringName(str(request.get("use_tag", &""))),
		BuildingLotPolicy.KEY_HEIGHT_M: float(request.get("height_m", 0.0)),
		BuildingLotPolicy.KEY_NEIGHBORS: neighbors,
		BuildingLotPolicy.KEY_IGNORE_IDS: [parcel_id],
		BuildingLotPolicy.KEY_EXPECTED_REVISION: current_revision,
		BuildingLotPolicy.KEY_PARCEL_REVISION: current_revision,
	}
	# The runner omits the roads key when the plan had no network, so growth on a
	# roadless district does not invent an access warning. A planned network that
	# disappeared is already caught by the revision/signature check above.
	if not roads.is_empty():
		policy_request[BuildingLotPolicy.KEY_ROADS] = roads
	var verdict := BuildingLotPolicy.evaluate_for_growth(shells, site, parcel, policy_request)
	if not bool(verdict.get("eligible", false)):
		var problem := _growth_first_issue(verdict)
		var code := StringName(str(problem.get("code", &"strict_refused")))
		var reason := str(problem.get("reason", ""))
		if reason.is_empty():
			reason = "Strict growth refused the design."
		return _growth_refusal(code, reason)

	# The exact resolver result is copied, not rebuilt: its template record carries
	# the selected variant and colorway, and the copy keeps it independent of the
	# library after placement.
	var placed_blueprint := blueprint.duplicate_blueprint()
	if placed_blueprint == null:
		return _growth_refusal(&"invalid_blueprint", "The resolved design could not be copied.")
	var instance := BuildingInstance.new()
	instance.id = Ids.next(&"bld")
	instance.blueprint = placed_blueprint
	instance.blueprint_id = placed_blueprint.id
	instance.transform = placement
	instance.variation_seed = int(request.get("seed", 0))
	instance.parcel_id = parcel_id
	# Insert silently and announce only after the lot side settles. `add()` would
	# publish building_placed before the reciprocal association, so a refused lot
	# write would leave listeners believing a building exists that does not.
	if not registry.restore(instance):
		return _growth_refusal(&"registry_refused", "That building can't go there. Pick another lot.")
	if not manager.assign_building(parcel_id, instance.id, false):
		registry.detach(instance.id)
		return _growth_refusal(&"assign_failed", "The lot refused the building association.")

	# Both sides must agree before the runner is told the placement succeeded. A
	# partial insert is removed without a demolition event or a city history entry.
	var linked := manager.get_parcel(parcel_id)
	if linked == null or not linked.has_building(instance.id) or instance.parcel_id != parcel_id:
		if linked != null:
			manager.release_building(parcel_id, instance.id)
		registry.detach(instance.id)
		return _growth_refusal(&"association_failed", "The building and lot association did not settle.")

	EventBus.building_placed.emit(instance.id)
	return {
		"ok": true,
		"building_id": instance.id,
		"reason_code": &"",
		"reason": "",
		"parcel_id": parcel_id,
		"variant_id": StringName(str(request.get("variant_id", &""))),
		"colorway_id": StringName(str(request.get("colorway_id", &""))),
	}


func _growth_refusal(code: StringName, reason: String) -> Dictionary:
	return {
		"ok": false,
		"building_id": &"",
		"reason_code": code,
		"reason": reason,
	}


func _growth_identity_matches(blueprint: BuildingBlueprint, request: Dictionary) -> bool:
	var identity := RuntimeBake.variant_identity(blueprint)
	var wanted_template := StringName(str(request.get("template_id", "")))
	var wanted_variant := StringName(str(request.get("variant_id", "")))
	var wanted_colorway := StringName(str(request.get("colorway_id", "")))
	var actual_template := StringName(str(identity.get("template_id", "")))
	var actual_variant := StringName(str(identity.get("variant_id", "")))
	var actual_colorway := StringName(str(identity.get("colorway_id", "")))
	# A request that names a template must resolve to that exact variant/colorway.
	# A legacy design with no stamped identity is only placeable for a request that
	# names none; otherwise the selected elevation would not be the placed one.
	if wanted_template != &"" and actual_template != wanted_template:
		if not StockBlueprints.DESIGNS.has(wanted_template) or wanted_template != blueprint.id:
			return false
		if StockBlueprints.find(wanted_template).get_signature() != blueprint.get_signature():
			return false
	if wanted_variant != &"" and actual_variant != wanted_variant:
		return false
	if wanted_colorway != &"" and actual_colorway != wanted_colorway:
		return false
	return true


func _growth_transform_is_finite(transform: Transform3D) -> bool:
	var origin := transform.origin
	var x := transform.basis.x
	var y := transform.basis.y
	var z := transform.basis.z
	return origin.is_finite() and x.is_finite() and y.is_finite() and z.is_finite()


func _growth_shells(request: Dictionary) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var raw: Variant = request.get("shell_polygons", [])
	if raw is PackedVector2Array:
		var single: PackedVector2Array = raw
		if single.size() >= 3:
			out.append(single.duplicate())
		return out
	if not (raw is Array):
		return out
	for entry in raw as Array:
		if entry is PackedVector2Array and (entry as PackedVector2Array).size() >= 3:
			out.append((entry as PackedVector2Array).duplicate())
	return out


func _growth_site(request: Dictionary) -> PackedVector2Array:
	var raw: Variant = request.get("site_polygon", PackedVector2Array())
	if raw is PackedVector2Array:
		return (raw as PackedVector2Array).duplicate()
	return PackedVector2Array()


func _growth_rules(request: Dictionary) -> Dictionary:
	var rules := DistrictBuildingGrowthPolicy.default_growth_rules()
	var supplied: Variant = request.get("rules", null)
	if supplied is Dictionary:
		for key in (supplied as Dictionary).keys():
			rules[str(key)] = (supplied as Dictionary)[key]
	return rules


func _growth_body_outside(
	blueprint: BuildingBlueprint,
	transform: Transform3D,
	shell: PackedVector2Array
) -> int:
	if shell.size() < 3:
		return 1
	var body := DistrictBuildingGrowthPolicy.body_envelope(blueprint)
	var floor_centroid := blueprint.footprint_centroid()
	var outside := 0
	for point in body:
		var rotated := transform.basis * Vector3(
			point.x - floor_centroid.x, 0.0, point.y - floor_centroid.y
		)
		var world := Vector2(transform.origin.x + rotated.x, transform.origin.z + rotated.z)
		if not _growth_point_inside(world, shell):
			outside += 1
	return outside


func _growth_point_inside(point: Vector2, polygon: PackedVector2Array) -> bool:
	if polygon.size() < 3:
		return false
	if Geom2D.point_in_polygon(point, polygon):
		return true
	for index in polygon.size():
		var a := polygon[index]
		var b := polygon[(index + 1) % polygon.size()]
		var closest := Geometry2D.get_closest_point_to_segment(point, a, b)
		if point.distance_to(closest) <= 0.02:
			return true
	return false


func _growth_neighbors(manager: ParcelManager, registry: BuildingRegistry, target: StringName) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for parcel in manager.get_parcels():
		if parcel == null or parcel.id == target:
			continue
		var polygon := parcel.get_polygon()
		if polygon.size() >= 3:
			out.append({"id": parcel.id, "kind": &"parcel", "polygon": polygon})
	for instance in registry.get_all():
		if instance == null:
			continue
		var footprint := instance.get_footprint_world()
		if footprint.size() >= 3:
			out.append({"id": instance.id, "kind": &"building", "polygon": footprint})
	return out


func _growth_roads_snapshot() -> Array:
	var out: Array = []
	if RoadService == null:
		return out
	if RoadService.has_method("is_ready") and not bool(RoadService.call("is_ready")):
		return out
	var edges: Variant = RoadService.call("query_edges_in_rect", GridManager.get_bounds())
	if edges is Array:
		out = edges as Array
	return out


func _growth_roads_match(request: Dictionary, roads: Array) -> bool:
	if not request.has("road_revision") and not request.has("road_signature"):
		return true
	var current := _growth_road_state(roads)
	return int(current.get("revision", -1)) == int(request.get("road_revision", -1)) \
		and str(current.get("signature", "")) == str(request.get("road_signature", ""))


func _growth_road_state(roads: Array) -> Dictionary:
	var rows: Array[String] = []
	for raw in roads:
		if not (raw is Dictionary):
			continue
		var edge: Dictionary = raw
		var a: Vector2 = edge.get("a", Vector2.ZERO)
		var b: Vector2 = edge.get("b", Vector2.ZERO)
		rows.append("%s|%.3f,%.3f|%.3f,%.3f|%d|%.3f|%.3f" % [
			str(edge.get("segment_id", "")),
			a.x, a.y, b.x, b.y,
			int(edge.get("side", 0)),
			float(edge.get("half_width", 0.0)),
			float(edge.get("sidewalk_width", 0.0)),
		])
	rows.sort()
	var signature := ""
	for row in rows:
		if not signature.is_empty():
			signature += "\n"
		signature += row
	var revision := 0
	if RoadService != null and RoadService.has_method("get_revision"):
		revision = int(RoadService.call("get_revision"))
	return {"revision": revision, "signature": signature}


func _growth_first_issue(verdict: Dictionary) -> Dictionary:
	var issues: Variant = verdict.get("issues", [])
	if issues is Array and not (issues as Array).is_empty():
		var first: Variant = (issues as Array)[0]
		if first is Dictionary:
			return first as Dictionary
	return {}


## Keys reach the world SubViewport before the Studio sees them: its container
## forwards them during the root viewport's _input pass. While the Studio is open
## the district viewport therefore takes no input at all, or a district shortcut
## would act behind it (Delete demolishing the selected building, Space resuming
## the clock the Studio paused, 1-4 switching the hidden HUD's mode).
func _on_studio_visibility_changed() -> void:
	var shown := _studio != null and is_instance_valid(_studio) and _studio.visible
	var building := _builder != null and is_instance_valid(_builder) and _builder.is_open()
	_set_district_input_blocked(shown or building)


func _set_district_input_blocked(blocked: bool) -> void:
	if not is_inside_tree():
		return
	var district := get_viewport()
	# Only the world SubViewport: a Studio mounted in the same viewport (a headless
	# fixture without Main) must keep its own input.
	if not (district is SubViewport):
		return
	if _studio != null and is_instance_valid(_studio) and _studio.is_inside_tree() \
			and _studio.get_viewport() == district:
		return
	(district as SubViewport).gui_disable_input = blocked


func _resolve_display() -> Node3D:
	var refs := WorldRefs.current
	if refs != null:
		var root := refs.get_layer_root(&"BuildingRoot")
		if root != null:
			return root
	return self


## The studio must live in the main viewport, above the world SubViewport and the
## district HUD, never inside the 3D world.
func _studio_host() -> Node:
	var tree := get_tree()
	if tree == null:
		return self
	var main := tree.current_scene
	if main == null:
		main = tree.root
	return main
