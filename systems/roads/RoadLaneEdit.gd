class_name RoadLaneEdit
extends RefCounted
## Wave 4 RB4.2: side-specific lane addition, taper, branch and merge model.
##
## A plan is plain data: stable lane IDs, host stations, an entry taper, a full
## parallel strip and either an end fill, Continue beside or Merge into lane.
## Geometry is sampled against the host so the split marker, the first outgoing
## sample and its tangent agree. Applying a plan appends interval rows to the
## affected segments' additive lane_edits; old segments have an empty array and
## keep their legacy behavior.

const ARRIVAL_CONTINUE := "continue"
const ARRIVAL_MERGE := "merge"
const ROLE_ENTRY := "entry"
const ROLE_FULL := "full"
const ROLE_BRANCH := "branch"
const ROLE_CONTINUE := "continue"
const ROLE_MERGE := "merge"
const ROLE_END_FILL := "end_fill"
const MIN_PARALLEL_M := 5.0
const DEFAULT_TAPER_M := 17.0
const SAMPLE_STEP_M := 2.0


static func lane_width_for(segment: RoadSegment) -> float:
	if segment == null or segment.profile == null:
		return 3.4
	if segment.profile.is_path():
		return 3.4
	return clampf(segment.profile.lane_width, 2.8, 4.0)


## Lateral centre of the outer existing lane on `side` in the host frame.
## Right is positive, matching tangent.cross(UP); left is negative.
static func existing_lane_center(profile: RoadProfile, side: int) -> float:
	if profile == null or profile.is_path():
		return 0.0
	var half := profile.get_total_width() * 0.5
	if side > 0:
		var lanes := profile.lane_fwd
		var outer := profile.parking_r
		if lanes <= 0:
			lanes = profile.lane_back
			outer = profile.parking_l
		if lanes <= 0:
			return 0.0
		return half - profile.sidewalk_r - RoadProfile.parking_span(outer) - profile.lane_width * 0.5
	var lanes_l := profile.lane_back
	var outer_l := profile.parking_l
	if lanes_l <= 0:
		lanes_l = profile.lane_fwd
		outer_l = profile.parking_r
	if lanes_l <= 0:
		return 0.0
	return -half + profile.sidewalk_l + RoadProfile.parking_span(outer_l) + profile.lane_width * 0.5


static func existing_lane_width(profile: RoadProfile) -> float:
	if profile == null or profile.is_path():
		return 3.4
	return clampf(profile.lane_width, 2.8, 4.0)


## Centre offset of the added strip: existing lane centre plus half the sum of
## the two lane widths, outward on `side`. Two 3.4 m lanes are 3.4 m apart at
## their centres and share only their boundary.
static func offset_for(segment: RoadSegment, side: int, width: float) -> float:
	var profile := segment.profile if segment != null else null
	var existing := existing_lane_center(profile, side)
	var half_sum := (existing_lane_width(profile) + width) * 0.5
	return existing + float(signi(side)) * half_sum


static func frame_at(segment: RoadSegment, station_m: float) -> Dictionary:
	var length := segment.get_length() if segment != null else 0.0
	var s := clampf(station_m, 0.0, length)
	var pos := segment.sample_point(s)
	var tangent := segment.sample_tangent(s)
	var t2 := Vector2(tangent.x, tangent.z)
	if t2.length_squared() <= 0.000001:
		t2 = Vector2(0.0, -1.0)
	t2 = t2.normalized()
	var right := Vector2(-t2.y, t2.x)
	return {"pos": pos, "xz": Vector2(pos.x, pos.z), "tangent": t2, "right": right, "station_m": s}


static func _offset_point(frame: Dictionary, offset: float) -> Vector2:
	var right: Vector2 = frame["right"]
	return (frame["xz"] as Vector2) + right * offset


static func _stable_lane_id(prefix: String, host_id: StringName, revision: int, seed: String) -> StringName:
	return StringName("%s:%s:%s:%s" % [prefix, String(host_id), str(revision), seed])


static func _default_lane_id(segment_id: StringName, direction: int, index: int) -> StringName:
	return StringName("lane:%s:%s:%d" % [String(segment_id), "fwd" if direction >= 0 else "back", index])


static func _hermite(p0: Vector2, t0: Vector2, p1: Vector2, t1: Vector2, length: float, u: float) -> Vector2:
	var u2 := u * u
	var u3 := u2 * u
	var h00 := 2.0 * u3 - 3.0 * u2 + 1.0
	var h10 := u3 - 2.0 * u2 + u
	var h01 := -2.0 * u3 + 3.0 * u2
	var h11 := u3 - u2
	return p0 * h00 + t0 * (h10 * length) + p1 * h01 + t1 * (h11 * length)


