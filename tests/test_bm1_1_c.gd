extends "res://tests/TestCase.gd"
## BM1.1 — build drafts, the district identity they hang on, and the boundary between
## a draft and the one command that commits it (CR-091).

const KIND := &"blocks"
const LOT := "lot:parcel_1"
## BC5.1's lot, terrain and registry harness; its own tests are not run from here.
const LotHarness := preload("res://tests/test_bc51_transactions.gd")


## Every test gets an empty draft folder and leaves GameState and SaveService as found.
func run_all() -> Dictionary:
	var root := BuildDraftStore.root_dir
	var state := GameState.save_state()
	var ids := Ids.snapshot()
	BuildDraftStore.root_dir = session_dir("bm11_drafts")
	var result: Dictionary = super()
	_wipe(session_dir("bm11_drafts"))
	BuildDraftStore.root_dir = root
	GameState.load_state(state)
	SaveSlots.delete_slot(_slot("a"))
	SaveSlots.delete_slot(_slot("b"))
	SaveService.mark_clean()
	Ids.restore(ids)
	return result


# --- the service --------------------------------------------------------------


func test_the_service_is_registered_by_core() -> void:
	var service := ServiceLocator.get_service(BuildDraftStore.SERVICE_KEY)
	check_true(service is BuildDraftStore, "SaveService registers build_drafts")
	check_true(BuildDraftStore.root_dir.begins_with("user://test_sessions/"), "a suite never uses the player's folder")


func test_a_draft_survives_a_new_store_with_unknown_keys_intact() -> void:
	var store := _fresh()
	var payload := {
		"plan": {"masses": [{"id": 1, "area": Rect2(0, 0, 6, 6)}], "from_a_later_build": [1, {"x": Vector3.UP}]},
		"mode": &"new", "selected": 1, "site": Transform3D(Basis(Vector3.UP, 0.4), Vector3(3, 0, 9)),
	}
	check_true(store.put(KIND, LOT, payload, "base"), "the draft is written")
	payload["plan"]["masses"].clear()
	# A second store has no memory of the first: this is what a restart sees.
	var back := BuildDraftStore.new().fetch(KIND, LOT)
	check_eq(back.get("base_digest"), "base", "the base digest comes back")
	check_eq(back.get("subject"), LOT, "with its subject")
	check_eq((back["payload"]["plan"]["masses"] as Array).size(), 1, "the file holds a copy, not the live plan")
	check_eq(back["payload"]["plan"]["from_a_later_build"], [1, {"x": Vector3.UP}], "unknown keys are kept")
	check_eq(back["payload"]["site"], Transform3D(Basis(Vector3.UP, 0.4), Vector3(3, 0, 9)), "transforms are exact")
	check_eq(store.fetch(KIND, "lot:parcel_2"), {}, "another lot has no draft")


func test_discard_and_list() -> void:
	var store := _fresh()
	check_eq(store.list(), [] as Array[Dictionary], "no folder is an empty list")
	store.put(KIND, "lot:parcel_1", {}, "")
	store.put(KIND, "design:new", {"n": 1}, "")
	var rows := store.list()
	check_eq(rows.size(), 2, "both drafts are listed")
	check_false(rows[0].has("payload"), "without payloads")
	check_true(store.discard(KIND, "lot:parcel_1"), "one is discarded")
	check_true(store.discard(KIND, "lot:parcel_1"), "discarding nothing is fine")
	check_eq(store.fetch(KIND, "lot:parcel_1"), {}, "it is gone")
	check_eq(store.list().size(), 1, "the other stays")


func test_subjects_that_share_a_file_slug_stay_apart() -> void:
	var store := _fresh()
	var subjects := ["design:a b", "design:a_b", "design:A_b", "design:../../a", "design:é"]
	for subject: String in subjects:
		check_true(store.put(KIND, subject, {"is": subject}, ""), "%s is written" % subject)
	for subject: String in subjects:
		check_eq((store.fetch(KIND, subject).get("payload", {}) as Dictionary).get("is"), subject, "%s reads itself" % subject)
	check_eq(store.list().size(), subjects.size(), "all of them stay inside the district's folder")


