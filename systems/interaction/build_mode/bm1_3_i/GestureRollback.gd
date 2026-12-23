class_name GestureRollback
extends RefCounted
## Takes a held tool stroke back to its press without committing (BM1.3, CR-092).
##
## `armed_before_press` separates a held stroke from a click-move-click draft: a road or
## a lot outline that was already open keeps its points. The planner reports itself armed
## for its whole session, and its `cancel()` walks the Esc cascade, so it goes through the
## session facade instead.

const PLANNER_ID := &"community_planner"


static func roll_back(tool: ToolBase, armed_before_press: bool) -> void:
	if tool == null or not is_instance_valid(tool):
		return
	if tool.tool_id == PLANNER_ID:
		_roll_back_planner()
	elif not armed_before_press and ToolService.get_active_tool() == tool:
		ToolService.cancel()


static func _roll_back_planner() -> void:
	var session: Object = ServiceLocator.get_service(PLANNER_ID)
	if session == null or not session.has_method(&"get_modules"):
		return
	var modules: Array = session.call(&"get_modules")
	for module: Variant in modules:
		if module is Object and (module as Object).has_method(&"get_draft_count") \
				and int((module as Object).call(&"get_draft_count")) > 0:
			return # corners already placed stay
	if session.has_method(&"cancel_gesture"):
		session.call(&"cancel_gesture")
	# A press that has not moved yet is known only to its module.
	for module: Variant in modules:
		if module is Object and (module as Object).has_method(&"is_gesture_open") \
				and bool((module as Object).call(&"is_gesture_open")):
			(module as Object).call(&"cancel")
