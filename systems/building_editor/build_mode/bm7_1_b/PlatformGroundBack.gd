extends EditorCommand
## Build mode BM7.1: the ground a building's decks and porches had levelled comes back when
## the building goes. A part of a PropertyTransaction; free, undone with it.

const Grade := preload("res://systems/building_editor/build_mode/bm7_1_b/PlatformGrade.gd")

var blueprint: BuildingBlueprint = null
var footprint := PackedVector2Array()
var terrain: Object = null

var _tokens: Array = []


static func after(instance: BuildingInstance) -> EditorCommand:
	var out := new()
	out.blueprint = instance.blueprint
	out.footprint = instance.get_footprint_world()
	out.terrain = TerrainService
	return out


func _init() -> void:
	super(&"platform_ground_back", 0)


## Never refuses: ground that someone changed since stays as it is.
func execute() -> bool:
	_tokens = Grade.write(terrain, Grade.record_of(blueprint), {}, footprint)
	return true


func undo() -> bool:
	Grade.unwrite(terrain, _tokens)
	return true


func get_description() -> String:
	return "Restore the ground"
