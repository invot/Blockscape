# RB2.3 · CR-200 terrain readout

H calls TerrainService.road_plan_sample(point: Vector2) -> Dictionary with world XZ. Missing canvas or outside district returns {}. Example on a ramp

    {"height_m":5.0,"grade_percent":10.0,"water_level_m":0.0,"label":"5.0 m · 10.0%","revision":7,"cover_revision":3,"relief_revision":1}

Grade is steepest rise per horizontal run on drawn terrain, independent of draft deck grade. Plan ground rays use that surface. T draws major labels in world space, hides water mesh and plants only while overhead, and reads ToolService.road_plan_changed for grade and inspection.
