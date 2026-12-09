class_name SaveSchema
extends RefCounted
## What a complete save contains, in load order, and the two rules that decide how a
## section is treated. Data only: SaveService owns the mechanics, this file owns the
## list, so adding or renaming a section does not mean editing the facade.
##
## A rename is still a save-format break: bump SaveGame.CURRENT_SAVE_VERSION and add
## a step to SaveMigration (contract §5b, skills/01 §11).

## Every section a complete 0.1 save has. World geometry first: parcels and buildings
## read the terrain height when they restore their meshes. Providers registered under
## any other id are still saved and loaded, after these, in id order.
const SECTIONS := [
	&"terrain",
	&"roads",
	&"parcels",
	&"buildings",
	&"state",
	&"economy",
	&"clock",
]

## The facades whose is_ready() means "the world behind me exists" (contract §5).
## Only these sections are recorded absent when their provider answers false; a
## readiness flag on any other provider is about something else and must not drop its
## state from a save.
const FACADE_SECTIONS := [&"terrain", &"roads"]

## Late-bound service key for a section whose owner registers as a ServiceLocator
## service. Probed only to tell "the feature is not in this build yet" from "the
## provider was never registered".
const SERVICE_KEYS := {
	&"parcels": &"parcels",
	&"buildings": &"buildings",
}

## Row keys inside a section that carry an entity id. Read only by the post-load
## Ids.observe() sweep, so a provider that forgets to observe cannot hand out a
## loaded id twice.
const ENTITY_ROW_KEYS := [&"parcels", &"nodes", &"segments", &"instances"]


static func is_facade(id: StringName) -> bool:
	return FACADE_SECTIONS.has(id)


## The locator key for a section, or &"" when the section has none.
static func service_key(id: StringName) -> StringName:
	var key: Variant = SERVICE_KEYS.get(id)
	if key == null:
		return &""
	return StringName(str(key))