static func _hermite_tangent(p0: Vector2, t0: Vector2, p1: Vector2, t1: Vector2, length: float, u: float) -> Vector2:
	var u2 := u * u
	var d00 := 6.0 * u2 - 6.0 * u
	var d10 := 3.0 * u2 - 4.0 * u + 1.0
	var d01 := -6.0 * u2 + 6.0 * u
	var d11 := 3.0 * u2 - 2.0 * u
	var d := (p1 - p0) * d00 + t0 * (d10 * length) + t1 * (d11 * length)
	if d.length_squared() <= 0.000001:
		return t0
	return d.normalized()


## Build a complete lane-addition plan without changing the graph.
## params: start_m, end_m, side (+1 right / -1 left), arrival ("continue"/"merge"),
## branch_m (optional), taper_in_m, taper_out_m, target_id, target_lane_id,
## target_join_m, target_station_m (tip / end), end_extra_offset_m, end_m.
static func plan(network: RoadNetwork, host_id: StringName, params: Dictionary = {}) -> Dictionary:
	if network == null:
		return _fail("No road network.")
	var host := network.get_segment(host_id)
	if host == null:
		return _fail("The selected road no longer exists.")
	if host.profile == null or host.profile.is_path():
		return _fail("Lane changes need a drivable street.")
	var length := host.get_length()
	if length < 2.0:
		return _fail("The road is too short to widen.")
	var side := int(params.get("side", 1))
	if side != 1 and side != -1:
		return _fail("Choose the left or right side of the road.")
	var arrival := str(params.get("arrival", ARRIVAL_CONTINUE))
	if arrival == "follow" or arrival == "branch":
		arrival = ARRIVAL_CONTINUE
	if arrival != ARRIVAL_CONTINUE and arrival != ARRIVAL_MERGE:
		return _fail("Choose Continue beside or Merge into lane.")
	var width := lane_width_for(host)
	var start_m := float(params.get("start_m", 20.0))
	var end_m := float(params.get("end_m", length - 17.0))
	var taper_in := float(params.get("taper_in_m", DEFAULT_TAPER_M))
	var taper_out := float(params.get("taper_out_m", DEFAULT_TAPER_M))
	var branch_given := params.has("branch_m") and float(params.get("branch_m", -1.0)) >= 0.0
	var branch_m := float(params.get("branch_m", -1.0))
	if start_m < 0.0 or start_m > length - 2.0:
		return _fail("The lane needs at least 2 m of road.")
	taper_in = clampf(taper_in, 2.0, maxf(2.0, length - start_m))
	taper_out = clampf(taper_out, 2.0, maxf(2.0, length - start_m))
	if end_m > length + 0.0001:
		return _fail("The lane must stay on the selected road.")
	if end_m <= start_m + taper_in + 1.0:
		return _fail("The road is too short for the entry taper and a full lane.")
	if branch_given and (branch_m <= start_m + taper_in + 0.5 or branch_m >= end_m - 0.5):
		return _fail("The split marker must sit after the entry taper and before the lane end.")
	var target_id: StringName = StringName(str(params.get("target_id", String(host_id))))
	var target := network.get_segment(target_id)
	if target == null:
		return _fail("The receiving road no longer exists.")
	if target_id != host_id and target.profile != null and target.profile.is_path():
		return _fail("The receiving road cannot carry motor lanes.")
	var target_length := target.get_length()
	var target_join := float(params.get("target_join_m", 0.0))
	if target_join < 0.0 or target_join > target_length:
		return _fail("The receiving station is outside that road.")
	var same_host := target_id == host_id
	if same_host and branch_given:
		target_join = branch_m
	var available := (end_m - branch_m) if branch_given else (end_m - start_m)
	var full_span := available
	var tip_m := end_m
	if arrival == ARRIVAL_MERGE:
		if same_host:
			tip_m = end_m
			available = tip_m - (branch_m if branch_given else start_m)
			var required := taper_in + MIN_PARALLEL_M + taper_out if not branch_given else MIN_PARALLEL_M + taper_out
			if available + 0.0001 < required:
				var need := required - available
				return _fail("Needs %.0f m more before the road end to merge." % ceilf(need))
			full_span = available - taper_out
		else:
			var target_tip := float(params.get("target_station_m", target_length))
			target_tip = clampf(target_tip, target_join, target_length)
			var target_room := target_tip - target_join
			var required_t := MIN_PARALLEL_M + taper_out
			if target_room + 0.0001 < required_t:
				return _fail("Needs %.0f m more before the receiving road end to merge." % ceilf(required_t - target_room))
			full_span = target_room - taper_out
			tip_m = target_tip
	if arrival == ARRIVAL_CONTINUE and branch_given:
		full_span = available
	if branch_given and arrival == ARRIVAL_CONTINUE and not same_host:
		if target_join >= target_length - 0.5:
			return _fail("The receiving road has no room for a lane beside it.")

	var revision := int(network.get_revision())
	var entry_end := start_m + taper_in
	var approach_end := branch_m if branch_given else end_m
	var parallel_end := approach_end if (arrival == ARRIVAL_CONTINUE or branch_given) else end_m - taper_out
	if arrival == ARRIVAL_MERGE and not branch_given:
		parallel_end = end_m - taper_out
	var offset_host := offset_for(host, side, width)
	var existing_host := existing_lane_center(host.profile, side)
	var existing_host_width := existing_lane_width(host.profile)
	var host_frame_start := frame_at(host, start_m)
	var host_frame_split := frame_at(host, branch_m if branch_given else end_m)

	var lane_id := _stable_lane_id("add", host_id, revision, "%d:%d:%s" % [side, int(round(start_m * 10.0)), arrival])
	var branch_id := _stable_lane_id("branch", host_id, revision, "%d:%d" % [side, int(round((branch_m if branch_given else end_m) * 10.0))])
	var continue_id := _stable_lane_id("cont", target_id, revision, "%d:%d" % [side, int(round(target_join * 10.0))])
	var target_lane_id: StringName = StringName(str(params.get("target_lane_id", String(_default_lane_id(target_id, 1 if target.profile == null or target.profile.lane_fwd > 0 or target.profile.one_way <= 0 else -1, 0)))))
	if arrival == ARRIVAL_MERGE and target_id == host_id:
		target_lane_id = _default_lane_id(host_id, 1 if host.profile.lane_fwd > 0 or host.profile.one_way <= 0 else -1, 0)

	var lanes: Array[Dictionary] = []
	# Host entry taper and full parallel strip.
	lanes.append({
		"id": StringName("%s:e" % String(lane_id)), "lane_id": lane_id, "role": ROLE_ENTRY,
		"segment_id": host_id, "side": side, "arrival": arrival,
		"from_m": start_m, "to_m": entry_end, "width_from": 0.0, "width_to": width,
		"offset_m": offset_host, "split_m": branch_m if branch_given else -1.0,
	})
	var parallel_to := approach_end
	if arrival == ARRIVAL_MERGE and not branch_given:
		parallel_to = parallel_end
	if branch_given:
		parallel_to = branch_m
	lanes.append({
		"id": StringName("%s:f" % String(lane_id)), "lane_id": lane_id, "role": ROLE_FULL,
		"segment_id": host_id, "side": side, "arrival": arrival,
		"from_m": entry_end, "to_m": parallel_to, "width_from": width, "width_to": width,
		"offset_m": offset_host, "split_m": branch_m if branch_given else -1.0,
	})

	# Samples for approach, outgoing branch and end taper / merge strip.
	var samples: Array[Dictionary] = []
	var step := SAMPLE_STEP_M
	var s := start_m
	while s <= parallel_to + 0.0001:
		var f := frame_at(host, s)
		var w := 0.0
		if s <= entry_end:
			w = width * clampf((s - start_m) / maxf(taper_in, 0.001), 0.0, 1.0)
		else:
			w = width
		var center := _offset_point(f, offset_host)
		var right: Vector2 = f["right"]
		var tangent: Vector2 = f["tangent"]
		samples.append({
			"station_m": s, "part": "approach", "center": center,
			"tangent": tangent, "right": right, "width": w,
			"inner_edge": center - right * (w * 0.5) * float(side),
			"outer_edge": center + right * (w * 0.5) * float(side),
			"offset_m": offset_host, "segment_id": host_id,
		})
		s += step
	if samples.is_empty() or float(samples[-1]["station_m"]) < parallel_to - 0.001:
		var f_end := frame_at(host, parallel_to)
		var c_end := _offset_point(f_end, offset_host)
		var r_end: Vector2 = f_end["right"]
		samples.append({
			"station_m": parallel_to, "part": "approach", "center": c_end,
			"tangent": f_end["tangent"], "right": r_end, "width": width,
			"inner_edge": c_end - r_end * (width * 0.5) * float(side),
			"outer_edge": c_end + r_end * (width * 0.5) * float(side),
			"offset_m": offset_host, "segment_id": host_id,
		})

	var split_point := Vector2.ZERO
	var split_tangent := Vector2(0.0, -1.0)
	if branch_given:
		var fs := frame_at(host, branch_m)
		split_point = _offset_point(fs, offset_host)
		split_tangent = fs["tangent"]
	if arrival == ARRIVAL_MERGE and not branch_given:
		# End fill narrows the added strip back into the existing lane.
		var taper_start := maxf(entry_end, end_m - taper_out)
		lanes.append({
			"id": StringName("%s:m" % String(lane_id)), "lane_id": lane_id, "role": ROLE_END_FILL,
			"segment_id": host_id, "side": side, "arrival": arrival,
			"from_m": taper_start, "to_m": end_m, "width_from": width, "width_to": 0.0,
			"offset_from_m": offset_host,
			"offset_to_m": existing_host + float(side) * existing_host_width * 0.5,
			"successor_lane_id": target_lane_id, "split_m": -1.0,
		})
		var s2 := taper_start
		while s2 < end_m - 0.001:
			s2 = minf(end_m, s2 + step)
			var u := clampf((s2 - taper_start) / maxf(end_m - taper_start, 0.001), 0.0, 1.0)
			var f2 := frame_at(host, s2)
			var w2 := lerpf(width, 0.0, u)
			var tip_offset := existing_host + float(side) * existing_host_width * 0.5
			var off2 := lerpf(offset_host, tip_offset, u)
			var c2 := _offset_point(f2, off2)
			var r2: Vector2 = f2["right"]
			samples.append({
				"station_m": s2, "part": "merge_taper", "center": c2,
				"tangent": f2["tangent"], "right": r2, "width": w2,
				"inner_edge": c2 - r2 * (w2 * 0.5) * float(side),
				"outer_edge": c2 + r2 * (w2 * 0.5) * float(side),
				"offset_m": off2, "segment_id": host_id,
			})
		parallel_end = taper_start
	elif arrival == ARRIVAL_CONTINUE and not branch_given:
		# Plain lane widening that ends with an end fill at the host end.
		var taper_start_c := maxf(entry_end, end_m - taper_out)
		if end_m - entry_end > taper_out + 0.01:
			lanes.append({
				"id": StringName("%s:x" % String(lane_id)), "lane_id": lane_id, "role": ROLE_END_FILL,
				"segment_id": host_id, "side": side, "arrival": arrival,
				"from_m": taper_start_c, "to_m": end_m, "width_from": width, "width_to": 0.0,
				"offset_m": offset_host, "split_m": -1.0,
			})
			var s3 := taper_start_c
			while s3 < end_m - 0.001:
				s3 = minf(end_m, s3 + step)
				var u3 := clampf((s3 - taper_start_c) / maxf(end_m - taper_start_c, 0.001), 0.0, 1.0)
				var f3 := frame_at(host, s3)
				var w3 := lerpf(width, 0.0, u3)
				var c3 := _offset_point(f3, offset_host)
				var r3: Vector2 = f3["right"]
				samples.append({
					"station_m": s3, "part": "end_fill", "center": c3,
					"tangent": f3["tangent"], "right": r3, "width": w3,
					"inner_edge": c3 - r3 * (w3 * 0.5) * float(side),
					"outer_edge": c3 + r3 * (w3 * 0.5) * float(side),
					"offset_m": offset_host, "segment_id": host_id,
				})
			parallel_end = taper_start_c

	var target_successor := target_lane_id
	var split_after_m := branch_m
	var target_offset := existing_lane_center(target.profile, side) + float(side) * (existing_lane_width(target.profile) + width) * 0.5
	if branch_given:
		# Outgoing lane leaves the split point with the exact host offset and tangent.
		var target_frame_start := frame_at(target, target_join)
		var target_parallel_end := target_join
		var outgoing_end_point := Vector2.ZERO
		var outgoing_end_tangent: Vector2 = target_frame_start["tangent"]
		if same_host and arrival == ARRIVAL_CONTINUE:
			var fe := frame_at(host, end_m)
			outgoing_end_point = _offset_point(fe, offset_host + float(params.get("end_extra_offset_m", 0.0)) * float(side))
			outgoing_end_tangent = fe["tangent"]
			lanes.append({
				"id": StringName("%s:b" % String(lane_id)), "lane_id": branch_id, "role": ROLE_BRANCH,
				"segment_id": host_id, "side": side, "arrival": arrival,
				"from_m": branch_m, "to_m": end_m, "width_from": width, "width_to": width,
				"offset_m": offset_host, "predecessor_lane_id": lane_id,
				"successor_lane_id": continue_id, "split_m": branch_m,
			})
			lanes.append({
				"id": StringName("%s:c" % String(lane_id)), "lane_id": continue_id, "role": ROLE_CONTINUE,
				"segment_id": host_id, "side": side, "arrival": arrival,
				"from_m": end_m, "to_m": end_m, "width_from": width, "width_to": width,
				"offset_m": offset_host, "predecessor_lane_id": branch_id,
			})
		elif same_host and arrival == ARRIVAL_MERGE:
			var required_end := branch_m + MIN_PARALLEL_M + taper_out
			if end_m + 0.0001 < required_end:
				return _fail("Needs %.0f m more before the road end to merge." % ceilf(required_end - end_m))
			target_parallel_end = end_m - taper_out
			parallel_end = target_parallel_end
			var tip_frame := frame_at(host, end_m)
			var tip_offset := existing_host + float(side) * existing_host_width * 0.5
			outgoing_end_point = _offset_point(tip_frame, tip_offset)
			outgoing_end_tangent = tip_frame["tangent"]
			lanes.append({
				"id": StringName("%s:b" % String(lane_id)), "lane_id": branch_id, "role": ROLE_BRANCH,
				"segment_id": host_id, "side": side, "arrival": arrival,
				"from_m": branch_m, "to_m": target_parallel_end, "width_from": width, "width_to": width,
				"offset_m": offset_host, "predecessor_lane_id": lane_id,
				"successor_lane_id": branch_id, "split_m": branch_m,
			})
			lanes.append({
				"id": StringName("%s:m" % String(lane_id)), "lane_id": branch_id, "role": ROLE_MERGE,
				"segment_id": host_id, "side": side, "arrival": arrival,
				"from_m": target_parallel_end, "to_m": end_m, "width_from": width, "width_to": 0.0,
				"offset_from_m": offset_host, "offset_to_m": tip_offset,
				"predecessor_lane_id": branch_id, "successor_lane_id": target_lane_id,
				"split_m": branch_m,
			})
			target_successor = target_lane_id
		elif arrival == ARRIVAL_CONTINUE and not same_host:
			if target_join >= target_length - 0.5:
				return _fail("The receiving road has no room for a lane beside it.")
			outgoing_end_point = _offset_point(target_frame_start, offset_host if absf(existing_host - existing_lane_center(target.profile, side)) < 0.01 else target_offset)
			outgoing_end_point = (target_frame_start["xz"] as Vector2) + (target_frame_start["right"] as Vector2) * target_offset
			outgoing_end_tangent = target_frame_start["tangent"]
			lanes.append({
				"id": StringName("%s:b" % String(lane_id)), "lane_id": branch_id, "role": ROLE_BRANCH,
				"segment_id": host_id, "side": side, "arrival": arrival,
				"from_m": branch_m, "to_m": end_m, "width_from": width, "width_to": width,
				"offset_m": offset_host, "predecessor_lane_id": lane_id,
				"successor_lane_id": continue_id, "split_m": branch_m,
			})
			lanes.append({
				"id": StringName("%s:c" % String(lane_id)), "lane_id": continue_id, "role": ROLE_CONTINUE,
				"segment_id": target_id, "side": side, "arrival": arrival,
				"from_m": target_join, "to_m": target_length, "width_from": width, "width_to": width,
				"offset_m": target_offset, "predecessor_lane_id": branch_id,
			})
			target_successor = continue_id
			target_parallel_end = target_length - taper_out
		elif arrival == ARRIVAL_MERGE and not same_host:
			var target_tip := clampf(float(params.get("target_station_m", target_length)), target_join, target_length)
			var room := target_tip - target_join
			if room + 0.0001 < MIN_PARALLEL_M + taper_out:
				return _fail("Needs %.0f m more before the receiving road end to merge." % ceilf(MIN_PARALLEL_M + taper_out - room))
			target_parallel_end = target_join + minf(full_span, room - taper_out)
			var tip_frame_t := frame_at(target, target_tip)
			var tip_offset_t := existing_lane_center(target.profile, side) + float(side) * existing_lane_width(target.profile) * 0.5
			outgoing_end_point = _offset_point(tip_frame_t, tip_offset_t)
			outgoing_end_tangent = tip_frame_t["tangent"]
			lanes.append({
				"id": StringName("%s:b" % String(lane_id)), "lane_id": branch_id, "role": ROLE_BRANCH,
				"segment_id": host_id, "side": side, "arrival": arrival,
				"from_m": branch_m, "to_m": end_m, "width_from": width, "width_to": width,
				"offset_m": offset_host, "predecessor_lane_id": lane_id,
				"successor_lane_id": branch_id, "split_m": branch_m,
			})
			lanes.append({
				"id": StringName("%s:m" % str(lane_id)), "lane_id": branch_id, "role": ROLE_MERGE,
				"segment_id": target_id, "side": side, "arrival": arrival,
				"from_m": target_parallel_end, "to_m": target_tip, "width_from": width, "width_to": 0.0,
				"offset_from_m": target_offset, "offset_to_m": tip_offset_t,
				"predecessor_lane_id": branch_id, "successor_lane_id": target_lane_id,
				"split_m": branch_m,
			})
			target_successor = target_lane_id
		var curve_len := split_point.distance_to(outgoing_end_point)
		var sample_count := maxi(3, int(ceil(curve_len / step)))
		var prev_point := split_point
		samples.append({
			"station_m": branch_m, "part": "outgoing", "center": split_point,
			"tangent": split_tangent, "right": (Vector2(-split_tangent.y, split_tangent.x)),
			"width": width,
			"inner_edge": split_point - Vector2(-split_tangent.y, split_tangent.x) * (width * 0.5) * float(side),
			"outer_edge": split_point + Vector2(-split_tangent.y, split_tangent.x) * (width * 0.5) * float(side),
			"offset_m": offset_host, "segment_id": host_id, "path_m": 0.0,
		})
		for i in range(1, sample_count + 1):
			var u := float(i) / float(sample_count)
			var pt := _hermite(split_point, split_tangent, outgoing_end_point, outgoing_end_tangent, maxf(curve_len, 0.01), u)
			var tan := _hermite_tangent(split_point, split_tangent, outgoing_end_point, outgoing_end_tangent, maxf(curve_len, 0.01), u)
			var r := Vector2(-tan.y, tan.x)
			var w_out := width
			var offset_out := offset_host
			if arrival == ARRIVAL_MERGE:
				var taper_begin_u := 0.0
				if same_host:
					taper_begin_u = clampf((target_parallel_end - branch_m) / maxf(end_m - branch_m, 0.01), 0.0, 1.0)
				else:
					taper_begin_u = maxf(0.0, 1.0 - taper_out / maxf(curve_len, 0.01))
				if u > taper_begin_u:
					var mu := clampf((u - taper_begin_u) / maxf(1.0 - taper_begin_u, 0.0001), 0.0, 1.0)
					w_out = lerpf(width, 0.0, mu)
			samples.append({
				"station_m": branch_m + curve_len * u, "part": "outgoing", "center": pt,
				"tangent": tan, "right": r, "width": w_out,
				"inner_edge": pt - r * (w_out * 0.5) * float(side),
				"outer_edge": pt + r * (w_out * 0.5) * float(side),
				"offset_m": offset_out, "segment_id": host_id, "path_m": prev_point.distance_to(pt),
			})
			prev_point = pt
	else:
		# Direct merge into a different receiving road without a branch marker.
		if arrival == ARRIVAL_MERGE and not same_host:
			var target_tip2 := clampf(float(params.get("target_station_m", target_length)), target_join, target_length)
			var target_parallel_end2 := target_join + minf(available, target_tip2 - target_join - taper_out)
			var tip_offset2 := existing_lane_center(target.profile, side) + float(side) * existing_lane_width(target.profile) * 0.5
			lanes.append({
				"id": StringName("%s:m" % str(lane_id)), "lane_id": lane_id, "role": ROLE_MERGE,
				"segment_id": target_id, "side": side, "arrival": arrival,
				"from_m": target_join, "to_m": target_tip2, "width_from": width, "width_to": 0.0,
				"offset_from_m": target_offset, "offset_to_m": tip_offset2,
				"predecessor_lane_id": lane_id, "successor_lane_id": target_lane_id,
			})
			target_successor = target_lane_id
			parallel_end = maxf(parallel_end, target_join)
		elif arrival == ARRIVAL_CONTINUE and not same_host:
			var target_offset2 := existing_lane_center(target.profile, side) + float(side) * (existing_lane_width(target.profile) + width) * 0.5
			lanes.append({
				"id": StringName("%s:c" % str(lane_id)), "lane_id": continue_id, "role": ROLE_CONTINUE,
				"segment_id": target_id, "side": side, "arrival": arrival,
				"from_m": target_join, "to_m": target_length, "width_from": width, "width_to": width,
				"offset_m": target_offset2, "predecessor_lane_id": lane_id,
			})
			target_successor = continue_id

	# Pricing: integer cents from the added asphalt area.
	var entry_area := 0.5 * width * taper_in
	var full_length := 0.0
	for lane in lanes:
		if str(lane.get("role", "")) in [ROLE_FULL, ROLE_BRANCH, ROLE_CONTINUE]:
			full_length += maxf(float(lane.get("to_m", 0.0)) - float(lane.get("from_m", 0.0)), 0.0)
	var taper_area := 0.5 * width * taper_out if (arrival == ARRIVAL_MERGE or not branch_given) else 0.0
	if branch_given and arrival == ARRIVAL_CONTINUE and same_host:
		taper_area = 0.0
		full_length = (entry_end - start_m) * 0.0 + maxf(branch_m - entry_end, 0.0) + maxf(end_m - branch_m, 0.0)
	var area := entry_area + full_length * width + taper_area
	var price_cents := int(round(area * float(RoadProfile.ASPHALT_CENTS_PER_M2)))
	if price_cents < 0:
		price_cents = 0
	var blocked := false
	var blocked_reason := ""
	var parking_approval := false
	var parking_lost := 0
	var sites: Array[Dictionary] = []
	for raw_extra in params.get("affected_sites", []):
		if raw_extra is Dictionary:
			sites.append((raw_extra as Dictionary).duplicate(true))
	# Wave 5: real service screening for parking bays, parcels, buildings and protected lots.
	var profile_host := host.profile
	if profile_host != null and not profile_host.is_path():
		var has_parking := false
		if side > 0 and profile_host.parking_r != RoadProfile.Parking.NONE:
			has_parking = true
		elif side < 0 and profile_host.parking_l != RoadProfile.Parking.NONE:
			has_parking = true
		if has_parking:
			parking_lost = maxi(0, int(floor((end_m - start_m) / 6.0)))
			for bay_index in parking_lost:
				sites.append({"kind": "parking", "id": "bay_%d" % bay_index, "side": side})
			if parking_lost > 0 and not bool(params.get("accept_parking_loss", false)):
				parking_approval = true
				blocked = true
				blocked_reason = "Use %d parking spaces" % parking_lost
	# Footprint polygon of the added strip (inner and outer edges, every second sample).
	var footprint := PackedVector2Array()
	var inner_points: Array[Vector2] = []
	var outer_points: Array[Vector2] = []
	for i in range(0, samples.size(), 2):
		var sample: Dictionary = samples[i]
		if float(sample.get("width", 0.0)) <= 0.001:
			continue
		inner_points.append(sample["inner_edge"] as Vector2)
		outer_points.append(sample["outer_edge"] as Vector2)
	if not outer_points.is_empty():
		for pt in outer_points:
			footprint.append(pt)
		for i in range(inner_points.size() - 1, -1, -1):
			footprint.append(inner_points[i])
	if footprint.size() >= 3:
		var parcels := ServiceLocator.get_service(&"parcels") as ParcelManager
		if parcels != null:
			for parcel in parcels.parcels_intersecting_polygon(footprint):
				if parcel == null:
					continue
				if parcel.is_community_lot():
					blocked = true
					blocked_reason = "This street belongs to a community (protected parcel %s). Revise the community to edit it." % String(parcel.id)
					sites.append({"kind": "community_parcel", "id": parcel.id})
				elif parcel.is_locked():
					blocked = true
					blocked_reason = "This lane would affect protected parcel %s." % String(parcel.id)
					sites.append({"kind": "protected_parcel", "id": parcel.id})
				elif not parcel.get_building_ids().is_empty() or not parcel.get_protected_building_ids().is_empty():
					blocked = true
					blocked_reason = "This lane would displace a building on parcel %s." % String(parcel.id)
					sites.append({"kind": "occupied_parcel", "id": parcel.id})
		var buildings := ServiceLocator.get_service(&"buildings") as BuildingRegistry
		if buildings != null:
			for instance in buildings.overlaps_polygon(footprint):
				if instance == null:
					continue
				blocked = true
				blocked_reason = "This lane would displace building %s." % String(instance.id)
				sites.append({"kind": "building", "id": instance.id})
	# Wave 8: automatic driveway discovery from built parcels near the host.
	var discovered: Array[Dictionary] = []
	if bool(params.get("auto_entrances", true)) and footprint.size() >= 3 and samples.size() >= 2:
		var parcels_auto := ServiceLocator.get_service(&"parcels") as ParcelManager
		if parcels_auto != null:
			for parcel in parcels_auto.get_parcels():
				if parcel == null or (parcel.get_building_ids().is_empty() and parcel.get_protected_building_ids().is_empty()):
					continue
				var polygon := parcel.get_polygon()
				if polygon.size() < 3:
					continue
				var centroid := parcel.get_centroid()
				var best_index := -1
				var best_distance := 12.0
				for i in samples.size():
					var probe: Dictionary = samples[i]
					var point: Vector2 = probe.get("center", Vector2.ZERO)
					var distance := point.distance_to(centroid)
					if distance < best_distance:
						best_distance = distance
						best_index = i
				if best_index < 0:
					continue
				var probe: Dictionary = samples[best_index]
				var point: Vector2 = probe.get("center", Vector2.ZERO)
				var right: Vector2 = probe.get("right", Vector2.RIGHT)
				var lateral := (centroid - point).dot(right)
				var parcel_side := 1 if lateral >= 0.0 else -1
				var ratio := float(best_index) / float(maxi(samples.size() - 1, 1))
				var approx_station := lerpf(start_m, end_m, ratio)
				var entry := {"kind": "entrance", "id": String(parcel.id), "station_m": approx_station, "side": parcel_side, "auto": true}
				discovered.append(entry)
				sites.append(entry.duplicate(true))
				if not blocked and parcel_side == side and approx_station >= start_m and approx_station <= end_m:
					blocked = true
					blocked_reason = "This lane would block the entrance at %.0f m." % approx_station
	if not blocked:
		for raw_entrance in params.get("entrances", []):
			if not raw_entrance is Dictionary:
				continue
			var entrance: Dictionary = raw_entrance
			var station := float(entrance.get("station_m", -1.0))
			if station >= start_m and station <= end_m and (not entrance.has("side") or int(entrance["side"]) == side):
				blocked = true
				blocked_reason = "This lane would block the entrance at %.0f m." % station
				sites.append({"kind": "entrance", "id": entrance.get("id", "entrance"), "station_m": station})
				break
	if not blocked and bool(params.get("community_owned", false)):
		blocked = true
		blocked_reason = "This street belongs to a community. Revise the community to edit it."
	if bool(params.get("protected", false)) and not blocked:
		blocked = true
		blocked_reason = "This edge is protected. Choose another side or station."
	if bool(params.get("occupied", false)) and not blocked:
		blocked = true
		blocked_reason = "An occupied site blocks this lane."
	return {
		"parking_loss": parking_lost, "parking_lost": parking_lost,
		"parking_approval_required": parking_approval,
		"parking_conversion": parking_lost > 0 and bool(params.get("accept_parking_loss", false)),
		"ok": true, "revision": revision,
		"host_id": host_id, "target_id": target_id, "side": side, "arrival": arrival,
		"lane_width": width, "offset_m": offset_host, "target_offset_m": target_offset,
		"start_m": start_m, "entry_end_m": entry_end, "end_m": end_m,
		"branch_m": branch_m if branch_given else -1.0, "split_m": branch_m if branch_given else -1.0,
		"split_point": split_point, "split_tangent": split_tangent,
		"parallel_end_m": parallel_end, "taper_in_m": taper_in, "taper_out_m": taper_out,
		"full_span_m": full_span, "tip_m": tip_m,
		"lane_id": lane_id, "branch_lane_id": branch_id,
		"continue_lane_id": continue_id, "merge_lane_id": lane_id,
		"target_lane_id": target_lane_id, "target_successor_id": target_successor,
		"has_branch": branch_given, "target_join_m": target_join,
		"samples": samples, "lanes": lanes,
		"price_cents": price_cents, "cost_cents": price_cents, "delta_cents": price_cents,
		"blocked": blocked, "blocked_reason": blocked_reason,
		"affected_sites": sites, "reason": blocked_reason,
		"auto_entrances": discovered,
	}


