class_name MetricsRoot
extends Node
## Lane M root. Main installs this scene when the file exists (contract §10,
## CR-026); `_ready` registers this lane's metric overlays with OverlayService and
## the scene's MetricsService registers itself under `&"metrics"`. The `traffic`
## overlay id belongs to lane V (P3.3), so this root never registers it.
##
## The providers are registered even if the service node is absent: a provider
## with no service answers a null heatmap, which the HUD renders as "no data yet"
## instead of an error (contract §1, §5c).

@onready var service: MetricsService = %MetricsService

var _providers: Dictionary = {} ## StringName -> MetricOverlayProvider


func _ready() -> void:
	for spec in MetricConfig.overlay_specs():
		var id := StringName(spec.get("id", &""))
		if id == &"":
			continue
		var provider := MetricOverlayProvider.new(spec)
		_providers[id] = provider
		OverlayService.register_provider(id, provider)


func _exit_tree() -> void:
	# Only drop a registration that is still ours: a later provider (P3.3's
	# traffic overlay, or a test fake) must survive this root's teardown.
	for raw_id in _providers.keys():
		var id: StringName = raw_id
		var provider: Object = _providers[id]
		if OverlayService.get_provider(id) == provider:
			OverlayService.unregister_provider(id)
	_providers.clear()
