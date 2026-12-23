class_name BuilderNatureSettings
extends RefCounted
## Plant detail and reduced motion as Settings cards (BM4.4). The environment
## service owns and stores both (BM4.5); neither changes what is planted.

const QUALITY_ID := &"graphics_plant_detail"
const MOTION_ID := &"access_reduced_motion"
const QUALITIES: Array[StringName] = [&"low", &"medium", &"high"]
const QUALITY_LABELS: Array[String] = ["Low", "Medium", "High"]


static func service() -> EnvironmentService:
	return ServiceLocator.get_service(&"environment") as EnvironmentService


static func quality_index() -> int:
	var environment := service()
	var quality: StringName = environment.get_quality() if environment != null else EnvironmentService.DEFAULT_QUALITY
	return maxi(QUALITIES.find(quality), 0)


static func reduced_motion() -> bool:
	var environment := service()
	return environment != null and environment.is_reduced_motion()


static func handles(control_id: StringName) -> bool:
	return control_id == QUALITY_ID or control_id == MOTION_ID


## False for another control, a value of the wrong kind, or no service.
static func apply(control_id: StringName, raw: Variant) -> bool:
	var environment := service()
	if environment == null:
		return false
	if control_id == MOTION_ID and raw is bool:
		environment.set_reduced_motion(raw)
		return true
	if control_id == QUALITY_ID and raw is int and raw >= 0 and raw < QUALITIES.size():
		environment.set_quality(QUALITIES[raw])
		return true
	return false
