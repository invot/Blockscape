extends "res://tests/TestCase.gd"
## P3.2 — lane M: the civic metric fields (skills/08).
##
## What this file guards, in the prompt's order:
##   1. the 4 m field: 100 x 100 values per metric, a 4.0 m cell, dirty recompute;
##   2. the models: a highway raises noise above a park-side house, industry raises
##      pollution, a school catchment covers the parcels inside it, land value is a
##      blend that prefers the quiet served site;
##   3. the overlay providers: one per UtilityBar toggle this lane owns (traffic
##      is lane V's), a heatmap whose dimensions and colours match the field, and
##      an honest "no data yet" with no service;
##   3b. the world-space heatmap (F3): the active provider's pixels reach a
##      terrain-conforming mesh, a self-drawn overlay and a switched-off overlay
##      cost nothing, and the traffic network draws through the same layer;
##   4. the triggers: road changes are debounced 250 ms, the beat is 5 Hz max, a
##      relocate or demolition undo command marks the field (B1/B2), and lane V's
##      congestion feed wins over the static proxy when it is present (CR-028);
##   5. the root scene registers the service and the overlays.
##
## Sources are fakes under the real ServiceLocator keys, except roads: RoadService
## is an autoload facade, so a real RoadNetwork is installed and restored. Commands
## are fakes on the real EventBus: the service checks `command_name` only.

## The five UtilityBar metric toggles. `traffic` is lane V's overlay (P3.3).
const METRIC_OVERLAYS := [&"noise", &"traffic", &"safety", &"education", &"land_value"]
## The toggles this lane's providers light. Traffic is deliberately absent: lane V
## owns that overlay id and two providers under one id would fight.
const PROVIDER_TOGGLES := [&"noise", &"safety", &"education", &"land_value"]
## Every provider lane M registers: the four toggles above plus pollution, which
## has no chip in the frozen HUD catalogue yet.
const ALL_OVERLAYS := [&"noise", &"pollution", &"safety", &"education", &"land_value"]


class FakeParcels:
	extends Node
	var parcels: Array[ZoneParcel] = []

	func get_parcels() -> Array[ZoneParcel]:
		return parcels

	func get_parcel(id: StringName) -> ZoneParcel:
		for parcel in parcels:
			if parcel.id == id:
				return parcel
		return null


class FakeBuildings:
	extends Node
	var instances: Array[Object] = []

	func get_all() -> Array[Object]:
		return instances

	func get_instance(id: StringName) -> Object:
		for instance in instances:
			if StringName(str(instance.get("id"))) == id:
				return instance
		return null


## The service reads only `command_name`; the stack's real signals are typed to
## EditorCommand, so a test stand-in extends it.
class FakeCommand:
	extends EditorCommand

	func _init(p_name: StringName) -> void:
		super(p_name, 0)


## A provider that draws itself in the world (like the zoning fills): the heatmap
## layer must leave it alone instead of polling it forever.
class FakeSelfDrawnOverlay:
	extends RefCounted

	func get_overlay_group() -> StringName:
		return &"info"

	func get_overlay_label() -> String:
		return "Fake self-drawn"

	func get_heatmap() -> Texture2D:
		return null

	func draw_overlay(_canvas: CanvasItem) -> void:
		pass


## Duck-typed stand-in for BuildingInstance: the service reads id, blueprint,
## blueprint_id and get_aabb(), never a lane-B private member.
class FakeBuilding:
	extends RefCounted
	var id: StringName = &""
	var blueprint_id: StringName = &""
	var blueprint: Dictionary = {}
	var position := Vector2.ZERO
	var size := Vector2(8.0, 8.0)

	func get_aabb() -> Rect2:
		return Rect2(position - size * 0.5, size)


var _service: MetricsService = null
var _parcels: FakeParcels = null
var _buildings: FakeBuildings = null
var _created_network: RoadNetwork = null
var _previous_parcels: Object = null
var _previous_buildings: Object = null
var _previous_metrics: Object = null
var _previous_network: RoadNetwork = null
var _next_id := 0


# --- 1. field shape ---------------------------------------------------------

func test_field_is_100x100_of_4m_cells() -> void:
	_begin()
	_service.recompute_dirty()
	check_almost(_service.get_cell_size(), 4.0, 0.0001, "contract §5c: 4 m cells")
	for id in MetricConfig.METRIC_IDS:
		check_eq(
			_service.get_field(StringName(id)).size(),
			100 * 100,
			"%s covers the 400 m district with 10,000 cells" % MetricConfig.metric_label(StringName(id))
		)
	check_true(_service.get_field(&"not_a_metric").is_empty(), "an unknown id is empty, never null or an error")
	check_true(_service.get_revision() > 0, "a recompute bumps the revision caches key off")
	_dispose()


func test_sample_clamps_outside_the_district() -> void:
	_begin(true)
	_service.recompute_dirty()
	var inside := _service.sample_noise(Vector2(10.0, -40.0))
	var edge := _service.sample_noise(Vector2(198.0, -40.0))
	var outside := _service.sample_noise(Vector2(5000.0, -5000.0))
	check_true(is_finite(outside), "a point far outside returns a finite value, not NaN")
	check_true(outside > 0.0, "and the district floor, not a zero (%.1f dB)" % outside)
	check_true(inside > outside, "an inside point on the road is louder than the clamped corner")
	# The clamp is to the nearest edge cell, not to zero: the same cell values.
	check_almost(
		_service.sample_noise(Vector2(5000.0, -40.0)),
		edge,
		0.0001,
		"a point beyond the edge repeats the edge cell, not 0 (%.2f dB)" % edge
	)
	check_almost(
		_service.sample_land_value(Vector2(-9000.0, 9000.0)),
		_service.sample_land_value(Vector2(-198.0, 198.0)),
		0.0001,
		"every metric clamps, not just noise"
	)
	_dispose()


