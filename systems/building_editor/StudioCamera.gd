class_name StudioCamera
extends Camera3D
## 3/4 orbit camera for the isolated studio. The cutaway is the near plane, not a
## shader (skills/05 §7): everything closer to the camera than the selected
## floor's ceiling plane is clipped, so the storey below reads from above.
##
## BC1.3 adds the view maths the Studio router needs: a SubViewport-local ray to the
## selected story plane, an anchor-preserving wheel zoom, a screen-space pan,
## framing, and the top/oblique presets. orbit(), zoom_by(), apply() and
## set_cutaway() keep their old meaning, so BuildingStudio's existing call path is
## unchanged.

const MIN_PITCH := 0.1396263 ## 8 degrees, keeps look_at off the pole
const MAX_PITCH := 1.3962634 ## 80 degrees
const MIN_DISTANCE := 6.0
## Far enough to frame the largest lot preset (200 x 250 ft = 61 x 76 m) plus a
## 20-storey shell. The SubViewport far plane is 500 m, so 400 still renders.
const MAX_DISTANCE := 400.0
const BASE_NEAR := 0.1
## A ray this close to horizontal cannot meet the story plane.
const PARALLEL_EPSILON := 1e-6
## Used only when the camera sits outside any viewport (unit fixtures).
const FALLBACK_VIEW_SIZE := Vector2(1280.0, 720.0)
## Framing leaves this much room around the bounds so handles are not clipped.
const FRAME_MARGIN := 1.12
## The rig's nearest-plan pitch: an 80-degree high view, not an exact 90-degree
## plan, because look_at cannot use the pole.
const TOP_VIEW_PITCH := MAX_PITCH
const OBLIQUE_YAW := 0.6108652 ## 35 degrees, the default 3/4 heading
const OBLIQUE_PITCH := 0.4537856 ## 26 degrees, the default 3/4 elevation

var target := Vector3(0.0, 1.6, 0.0)
var yaw := 0.6108652 ## 35 degrees
var pitch := 0.4537856 ## 26 degrees
var orbit_distance := 20.0

var _cutaway_enabled := false
var _cutaway_y := 0.0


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
	_update_near_plane()


## `plane_y` is the world height above which geometry is cut away.
func set_cutaway(plane_y: float, enabled: bool) -> void:
	_cutaway_y = plane_y
	_cutaway_enabled = enabled
	_update_near_plane()


## The SubViewport's own size: projection and pan maths must use the render
## target, not the window the container happens to stretch into.
func get_view_size() -> Vector2:
	if not is_inside_tree():
		return FALLBACK_VIEW_SIZE
	var viewport := get_viewport()
	if viewport == null:
		return FALLBACK_VIEW_SIZE
	var size := viewport.get_visible_rect().size
	if size.x <= 0.0 or size.y <= 0.0:
		return FALLBACK_VIEW_SIZE
	return size


## Map a point in the Studio SubViewport's local pixels to the story plane
## `plane_y`, with the camera that actually renders that SubViewport.
## Keys: hit, position, plane, distance, normal, plane_y, reason.
## reason is &"" on a hit, &"no_viewport"|&"invalid_ray"|&"parallel"|&"behind" otherwise.
func screen_to_plane(viewport_pos: Vector2, plane_y: float) -> Dictionary:
	if not is_inside_tree() or get_viewport() == null:
		return _no_hit(&"no_viewport", plane_y)
	var origin := project_ray_origin(viewport_pos)
	var direction := project_ray_normal(viewport_pos)
	return ray_plane_hit(origin, direction, plane_y)


## Analytic ray/plane intersection. A parallel ray and a plane behind the ray
## origin both return hit = false; the caller never has to special-case them.
func ray_plane_hit(origin: Vector3, direction: Vector3, plane_y: float) -> Dictionary:
	if not origin.is_finite() or not direction.is_finite():
		return _no_hit(&"invalid_ray", plane_y)
	var length_squared := direction.length_squared()
	if length_squared < PARALLEL_EPSILON:
		return _no_hit(&"invalid_ray", plane_y)
	var ray := direction / sqrt(length_squared)
	if absf(ray.y) < PARALLEL_EPSILON:
		return _no_hit(&"parallel", plane_y)
	var distance := (plane_y - origin.y) / ray.y
	if not is_finite(distance) or distance <= 0.0:
		return _no_hit(&"behind", plane_y)
	var position := origin + ray * distance
	return {
		"hit": true,
		"position": position,
		"plane": Vector2(position.x, position.z),
		"distance": distance,
		"normal": Vector3.UP,
		"plane_y": plane_y,
		"reason": &"",
	}


