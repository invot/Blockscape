extends "res://tests/TestCase.gd"

const Traffic := preload("res://systems/roads/RoadTraffic.gd")


func test_car_fleet_and_paints() -> void:
	check_eq(VehicleModels.MODELS.size(), 12, "all twelve supplied cars")
	for i in VehicleModels.MODELS.size():
		var id: String = VehicleModels.MODELS[i]
		var mesh := VehicleModels.mesh(i)
		check_eq(mesh.resource_name, id, "model " + id)
		check_true(mesh == VehicleModels.mesh(i + VehicleModels.MODELS.size()), id + " shares geometry")
		check_almost(mesh.get_aabb().position.y, 0, 0.01, id + " wheels grounded")
		var size := mesh.get_aabb().size
		check_almost(maxf(size.x / 1.97, size.z / 5.0), 1.10, 0.001, id + " uniform visual scale")
		check_lt(size.x, RoadProfile.PARALLEL_PARKING_WIDTH, id + " fits the parking strip")
		check_lt(size.z, RoadMeshBuilder.BAY_LENGTH_M, id + " fits between the parking marks")
		var lamps := AABB()
		var finish := false
		for j in mesh.get_surface_count():
			var material := mesh.surface_get_material(j) as ShaderMaterial
			if material == null:
				continue
			if material.shader == VehicleModels.LAMPS:
				for p: Vector3 in mesh.surface_get_arrays(j)[Mesh.ARRAY_VERTEX]:
					lamps = lamps.expand(p)
			elif material.shader == VehicleModels.PAINT:
				finish = true
		check_true(finish, id + " painted shell")
		check_lt(lamps.position.z, -1.0, id + " has headlights")
		check_true(lamps.end.z > 1, id + " has tail lamps")
		var car := MeshInstance3D.new()
		car.mesh = mesh
		var paints := {}
		for variant in VehicleModels.COLORS.size() + 1:
			VehicleModels.paint(car, variant)
			paints[car.get_instance_shader_parameter(&"body_color")] = true
		check_eq(paints.size(), 7, id + " original plus six variants")
		car.free()


func test_traffic_switches_and_limits_light_beams() -> void:
	check_true(VehicleModels.night_at(18) and VehicleModels.night_at(5), "headlights after dusk")
	check_false(VehicleModels.night_at(6) or VehicleModels.night_at(17), "daytime running lights")
	var viewport := SubViewport.new()
	get_tree_root().add_child(viewport)
	var camera := Camera3D.new()
	viewport.add_child(camera)
	camera.current = true
	var traffic := Traffic.new()
	viewport.add_child(traffic)
	var parked := traffic._spawn(0, true)
	for i in VehicleModels.MODELS.size():
		var car := traffic._spawn(i)
		car.position.x = i * 4
		traffic._moving.append(car)
	traffic._refresh_lights(true)
	check_eq(traffic._beams.size(), Traffic.BEAM_BUDGET, "bounded number of illuminated vehicles")
	check_false(traffic._beams.has(parked), "parked cars keep their lights off")
	for car in traffic._beams:
		var pair: Node3D = traffic._beams[car]
		check_true(pair.get_parent() == car and pair.position.z < 0, "lights follow the nose")
		check_eq(pair.get_child_count(), 2, "paired headlights")
		check_true(pair.get_child(0) is SpotLight3D, "casts light on the ground")
	camera.position.x = 39
	traffic._refresh_lights(true)
	check_true(traffic._beams.has(traffic._moving[-1]), "light budget follows camera")
	traffic._refresh_lights(false)
	check_true(traffic._beams.is_empty(), "sunrise retires beams")
	check_eq(traffic._moving[0].get_instance_shader_parameter(&"lamp_power"), 0.13, "running lights remain visible")
	viewport.free()

