class_name AgentInspector
extends RefCounted
## Inspectable proxy for one citizen (contract §7). The HUD never reads AgentTable
## directly, so a card holds a proxy: the front table, the household table, the
## index and the id the card was opened on. If the slot is recycled, `is_valid()`
## answers false and the card degrades instead of showing a stranger's data.
##
## SimService.get_inspectable() binds the proxy to the service, and every read
## resolves the current front table: the Tier A step swaps buffers, so a proxy that
## kept the table it was built with would read the worker's back buffer.
## `setup()` keeps a static snapshot for a test or a replay with no service.
##
## Rows carry an index, not a parcel name: ParcelManager has no lot names in 0.1.
## P4.3's CitizenCard renders these rows and the opinion chips it owns.

var _table: AgentTable
var _households: HouseholdTable
var _service: SimService = null
var _index: int = -1
var _agent_id: StringName = &""


## Bind to the live service. Every read resolves its current front table.
func setup_live(service: SimService, agent_index: int) -> void:
	_service = service
	_table = null
	_households = null
	_index = agent_index
	_capture_id()


## Bind to explicit tables: a snapshot that never re-resolves.
func setup(table: AgentTable, households: HouseholdTable, agent_index: int) -> void:
	_service = null
	_table = table
	_households = households
	_index = agent_index
	_capture_id()


func _capture_id() -> void:
	_agent_id = &""
	var table := _current_table()
	if table != null and table.is_alive(_index):
		_agent_id = StringName(table.id[_index])


## The table a read must use: the service's front buffer, else the snapshot.
func _current_table() -> AgentTable:
	if _service != null and is_instance_valid(_service):
		return _service.get_table()
	return _table


func is_valid() -> bool:
	var table := _current_table()
	if table == null or not table.is_alive(_index):
		return false
	return StringName(table.id[_index]) == _agent_id


func get_agent_index() -> int:
	return _index


func get_agent_id() -> StringName:
	return _agent_id


## Plan position for the follow camera; Vector2.ZERO when the slot is gone.
func get_plan_position() -> Vector2:
	if not is_valid():
		return Vector2.ZERO
	return _current_table().get_plan_position(_index)


func get_inspect_kind() -> StringName:
	return &"citizen"


func get_inspect_title() -> String:
	if _agent_id == &"":
		return "Citizen"
	if not is_valid():
		return "Citizen (gone)"
	return "Citizen %s" % String(_agent_id)


func get_inspect_rows() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if not is_valid():
		rows.append({"label": "Status", "value": "No longer here", "tone": 0})
		return rows
	var table := _current_table()
	var age := int(table.age_group[_index])
	var activity := int(table.state[_index])
	var score := int(table.sentiment[_index])
	rows.append({
		"label": "Age",
		"value": ScheduleTable.age_group_name(age),
		"tone": 0,
	})
	rows.append({
		"label": "Household",
		"value": _household_label(table),
		"tone": 0,
	})
	rows.append({
		"label": "Home",
		"value": _parcel_label(int(table.home_parcel[_index])),
		"tone": 0,
	})
	rows.append({
		"label": "Workplace" if age == ScheduleTable.AgeGroup.ADULT else "School",
		"value": _parcel_label(int(table.work_parcel[_index])),
		"tone": 0,
	})
	rows.append({
		"label": "Activity",
		"value": ScheduleTable.state_name(activity),
		"tone": 0,
	})
	rows.append({
		"label": "Mood",
		"value": "%d / 100" % score,
		"tone": _mood_tone(score),
	})
	return rows


func get_inspect_actions() -> Array[Dictionary]:
	var actions: Array[Dictionary] = []
	if not is_valid():
		return actions
	var table := _current_table()
	actions.append({"id": &"follow", "label": "Follow"})
	actions.append({"id": &"locate_home", "label": "Locate home"})
	if int(table.work_parcel[_index]) != AgentTable.NO_PARCEL:
		actions.append({"id": &"inspect_workplace", "label": "Inspect workplace"})
	return actions


static func _mood_tone(score: int) -> int:
	if score < 25:
		return 3
	if score < 45:
		return 2
	if score >= 70:
		return 1
	return 0


func _household_label(table: AgentTable) -> String:
	var household_index := int(table.household[_index])
	if _service != null and is_instance_valid(_service):
		var row := _service.get_household_row(household_index)
		var id := str(row.get("id", ""))
		return id if id != "" else "none"
	if _households == null:
		return "none"
	var household := _households.get_household(household_index)
	if household == null:
		return "none"
	return String(household.id)


func _parcel_label(parcel_index: int) -> String:
	if parcel_index == AgentTable.NO_PARCEL:
		return "none"
	return "Parcel #%d" % parcel_index
