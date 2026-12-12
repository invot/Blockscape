extends "res://tests/TestCase.gd"
## HUD v2 HV1.4: the top tool strip replaces the floating cursor toolbar. Select, Sample
## and Bulldoze arm in every authoring mode through `tool:<id>` on EventBus, and the tool
## options bar docks above HUDRoot.get_tool_bar_anchor() (old placement without it).

const AUTHORING: Array[int] = [
	GameState.Mode.BUILD, GameState.Mode.COMMUNITY, GameState.Mode.LANDSCAPE,
]
const TOOLS: Array[StringName] = [&"select", &"eyedropper", &"demolish"]


## A HUD stand-in that exposes only the anchor method.
class FakeHud:
	extends Control
	var anchor := Rect2(300, 700, 900, 0)

	func get_tool_bar_anchor() -> Rect2:
		return anchor


func test_the_cursor_toolbar_is_not_mounted() -> void:
	var source := FileAccess.get_file_as_string("res://systems/interaction/InteractionRoot.gd")
	var install := source.substr(source.find("func _install_ui"))
	install = install.substr(0, install.find("\nfunc ", 5))
	check_false(install.contains("SCENE_CURSOR_TOOLBAR"), "_install_ui no longer mounts the cursor toolbar")
	check_true(install.contains("SCENE_TOOL_OPTIONS"), "it still mounts the options bar")


func test_each_tool_arms_in_each_authoring_mode() -> void:
	var root := get_tree_root()
	if root == null:
		return
	var interaction := InteractionRoot.new()
	root.add_child(interaction)
	for mode in AUTHORING:
		GameState.set_mode(mode)
		for id in TOOLS:
			ToolService.deactivate()
			EventBus.action_requested.emit(StringName("tool:" + String(id)), null)
			var active := ToolService.get_active_tool()
			check_true(
				active != null and active.tool_id == id,
				"%s arms in %s" % [id, GameState.get_mode_name()]
			)
	ToolService.deactivate()
	GameState.set_mode(GameState.Mode.COMMUNITY)
	interaction.free()


func test_the_options_bar_docks_above_the_anchor() -> void:
	var root := get_tree_root()
	if root == null:
		return
	var hud := FakeHud.new()
	hud.size = Vector2(1600, 900)
	root.add_child(hud)
	var packed := load("res://ui/ToolOptionsBar.tscn") as PackedScene
	var bar := packed.instantiate() as ToolOptionsBar
	hud.add_child(bar)
	bar.visible = true
	bar._place()
	var rect := bar.get_bar_rect()
	check_almost(rect.end.y, 700.0 - ToolOptionsBar.DOCK_GAP, 1.0, "the bar's bottom sits above the anchor")
	check_almost(rect.position.x, 300.0 + ToolOptionsBar.DOCK_GAP, 1.0, "aligned to the anchor's left")
	check_almost(rect.size.x, 900.0 - 2.0 * ToolOptionsBar.DOCK_GAP, 1.0, "spanning the anchor's width")
	hud.anchor = Rect2(300, 600, 900, 156)
	bar._process(0.0)
	check_almost(bar.get_bar_rect().end.y, 600.0 - ToolOptionsBar.DOCK_GAP, 1.0, "a moved anchor re-docks the bar")
	bar.free()
	hud.free()


func test_without_the_anchor_the_old_placement_holds() -> void:
	var root := get_tree_root()
	if root == null:
		return
	var host := Control.new()
	host.size = Vector2(1600, 900)
	root.add_child(host)
	var packed := load("res://ui/ToolOptionsBar.tscn") as PackedScene
	var bar := packed.instantiate() as ToolOptionsBar
	host.add_child(bar)
	bar.visible = true
	bar._place()
	var rect := bar.get_bar_rect()
	check_almost(rect.position.x, ToolOptionsBar.EDGE, 1.0, "the old left edge")
	check_almost(rect.end.y, 900.0 - ToolOptionsBar.BOTTOM_OFFSET, 1.0, "the old fallback floor")
	bar.free()
	host.free()