# --- 2. models --------------------------------------------------------------

func test_highway_raises_noise_above_a_park_side_house() -> void:
	_begin(true)
	_add_parcel(&"park_house", ZoneParcel.Zone.PARK, Rect2(130.0, 130.0, 40.0, 40.0))
	_service.recompute_dirty()

	var by_highway := Vector2(0.0, -20.0)
	var by_park := Vector2(150.0, 150.0)
	var highway_db := _service.sample_noise(by_highway)
	var park_db := _service.sample_noise(by_park)
	check_true(highway_db > park_db + 12.0, "a 6-lane 100 km/h highway out-shouts a park (%.1f vs %.1f dB)" % [highway_db, park_db])
	check_true(highway_db > 62.0, "the highway reads as traffic noise, not ambient (%.1f dB)" % highway_db)
	check_lt(park_db, 45.0, "the park-side house sits near the quiet floor")
	check_true(
		_service.get_field(&"traffic")[40 * 100 + 50] > 55.0,
		"the traffic overlay field reads the highway's own cell as loaded"
	)
	_dispose()


func test_curved_road_is_scored_along_its_arc() -> void:
	_begin(false, true)
	_service.recompute_dirty()
	var on_arc := Vector2(70.0, 0.0)
	var on_chord := Vector2(0.0, 0.0)
	var arc_db := _service.sample_noise(on_arc)
	var chord_db := _service.sample_noise(on_chord)
	check_true(
		arc_db > chord_db + 8.0,
		"the bowed road is louder on its arc than on the empty chord (%.1f vs %.1f dB)" % [arc_db, chord_db]
	)
	check_true(arc_db > 70.0, "the arc reads as a highway, not as its chord (%.1f dB)" % arc_db)
	check_true(
		_service.sample_land_value(on_chord) > _service.sample_land_value(on_arc),
		"the empty chord out-values the noisy road-side lot"
	)
	_dispose()


func test_industry_raises_pollution() -> void:
	_begin()
	_add_parcel(&"industry", ZoneParcel.Zone.INDUSTRIAL, Rect2(-20.0, -20.0, 40.0, 40.0))
	_add_parcel(&"homes", ZoneParcel.Zone.RESIDENTIAL, Rect2(100.0, 100.0, 40.0, 40.0))
	_service.recompute_dirty()

	var at_industry := _service.sample_pollution(Vector2.ZERO)
	var at_home := _service.sample_pollution(Vector2(120.0, 120.0))
	check_true(at_industry > at_home + 15.0, "industry raises AQI over the homes (%.1f vs %.1f)" % [at_industry, at_home])
	check_true(at_industry > 40.0, "an industrial lot is a real source, not a rounding error (%.1f AQI)" % at_industry)
	check_lt(_service.get_field(&"pollution")[0], 20.0, "the far corner of the grid stays clean")
	_dispose()


func test_school_catchment_covers_the_expected_parcels() -> void:
	_begin()
	var near_parcel := _add_parcel(&"near_school", ZoneParcel.Zone.RESIDENTIAL, Rect2(-15.0, -15.0, 30.0, 30.0))
	var far_parcel := _add_parcel(&"far_school", ZoneParcel.Zone.RESIDENTIAL, Rect2(90.0, 90.0, 30.0, 30.0))
	_add_building(&"civic", "Primary School", Vector2.ZERO)
	_service.recompute_dirty()

	var near_score := _service.sample_education(near_parcel.get_centroid())
	var far_score := _service.sample_education(far_parcel.get_centroid())
	check_true(near_score > 60.0, "the parcel inside the catchment gets the school (%.1f)" % near_score)
	check_lt(far_score, 20.0, "the parcel outside it does not (%.1f)" % far_score)
	# A library is coverage too: the same school site plus a library lifts the score.
	# The fake registry does not emit, so announce the placement the way the real
	# BuildingRegistry does and let the trigger mark the neighbourhood.
	var library := _add_building(&"civic", "Branch Library", Vector2.ZERO)
	EventBus.building_placed.emit(library.id)
	_service.recompute_dirty()
	check_true(
		_service.sample_education(near_parcel.get_centroid()) > near_score,
		"library coverage adds to the school catchment"
	)
	_dispose()


func test_land_value_is_a_blend_buildings_can_read() -> void:
	_begin()
	_add_parcel(&"industry", ZoneParcel.Zone.INDUSTRIAL, Rect2(-100.0, -30.0, 50.0, 60.0))
	_add_parcel(&"park", ZoneParcel.Zone.PARK, Rect2(100.0, 100.0, 50.0, 50.0))
	_add_building(&"civic", "Primary School", Vector2(120.0, 120.0))
	_service.recompute_dirty()

	var quiet_served := Vector2(120.0, 120.0)
	var noisy_isolated := Vector2(-75.0, 0.0)
	var good := _service.sample_land_value(quiet_served)
	var poor := _service.sample_land_value(noisy_isolated)
	check_true(good > poor + 10.0, "the quiet school-and-park site out-values the industrial one (%.1f vs %.1f)" % [good, poor])
	check_true(good > 0.0 and good <= 100.0, "land value stays on the documented 0..100 scale")
	check_true(_service.sample_land_value(Vector2(120.0, 120.0)) == good, "sampling is deterministic")
	_dispose()


# --- 3. overlays ------------------------------------------------------------

