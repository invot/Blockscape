# CR-200 RoadTool implementation
begin_road_plan(), road_plan_snapshot(), road_plan_history(redo), road_plan_command() as agreed. Public snapshot via ToolService (example after two 60m crossings, prices illustrative).

    {dirty:true, can_undo:true, can_redo:false, cost_cents:240000, reason:"", revision:2,
     length_m:120.0, worst_grade_pct:0.0, affected_owners:[], pending_nodes:[{id:&"rn_1", position:Vector3.ZERO, degree:4}, ...],
     items:[{cost_cents:120000, length_m:60.0, worst_grade_pct:0.0, affected_owners:[]}, ...],
     grid:false, magnets:true}

Independent TOGGLE ids snap (grid) and magnets. Local node ids provisional. Affected owners are existing road segment ids. Only actual junctions have degree >=3. Use items.size() for stroke count. Cost in positive cents includes grading. Tool get_cost_preview() remains for an in-progress gesture.
