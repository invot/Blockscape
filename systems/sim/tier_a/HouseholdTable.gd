class_name HouseholdTable
extends RefCounted
## Household records, index-stable like AgentTable. A household is a small
## Resource, never a Node (skills/06 §2): a district of 6 000 agents is a few
## thousand of these, not scene objects.

var count: int = 0
## Next index to hand out when the free list is empty.
var high_water: int = 0

var _rows: Array[Household] = []
var _alive: PackedByteArray = PackedByteArray()
var _free: PackedInt32Array = PackedInt32Array()


func add(household: Household) -> int:
	if household == null:
		return -1
	var index := _take_slot()
	if index < 0:
		return -1
	_rows[index] = household
	_alive[index] = 1
	count += 1
	return index


func _take_slot() -> int:
	if not _free.is_empty():
		var reused := _free[_free.size() - 1]
		_free.remove_at(_free.size() - 1)
		return reused
	var index := _rows.size()
	_rows.append(null)
	_alive.append(0)
	high_water = _rows.size()
	return index


func get_household(index: int) -> Household:
	if not is_alive(index):
		return null
	return _rows[index]


func is_alive(index: int) -> bool:
	return index >= 0 and index < _rows.size() and _alive[index] != 0


func remove(index: int) -> bool:
	if not is_alive(index):
		return false
	_rows[index] = null
	_alive[index] = 0
	count = maxi(count - 1, 0)
	_free.append(index)
	return true


func clear() -> void:
	count = 0
	high_water = 0
	_rows.clear()
	_alive.clear()
	_free.clear()


## Mean sentiment of the household's live members, 0..100. A household with no
## live member answers 50 (neutral): an empty list must not read as "miserable"
## and evict a household that simply lost its last agent to a reload.
func mean_sentiment(table: AgentTable, household_index: int) -> float:
	var household := get_household(household_index)
	if household == null or table == null:
		return 50.0
	var total := 0
	var seen := 0
	for member in household.members:
		if not table.is_alive(member):
			continue
		total += table.sentiment[member]
		seen += 1
	if seen == 0:
		return 50.0
	return float(total) / float(seen)


# --- save contract §5b ------------------------------------------------------

## Each row carries its slot. An agent's `household` column is an index into this
## table, so a load that renumbered the families would point every resident at the
## wrong one (or at nothing) after a single move-out.
func to_rows() -> Array:
	var rows: Array = []
	for index in high_water:
		var household := get_household(index)
		if household != null:
			var row := household.to_row()
			row["index"] = index
			rows.append(row)
	return rows


## Restore from to_rows() into the saved slots, gaps preserved. A row with no
## `index` (an older save) or a colliding one appends, so a load never drops a
## family. Unknown or unusable rows are skipped with a warning; a load never fails
## because one household is unfamiliar (contract §5b).
func load_rows(rows: Array) -> void:
	clear()
	for raw in rows:
		if not (raw is Dictionary):
			push_warning("HouseholdTable.load_rows(): skipping a non-dictionary row.")
			continue
		var row := raw as Dictionary
		var household := Household.from_row(row)
		if household.id == &"":
			push_warning("HouseholdTable.load_rows(): skipping a row with no id.")
			continue
		var restored := _restore_at(int(row.get("index", -1)), household)
		if restored < 0:
			restored = add(household)
		if restored < 0:
			push_warning("HouseholdTable.load_rows(): '%s' could not be restored." % household.id)
			continue
		Ids.observe(household.id)


## Put a household back in its saved slot. -1 when the slot is taken or the index
## is out of any real table, so the caller can fall back to add(). A hand-edited
## save must not make the table grow to its index.
func _restore_at(index: int, household: Household) -> int:
	if household == null or index < 0 or index > AgentTable.MAX_CAPACITY:
		return -1
	while _rows.size() <= index:
		_rows.append(null)
		_alive.append(0)
	if _alive[index] != 0:
		return -1
	_rows[index] = household
	_alive[index] = 1
	count += 1
	high_water = maxi(high_water, index + 1)
	return index
