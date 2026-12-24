extends PanelContainer
## The measurements of a held gesture, beside the pointer (BM3.3). Reads only the
## gesture dictionary of BM3.1; an empty or unheld one hides it, so a cancelled
## drag leaves nothing behind.

const HEADINGS := {
	&"draw": "Drawing", &"move": "Moving", &"resize": "Resizing", &"raise": "Raising",
	&"pitch": "Roof pitch", &"overhang": "Eaves", &"cut": "Cutting",
	&"attach": "Drawing", &"attach_size": "Resizing", &"attach_move": "Moving",
	&"attach_lift": "Raising", &"attach_access": "Moving the steps",
	&"climber": "Planting", &"prune": "Pruning",
}
const COPY_HEADING := "Copying · the original stays"
## Gestures that carry any of these are measured here rather than in the status line.
const MEASURES: Array[String] = ["delta", "floors_delta", "offset", "pitch", "overhang", "cost_cents", "copy"]

const GAP := 32.0
const EDGE := 8.0

var heading: Label = null
var body: Label = null


func _init() -> void:
	theme_type_variation = &"CardPanel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	add_child(column)
	heading = Label.new()
	heading.theme_type_variation = &"DisplayLabel"
	column.add_child(heading)
	body = Label.new()
	body.theme_type_variation = &"NumericStrong"
	column.add_child(body)


static func measures(gesture: Dictionary) -> bool:
	# Painting and building cell by cell carry the keys too, with nothing to measure.
	return bool(gesture.get("held", false)) and HEADINGS.has(gesture.get("kind", &"")) and MEASURES.any(func(key: String) -> bool: return gesture.has(key))


## `room` is what the side panel leaves free; `taken` is the refusal beside the
## pointer, or empty.
func show_gesture(gesture: Dictionary, room: Vector2, taken: Rect2 = Rect2()) -> void:
	visible = measures(gesture)
	if not visible:
		return
	var copying := bool(gesture.get("copy", false))
	heading.text = COPY_HEADING if copying else str(HEADINGS.get(gesture.get("kind", &""), "Changing"))
	body.text = "\n".join(lines(gesture))
	reset_size()
	position = spot(gesture.get("at", Vector2.ZERO), size, room, taken)


## Beside the pointer on the side away from the middle of the view, where the lot
## being shaped is; on the other side only when that one has no space.
static func spot(at: Vector2, box: Vector2, room: Vector2, taken: Rect2 = Rect2()) -> Vector2:
	var out := Vector2(
		at.x - box.x - GAP if at.x < room.x * 0.5 else at.x + GAP,
		at.y - box.y - GAP if at.y < room.y * 0.5 else at.y + GAP)
	if out.x < EDGE or out.x + box.x > room.x - EDGE:
		out.x = at.x + GAP if out.x < at.x else at.x - box.x - GAP
	if out.y < EDGE or out.y + box.y > room.y - EDGE:
		out.y = at.y + GAP if out.y < at.y else at.y - box.y - GAP
	out = out.clamp(Vector2(EDGE, EDGE), (room - box - Vector2(EDGE, EDGE)).max(Vector2(EDGE, EDGE)))
	if taken.has_area() and taken.intersects(Rect2(out, box)):
		out.y = taken.end.y + 4.0 if taken.end.y + 4.0 + box.y <= room.y - EDGE else taken.position.y - box.y - 4.0
	return out


static func lines(gesture: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var kind: StringName = gesture.get("kind", &"")
	var size: Vector2 = gesture.get("size", Vector2.ZERO)
	var floors := int(gesture.get("floors", 0))
	match kind:
		&"pitch":
			out.append("%d°" % roundi(float(gesture.get("pitch", 0.0))))
		&"overhang":
			out.append("Overhang %.2f m" % float(gesture.get("overhang", 0.0)))
		&"move":
			var offset: Vector2 = gesture.get("offset", Vector2.ZERO)
			out.append("Across %s m  ·  Back %s m" % [signed(offset.x), signed(offset.y)])
		_:
			# A trellis stands up: its second size is how high it is (BM8.4).
			var upright := bool(gesture.get("upright", false))
			if size.x > 0.0 and size.y > 0.0:
				var width := "Width %.1f m" % size.x
				var depth := "%s %.1f m" % ["Height" if upright else "Depth", size.y]
				# A shape being drawn has no size to differ from.
				if gesture.has("delta") and kind != &"draw":
					var delta: Vector2 = gesture["delta"]
					width += " (%s)" % signed(delta.x)
					depth += " (%s)" % signed(delta.y)
				out.append(width)
				out.append(depth)
			if floors > 0 or gesture.has("floors_delta"):
				var storeys := "Storeys %d" % floors
				if gesture.has("floors_delta") and kind != &"draw":
					var change := int(gesture["floors_delta"])
					storeys += " (%s)" % ("±0" if change == 0 else "%+d" % change)
				out.append(storeys)
	if gesture.has("lift_m"):
		out.append("%s %s m" % ["Gap below" if gesture.get("upright", false) else "Floor", signed(float(gesture["lift_m"]))])
	if gesture.has("cost_cents"):
		var cost := "%s %s" % ["Costs" if kind == &"climber" else "Shell", HudFormat.format_money_whole(int(gesture["cost_cents"]))]
		var change := int(gesture.get("cost_delta_cents", 0))
		if change != 0:
			cost += "  (%s%s)" % ["+" if change > 0 else "−", HudFormat.format_money_whole(absi(change))]
		out.append(cost)
	var guides: Array = gesture.get("guides", [])
	if not guides.is_empty():
		out.append("Aligned on %d line%s  ·  Shift releases" % [guides.size(), "" if guides.size() == 1 else "s"])
	return out


## Metres with a sign, so shrinking never reads as growing.
static func signed(metres: float) -> String:
	if absf(metres) < 0.005:
		return "±0"
	return "%s%s" % ["+" if metres > 0.0 else "−", String.num(absf(metres), 2 if absf(fmod(metres * 10.0, 1.0)) > 0.01 else 1)]