func test_every_metric_heatmap_matches_its_field() -> void:
	_begin()
	_service.recompute_dirty()
	var specs := MetricConfig.overlay_specs()
	check_eq(specs.size(), 5, "one provider per owned metric: four toggles plus pollution")
	for spec in specs:
		var provider := MetricOverlayProvider.new(spec)
		var texture := provider.get_heatmap()
		var id := StringName(spec.get("id", &""))
		check_true(texture != null, "%s has a heatmap" % MetricConfig.metric_label(id))
		if texture == null:
			continue
		var field := _service.get_field(StringName(spec.get("field", id)))
		check_eq(texture.get_width() * texture.get_height(), field.size(), "%s heatmap covers every cell" % id)
		check_eq(texture.get_width(), 100, "%s heatmap is 100 cells wide" % id)
		check_eq(provider.get_overlay_group(), &"info", "%s is an info overlay" % id)
	_dispose()


func test_overlay_ids_match_the_utility_bar_toggles() -> void:
	_begin()
	_service.recompute_dirty()
	var toolbar_ids: Array = []
	for raw_id in OverlayCatalog.TOOLBAR_IDS:
		if StringName(raw_id) != &"grids":
			toolbar_ids.append(StringName(raw_id))
	check_eq(toolbar_ids.size(), 5, "the bar offers five metric toggles plus grids")
	var matched := 0
	var has_pollution := false
	for spec in MetricConfig.overlay_specs():
		var id := StringName(spec.get("id", &""))
		check_true(id != &"traffic", "lane V owns the traffic overlay id; metrics lists no provider for it")
		if toolbar_ids.has(id):
			matched += 1
		if id == &"pollution":
			has_pollution = true
		# A row in the catalogue alone would pass with nothing behind it: every
		# spec must build a provider that answers real data from this service.
		var provider := MetricOverlayProvider.new(spec)
		check_true(
			provider.get_heatmap() != null,
			"the %s spec builds a provider with data, not just a catalogue row" % id
		)
	check_eq(matched, 4, "this lane's providers match four of the five metric toggles")
	check_true(has_pollution, "pollution has a provider for the day lane H adds a chip")
	_dispose()


## The colour half of the acceptance: the LUT maps a loud cell hot and a quiet
## cell green. A dimensions-only test passes with every pixel the same colour.
func test_noise_heatmap_paints_loud_cells_hot_and_quiet_cells_green() -> void:
	_begin(true)
	_service.recompute_dirty()
	var provider := MetricOverlayProvider.new(_spec_for(&"noise"))
	var image := provider.build_image()
	check_true(image != null, "the noise provider builds an image")
	if image == null:
		_dispose()
		return
	# The highway runs along z = -40, i.e. cell row 40; cell (50, 40) sits on it.
	var loud := image.get_pixel(50, 40)
	var quiet := image.get_pixel(90, 90)
	check_true(loud.r > loud.g, "a highway cell is red-dominant (%.2f, %.2f)" % [loud.r, loud.g])
	check_true(quiet.g > quiet.r, "a quiet corner is green-dominant (%.2f, %.2f)" % [quiet.r, quiet.g])
	check_true(loud.r > quiet.r + 0.3, "and the loud cell is the redder one")
	check_true(loud.g < quiet.g - 0.2, "with less green than the quiet one")
	check_eq(image.get_width(), 100, "one pixel per cell")
	_dispose()


func test_null_metrics_service_makes_the_overlay_say_no_data() -> void:
	var previous := ServiceLocator.get_service(&"metrics")
	if previous != null:
		ServiceLocator.unregister(&"metrics", previous)
	var provider := MetricOverlayProvider.new(MetricConfig.overlay_specs()[0])
	OverlayService.register_provider(&"noise", provider)
	check_true(OverlayService.has_provider(&"noise"), "the chip is available")
	check_eq(provider.get_heatmap(), null, "no service -> no texture, no error")
	var state := OverlayCatalog.state(&"noise")
	check_false(bool(state.get("has_heatmap", true)), "the HUD sees no data")

	var root := get_tree_root()
	var legend: Object = OverlayLegendChip.new()
	root.add_child(legend)
	OverlayService.set_overlay(&"noise", true)
	legend.call("sync")
	check_eq(legend.call("get_state_text"), "no data yet", "the legend says no data instead of erroring")
	check_false(bool(legend.call("is_showing_data")), "and never pretends to show a field")
	legend.free()
	OverlayService.set_overlay(&"noise", false)
	OverlayService.unregister_provider(&"noise")
	if previous != null and is_instance_valid(previous):
		ServiceLocator.register(&"metrics", previous)


# --- 3b. world-space heatmap (F3) -------------------------------------------

