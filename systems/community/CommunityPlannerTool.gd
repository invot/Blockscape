class_name CommunityPlannerTool
extends ToolBase
## The planner as one tool behind `ToolService` (DESIGN.md §3, skills/01 §6).
##
## `tool_id = &"community_planner"`. It owns no state: pointer, options, quote and
## cancel all forward to the session. The HUD renders the session's snapshot; the
## tool exists so the planner participates in the generic tool surface and in
## `ToolService.cancel()` (Esc).

var session: CommunityPlannerSession = null


func _init(session_ref: CommunityPlannerSession = null) -> void:
	tool_id = &"community_planner"
	display_name = "Plan community"
	icon_name = &"community_planner"
	session = session_ref


func activate() -> void:
	if session != null:
		session.set_active(true)


func deactivate() -> void:
	if session != null:
		session.set_active(false)


func handle_pointer(event: InputEvent, ground_hit: Dictionary) -> bool:
	if session == null:
		return false
	return session.handle_pointer(event, ground_hit)


func get_option_specs() -> Array[ToolOption]:
	if session == null:
		return []
	return session.get_option_specs()


func set_option(id: StringName, value: Variant) -> void:
	if session != null:
		session.set_option(id, value)


func get_cost_preview() -> Dictionary:
	if session == null:
		return {"items": [], "total_cents": 0}
	return session.get_cost_preview()


func cancel() -> void:
	if session != null:
		session.cancel()


## Esc belongs to the planner while it is open. `InteractionController._escape()`
## routes to `ToolService.cancel()` when a tool is armed and otherwise deactivates
## it, so reporting "armed" for the whole session is what lets Esc run the
## gesture -> step -> discard -> close cascade instead of closing on the first press.
func is_armed() -> bool:
	return session != null and session.is_active()
