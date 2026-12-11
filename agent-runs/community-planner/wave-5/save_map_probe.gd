extends Node
## CP5.5 save diagnostic probe (read-only; no production or QA test is changed).
##
##   godot --headless --path . -s res://agent-runs/community-planner/wave-5/save_map_probe.gd
##
## Reproduces the two failing scenarios-3 reload assertions from the two providers'
## own save/load entry points:
##   * `communities` -> CommunityRegistry.save_state() / load_state()
##   * `roads`       -> RoadNetwork.capture_state() / apply_state()
## and prints, for `key_to_segment_ids` / `key_to_parcel_ids`:
##   - the key and id Variant types before vs after (String vs StringName)
##   - whether the key order is preserved
##   - whether the semantic map (ordered key:id pairs) is identical
##   - whether the reloaded ids resolve in the reloaded road network
## plus the SaveGame envelope fields the load path could read (created_at, versions).

const TYPE_NAMES := {
	TYPE_NIL: "null", TYPE_BOOL: "bool", TYPE_INT: "int", TYPE_FLOAT: "float",
	TYPE_STRING: "String", TYPE_STRING_NAME: "StringName", TYPE_ARRAY: "Array",
	TYPE_DICTIONARY: "Dictionary",
}


func _ready() -> void:
	print("SAVE-PROBE begin")
	_probe_registry_round_trip()
	_probe_road_provider()
	_probe_envelope()
	print("SAVE-PROBE end")
	get_tree().quit(0)


func _probe_registry_round_trip() -> void:
	var plan := _plan()
	# Exactly the shape CommunityTransaction stores at commit time:
	# `_copy_map()` -> String keys, and the road planner's Array[StringName] values.
	plan.key_to_segment_ids = {
		"g:link:0": [&"seg_1"] as Array[StringName],
		"g:link:1": [&"seg_2"] as Array[StringName],
		"g:loop:0": [&"seg_3", &"seg_4"] as Array[StringName],
	}
	plan.key_to_parcel_ids = {
		"block_fbe87d3e/lot_0": [&"parcel_1"] as Array[StringName],
		"block_fbe87d3e/lot_1": [&"parcel_2"] as Array[StringName],
	}
	var registry := CommunityRegistry.new()
	registry.add(plan)
	var save := registry.save_state()

	var reloaded := CommunityRegistry.new()
	var error := reloaded.load_state(save)
	var stored := reloaded.get_community(&"save_probe")
	print("PROBE registry load error=%d stored=%s" % [error, str(stored != null)])
	if stored == null:
		return
	var pairs := [
		["key_to_segment_ids", plan.key_to_segment_ids, stored.key_to_segment_ids],
		["key_to_parcel_ids", plan.key_to_parcel_ids, stored.key_to_parcel_ids],
	]
	for row in pairs:
		var label: String = row[0]
		var before: Dictionary = row[1]
		var after: Dictionary = row[2]
		print("PROBE %s before_keys=%s after_keys=%s" % [
			label, _key_types(before), _key_types(after),
		])
		print("PROBE %s before_ids=%s after_ids=%s" % [
			label, _id_types(before), _id_types(after),
		])
		print("PROBE %s order_preserved=%s" % [label, str(_ordered_pairs(before) == _ordered_pairs(after))])
		print("PROBE %s semantic_equal=%s var_to_str_equal=%s deep_equal=%s" % [
			label,
			str(_ordered_pairs(before) == _ordered_pairs(after)),
			str(var_to_str(before) == var_to_str(after)),
			str(before == after),
		])
		var first: StringName = _first_key_id(after)
		print("PROBE %s first_key=%s StringName_lookup=%s String_lookup=%s" % [
			label,
			str(first),
			str(after.has(first)),
			str(after.has(String(first))),
		])
	registry.free()
	reloaded.free()


func _probe_road_provider() -> void:
	var network := RoadNetwork.new()
	var state := {
		"nodes": [
			{"id": "node_1", "pos": [0.0, 0.0, 0.0], "segments": ["seg_1"]},
			{"id": "node_2", "pos": [10.0, 0.0, 0.0], "segments": ["seg_1"]},
		],
		"segments": [{
			"id": "seg_1",
			"a": "node_1",
			"b": "node_2",
			"curve": false,
			"points": PackedVector3Array([Vector3.ZERO, Vector3(10.0, 0.0, 0.0)]),
			"profile": {},
			"markings": 1,
			"speed": 50.0,
		}],
	}
	network.apply_state(state)
	var captured := network.capture_state()
	var reloaded := RoadNetwork.new()
	reloaded.apply_state(captured)
	print("PROBE roads segment_preserved=%s node_preserved=%s" % [
		str(reloaded.get_segment(&"seg_1") != null),
		str(reloaded.get_road_node(&"node_1") != null),
	])
	print("PROBE roads captured_segment_id=%s" % str(((captured.get("segments", []) as Array)[0] as Dictionary).get("id", "")))
	network.free()
	reloaded.free()


func _probe_envelope() -> void:
	var game := SaveGame.new()
	game.save_version = SaveGame.CURRENT_SAVE_VERSION
	game.created_at = 1234
	game.sections[&"communities"] = {"version": 1, "plans": [], "drafts": []}
	game.provider_versions[&"communities"] = 1
	print("PROBE envelope created_at=%d version=%d section=%s provider_version=%d" % [
		game.created_at,
		game.save_version,
		str(game.has_section(&"communities")),
		game.get_provider_version(&"communities"),
	])
	print("PROBE envelope created_at_after_new=%d (load path never reads it; SaveService.apply_save uses sections/versions only)" % SaveGame.new().created_at)


func _plan() -> CommunityPlan:
	var plan := CommunityPlan.new()
	plan.id = &"save_probe"
	plan.name = "Save probe"
	var corners := [
		Vector2(0.0, 0.0), Vector2(40.0, 0.0), Vector2(40.0, 40.0), Vector2(0.0, 40.0),
	]
	for index in corners.size():
		var edge := CommunityEdge.new()
		edge.start = corners[index]
		edge.end = corners[(index + 1) % corners.size()]
		plan.edges.append(edge)
	plan.sanitise()
	return plan


func _key_types(map: Dictionary) -> String:
	var seen: Array[String] = []
	for key in map.keys():
		var name: String = str(TYPE_NAMES.get(typeof(key), str(typeof(key))))
		if not seen.has(name):
			seen.append(name)
	return "+".join(seen)


func _id_types(map: Dictionary) -> String:
	var seen: Array[String] = []
	for key in map.keys():
		var values: Variant = map[key]
		if values is Array:
			for value in values as Array:
				var name: String = str(TYPE_NAMES.get(typeof(value), str(typeof(value))))
				if not seen.has(name):
					seen.append(name)
	return "+".join(seen)


func _ordered_pairs(map: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for key in map.keys():
		var ids: Array[String] = []
		for value in map[key] as Array:
			ids.append(str(value))
		out.append("%s=%s" % [str(key), ",".join(ids)])
	return out


func _first_key_id(map: Dictionary) -> StringName:
	for key in map.keys():
		return StringName(str(key))
	return &""