## F3: toggling an overlay used to change only the legend swatch. Every provider this
## lane registers must reach the world renderer with its own pixels (i.e. the ramp the
## legend shows), and switching off must clear it.
func test_world_heatmap_draws_each_active_overlay_and_clears_when_off() -> void:
	_begin(true)
	_service.recompute_dirty()
	var previous: Dictionary = {}
	for id in ALL_OVERLAYS:
		previous[id] = OverlayService.get_provider(id)

	var renderer := WorldHeatmapOverlay.new()
	get_tree_root().add_child(renderer)
	check_true(renderer.mesh == null, "no active overlay draws nothing")
	check_false(renderer.is_processing(), "and the renderer costs no per-frame work")
	check_eq(renderer.get_cell_count(), 0, "no cells are held either")
	check_eq(renderer.get_active_id(), &"", "no overlay is reported as drawn")

	for id in ALL_OVERLAYS:
		var provider := MetricOverlayProvider.new(_spec_for(id))
		OverlayService.register_provider(id, provider)
		OverlayService.set_overlay(id, true)

		check_eq(renderer.get_active_id(), id, "%s is the overlay the renderer draws" % id)
		check_true(renderer.mesh != null, "%s builds a world mesh" % id)
		check_true(renderer.is_processing(), "%s keeps the 2 Hz poll alive" % id)
		check_eq(renderer.get_cell_count(), 100 * 100, "%s covers every 4 m field cell" % id)

		# The mesh colour must be the provider's own pixel: that image is the ramp the
		# legend chip shows, so a ramp edit reaches the world without another change.
		var image := provider.build_image()
		check_true(image != null, "%s has an image to compare" % id)
		if image != null:
			var pixel := image.get_pixel(50, 40)
			var mesh_colour := renderer.get_cell_colour(50, 40)
			check_almost(mesh_colour.r, float(pixel.r), 0.01, "%s: mesh red is the legend ramp's red" % id)
			check_almost(mesh_colour.g, float(pixel.g), 0.01, "%s: mesh green is the ramp's green" % id)
			check_almost(mesh_colour.b, float(pixel.b), 0.01, "%s: mesh blue is the ramp's blue" % id)
			check_almost(
				mesh_colour.a, WorldHeatmapOverlay.HEATMAP_ALPHA, 0.01,
				"%s draws semi-transparent, so the district stays visible" % id
			)
			# The mesh carries no colour attribute: the shader samples the texture. If the
			# uniform were ever dropped, every colour assertion above would still pass
			# while the world painted nothing.
			var material := renderer.mesh.surface_get_material(0) as ShaderMaterial
			check_true(material != null, "%s draws through the heatmap shader" % id)
			if material != null:
				check_eq(
					material.get_shader_parameter("heatmap"), provider.get_heatmap(),
					"%s: the shader samples the provider's own texture" % id
				)

		OverlayService.set_overlay(id, false)
		check_true(renderer.mesh == null, "%s: switching off clears the layer" % id)
		check_eq(renderer.get_active_id(), &"", "%s: nothing is reported as drawn" % id)
		check_false(renderer.is_processing(), "%s: and the per-frame cost is gone" % id)
		check_almost(renderer.get_cell_colour(50, 40).a, 0.0, 0.0001, "%s: no colour survives the clear" % id)
		OverlayService.unregister_provider(id)

	# Geometry, once: one quad per cell, on the ground, every triangle facing up.
	OverlayService.register_provider(&"noise", MetricOverlayProvider.new(_spec_for(&"noise")))
	OverlayService.set_overlay(&"noise", true)
	var arrays: Array = renderer.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	check_eq(vertices.size(), renderer.get_cell_count() * 4, "four vertices per cell")
	check_eq(indices.size(), renderer.get_cell_count() * 6, "two triangles per cell")
	var index := renderer.get_cell_vertex_index(50, 40)
	check_true(index >= 0, "a field cell always has a vertex")
	if index >= 0:
		check_almost(
			vertices[index].y,
			TerrainService.get_height_at(vertices[index].x, vertices[index].z) + WorldHeatmapOverlay.HEIGHT_OFFSET,
			0.0001,
			"a vertex sits on the terrain, not on a flat plane"
		)
	var all_up := true
	for i in range(0, indices.size(), 3):
		if not Geom2D.faces_up(vertices[indices[i]], vertices[indices[i + 1]], vertices[indices[i + 2]]):
			all_up = false
			break
	check_true(all_up, "every heatmap triangle faces up (Geom2D authority)")
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	check_eq(uvs.size(), vertices.size(), "every vertex carries the cell's UV")
	check_almost(uvs[index].x, 50.5 / 100.0, 0.0001, "the quad samples its own cell centre, so no neighbour bleeds in")
	check_almost(uvs[index].y, 40.5 / 100.0, 0.0001, "on the z axis too")

	# A revision change waits for the 0.5 s poll. The field still covers every cell, so
	# the poll swaps the texture and reuses the geometry: a refresh is nearly free.
	var builds := renderer.get_build_count()
	var applies := renderer.get_apply_count()
	_add_parcel(&"late_industry", ZoneParcel.Zone.INDUSTRIAL, Rect2(-20.0, -20.0, 40.0, 40.0))
	EventBus.parcel_changed.emit(&"late_industry")
	_service.recompute_dirty()
	check_eq(renderer.get_apply_count(), applies, "a data revision change waits for the poll")
	renderer.poll_once()
	check_eq(renderer.get_apply_count(), applies + 1, "the poll applies the new revision")
	check_eq(renderer.get_build_count(), builds, "an unchanged cell mask reuses the geometry")
	var settled := renderer.get_apply_count()
	renderer.poll_once()
	check_eq(renderer.get_apply_count(), settled, "an unchanged revision applies nothing")

	# In the game the 0.5 s timer is what refreshes; poll_once() is only the test seam.
	_add_parcel(&"later_industry", ZoneParcel.Zone.INDUSTRIAL, Rect2(60.0, 60.0, 40.0, 40.0))
	EventBus.parcel_changed.emit(&"later_industry")
	_service.recompute_dirty()
	renderer._process(0.1)
	check_eq(renderer.get_apply_count(), settled, "the timer does not poll early")
	renderer._process(0.5)
	check_eq(renderer.get_apply_count(), settled + 1, "the 0.5 s timer applies the new revision")

	# A provider that draws itself needs no raster layer: zero cost, no polling.
	var self_drawn := FakeSelfDrawnOverlay.new()
	OverlayService.unregister_provider(&"noise")
	OverlayService.register_provider(&"t_self_drawn", self_drawn)
	OverlayService.set_overlay(&"t_self_drawn", true)
	check_true(renderer.mesh == null, "a self-drawn overlay leaves the heatmap empty")
	check_false(renderer.is_processing(), "and costs nothing per frame")
	OverlayService.set_overlay(&"t_self_drawn", false)
	OverlayService.unregister_provider(&"t_self_drawn")

	renderer.free()
	for id in ALL_OVERLAYS:
		var prior: Variant = previous.get(id)
		if prior != null and is_instance_valid(prior):
			OverlayService.register_provider(id, prior)
	_dispose()


