extends Node
## District bounds and snapping. Contract §8: snap ∈ {0.25, 0.5, 1, 2, 5} m,
## angle snap ∈ {45°, 90°, free}; default 1 m and 45°.
## Emits a local signal only — the grid toggle is HUD-local, not a cross-lane event.

signal grid_changed(enabled: bool, increment: float, angle_snap_deg: float)

const DISTRICT_BOUNDS := Rect2(-200.0, -200.0, 400.0, 400.0)
const SNAP_INCREMENTS := [0.25, 0.5, 1.0, 2.0, 5.0]
const ANGLE_SNAPS := [45.0, 90.0, 0.0] ## 0 = free
const DEFAULT_INCREMENT := 1.0
const DEFAULT_ANGLE_SNAP := 45.0

signal district_changed

var auto_gardens := true
var district_size := 400
var biome := "meadow"
var border := "road"
var lot_size := Vector2.ZERO

func configure_district(settings: Dictionary) -> void:
	auto_gardens = bool(settings.get("gardens", true))
	district_size = clampi(int(settings.get("scale", 1)), 1, 4) * 400
	biome = str(settings.get("biome", "meadow"))
	border = str(settings.get("border", "road"))
	var lot: Variant = settings.get("lot", Vector2.ZERO)
	lot_size = lot if lot is Vector2 and lot in [Vector2(12, 20), Vector2(18, 28), Vector2(26, 36)] else Vector2.ZERO
	district_changed.emit()


func district_settings() -> Dictionary:
	var settings := {"scale": district_size / 400, "biome": biome, "border": border, "lot": lot_size}
	if not auto_gardens:
		settings["gardens"] = false
	return settings


var snap_increment: float = DEFAULT_INCREMENT
var angle_snap_deg: float = DEFAULT_ANGLE_SNAP
var grid_enabled: bool = true

## Alias used by skills/04 (zone vertex snapping) and skills/03.
var grid_snap_increment: float:
	get:
		return snap_increment
	set(value):
		set_snap_increment(value)


func reset() -> void:
	snap_increment = DEFAULT_INCREMENT
	angle_snap_deg = DEFAULT_ANGLE_SNAP
	grid_enabled = true


func get_bounds() -> Rect2:
	var span := Vector2.ONE * district_size
	return Rect2(-span * 0.5, span)


## Inclusive of the district edge. Rect2.has_point() excludes the right/bottom
## edges by convention, which would reject x = +200 that clamp_to_bounds() allows.
func is_in_bounds(point: Vector2) -> bool:
	var bounds := get_bounds()
	return (
		point.x >= bounds.position.x and point.x <= bounds.end.x
		and point.y >= bounds.position.y and point.y <= bounds.end.y
	)


func clamp_to_bounds(point: Vector2) -> Vector2:
	return Vector2(
		clampf(point.x, get_bounds().position.x, get_bounds().end.x),
		clampf(point.y, get_bounds().position.y, get_bounds().end.y)
	)


func snap_position(point: Vector2) -> Vector2:
	if not grid_enabled:
		return point
	return point.snapped(Vector2(snap_increment, snap_increment))


## Alias kept for the interaction/road skills.
func snap_xz(point: Vector2) -> Vector2:
	return snap_position(point)


func snap_angle(radians: float) -> float:
	if angle_snap_deg <= 0.0:
		return radians
	var step := deg_to_rad(angle_snap_deg)
	return roundf(radians / step) * step


func set_snap_increment(value: float) -> void:
	if not SNAP_INCREMENTS.has(value):
		push_warning("GridManager: %s m is not a legal snap increment; ignored." % value)
		return
	if is_equal_approx(value, snap_increment):
		return
	snap_increment = value
	_emit_changed()


func set_angle_snap(degrees: float) -> void:
	if not ANGLE_SNAPS.has(degrees):
		push_warning("GridManager: %s° is not a legal angle snap; ignored." % degrees)
		return
	if is_equal_approx(degrees, angle_snap_deg):
		return
	angle_snap_deg = degrees
	_emit_changed()


func toggle_grid() -> void:
	grid_enabled = not grid_enabled
	_emit_changed()


func _emit_changed() -> void:
	grid_changed.emit(grid_enabled, snap_increment, angle_snap_deg)