func test_bad_keys_and_live_objects_are_refused() -> void:
	var store := _fresh()
	check_false(store.put(&"", LOT, {}, ""), "no kind")
	check_false(store.put(&"../x", LOT, {}, ""), "a kind that is a path")
	check_false(store.put(KIND, "", {}, ""), "no subject")
	check_false(store.put(KIND, LOT, {}, "", "../saves"), "a scope that is a path")
	check_false(store.put(KIND, LOT, {"rows": [{"node": RefCounted.new()}]}, ""), "a live object")
	check_eq(store.list(), [] as Array[Dictionary], "nothing was written")


# --- failure ------------------------------------------------------------------


func test_a_failed_write_keeps_the_earlier_draft() -> void:
	var store := _fresh()
	store.put(KIND, LOT, {"step": 1}, "base")
	# A folder where the temporary file goes makes the writer fail for real.
	var folder := BuildDraftStore.root_dir.path_join(store.current_scope())
	var file := DirAccess.get_files_at(folder)[0]
	var blocker := folder.path_join(file.trim_suffix(".res") + ".tmp.res")
	DirAccess.make_dir_absolute(blocker)
	check_false(store.put(KIND, LOT, {"step": 2}, "base"), "the write reports failure")
	check_eq(store.fetch(KIND, LOT)["payload"], {"step": 1}, "the earlier draft is untouched")
	DirAccess.remove_absolute(blocker)
	check_true(store.put(KIND, LOT, {"step": 2}, "base"), "and the next write works")
	check_eq(store.fetch(KIND, LOT)["payload"], {"step": 2}, "with the new step")


func test_a_damaged_or_newer_file_is_not_restored() -> void:
	var store := _fresh()
	store.put(KIND, LOT, {"step": 1}, "")
	var folder := BuildDraftStore.root_dir.path_join(store.current_scope())
	var path := folder.path_join(DirAccess.get_files_at(folder)[0])
	var newer := Resource.new()
	newer.set_meta(BuildDraftStore.META_KEY, {
		"version": BuildDraftStore.FORMAT_VERSION + 1, "kind": KIND, "subject": LOT,
		"scope": store.current_scope(), "payload": {"later": true},
	})
	ResourceSaver.save(newer, path)
	check_eq(store.fetch(KIND, LOT), {}, "a newer format is not read")
	check_false(store.put(KIND, LOT, {"step": 2}, ""), "and not overwritten")
	ResourceSaver.save(Resource.new(), path)
	check_eq(store.fetch(KIND, LOT), {}, "a file that is no draft is not read")
	check_eq(store.list(), [] as Array[Dictionary], "or listed")
	check_true(store.put(KIND, LOT, {"step": 2}, ""), "and may be replaced")


func test_a_failed_district_save_keeps_the_draft_and_the_treasury() -> void:
	var store := _fresh()
	store.put(KIND, LOT, {"step": 1}, "")
	var balance := EconomyManager.get_balance_cents()
	var blocked := session_dir("bm11_blocked") + "/slot.res"
	DirAccess.make_dir_recursive_absolute(blocked.get_basename() + ".tmp.res")
	check_ne(SaveService.save_to(blocked), OK, "the district save fails")
	check_eq(store.fetch(KIND, LOT)["payload"], {"step": 1}, "the draft is still there")
	check_eq(EconomyManager.get_balance_cents(), balance, "no money moved")
	_wipe(session_dir("bm11_blocked"))


# --- district identity --------------------------------------------------------