static func _fail(reason: String) -> Dictionary:
	return {
		"ok": false, "reason": reason, "revision": 0, "has_branch": false,
		"samples": [], "lanes": [], "price_cents": 0, "cost_cents": 0, "delta_cents": 0,
		"blocked": false, "blocked_reason": "", "affected_sites": [],
		"split_point": Vector2.ZERO, "split_tangent": Vector2(0.0, -1.0),
	}


static func validate_plan(network: RoadNetwork, plan: Dictionary) -> String:
	if network == null:
		return "The district road network is unavailable."
	if not bool(plan.get("ok", false)):
		return "This lane plan is not valid."
	if bool(plan.get("blocked", false)):
		return str(plan.get("blocked_reason", "This lane change is blocked."))
	var host_id := StringName(str(plan.get("host_id", "")))
	if network.get_segment(host_id) == null:
		return "The selected road no longer exists."
	var target_id := StringName(str(plan.get("target_id", "")))
	if network.get_segment(target_id) == null:
		return "The receiving road no longer exists."
	if int(plan.get("revision", -1)) != int(network.get_revision()):
		return "The district changed. Plan this lane edit again."
	for raw in plan.get("lanes", []):
		var row: Dictionary = raw
		if network.get_segment(StringName(str(row.get("segment_id", "")))) == null:
			return "A road in this lane edit no longer exists."
	return ""