## Traffic is lane V's provider, but the renderer is one consumer for every heatmap:
## it must draw the network through the same layer, on the terrain, and turn red when
## the road jams.
func test_world_heatmap_draws_the_traffic_network_on_the_terrain() -> void:
	_begin(false, false, null, true)
	_service.recompute_dirty()
	var previous: Object = OverlayService.get_provider(&"traffic")
	var segments := RoadService.get_segments()
	check_eq(segments.size(), 1, "the test street is the only road")
	var lanes := LaneGraph.new()
	lanes.build(RoadService.get_nodes(), segments)
	var sim := TrafficSim.new()
	sim.setup(lanes)
	var provider := TrafficOverlayProvider.new()
	provider.setup(sim, segments)
	OverlayService.register_provider(&"traffic", provider)

	var renderer := WorldHeatmapOverlay.new()
	# A raised shelf under the road's own row: a flat layer at Y = 0 would be buried.
	renderer.height_source = func(point: Vector2) -> float:
		return 6.0 if point.y >= -40.5 else 0.0
	get_tree_root().add_child(renderer)

	OverlayService.set_overlay(&"traffic", true)
	check_true(renderer.mesh != null, "traffic draws a world mesh")
	check_eq(renderer.get_active_id(), &"traffic", "lane V's provider is the source")
	check_eq(renderer.get_cell_count(), 100 * 100, "traffic uses the same 100 x 100 lattice")
	check_false(renderer.is_cell_drawn(5, 5), "empty ground emits no quad, so the network reads as a network")
	check_true(renderer.is_cell_drawn(50, 40), "a road cell draws")
	check_true(
		renderer.get_cell_colour(50, 40).g > renderer.get_cell_colour(50, 40).r,
		"a free-flowing road is green"
	)
	var vertices: PackedVector3Array = renderer.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var index := renderer.get_cell_vertex_index(50, 40)
	check_almost(
		vertices[index].y, 6.0 + WorldHeatmapOverlay.HEIGHT_OFFSET, 0.0001,
		"the layer follows the terrain height under the road"
	)

	# A rebuild that changes the traffic model must reach the mesh on the next poll.
	var builds := renderer.get_build_count()
	var applies := renderer.get_apply_count()
	sim.set_load(segments[0].id, 3600.0)
	sim.settle()
	provider.setup(sim, segments)
	check_eq(renderer.get_apply_count(), applies, "the jam waits for the poll")
	renderer.poll_once()
	check_eq(renderer.get_apply_count(), applies + 1, "the poll applies the jammed network")
	check_eq(renderer.get_build_count(), builds, "the same road cells reuse the geometry")
	check_true(
		renderer.get_cell_colour(50, 40).r > renderer.get_cell_colour(50, 40).g,
		"a jammed road turns red"
	)

	OverlayService.set_overlay(&"traffic", false)
	check_true(renderer.mesh == null, "switching traffic off clears the layer")
	renderer.free()
	OverlayService.unregister_provider(&"traffic")
	if previous != null and is_instance_valid(previous):
		OverlayService.register_provider(&"traffic", previous)
	_dispose()


# --- 4. triggers and rate ---------------------------------------------------

func test_road_change_is_debounced_by_250ms() -> void:
	_begin()
	_service.recompute_dirty()
	var revision := _service.get_revision()
	EventBus.road_network_changed.emit()
	_service.recompute_dirty()
	check_eq(_service.get_revision(), revision, "a road burst is not applied inside 250 ms")
	_service._process(0.1)
	check_eq(_service.get_revision(), revision, "still waiting at 100 ms")
	_service._process(0.2)
	_service.recompute_dirty()
	check_true(_service.get_revision() > revision, "the debounced road change lands after 250 ms")
	_dispose()


func test_recompute_beat_is_at_most_5hz() -> void:
	_begin()
	_add_parcel(&"home", ZoneParcel.Zone.RESIDENTIAL, Rect2(-20.0, -20.0, 40.0, 40.0))
	_service.recompute_dirty()
	var revision := _service.get_revision()
	EventBus.parcel_changed.emit(&"home")
	_service._process(0.1)
	check_eq(_service.get_revision(), revision, "a change waits for the next 200 ms slot")
	_service._process(0.1)
	_service.recompute_dirty()
	check_true(_service.get_revision() > revision, "the next slot applies it")
	_dispose()


func test_building_change_marks_only_its_neighbourhood() -> void:
	_begin()
	_add_parcel(&"home", ZoneParcel.Zone.RESIDENTIAL, Rect2(-20.0, -20.0, 40.0, 40.0))
	_service.recompute_dirty()
	var revision := _service.get_revision()
	var house := _add_building(&"residential", "Terrace House", Vector2(-150.0, -150.0))
	EventBus.building_placed.emit(house.id)
	var dirty: Rect2i = _service._dirty
	check_true(dirty.has_area(), "the placement marks a dirty rect")
	check_lt(
		float(dirty.size.x * dirty.size.y),
		float(MetricConfig.FIELD_SIZE * MetricConfig.FIELD_SIZE),
		"and the rect is smaller than the whole field"
	)
	_service.recompute_dirty()
	check_true(_service.get_revision() > revision, "a placement recomputes")
	# The base floor is 50 - the empty-district response penalty, so `> 0` proves
	# nothing. The new house must beat a cell it does not light.
	var lit := _service.sample_safety(Vector2(-150.0, -150.0))
	var unlit := _service.sample_safety(Vector2(150.0, 150.0))
	check_true(
		lit > unlit + 1.0,
		"the new house raises lighting safety over a bare cell (%.1f vs %.1f)" % [lit, unlit]
	)
	_dispose()