func test_two_districts_with_the_same_name_and_lot_never_share_a_draft() -> void:
	var store := _fresh()
	GameState.set_scenario(&"sandbox")
	GameState.set_district_name("Sandbox")
	var first := store.current_scope()
	store.put(KIND, LOT, {"in": "a"}, "same")
	check_eq(SaveService.save_slot(_slot("a")), OK, "the first district is saved")

	GameState.set_scenario(&"sandbox")
	GameState.set_district_name("Sandbox")
	var second := store.current_scope()
	check_ne(second, first, "a new run is a new district")
	check_eq(store.fetch(KIND, LOT), {}, "the same lot id finds nothing here")
	store.put(KIND, LOT, {"in": "b"}, "same")
	# A debounced write of the first district that fires late still goes home.
	check_true(store.put(KIND, LOT, {"in": "a late"}, "same", first), "a late write is accepted")
	check_eq(store.fetch(KIND, LOT)["payload"], {"in": "b"}, "without touching this district's draft")

	check_eq(SaveService.load_slot(_slot("a")), OK, "the first district loads again")
	check_eq(store.current_scope(), first, "with its own id")
	check_eq(store.fetch(KIND, LOT)["payload"], {"in": "a late"}, "and its own draft")
	check_eq(store.fetch(KIND, LOT, BuildDraftStore.SCOPE_LIBRARY), {}, "the title's drafts are separate")


func test_an_old_save_without_an_id_always_gets_the_same_one() -> void:
	_fresh()
	var game := _old_save(1_700_000_000)
	check_eq(ResourceSaver.save(game, SaveSlots.path_for(_slot("a"))), OK, "an old save")
	check_eq(ResourceSaver.save(_old_save(1_700_000_001), SaveSlots.path_for(_slot("b"))), OK, "a second one")
	check_eq(SaveService.load_slot(_slot("a")), OK, "it loads")
	var first := GameState.district_uid
	check_eq(first.length(), 32, "and gets an id")
	check_eq(SaveService.load_slot(_slot("b")), OK, "the other loads")
	check_ne(GameState.district_uid, first, "two empty old districts are still two")
	check_eq(SaveService.load_slot(_slot("a")), OK, "the first again")
	check_eq(GameState.district_uid, first, "has the same id")
	check_eq(SaveService.save_slot(_slot("a")), OK, "saving writes it down")
	GameState.set_scenario(&"sandbox")
	SaveService.load_slot(_slot("a"))
	check_eq(GameState.district_uid, first, "so the rewritten file keeps it")


func test_a_bad_id_is_replaced_and_a_refused_load_changes_nothing() -> void:
	_fresh()
	for bad: Variant in ["../../saves", "", 7, "ABCDEF0123456789ABCDEF0123456789"]:
		GameState.load_state({"district_uid": bad})
		check_false(GameState.has_district_uid(), "%s is not an id" % [bad])
		check_eq(GameState.district_uid.length(), 32, "reading makes a real one")
	var before := GameState.district_uid
	var newer := _old_save(1)
	newer.save_version = SaveGame.CURRENT_SAVE_VERSION + 1
	ResourceSaver.save(newer, SaveSlots.path_for(_slot("a")))
	check_ne(SaveService.load_slot(_slot("a")), OK, "a newer save is refused")
	check_eq(GameState.district_uid, before, "and the open district keeps its id")