## Wheel zoom that keeps the story-plane point under the cursor fixed. The target
## slides by the measured error, so the anchor is exact rather than approximate.
## Returns true when the distance changed (a clamped wheel is a no-op).
func zoom_by_at(factor: float, viewport_pos: Vector2, plane_y: float) -> bool:
	if not is_finite(factor) or factor <= 0.0:
		return false
	var anchor := screen_to_plane(viewport_pos, plane_y)
	var previous := orbit_distance
	zoom_by(factor)
	if is_equal_approx(previous, orbit_distance):
		return false
	if not bool(anchor.get("hit", false)):
		return true
	for _iteration in 2:
		var current := screen_to_plane(viewport_pos, plane_y)
		if not bool(current.get("hit", false)):
			break
		var shift: Vector3 = anchor["position"] - current["position"]
		target.x += shift.x
		target.z += shift.z
		apply()
	return true


## Right-drag pan: the content follows the cursor, one pixel at the target stays
## one pixel on screen. Returns true when the target moved.
func pan_by_screen(delta: Vector2) -> bool:
	if not delta.is_finite() or delta.is_zero_approx():
		return false
	var scale := 2.0 * orbit_distance * tan(deg_to_rad(fov) * 0.5) / maxf(get_view_size().y, 1.0)
	target -= _flat_right() * delta.x * scale
	target += _flat_forward() * delta.y * scale
	apply()
	return true


## Centre on a world AABB and pull back until its full diagonal fits the view.
func frame_aabb(bounds: AABB) -> void:
	if bounds.size.is_zero_approx():
		target = bounds.position
		apply()
		return
	target = bounds.get_center()
	orbit_distance = clampf(_fit_distance(bounds.size.length() * 0.5), MIN_DISTANCE, MAX_DISTANCE)
	apply()


## Frame a plan rectangle at the current target height.
func frame_rect(rect: Rect2) -> void:
	frame_aabb(AABB(
		Vector3(rect.position.x, target.y, rect.position.y),
		Vector3(rect.size.x, 0.0, rect.size.y)
	))


## Frame an arbitrary point cloud (a draft's vertices, handles, a selection).
func frame_points(points: PackedVector3Array) -> void:
	if points.is_empty():
		return
	var bounds := AABB(points[0], Vector3.ZERO)
	for point in points:
		bounds = bounds.expand(point)
	frame_aabb(bounds)


## Near-plan view: the strongest pitch the orbit rig allows, same heading.
func top_view() -> void:
	pitch = TOP_VIEW_PITCH
	apply()


## The default 3/4 view, same target and distance.
func oblique_view() -> void:
	yaw = OBLIQUE_YAW
	pitch = OBLIQUE_PITCH
	apply()


## Set the whole orbit at once (restore, tests, a named view).
func set_orbit(new_target: Vector3, new_yaw: float, new_pitch: float, new_distance: float) -> void:
	target = new_target
	yaw = wrapf(new_yaw, -PI, PI)
	pitch = clampf(new_pitch, MIN_PITCH, MAX_PITCH)
	orbit_distance = clampf(new_distance, MIN_DISTANCE, MAX_DISTANCE)
	apply()


func _fit_distance(radius: float) -> float:
	var view := get_view_size()
	var aspect := view.x / maxf(view.y, 1.0)
	var half_vertical := deg_to_rad(fov) * 0.5
	var half_horizontal := atan(tan(half_vertical) * aspect)
	var half := minf(half_vertical, half_horizontal)
	return maxf(radius, 0.1) * FRAME_MARGIN / maxf(sin(half), 0.001)


func _flat_right() -> Vector3:
	var right := global_transform.basis.x
	right.y = 0.0
	if right.length_squared() < 0.0001:
		return Vector3.RIGHT
	return right.normalized()


func _flat_forward() -> Vector3:
	var forward := -global_transform.basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.0001:
		return Vector3.FORWARD
	return forward.normalized()


func _update_near_plane() -> void:
	if not _cutaway_enabled:
		near = BASE_NEAR
		return
	var vertical := global_position.y - _cutaway_y
	if vertical <= 0.05:
		near = BASE_NEAR
		return
	var along_view := vertical / maxf(0.001, sin(pitch))
	near = clampf(along_view, BASE_NEAR, minf(orbit_distance * 2.0, far * 0.9))


func _no_hit(reason: StringName, plane_y: float) -> Dictionary:
	return {
		"hit": false,
		"position": Vector3.ZERO,
		"plane": Vector2.ZERO,
		"distance": 0.0,
		"normal": Vector3.UP,
		"plane_y": plane_y,
		"reason": reason,
	}