# --- 5. cross-lane triggers ---------------------------------------------------

## B1: BuildingRegistry.move() changes the transform and emits nothing.
## RelocateBuildingCommand calls it; the command stack's commit is the only
## announcement the metric service gets, so the fields must follow it.
func test_relocate_command_refreshes_the_field() -> void:
	_begin()
	var school := _add_building(&"civic", "Primary School", Vector2(-100.0, 0.0))
	_service.recompute_dirty()
	var old_site := school.get_aabb().get_center()
	var new_site := Vector2(100.0, 0.0)
	check_true(_service.sample_education(old_site) > 60.0, "the school covers its first site")
	check_lt(_service.sample_education(new_site), 20.0, "and not the destination yet")

	school.position = new_site
	EventBus.command_committed.emit(FakeCommand.new(&"relocate_building"))
	_service.recompute_dirty()

	check_lt(_service.sample_education(old_site), 20.0, "the old site loses the catchment after the move")
	check_true(_service.sample_education(new_site) > 60.0, "the destination gains it (B1: a relocate refreshes)")
	_dispose()


## B2: BuildingRegistry.remove() announces the demolition, but restore() inserts
## with announce = false, so an undo would leave every field at the removed value.
func test_demolish_undo_and_redo_refresh_the_field() -> void:
	_begin()
	var school := _add_building(&"civic", "Primary School", Vector2.ZERO)
	_service.recompute_dirty()
	var site := school.get_aabb().get_center()
	var with_school := _service.sample_education(site)
	check_true(with_school > 60.0, "the school reaches its catchment first")

	_buildings.instances.erase(school)
	EventBus.building_removed.emit(school.id)
	_service.recompute_dirty()
	check_lt(_service.sample_education(site), 20.0, "the demolition clears the catchment")

	_buildings.instances.append(school)
	EventBus.command_undone.emit(FakeCommand.new(&"demolish_building"))
	_service.recompute_dirty()
	check_almost(
		_service.sample_education(site),
		with_school,
		0.01,
		"an undo restores the field to the pre-demolition value (B2)"
	)

	_buildings.instances.erase(school)
	EventBus.command_redone.emit(FakeCommand.new(&"demolish_building"))
	_service.recompute_dirty()
	check_lt(_service.sample_education(site), 20.0, "and a redo clears it again")
	_dispose()


## A placement is already announced through `building_placed`, so its commit must
## not add a second, full-field mark; its undo can restore blockers silently and
## must mark.
func test_placement_commit_does_not_mark_the_whole_field() -> void:
	_begin()
	_service.recompute_dirty()
	EventBus.command_committed.emit(FakeCommand.new(&"place_building"))
	check_false(
		_service._dirty.has_area(),
		"a placement commit adds no second mark; building_placed owns that edit"
	)
	EventBus.command_undone.emit(FakeCommand.new(&"place_building"))
	var dirty: Rect2i = _service._dirty
	check_eq(
		dirty.size,
		Vector2i(MetricConfig.FIELD_SIZE, MetricConfig.FIELD_SIZE),
		"undoing a placement marks the field (its blocker restore is silent)"
	)
	_dispose()


## B4: the attenuation table must cover the longer of the two noise radii, or a
## retuned industrial radius clamps far industry noise to the last road entry.
func test_industry_noise_keeps_falling_past_the_road_radius() -> void:
	var cfg := MetricConfig.new()
	cfg.noise_radius_m = 130.0
	cfg.industrial_noise_radius_m = 200.0
	_begin(false, false, cfg)
	_add_building(&"industrial", "Cement Factory", Vector2.ZERO)
	_service.recompute_dirty()
	var near_db := _service.sample_noise(Vector2(145.0, 0.0))
	var far_db := _service.sample_noise(Vector2(195.0, 0.0))
	check_true(near_db > 0.0 and far_db > 0.0, "both probes read a level")
	check_true(
		near_db > far_db + 1.2,
		"industry noise keeps decaying past the 130 m road radius (%.1f -> %.1f dB)" % [near_db, far_db]
	)
	_dispose()


## CR-028: live congestion from lane V replaces the static class/volume proxy for
## the pollution road term; a segment with no published value keeps the proxy.
func test_pollution_uses_live_congestion_and_falls_back_to_the_proxy() -> void:
	var cfg := MetricConfig.new()
	_begin(false, false, cfg, true)
	_service.recompute_dirty()
	var segments := RoadService.get_segments()
	check_eq(segments.size(), 1, "the test street is the only road")
	if segments.is_empty():
		_dispose()
		return
	var segment: RoadSegment = segments[0]
	var at_road := Vector2(0.0, -40.0)

	# No congestion published: base 4 + 16 x load, load = 0.15 + 0.05x2 + 0.0015x30.
	var proxy_load := 0.15 + 0.05 * 2.0 + 0.0015 * 30.0
	var proxy_only := _service.sample_pollution(at_road)
	check_almost(
		proxy_only,
		cfg.base_pollution + cfg.road_pollution_aqi * proxy_load,
		0.6,
		"with no feed the static class proxy still scores (%.2f AQI)" % proxy_only
	)

	_service.set_congestion(segment.id, 1.0)
	_service.recompute_dirty()
	var jammed := _service.sample_pollution(at_road)
	check_almost(
		jammed,
		cfg.base_pollution + cfg.road_pollution_aqi,
		0.6,
		"a saturated segment pollutes at the full coefficient (%.2f AQI)" % jammed
	)
	check_true(
		jammed > proxy_only + 5.0,
		"live congestion raises AQI well above the proxy (%.1f vs %.1f)" % [jammed, proxy_only]
	)
	_dispose()