func test_work_from_a_district_that_is_gone_moves_to_the_title_builder() -> void:
	var store := _fresh()
	GameState.set_scenario(&"sandbox")
	var saved := store.current_scope()
	store.put(KIND, LOT, {"in": "saved"}, "base")
	check_eq(SaveService.save_slot(_slot("a")), OK, "one district is saved")
	GameState.set_scenario(&"sandbox")
	var lost := store.current_scope()
	store.put(KIND, LOT, {"in": "lost", "later": 1}, "base")
	store.put(KIND, "design:new", {"in": "lost free"}, "")
	store.put(KIND, "design:new", {"in": "title"}, "", BuildDraftStore.SCOPE_LIBRARY)

	check_eq(BuildDraftStore.new().rescue_abandoned(), 2, "both drafts of the unsaved one move")
	check_eq(store.list(lost), [] as Array[Dictionary], "none stays behind")
	var found := {}
	for row in store.list(BuildDraftStore.SCOPE_LIBRARY):
		if str(row["subject"]).begins_with(BuildDraftStore.KEPT_PREFIX):
			found[store.fetch(KIND, row["subject"], BuildDraftStore.SCOPE_LIBRARY)["payload"]["in"]] = row["base_digest"]
	check_eq(found, {"lost": "", "lost free": ""}, "the title's builder has them as free designs")
	check_eq(store.fetch(KIND, "design:new", BuildDraftStore.SCOPE_LIBRARY)["payload"], {"in": "title"}, "its own draft is untouched")
	check_eq(store.fetch(KIND, LOT, saved)["payload"], {"in": "saved"}, "and so is the saved district's")
	check_eq(store.rescue_abandoned(), 0, "a second look finds nothing")

	# The only save of the first district is replaced by another one.
	check_eq(SaveService.save_slot(_slot("a")), OK, "the slot is saved over")
	check_eq(store.rescue_abandoned(), 1, "so the first district's draft moves too")
	store.put(KIND, LOT, {"in": "third"}, "")
	check_eq(store.rescue_abandoned(), 0, "the district now in the slot keeps its own")
	SaveService.delete_slot(_slot("a"))
	check_eq(store.rescue_abandoned(), 1, "until that save is deleted")


func test_the_title_says_when_designs_are_waiting() -> void:
	var store := _fresh()
	var title := TitleScreen.new()
	get_tree_root().add_child(title)
	check_eq(title.get_button(&"builder").text, "Build", "nothing is waiting")
	title.free()
	GameState.set_scenario(&"sandbox")
	store.put(KIND, "design:new", {"n": 1}, "")
	title = TitleScreen.new()
	get_tree_root().add_child(title)
	check_eq(title.get_button(&"builder").text, "Build · 1 unfinished", "the lost design is announced")
	title.free()


# --- digest -------------------------------------------------------------------


func test_the_digest_sees_content_and_not_representation() -> void:
	var typed: Array[StringName] = [&"a", &"b"]
	var one := BuildDraftStore.digest({"x": 1, "y": {"p": typed, "q": 0.5}})
	check_eq(one.length(), 64, "a sha256")
	check_eq(BuildDraftStore.digest({"y": {"q": 0.5, &"p": ["a", "b"]}, &"x": 1.0}), one, "key order and types do not count")
	for other: Variant in [
		{"x": 1, "y": {"p": ["b", "a"], "q": 0.5}}, {"x": 1, "y": {"p": ["a", "b"], "q": 0.5000001}},
		{"x": "1", "y": {"p": ["a", "b"], "q": 0.5}}, {"x": 1, "y": {"p": ["ab"], "q": 0.5}}, {},
	]:
		check_ne(BuildDraftStore.digest(other), one, "%s differs" % [other])


func test_a_changed_or_missing_lot_shows_as_stale() -> void:
	var store := _fresh()
	var harness := LotHarness.new()
	harness._begin()
	var lot: ZoneParcel = harness._lot(harness._rect(-15.0, -15.0, 30.0, 30.0))
	var subject := "lot:%s" % lot.id
	store.put(KIND, subject, {}, _lot_digest(lot))
	check_eq(store.fetch(KIND, subject)["base_digest"], _lot_digest(lot), "an untouched lot matches")
	check_true(harness._commit_new(harness._box()) != null, "somebody builds on it")
	check_ne(store.fetch(KIND, subject)["base_digest"], _lot_digest(lot), "now the draft is stale")
	CommandStack.undo()
	check_eq(store.fetch(KIND, subject)["base_digest"], _lot_digest(lot), "undoing makes it current, whatever the revision says")
	harness._end()


# --- the commit boundary ------------------------------------------------------


