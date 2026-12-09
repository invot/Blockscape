class_name AgentProfile
extends Resource
## Creation template for one citizen: age, income, home and work, plus the four
## sentiment traits. Traits are drawn once from the agent seed (skills/06 §5, §8),
## so a reload reproduces the same person and the same opinion.
##
## The live truth is AgentTable's struct-of-arrays; this Resource is what the
## demand model and a future scenario file hand to it.

@export var display_name: String = ""
@export var age_group: int = ScheduleTable.AgeGroup.ADULT
@export var income_tier: int = 2
@export var home_parcel_index: int = -1
@export var work_parcel_index: int = -1
@export var seed: int = 0
@export var noise_tolerance: float = 0.5
@export var green_affinity: float = 0.5
@export var errand_patience: float = 0.5
@export var commute_patience: float = 0.5


static func make(
	agent_seed: int, age_group_value: int, income_tier_value: int, home: int, work: int
) -> AgentProfile:
	var profile := AgentProfile.new()
	profile.age_group = clampi(
		age_group_value, ScheduleTable.AgeGroup.CHILD, ScheduleTable.AgeGroup.ELDER
	)
	profile.income_tier = clampi(income_tier_value, 0, 4)
	profile.home_parcel_index = home
	profile.work_parcel_index = work
	profile.roll_traits(agent_seed)
	return profile


## The four traits for a seed, in a fixed draw order. The seed is already in the
## save, so a consumer (lane S3) can read the traits without four more columns and
## still get the same person after a reload. Appending a trait is safe; inserting
## one in the middle would shift every existing agent's values.
static func traits_for_seed(agent_seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = agent_seed
	return {
		"noise_tolerance": rng.randf(),
		"green_affinity": rng.randf(),
		"errand_patience": rng.randf(),
		"commute_patience": rng.randf(),
	}


## Copy the seeded traits onto this profile.
func roll_traits(agent_seed: int) -> void:
	seed = agent_seed
	var traits := traits_for_seed(agent_seed)
	noise_tolerance = float(traits["noise_tolerance"])
	green_affinity = float(traits["green_affinity"])
	errand_patience = float(traits["errand_patience"])
	commute_patience = float(traits["commute_patience"])


func get_age_group() -> int:
	return age_group


func get_income_tier() -> int:
	return income_tier


func has_workplace() -> bool:
	return work_parcel_index >= 0