# --- 6. root scene ----------------------------------------------------------

func test_metrics_root_registers_the_service_and_five_overlays() -> void:
	var previous_metrics := ServiceLocator.get_service(&"metrics")
	var previous_providers: Dictionary = {}
	for id in ALL_OVERLAYS:
		previous_providers[id] = OverlayService.get_provider(id)
	var previous_traffic: Variant = OverlayService.get_provider(&"traffic")

	var packed := load("res://systems/metrics/MetricsRoot.tscn") as PackedScene
	check_true(packed != null, "systems/metrics/MetricsRoot.tscn exists (CR-026)")
	if packed == null:
		return
	var root := packed.instantiate()
	get_tree_root().add_child(root)
	check_true(ServiceLocator.get_service(&"metrics") != null, "the root registers MetricsService as &\"metrics\"")
	for id in ALL_OVERLAYS:
		check_true(OverlayService.has_provider(id), "%s provider registers from the root" % id)
		check_eq(OverlayService.get_group(id), &"info", "%s joins the exclusive info group" % id)
	check_eq(
		OverlayService.get_provider(&"traffic"),
		previous_traffic,
		"lane V owns traffic; the metrics root leaves that registration alone"
	)

	# The toggles that P2.3 left disabled now find a provider and enable themselves.
	var bar := UtilityBar.new()
	get_tree_root().add_child(bar)
	bar.refresh_overlay_buttons()
	for id in PROVIDER_TOGGLES:
		var button := bar.get_overlay_button(id)
		check_true(button != null, "%s has a UtilityBar toggle" % id)
		if button != null:
			check_false(button.disabled, "the %s toggle is enabled by its provider" % id)
	bar.free()

	# F3: the root scene carries the world-space heatmap layer, and it paints the
	# active provider's field over the district instead of leaving the legend alone.
	var heatmap: WorldHeatmapOverlay = root.call("get_heatmap_overlay")
	check_true(heatmap != null, "the root scene installs the world heatmap layer")
	if heatmap != null:
		check_eq(
			heatmap, root.get_node_or_null(^"%HeatmapOverlay"),
			"the accessor returns the scene's own node"
		)
		check_true(heatmap.mesh == null, "it draws nothing until an overlay is switched on")
		var live := ServiceLocator.get_service(&"metrics") as MetricsService
		if live != null:
			live.recompute_dirty()
		OverlayService.set_overlay(&"noise", true)
		check_true(heatmap.mesh != null, "activating Noise paints the district")
		check_eq(heatmap.get_cell_count(), 100 * 100, "the layer covers every field cell")
		OverlayService.set_overlay(&"noise", false)
		check_true(heatmap.mesh == null, "switching it off clears the layer")

	root.free()
	check_true(ServiceLocator.get_service(&"metrics") == null, "teardown unregisters the service")
	for id in ALL_OVERLAYS:
		check_false(OverlayService.has_provider(id), "teardown unregisters %s" % id)
	check_eq(
		OverlayService.get_provider(&"traffic"),
		previous_traffic,
		"teardown does not remove lane V's traffic provider"
	)
	for id in ALL_OVERLAYS:
		var provider: Variant = previous_providers.get(id)
		if provider != null and is_instance_valid(provider):
			OverlayService.register_provider(id, provider)
	if previous_metrics != null and is_instance_valid(previous_metrics):
		ServiceLocator.register(&"metrics", previous_metrics)


func test_sentiment_feed_round_trips() -> void:
	_begin()
	_service.set_sentiment(3, 72.5, 8)
	var row := _service.get_sentiment(3)
	check_almost(float(row.get("mean", -1.0)), 72.5, 0.001, "sentiment mean round-trips")
	check_eq(int(row.get("count", -1)), 8, "sentiment count round-trips")
	var empty := _service.get_sentiment(99)
	check_almost(float(empty.get("mean", -1.0)), 0.0, 0.001, "an unseen parcel is neutral")
	check_eq(int(empty.get("count", -1)), 0, "with no agents")
	_service.set_sentiment(4, 250.0, -5)
	check_almost(float(_service.get_sentiment(4).get("mean", 0.0)), 100.0, 0.001, "mean clamps to 0..100")
	check_eq(int(_service.get_sentiment(4).get("count", -1)), 0, "count clamps at zero")
	_dispose()


# --- fixtures ---------------------------------------------------------------

func _begin(
	with_highway: bool = false,
	curved: bool = false,
	cfg: MetricConfig = null,
	with_street: bool = false
) -> void:
	_next_id = 0
	_previous_parcels = ServiceLocator.get_service(&"parcels")
	_previous_buildings = ServiceLocator.get_service(&"buildings")
	_previous_metrics = ServiceLocator.get_service(&"metrics")
	_previous_network = RoadService.get_network()

	_parcels = FakeParcels.new()
	get_tree_root().add_child(_parcels)
	ServiceLocator.register(&"parcels", _parcels)
	_buildings = FakeBuildings.new()
	get_tree_root().add_child(_buildings)
	ServiceLocator.register(&"buildings", _buildings)

	# Before the service exists: RoadNetwork emits road_network_changed as it builds.
	if curved:
		_build_curved_road()
	elif with_highway:
		_build_highway()
	elif with_street:
		_build_street()

	_service = MetricsService.new()
	if cfg != null:
		# Before add_child: _ready builds the fields from this config.
		_service.config = cfg
	get_tree_root().add_child(_service)


