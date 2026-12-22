class_name TerrainCommand
extends EditorCommand
## One terrain stroke, reversible to the byte (skills/02-terrain.md §3).
##
## The tool applies the stroke live, so execute() is idempotent: it re-applies the
## recorded after-bytes and charges the recorded cents. undo() restores the
## before-bytes and refunds exactly what was charged — no delta replay, no rounding.

var canvas: TerrainCanvas
var pixel_rect: Rect2i = Rect2i()
var before_bytes := PackedByteArray()
var after_bytes := PackedByteArray()
var moved_m3: float = 0.0
var before_cover := PackedByteArray()
var after_cover := PackedByteArray()


func _init(
	p_canvas: TerrainCanvas = null,
	p_rect: Rect2i = Rect2i(),
	p_before: PackedByteArray = PackedByteArray(),
	p_after: PackedByteArray = PackedByteArray(),
	p_cost_cents: int = 0
) -> void:
	super(&"terrain", p_cost_cents)
	canvas = p_canvas
	pixel_rect = p_rect
	before_bytes = p_before
	after_bytes = p_after


func execute() -> bool:
	if canvas == null or not is_instance_valid(canvas):
		return false
	if before_bytes.size() != after_bytes.size() or before_bytes.is_empty():
		return false
	if cost_cents < 0 and not EconomyManager.can_afford(-cost_cents):
		EventBus.toast.emit(
			2,
			"Not enough funds: terrain grading needs %s." % EconomyManager.format_cents(-cost_cents)
		)
		return false

	if before_bytes != after_bytes:
		canvas.set_region_bytes(pixel_rect, after_bytes)
	canvas.restore_cover(pixel_rect, after_cover)
	_apply_cost()
	return true


func undo() -> bool:
	if canvas == null or not is_instance_valid(canvas):
		return false
	if before_bytes.size() != after_bytes.size() or before_bytes.is_empty():
		return false

	if before_bytes != after_bytes:
		canvas.set_region_bytes(pixel_rect, before_bytes)
	canvas.restore_cover(pixel_rect, before_cover)
	_reverse_cost()
	return true


func get_description() -> String:
	if moved_m3 <= 0.0:
		return "Terrain edit"
	return "Terrain edit (%.1f m³)" % moved_m3


## A stroke is one command, not one per tick, so there is nothing to merge.
func can_merge_with(_other: EditorCommand) -> bool:
	return false


func to_dict() -> Dictionary:
	return {
		"type": "terrain",
		"cost_cents": cost_cents,
		"rect": [pixel_rect.position.x, pixel_rect.position.y, pixel_rect.size.x, pixel_rect.size.y],
		"before": before_bytes,
		"after": after_bytes,
		"before_cover": before_cover,
		"after_cover": after_cover,
		"moved_m3": moved_m3,
	}


## cost_cents is signed: < 0 spends, > 0 refunds (contract §4).
func _apply_cost() -> void:
	if cost_cents < 0:
		EconomyManager.deduct(-cost_cents, "terrain grading")
	elif cost_cents > 0:
		EconomyManager.credit(cost_cents, "terrain grading refund")


func _reverse_cost() -> void:
	if cost_cents < 0:
		EconomyManager.credit(-cost_cents, "terrain grading refund")
	elif cost_cents > 0:
		EconomyManager.deduct(cost_cents, "terrain grading refund reversed")
