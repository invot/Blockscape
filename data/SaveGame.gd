class_name SaveGame
extends Resource
## One player save, as a `.res` Resource (ADR-009). SaveService writes it with
## ResourceSaver; nothing here is JSON.
##
## `sections` is keyed by the provider id a system registered with SaveService
## (`&"terrain"`, `&"parcels"`, …) and holds exactly the Dictionary that provider's
## `save_state()` returned — this file never names a system's fields.
##
## `absent` is the part that makes a save honest: a section whose provider did not
## exist when the player saved is listed here, not written as `{}`. After reload,
## "the feature was not built yet" and "the feature existed and was empty" are
## different facts, and only the file can tell them apart (contract §5b).
##
## The file-format version is this class's business (CR-005): SaveService reads
## CURRENT_SAVE_VERSION and SaveMigration upgrades older files step by step.

## 1 = P0.1's shape (sections only). 2 = adds the district header, `absent` and
## per-provider `provider_versions`. A rename of a section key is a version bump,
## never an in-place edit.
const CURRENT_SAVE_VERSION := 2

@export var save_version: int = CURRENT_SAVE_VERSION
## Unix seconds (Time.get_unix_time_from_system), 0 when unknown. Not a float:
## DisplayFormat/callers can localise it.
@export var created_at: int = 0
## The engine that wrote the file, for triage only. Never parsed.
@export var build_label: String = ""

# --- district header --------------------------------------------------------
# Copied from GameState when the save is written. The `state` section is still the
# authority on load; this header exists so a save list can be drawn without
# loading and applying a whole district.

@export var district_name: String = ""
@export var scenario_id: StringName = &""
@export var founded_year: int = 0

# --- payload ----------------------------------------------------------------

@export var sections: Dictionary = {}            ## StringName -> Dictionary
@export var absent: Array[StringName] = []       ## expected sections with no provider
@export var provider_versions: Dictionary = {}   ## StringName -> int (get_save_version())


func has_section(id: StringName) -> bool:
	return sections.has(id)


## The section's dictionary, or {} when the save did not record one. A caller that
## needs to tell "absent" from "empty" asks was_absent() as well.
func get_section(id: StringName) -> Dictionary:
	var value: Variant = sections.get(id)
	if value is Dictionary:
		return value as Dictionary
	return {}


func was_absent(id: StringName) -> bool:
	return absent.has(id)


func get_provider_version(id: StringName) -> int:
	return int(provider_versions.get(id, 0))