func test_a_refused_apply_keeps_draft_treasury_and_history() -> void:
	var store := _fresh()
	var harness := LotHarness.new()
	harness._begin()
	harness._lot(harness._rect(-15.0, -15.0, 30.0, 30.0))
	store.put(KIND, LOT, {"step": 4}, "")
	var command: ApplyLotEditCommand = ApplyLotEditCommand.prepare(harness._new_request(harness._box()))
	command.fault_injection = ApplyLotEditCommand.FAULT_REGISTRY
	check_false(CommandStack.commit(command), "a late failure refuses the Apply")
	check_eq(EconomyManager.get_balance_cents(), EconomyManager.STARTING_BALANCE_CENTS, "every cent is back")
	EconomyManager.set_balance_cents(1_000)
	check_false(CommandStack.commit(ApplyLotEditCommand.prepare(harness._new_request(harness._box()))), "a short treasury refuses too")
	check_eq(EconomyManager.get_balance_cents(), 1_000, "and pays nothing")
	check_eq(CommandStack.get_undo_count(), 0, "no undo entry was made")
	check_eq(store.fetch(KIND, LOT)["payload"], {"step": 4}, "the work is still recoverable")
	harness._end()


func test_one_apply_is_one_charge_one_undo_and_an_exact_refund() -> void:
	for unlimited: bool in [false, true]:
		var funds := "unlimited" if unlimited else "limited"
		var harness := LotHarness.new()
		harness._begin()
		harness._lot(harness._rect(-15.0, -15.0, 30.0, 30.0))
		EconomyManager.is_infinite_funds = unlimited
		var start := EconomyManager.get_balance_cents()
		var posted: Array[int] = []
		var record := func(cents: int, _reason: String) -> void: posted.append(cents)
		EventBus.transaction_posted.connect(record)
		var command: ApplyLotEditCommand = ApplyLotEditCommand.prepare(harness._new_request(harness._box()))
		var charge := int(command.get_quote()["charge_cents"])
		var paid := 0 if unlimited else charge
		check_true(charge > 0, "%s: the build has a price" % funds)
		check_true(CommandStack.commit(command), "%s: it applies" % funds)
		check_false(CommandStack.commit(command), "%s: the same Apply cannot run twice" % funds)
		check_eq(CommandStack.get_undo_count(), 1, "%s: one undo entry" % funds)
		check_eq(posted, [-charge] as Array[int], "%s: one charge" % funds)
		check_eq(EconomyManager.get_balance_cents(), start - paid, "%s: the balance" % funds)
		check_true(CommandStack.undo(), "%s: it undoes" % funds)
		check_eq(EconomyManager.get_balance_cents(), start, "%s: an exact refund" % funds)
		check_eq(posted, [-charge, charge] as Array[int], "%s: posted once" % funds)
		check_true(CommandStack.redo(), "%s: it redoes" % funds)
		check_eq(EconomyManager.get_balance_cents(), start - paid, "%s: charged once more" % funds)
		check_eq(CommandStack.get_undo_count(), 1, "%s: still one entry" % funds)
		EventBus.transaction_posted.disconnect(record)
		harness._end()


# --- helpers ------------------------------------------------------------------


func _fresh() -> BuildDraftStore:
	_wipe(BuildDraftStore.root_dir)
	SaveService.unregister_provider(&"parcels")
	SaveService.unregister_provider(&"buildings")
	SaveSlots.ensure_parent(SaveSlots.path_for(_slot("a")))
	return BuildDraftStore.new()


func _slot(tag: String) -> StringName:
	return session_slot("bm11%s" % tag)


func _old_save(created: int) -> SaveGame:
	var game := SaveGame.new()
	game.created_at = created
	game.sections = {&"state": {"district_name": "Blockscape"}}
	game.provider_versions = {&"state": 1}
	return game


func _lot_digest(lot: ZoneParcel) -> String:
	return BuildDraftStore.digest({"polygon": lot.get_polygon(), "buildings": lot.get_building_ids()})


func _wipe(folder: String) -> void:
	var directory := DirAccess.open(folder)
	if directory == null:
		return
	for file_name in directory.get_files():
		directory.remove(file_name)
	for child in directory.get_directories():
		_wipe(folder.path_join(child))
	DirAccess.remove_absolute(folder)
