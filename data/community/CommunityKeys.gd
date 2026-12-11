class_name CommunityKeys
extends RefCounted
## Deterministic structural keys for plan items (DESIGN.md §6.3).
##
## A generated key must be identical for identical parameters and seed, and must
## survive regeneration: `g:grid:r3:c2` always names the same grid block cell.
## A manual key comes from the plan's monotonic counter (`m:17`) and is never reused,
## which is what lets a pinned edit outlive a re-flow. Neither key is an entity id:
## committed roads and parcels get `core/ids.gd` ids once, at commit.

const GENERATED_PREFIX := "g"
const MANUAL_PREFIX := "m"


## `generated(&"grid", ["r3", "c2"])` -> `&"g:grid:r3:c2"`. Empty parts are dropped;
## a ':' inside a part becomes '_' so a key always splits into exactly its parts.
static func generated(prefix: StringName, parts: Array) -> StringName:
	var tokens: Array[String] = [GENERATED_PREFIX, String(prefix)]
	for part in parts:
		var token := str(part).strip_edges().replace(":", "_")
		if not token.is_empty():
			tokens.append(token)
	return StringName(":".join(tokens))


## A manual key for a zero-based counter value. `manual(17)` -> `&"m:17"`.
static func manual(index: int) -> StringName:
	return StringName("%s:%d" % [MANUAL_PREFIX, maxi(index, 0)])


## The next manual key for `plan`, incrementing its counter first so a key is never
## handed out twice. The counter is saved with the plan, so keys stay monotonic across
## save and load. `plan` is typed Variant to keep this file and CommunityPlan.gd free
## of a class cycle.
static func next_manual_key(plan: Variant) -> StringName:
	if plan == null:
		push_error("CommunityKeys.next_manual_key: plan is null")
		return &""
	var counter: int = int(plan.manual_counter) + 1
	plan.manual_counter = counter
	return manual(counter)


static func is_generated(key: StringName) -> bool:
	return String(key).begins_with(GENERATED_PREFIX + ":")


static func is_manual(key: StringName) -> bool:
	return String(key).begins_with(MANUAL_PREFIX + ":")
