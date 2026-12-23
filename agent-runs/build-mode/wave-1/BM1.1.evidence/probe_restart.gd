extends SceneTree
## Run twice with the same APPDATA: `-- write`, then `-- read`. Proves that a draft put
## from _exit_tree after quit() is on disk and found by the next process.

class Editor extends Node:
	func _exit_tree() -> void:
		var drafts: Object = root_service()
		var ok: bool = drafts.put(&"blocks", "lot:parcel_1", {"step": 7}, "base")
		print("PROBE put from _exit_tree: ", ok)

	func root_service() -> Object:
		return get_node("/root/ServiceLocator").get_service(&"build_drafts")


func _initialize() -> void:
	await process_frame
	var state := root.get_node("GameState")
	var saves := root.get_node("SaveService")
	if OS.get_cmdline_user_args().has("write"):
		state.set_scenario(&"sandbox")
		print("PROBE save: ", saves.save_slot(&"probe"), " uid ", state.district_uid)
		root.add_child(Editor.new())
	else:
		var drafts: Object = root.get_node("ServiceLocator").get_service(&"build_drafts")
		print("PROBE before load: ", drafts.fetch(&"blocks", "lot:parcel_1"))
		print("PROBE load: ", saves.load_slot(&"probe"), " uid ", state.district_uid)
		print("PROBE after load: ", drafts.fetch(&"blocks", "lot:parcel_1"))
	quit()