func _dispose() -> void:
	if _service != null:
		_service.free()
		_service = null
	RoadService.set_network(_previous_network if is_instance_valid(_previous_network) else null)
	_previous_network = null
	if _created_network != null:
		_created_network.free()
		_created_network = null
	if _parcels != null:
		ServiceLocator.unregister(&"parcels", _parcels)
		_parcels.free()
		_parcels = null
	if _buildings != null:
		ServiceLocator.unregister(&"buildings", _buildings)
		_buildings.free()
		_buildings = null
	if _previous_parcels != null and is_instance_valid(_previous_parcels):
		ServiceLocator.register(&"parcels", _previous_parcels)
	if _previous_buildings != null and is_instance_valid(_previous_buildings):
		ServiceLocator.register(&"buildings", _previous_buildings)
	if _previous_metrics != null and is_instance_valid(_previous_metrics):
		ServiceLocator.register(&"metrics", _previous_metrics)
	_previous_parcels = null
	_previous_buildings = null
	_previous_metrics = null


func _build_highway() -> void:
	var network := RoadNetwork.new()
	var start := network.add_node(Vector3(-120.0, 0.0, -40.0))
	var end := network.add_node(Vector3(120.0, 0.0, -40.0))
	var profile := RoadProfile.new()
	profile.profile_id = &"test_highway"
	profile.display_name = "Test Highway"
	profile.lane_fwd = 3
	profile.lane_back = 3
	profile.lane_width = 3.4
	profile.sidewalk_l = 2.0
	profile.sidewalk_r = 2.0
	profile.parking_l = RoadProfile.Parking.NONE
	profile.parking_r = RoadProfile.Parking.NONE
	profile.sanitise()
	profile.recompute_cost()
	var segment := network.add_segment(start.id, end.id, profile)
	segment.speed_limit_kph = 100.0
	_created_network = network
	RoadService.set_network(network)


## A bowed road from (0, -100) to (0, 100) whose apex sits at (70, 0). The chord
## runs through (0, 0), 70 m from the real asphalt.
func _build_curved_road() -> void:
	var network := RoadNetwork.new()
	var start := network.add_node(Vector3(0.0, 0.0, -100.0))
	var end := network.add_node(Vector3(0.0, 0.0, 100.0))
	var profile := RoadProfile.new()
	profile.profile_id = &"test_curved_highway"
	profile.display_name = "Test Curved Highway"
	profile.lane_fwd = 3
	profile.lane_back = 3
	profile.lane_width = 3.4
	profile.sidewalk_l = 2.0
	profile.sidewalk_r = 2.0
	profile.parking_l = RoadProfile.Parking.NONE
	profile.parking_r = RoadProfile.Parking.NONE
	profile.sanitise()
	profile.recompute_cost()
	var points := PackedVector3Array()
	for step in 21:
		var t := float(step) / 20.0
		points.append(Vector3(2.0 * (1.0 - t) * t * 140.0, 0.0, -100.0 + 200.0 * t))
	var segment := network.add_segment(start.id, end.id, profile, points)
	segment.speed_limit_kph = 100.0
	_created_network = network
	RoadService.set_network(network)


## A quiet two-lane 30 km/h street along z = -40. Its static load is 0.295, so a
## published saturation of 1.0 is unmistakable in the pollution field.
func _build_street() -> void:
	var network := RoadNetwork.new()
	var start := network.add_node(Vector3(-120.0, 0.0, -40.0))
	var end := network.add_node(Vector3(120.0, 0.0, -40.0))
	var profile := RoadProfile.new()
	profile.profile_id = &"test_street"
	profile.display_name = "Test Street"
	profile.lane_fwd = 1
	profile.lane_back = 1
	profile.lane_width = 3.0
	profile.sidewalk_l = 1.5
	profile.sidewalk_r = 1.5
	profile.parking_l = RoadProfile.Parking.NONE
	profile.parking_r = RoadProfile.Parking.NONE
	profile.sanitise()
	profile.recompute_cost()
	var segment := network.add_segment(start.id, end.id, profile)
	segment.speed_limit_kph = 30.0
	_created_network = network
	RoadService.set_network(network)


func _spec_for(id: StringName) -> Dictionary:
	for spec in MetricConfig.overlay_specs():
		if StringName(spec.get("id", &"")) == id:
			return spec
	return {}


func _add_parcel(id: StringName, zone: ZoneParcel.Zone, rect: Rect2) -> ZoneParcel:
	var parcel := ZoneParcel.new()
	parcel.id = id
	parcel.zone = zone
	var polygon := PackedVector2Array([
		rect.position,
		Vector2(rect.position.x + rect.size.x, rect.position.y),
		rect.position + rect.size,
		Vector2(rect.position.x, rect.position.y + rect.size.y),
	])
	parcel.assign_polygon(polygon, 0.0)
	_parcels.parcels.append(parcel)
	return parcel


func _add_building(use_tag: StringName, display_name: String, position: Vector2) -> FakeBuilding:
	_next_id += 1
	var building := FakeBuilding.new()
	building.id = StringName("tbld_%d" % _next_id)
	building.blueprint_id = StringName("test_%s" % display_name.to_lower().replace(" ", "_"))
	building.blueprint = {"use_tag": use_tag, "name": display_name}
	building.position = position
	_buildings.instances.append(building)
	return building
