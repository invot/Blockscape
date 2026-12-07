extends Node
## Terrain facade — Wave 0 STUB. Flat at y = 0, analytic ray/plane hit, no mesh.
## Lane T replaces the bodies behind these signatures in P1.1.
## Contract: skills/01-architecture-contracts.md §5.

const STUB_HEIGHT := 0.0


func is_ready() -> bool:
	return false


func get_height_at(_x: float, _z: float) -> float:
	return STUB_HEIGHT


func get_normal_at(_x: float, _z: float) -> Vector3:
	return Vector3.UP


## Never awaits. Origin/direction in world space; direction should be normalised.
func raycast_ground(origin: Vector3, direction: Vector3, max_distance: float = 2000.0) -> Dictionary:
	var miss := {"hit": false, "position": origin, "normal": Vector3.UP}
	if absf(direction.y) <= 0.000001:
		return miss
	var distance := -origin.y / direction.y
	if distance < 0.0 or distance > max_distance:
		return miss
	return {"hit": true, "position": origin + direction * distance, "normal": Vector3.UP}


## Row-major samples starting at rect.position, inclusive of both far edges.
## 4 x 4 at 1 m -> 5 x 5 = 25 zeros.
func sample_height_grid(rect: Rect2, step: float) -> PackedFloat32Array:
	if step <= 0.0:
		push_error("TerrainService.sample_height_grid(): step must be > 0.")
		return PackedFloat32Array()
	var columns := int(floor(maxf(rect.size.x, 0.0) / step)) + 1
	var rows := int(floor(maxf(rect.size.y, 0.0) / step)) + 1
	var samples := PackedFloat32Array()
	samples.resize(columns * rows)
	samples.fill(STUB_HEIGHT)
	return samples


func get_revision() -> int:
	return 0
