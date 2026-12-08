class_name StudioCamera
extends Camera3D
## 3/4 orbit camera for the isolated studio. The cutaway is the near plane, not a
## shader (skills/05 §7): everything closer to the camera than the selected
## floor's ceiling plane is clipped, so the storey below reads from above.

const MIN_PITCH := 0.1396263 ## 8 degrees, keeps look_at off the pole
const MAX_PITCH := 1.3962634 ## 80 degrees
const MIN_DISTANCE := 6.0
const MAX_DISTANCE := 60.0
const BASE_NEAR := 0.1

var target := Vector3(0.0, 1.6, 0.0)
var yaw := 0.6108652 ## 35 degrees
var pitch := 0.4537856 ## 26 degrees
var orbit_distance := 20.0


func _ready() -> void:
	apply()


func orbit(delta_x: float, delta_y: float) -> void:
	yaw = wrapf(yaw - delta_x * 0.01, -PI, PI)
	pitch = clampf(pitch + delta_y * 0.01, MIN_PITCH, MAX_PITCH)
	apply()


func zoom_by(factor: float) -> void:
	orbit_distance = clampf(orbit_distance * factor, MIN_DISTANCE, MAX_DISTANCE)
	apply()


func apply() -> void:
	var offset := Vector3(cos(pitch) * cos(yaw), sin(pitch), cos(pitch) * sin(yaw)) * orbit_distance
	global_position = target + offset
	look_at(target, Vector3.UP)


## `plane_y` is the world height above which geometry is cut away.
func set_cutaway(plane_y: float, enabled: bool) -> void:
	if not enabled:
		near = BASE_NEAR
		return
	var vertical := global_position.y - plane_y
	if vertical <= 0.05:
		near = BASE_NEAR
		return
	var along_view := vertical / maxf(0.001, sin(pitch))
	near = clampf(along_view, BASE_NEAR, orbit_distance * 2.0)
