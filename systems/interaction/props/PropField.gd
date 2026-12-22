class_name PropField
extends Node3D
## Every placed prop in the district: data first, one MultiMeshInstance3D per prop
## type to draw it (skills/00 §4 — nodes are expensive, transforms are not).
##
## Records are primitive Dictionaries so `save_state()` obeys contract §5b without
## a Resource reference. The per-parcel count the placement cap needs is derived
## from those records on demand; a prop remembers the lot it was placed in, so a
## later rezone cannot silently move it between caps.

signal props_changed()

const SAVE_KEY := &"props"
const SAVE_VERSION := 1
const PICK_RADIUS_SCALE := 1.35

var display_root: Node3D = null

var _records: Dictionary = {} ## StringName -> Dictionary
var _order: Array[StringName] = []
var _instances: Dictionary = {} ## StringName (entry id) -> MultiMeshInstance3D


## Register the save provider and draw into `display`. Called by InteractionRoot
## (production) and by tests with a container they own. Safe twice.
func setup(p_display_root: Node3D = null) -> void:
	if p_display_root != null and is_instance_valid(p_display_root):
		display_root = p_display_root
	if display_root == null or not is_instance_valid(display_root):
		display_root = self
	SaveService.register_provider(SAVE_KEY, self)
	_rebuild_all()


func _exit_tree() -> void:
	SaveService.unregister_provider(SAVE_KEY)


# --- reads ------------------------------------------------------------------

func get_count() -> int:
	return _order.size()


func has_prop(prop_id: StringName) -> bool:
	return _records.has(prop_id)


func get_record(prop_id: StringName) -> Dictionary:
	var record: Variant = _records.get(prop_id)
	return (record as Dictionary).duplicate(true) if record != null else {}


## Every prop whose centre lies inside `polygon`, for the Demolish tool's marquee.
func handles_in_polygon(polygon: PackedVector2Array) -> Array[PropHandle]:
	var out: Array[PropHandle] = []
	if polygon.size() < 3:
		return out
	for prop_id in _order:
		var record: Dictionary = _records[prop_id]
		var position: Variant = record.get("position", Vector3.ZERO)
		if not (position is Vector3):
			continue
		var point: Vector3 = position
		if Geom2D.point_in_polygon(Vector2(point.x, point.z), polygon):
			out.append(PropHandle.from_record(record))
	return out


func get_all() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for prop_id in _order:
		var record: Variant = _records.get(prop_id)
		if record != null:
			out.append((record as Dictionary).duplicate(true))
	return out


## Props inside `parcel_id`, both types together: the number the cap compares.
func count_in_parcel(parcel_id: StringName) -> int:
	var total := 0
	for prop_id in _order:
		var record: Dictionary = _records[prop_id]
		if StringName(record.get("parcel_id", &"")) == parcel_id:
			total += 1
	return total


## Props that sit outside every lot, for the district-wide loose cap.
func count_without_parcel() -> int:
	var total := 0
	for prop_id in _order:
		var record: Dictionary = _records[prop_id]
		if StringName(record.get("parcel_id", &"")) == &"":
			total += 1
	return total


## True when a footprint circle at `centre` would touch a placed prop. Prop
## footprints are round (PropCatalog.radius_m), so circle overlap is exact.
func overlaps_footprint(centre: Vector2, radius: float) -> bool:
	for prop_id in _order:
		var record: Dictionary = _records[prop_id]
		var position: Variant = record.get("position", Vector3.ZERO)
		if not (position is Vector3):
			continue
		var point: Vector3 = position
		var other := PropCatalog.radius_m(StringName(record.get("entry_id", &"")))
		if centre.distance_to(Vector2(point.x, point.z)) < maxf(radius + other, 0.05):
			return true
	return false


func count_of_type(entry_id: StringName) -> int:
	var total := 0
	for prop_id in _order:
		var record: Dictionary = _records[prop_id]
		if StringName(record.get("entry_id", &"")) == entry_id:
			total += 1
	return total


func count_type_in_parcel(entry_id: StringName, parcel_id: StringName) -> int:
	var total := 0
	for prop_id in _order:
		var record: Dictionary = _records[prop_id]
		if StringName(record.get("entry_id", &"")) == entry_id \
				and StringName(record.get("parcel_id", &"")) == parcel_id:
			total += 1
	return total


## Nearest prop whose footprint (grown a little so a thin bin is still clickable)
## contains or nearly contains `xz`; null when the pointer is on bare ground.
func query_at(xz: Vector2) -> PropHandle:
	var best: Dictionary = {}
	var best_distance := INF
	for prop_id in _order:
		var record: Dictionary = _records[prop_id]
		var position: Variant = record.get("position", Vector3.ZERO)
		if not (position is Vector3):
			continue
		var point: Vector3 = position
		var reach := PropCatalog.radius_m(StringName(record.get("entry_id", &""))) * PICK_RADIUS_SCALE
		var distance := xz.distance_to(Vector2(point.x, point.z))
		if distance <= maxf(reach, 0.5) and distance < best_distance:
			best_distance = distance
			best = record
	return PropHandle.from_record(best)


# --- mutations --------------------------------------------------------------

## Insert a new placement. False for a duplicate id or an unknown catalogue entry.
func add_prop(record: Dictionary) -> bool:
	var entry_id := StringName(record.get("entry_id", &""))
	if entry_id == &"" or not PropCatalog.has(entry_id):
		return false
	var prop_id := StringName(record.get("id", &""))
	if prop_id == &"" or _records.has(prop_id):
		return false
	_insert(record)
	_rebuild_type(entry_id)
	props_changed.emit()
	return true


