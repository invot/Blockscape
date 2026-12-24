extends Node
## Late-bound services (parcels, buildings, metrics, utilities, mobility, sim).
## get_service() returns null when the service is absent or freed; every caller must
## degrade, never crash. Contract: skills/01-architecture-contracts.md §1, §9.

var _services: Dictionary = {} ## StringName -> Object


## The wind has no scene of its own: title, district and previews all sample it (CR-098).
## Neither have the light looks and photo views (CR-105).
func _ready() -> void:
	var environment := EnvironmentService.new()
	add_child(environment)
	register(EnvironmentService.SERVICE_KEY, environment)
	var presentation := PresentationService.new()
	add_child(presentation)
	register(PresentationService.SERVICE_KEY, presentation)


func register(key: StringName, service: Object) -> void:
	if key == &"":
		push_error("ServiceLocator.register(): empty key.")
		return
	if service == null:
		push_error("ServiceLocator.register('%s'): null service." % key)
		return
	if _services.has(key) and _services[key] != service:
		push_warning("ServiceLocator: replacing service '%s'." % key)
	_services[key] = service


func get_service(key: StringName) -> Object:
	var service: Variant = _services.get(key)
	if service == null:
		return null
	if not is_instance_valid(service):
		_services.erase(key)
		return null
	return service


func has_service(key: StringName) -> bool:
	return get_service(key) != null


## Pass the service to guard against a stale _exit_tree() removing a newer
## registration under the same key. The one-argument form stays valid.
func unregister(key: StringName, service: Object = null) -> void:
	if service != null and _services.get(key) != service:
		return
	_services.erase(key)
