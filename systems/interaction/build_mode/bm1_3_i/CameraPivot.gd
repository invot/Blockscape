class_name CameraPivot
extends RefCounted
## Pure maths for the district camera's pivots (BM1.3). The view is a focus on Y = 0,
## a yaw, a pitch and an eye elevation. These functions answer one question: where must
## the focus sit so that a fixed world point stays on a fixed ray of the camera?

## A ray flatter than this (about 6 degrees) meets the ground too far away to hold.
const MIN_DESCENT := 0.1
const MIN_EYE_ABOVE_ANCHOR := 0.5


static func basis_of(yaw: float, pitch_degrees: float) -> Basis:
	return Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -deg_to_rad(pitch_degrees))


static func eye_offset(yaw: float, pitch_degrees: float, elevation: float) -> Vector3:
	var horizontal := elevation / maxf(tan(deg_to_rad(pitch_degrees)), 0.001)
	return Vector3(sin(yaw) * horizontal, elevation, cos(yaw) * horizontal)


## The focus that puts `anchor` on the camera-local ray `local_ray`, or Vector3.INF
## when that ray does not descend to it.
static func focus_for(
	anchor: Vector3, local_ray: Vector3, yaw: float, pitch_degrees: float, elevation: float
) -> Vector3:
	var ray := basis_of(yaw, pitch_degrees) * local_ray
	if ray.y > -MIN_DESCENT or elevation - anchor.y < MIN_EYE_ABOVE_ANCHOR:
		return Vector3.INF
	var eye := anchor + ray * ((elevation - anchor.y) / ray.y)
	var focus := eye - eye_offset(yaw, pitch_degrees, elevation)
	return Vector3(focus.x, 0.0, focus.z)


## Where `local_ray` meets the plane Y = `height`, or Vector3.INF.
static func plane_point(
	focus: Vector3, local_ray: Vector3, yaw: float, pitch_degrees: float,
	elevation: float, height: float
) -> Vector3:
	var ray := basis_of(yaw, pitch_degrees) * local_ray
	if ray.y > -MIN_DESCENT or elevation - height < MIN_EYE_ABOVE_ANCHOR:
		return Vector3.INF
	var eye := focus + eye_offset(yaw, pitch_degrees, elevation)
	return eye + ray * ((height - eye.y) / ray.y)