## Put an undone placement back without re-charging. Same storage as add_prop().
func restore_prop(record: Dictionary) -> bool:
	var prop_id := StringName(record.get("id", &""))
	if prop_id == &"" or _records.has(prop_id):
		return false
	_insert(record)
	_rebuild_type(StringName(record.get("entry_id", &"")))
	props_changed.emit()
	return true


## Remove and return the record so an undo can re-create the same prop id.
func remove_prop(prop_id: StringName) -> Dictionary:
	var raw: Variant = _records.get(prop_id)
	if raw == null:
		return {}
	var record: Dictionary = (raw as Dictionary).duplicate(true)
	_records.erase(prop_id)
	_order.erase(prop_id)
	_rebuild_type(StringName(record.get("entry_id", &"")))
	# A removed prop leaves no inspector card behind.
	var selected := SelectionService.get_selected()
	if selected is PropHandle and (selected as PropHandle).id == prop_id:
		SelectionService.clear_selection()
	props_changed.emit()
	return record


func clear() -> void:
	_records.clear()
	_order.clear()
	for entry_id in _instances.keys():
		var instance: MultiMeshInstance3D = _instances[entry_id]
		if instance != null and is_instance_valid(instance):
			instance.free()
	_instances.clear()
	props_changed.emit()


func _insert(record: Dictionary) -> void:
	var prop_id := StringName(record.get("id", &""))
	_records[prop_id] = record.duplicate(true)
	_order.append(prop_id)


# --- drawing ----------------------------------------------------------------

func _rebuild_all() -> void:
	for entry_id in PropCatalog.ids():
		_rebuild_type(StringName(entry_id))


## One MultiMesh per type: rebuild only the type that changed. Large counts stay one
## draw call per prop type and one node in the tree.
func _rebuild_type(entry_id: StringName) -> void:
	if entry_id == &"" or not is_inside_tree():
		return
	var records: Array[Dictionary] = []
	for prop_id in _order:
		var record: Dictionary = _records[prop_id]
		if StringName(record.get("entry_id", &"")) == entry_id:
			records.append(record)
	var instance: MultiMeshInstance3D = _instances.get(entry_id)
	if records.is_empty():
		if instance != null and is_instance_valid(instance):
			instance.free()
		_instances.erase(entry_id)
		return
	if instance == null or not is_instance_valid(instance):
		instance = MultiMeshInstance3D.new()
		instance.name = "Props_%s" % String(entry_id)
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		var parent := _display()
		if parent != null:
			parent.add_child(instance)
		_instances[entry_id] = instance
	var species := "maple" if entry_id == &"tree" else String(entry_id)
	var imported := NatureMesh.MODELS.has(species)
	var mesh := NatureMesh.mesh(species) if imported else PropMeshBuilder.build(entry_id)
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = records.size()
	for index in records.size():
		var position: Vector3 = records[index].get("position", Vector3.ZERO)
		var basis := Basis(Vector3.UP, deg_to_rad(float(records[index].get("rotation_deg", 0.0))))
		if imported:
			basis = basis.scaled(Vector3.ONE * float(NatureMesh.SCALE.get(species, 1.0)))
		multimesh.set_instance_transform(index, Transform3D(basis, position))
	instance.multimesh = multimesh


func _display() -> Node3D:
	if display_root != null and is_instance_valid(display_root) and display_root != self:
		return display_root
	return self


# --- persistence (contract §5b) --------------------------------------------

func get_save_version() -> int:
	return SAVE_VERSION


func save_state() -> Dictionary:
	var rows: Array = []
	for prop_id in _order:
		var record: Dictionary = _records[prop_id]
		var position: Vector3 = record.get("position", Vector3.ZERO)
		rows.append({
			"id": String(prop_id),
			"entry_id": String(record.get("entry_id", &"")),
			"position": [position.x, position.y, position.z],
			"rotation_deg": float(record.get("rotation_deg", 0.0)),
			"parcel_id": String(record.get("parcel_id", &"")),
		})
	return {"props": rows}


func load_state(state: Dictionary) -> Error:
	clear()
	var rows: Variant = state.get("props", [])
	if not (rows is Array):
		push_warning("PropField.load_state(): 'props' is not an array; nothing loaded.")
		return OK
	for raw in rows as Array:
		if not (raw is Dictionary):
			continue
		var entry: Dictionary = raw
		var entry_id := StringName(entry.get("entry_id", &""))
		if not PropCatalog.has(entry_id):
			push_warning("PropField.load_state(): unknown prop '%s'; skipped." % entry_id)
			continue
		var prop_id := StringName(entry.get("id", &""))
		if prop_id == &"":
			prop_id = Ids.next(&"prop")
		var values: Variant = entry.get("position", [])
		if not (values is Array) or (values as Array).size() < 3:
			continue
		var numbers: Array = values
		var record := {
			"id": prop_id,
			"entry_id": entry_id,
			"position": Vector3(float(numbers[0]), float(numbers[1]), float(numbers[2])),
			"rotation_deg": float(entry.get("rotation_deg", 0.0)),
			"parcel_id": StringName(entry.get("parcel_id", &"")),
		}
		if _records.has(prop_id):
			continue
		_insert(record)
		Ids.observe(prop_id)
	_rebuild_all()
	props_changed.emit()
	return OK