static func apply_plan(network: RoadNetwork, plan: Dictionary) -> Dictionary:
	var problem := validate_plan(network, plan)
	if not problem.is_empty():
		return {"ok": false, "reason": problem, "applied": 0}
	var applied := 0
	for raw in plan.get("lanes", []):
		var row: Dictionary = raw
		var segment := network.get_segment(StringName(str(row.get("segment_id", ""))))
		if segment == null:
			return {"ok": false, "reason": "A road in this lane edit no longer exists.", "applied": 0}
		segment.lane_edits.append(row.duplicate(true))
		applied += 1
	return {"ok": true, "reason": "", "applied": applied}


## Map one interval row into a cut piece [offset_m, offset_m + window_m] of a host.
static func remap_for_split(entries: Array, source_id: StringName, new_id: StringName,
		offset_m: float, window_m: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in entries:
		if not raw is Dictionary:
			continue
		var row: Dictionary = (raw as Dictionary).duplicate(true)
		if StringName(str(row.get("segment_id", ""))) != source_id:
			out.append(row)
			continue
		var from_m := float(row.get("from_m", 0.0))
		var to_m := float(row.get("to_m", 0.0))
		var lo := maxf(from_m, offset_m)
		var hi := minf(to_m, offset_m + window_m)
		if hi <= lo + 0.01:
			continue
		var span := maxf(to_m - from_m, 0.0001)
		var f0 := (lo - from_m) / span
		var f1 := (hi - from_m) / span
		var w0 := float(row.get("width_from", row.get("width", 0.0)))
		var w1 := float(row.get("width_to", row.get("width", w0)))
		row["segment_id"] = new_id
		row["from_m"] = lo - offset_m
		row["to_m"] = hi - offset_m
		row["width_from"] = lerpf(w0, w1, f0)
		row["width_to"] = lerpf(w0, w1, f1)
		row["id"] = StringName("%s:%s" % [str(row.get("id", "lane")), String(new_id)])
		row["split_remap"] = true
		out.append(row)
	return out
