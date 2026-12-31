class_name AutonomyNavigator
extends Node
## Multi-floor 2D Occupancy Grid SLAM (Floor 1 Basement + Floor 2 Main Level),
## 8-connected Frontier Exploration, A* path planner with Pure-Pursuit lookahead,
## autonomous stairwell ascent/descent, VFH+ avoidance, RTH (0,0,0), and Tier 0-5 Command Arbiter.

signal map_updated
signal floor_changed(new_floor: int)
signal mode_changed(new_mode: String, reason: String)
signal audit_event_logged(entry: Dictionary)

enum FlightMode {
	DISARMED,
	TAKEOFF,
	HOVER_MANUAL,
	CLICK_TO_MOVE,
	AUTO_RECON,
	RETURN_TO_ORIGIN,
	LANDING,
	EMERGENCY_STOP,
}

enum ReconPolicy {
	INDOOR_MULTI_FLOOR,
	NEIGHBORHOOD_STREET_SWEEP,
	MOUNTAIN_CORRIDOR_RECON,
}

const NUM_FLOORS: int = 2
const GRID_SIZE: int = 120
const FLOOR_SPLIT_Y: float = 3.05 ## Above this altitude = Floor 2 (index 1)

## Dynamic SLAM map bounds (0.25m/cell = 30m in House M1; 0.85m/cell = 102m in Neighborhood)
var cell_size_m: float = 0.25
var map_center_xz: Vector2 = Vector2.ZERO

## Per-floor SLAM maps (index 0 = Floor 1 Basement, index 1 = Floor 2 Main Living)
var floor_maps: Array[Dictionary] = []
var current_floor: int = 0
var active_target_world: Vector2 = Vector2.ZERO
var active_target_floor: int = 0
var has_active_target: bool = false
var current_path_world: PackedVector2Array = PackedVector2Array()

var current_mode: FlightMode = FlightMode.DISARMED
var active_owner_tier: int = 2
var active_owner_id: String = "GCS_ADMIN"
var audit_log: Array[Dictionary] = []

var cruise_clearance_m: float = 1.25
var outdoor_agl_m: float = 6.5
var max_auto_speed_mps: float = 2.0
var outdoor_terrain_mode: bool = false
var enable_indoor_stair_recon: bool = true
var recon_policy: ReconPolicy = ReconPolicy.INDOOR_MULTI_FLOOR
var terrain_height_provider: Callable = Callable()

## Stairwell vertical transition state
var _floor_transition_target: int = -1 ## -1 = none, 0 = down to F1, 1 = up to F2
var _stair_stage: int = 0 ## 0 = approach entry landing, 1 = climb/descend stairs
var _pending_click_target: Vector2 = Vector2.ZERO
var _has_pending_click: bool = false
var _floor_recon_done: Array[bool] = [false, false]

var _drone_pos_xz: Vector2 = Vector2.ZERO
var _drone_y: float = 0.0
var _drone_yaw: float = 0.0
var _last_lidar_angles: PackedFloat32Array = PackedFloat32Array()
var _last_lidar_ranges: PackedFloat32Array = PackedFloat32Array()
var _path_replan_timer_s: float = 0.0
var _goal_progress_timer_s: float = 0.0
var _best_goal_dist_m: float = 1e9
var _blocked_motion_timer_s: float = 0.0
var _backoff_timer_s: float = 0.0
var _backoff_vel_xz: Vector2 = Vector2.ZERO
var _last_desired_dir: Vector2 = Vector2.ZERO
var _bumper_contact_normal_xz: Vector2 = Vector2.ZERO
var _bumper_contact_fresh: bool = false
var _actual_vel_xz: Vector2 = Vector2.ZERO
var _glass_seal_log_cooldown_s: float = 0.0
var _last_vfh_steer_dir: Vector2 = Vector2.ZERO
var _path_blocked_log_cooldown_s: float = 0.0
var _frontier_refresh_accum_s: float = 0.0
var _scan_fov_rad: float = TAU
var _vision_scan_yaw_remaining: float = 0.0
var _sensor_bus: SensorBus
var _latest_scans_by_module: Dictionary = {} ## module_id -> RangeScanPacket Dictionary
var _fused_module_ids: PackedStringArray = PackedStringArray()
var _tof_alt_m: float = 0.0
var _tof_max_range_m: float = 6.0
var _has_tof_sensor: bool = false
var _recon_legs: Array[Dictionary] = []
var _recon_leg_idx: int = 0
var _flyover_log_cooldown_s: float = 0.0

## Zero-allocation A* Binary Min-Heap scratch buffers
const GRID_CELLS: int = GRID_SIZE * GRID_SIZE
var _astar_g: PackedFloat32Array = PackedFloat32Array()
var _astar_came_from: PackedInt32Array = PackedInt32Array()
var _astar_visit_stamp: PackedInt32Array = PackedInt32Array()
var _astar_closed_stamp: PackedInt32Array = PackedInt32Array()
var _astar_stamp: int = 0
var _heap_nodes: PackedInt32Array = PackedInt32Array()
var _heap_f: PackedFloat32Array = PackedFloat32Array()
var _heap_size: int = 0

## Microsecond frame-budget telemetry (ms)
var last_slam_ingest_ms: float = 0.0
var last_frontier_ms: float = 0.0
var last_astar_ms: float = 0.0


func _ready() -> void:
	_astar_g.resize(GRID_CELLS)
	_astar_came_from.resize(GRID_CELLS)
	_astar_visit_stamp.resize(GRID_CELLS)
	_astar_closed_stamp.resize(GRID_CELLS)
	_heap_nodes.resize(GRID_CELLS)
	_heap_f.resize(GRID_CELLS)
	reset_slam_map()


func reset_slam_map() -> void:
	floor_maps.clear()
	for _f in range(NUM_FLOORS):
		var gs := PackedInt32Array()
		gs.resize(GRID_CELLS)
		gs.fill(-1)
		var lo := PackedFloat32Array()
		lo.resize(GRID_CELLS)
		lo.fill(0.0)
		var top_y := PackedFloat32Array()
		top_y.resize(GRID_CELLS)
		top_y.fill(-100.0)
		var clr_abv := PackedByteArray()
		clr_abv.resize(GRID_CELLS)
		clr_abv.fill(0)
		floor_maps.append({
			"grid_state": gs,
			"grid_log_odds": lo,
			"grid_obs_top_y": top_y,
			"grid_clear_above": clr_abv,
			"frontier_cells": [] as Array[Vector2i],
			"trail_points": PackedVector2Array(),
			"unreachable": [] as Array[Vector2i],
			"explored_free": 0,
			"occupied_count": 0,
			"min_gx": GRID_SIZE,
			"max_gx": 0,
			"min_gz": GRID_SIZE,
			"max_gz": 0,
			"frontiers_dirty": true,
		})
	_floor_recon_done = [false, false]
	current_path_world.clear()
	has_active_target = false
	_floor_transition_target = -1
	_has_pending_click = false
	_frontier_refresh_accum_s = 0.0
	map_updated.emit()


func get_grid_half_m() -> float:
	return (float(GRID_SIZE) * cell_size_m) * 0.5


func configure_map_bounds(new_cell_size_m: float, new_center_xz: Vector2) -> void:
	cell_size_m = maxf(new_cell_size_m, 0.15)
	map_center_xz = new_center_xz
	reset_slam_map()


func get_floor_map(floor_idx: int) -> Dictionary:
	var idx: int = clampi(floor_idx, 0, NUM_FLOORS - 1)
	return floor_maps[idx]


func get_cruise_altitude_for_floor(floor_idx: int) -> float:
	if outdoor_terrain_mode:
		return get_terrain_ground_y(_drone_pos_xz) + outdoor_agl_m
	return (HouseBuilder.FLOOR2_Y if floor_idx >= 1 else HouseBuilder.FLOOR1_Y) + cruise_clearance_m


func get_terrain_ground_y(pos_xz: Vector2) -> float:
	if outdoor_terrain_mode and terrain_height_provider.is_valid():
		return float(terrain_height_provider.call(pos_xz.x, pos_xz.y))
	return HouseBuilder.FLOOR2_Y if current_floor == 1 else HouseBuilder.FLOOR1_Y


func get_total_explored_m2() -> float:
	var total_cells: int = 0
	for fm in floor_maps:
		total_cells += int(fm["explored_free"])
	return float(total_cells) * (cell_size_m * cell_size_m)


func get_active_frontiers_count() -> int:
	return (get_floor_map(current_floor)["frontier_cells"] as Array).size()


func get_mode_name(mode: FlightMode = current_mode) -> String:
	if _floor_transition_target >= 0 and mode in [FlightMode.AUTO_RECON, FlightMode.CLICK_TO_MOVE, FlightMode.RETURN_TO_ORIGIN]:
		return "STAIRS -> F%d" % (_floor_transition_target + 1)
	match mode:
		FlightMode.DISARMED: return "DISARMED"
		FlightMode.TAKEOFF: return "TAKEOFF"
		FlightMode.HOVER_MANUAL: return "MANUAL / HOVER"
		FlightMode.CLICK_TO_MOVE: return "CLICK-TO-MOVE"
		FlightMode.AUTO_RECON: return "AUTO RECON (F%d)" % (current_floor + 1)
		FlightMode.RETURN_TO_ORIGIN: return "RTH -> (0,0,0)"
		FlightMode.LANDING: return "LANDING"
		FlightMode.EMERGENCY_STOP: return "E-STOP (TIER 0)"
	return "UNKNOWN"


func request_mode(
	new_mode: FlightMode,
	sender_id: String,
	tier: int,
	reason: String,
	force_internal: bool = false
) -> bool:
	if not force_internal:
		if current_mode == FlightMode.EMERGENCY_STOP and tier > 2 and new_mode != FlightMode.DISARMED:
			return false
		if tier > active_owner_tier and current_mode in [FlightMode.CLICK_TO_MOVE, FlightMode.AUTO_RECON]:
			_log_audit("COMMAND_REJECTED", active_owner_id, sender_id, "Tier %d blocked by active Tier %d" % [tier, active_owner_tier])
			return false

	var old_owner: String = active_owner_id
	var old_mode_str: String = get_mode_name(current_mode)
	current_mode = new_mode
	if not force_internal:
		active_owner_tier = tier
		active_owner_id = sender_id
	_path_replan_timer_s = 0.0
	_goal_progress_timer_s = 0.0
	_best_goal_dist_m = 1e9
	_blocked_motion_timer_s = 0.0
	_backoff_timer_s = 0.0
	_floor_transition_target = -1
	_stair_stage = 0

	if new_mode == FlightMode.RETURN_TO_ORIGIN:
		_has_pending_click = false
		if current_floor > 0:
			_begin_floor_transition(0, "Descend stairs for RTH (0,0,0)")
		else:
			active_target_world = Vector2.ZERO
			active_target_floor = 0
			has_active_target = true
			_plan_path_to(Vector2.ZERO, 0)
	elif new_mode == FlightMode.AUTO_RECON:
		_has_pending_click = false
		_floor_recon_done = [false, false]
		for fm in floor_maps:
			(fm["unreachable"] as Array).clear()
		has_active_target = false
		current_path_world.clear()
		_build_recon_legs_for_policy()
		## Vision-only limited-FOV sensors (e.g., 91° Orbbec Gemini 2) do a 360° look-around spin at takeoff
		_vision_scan_yaw_remaining = TAU if (_scan_fov_rad < 5.5 and recon_policy == ReconPolicy.INDOOR_MULTI_FLOOR) else 0.0
	elif new_mode in [FlightMode.HOVER_MANUAL, FlightMode.DISARMED, FlightMode.EMERGENCY_STOP, FlightMode.LANDING]:
		_has_pending_click = false
		has_active_target = false
		current_path_world.clear()

	_log_audit("MISSION_OVERRIDDEN", old_owner, sender_id, "%s -> %s (%s)" % [old_mode_str, get_mode_name(new_mode), reason])
	mode_changed.emit(get_mode_name(new_mode), reason)
	return true


func set_click_to_move_target(
	world_xz: Vector2,
	target_floor: int = -1,
	sender_id: String = "GCS_ADMIN",
	tier: int = 2
) -> void:
	var dest_floor: int = current_floor if target_floor < 0 else clampi(target_floor, 0, NUM_FLOORS - 1)
	if current_mode == FlightMode.DISARMED or current_mode == FlightMode.EMERGENCY_STOP:
		_pending_click_target = world_xz
		active_target_floor = dest_floor
		_has_pending_click = true
		request_mode(FlightMode.TAKEOFF, sender_id, tier, "Takeoff before Click-to-Move (F%d)" % (dest_floor + 1))
		return

	request_mode(FlightMode.CLICK_TO_MOVE, sender_id, tier, "Target F%d (%.1f, %.1f)" % [dest_floor + 1, world_xz.x, world_xz.y])
	if dest_floor != current_floor:
		_pending_click_target = world_xz
		active_target_floor = dest_floor
		_has_pending_click = true
		_begin_floor_transition(dest_floor, "Stair transit to F%d target" % (dest_floor + 1))
	else:
		active_target_world = world_xz
		active_target_floor = dest_floor
		has_active_target = true
		_plan_path_to(world_xz, dest_floor)


func command_go_to_floor(target_floor: int, sender_id: String = "GCS_ADMIN", tier: int = 2) -> void:
	var dest: int = clampi(target_floor, 0, NUM_FLOORS - 1)
	var landing_pt := Vector2(HouseBuilder.STAIR_X, HouseBuilder.STAIR_TOP_Z if dest == 1 else HouseBuilder.STAIR_BOTTOM_Z)
	set_click_to_move_target(landing_pt, dest, sender_id, tier)


func _begin_floor_transition(dest_floor: int, reason: String) -> void:
	_floor_transition_target = dest_floor
	_stair_stage = 0
	var entry_pt: Vector2 = _get_stair_entry_for(dest_floor)
	active_target_world = entry_pt
	active_target_floor = current_floor
	has_active_target = true
	_path_replan_timer_s = 0.0
	_plan_path_to(entry_pt, current_floor)
	_log_audit("STAIR_TRANSITION", active_owner_id, "AUTONOMY", reason)


func _get_stair_entry_for(dest_floor: int) -> Vector2:
	if dest_floor == 1:
		return Vector2(HouseBuilder.STAIR_X, HouseBuilder.STAIR_BOTTOM_Z)
	return Vector2(HouseBuilder.STAIR_X, HouseBuilder.STAIR_TOP_Z)


func _get_stair_exit_for(dest_floor: int) -> Vector2:
	if dest_floor == 1:
		return Vector2(HouseBuilder.STAIR_X, HouseBuilder.STAIR_TOP_Z)
	return Vector2(HouseBuilder.STAIR_X, HouseBuilder.STAIR_BOTTOM_Z)


func log_discovery_event(message: String) -> void:
	_log_audit("DISCOVERY_DAEMON", "SYSTEM", "EEPROM_BUS", message)


func _log_audit(event_type: String, old_owner: String, new_owner: String, reason: String) -> void:
	var entry: Dictionary = {
		"time": Time.get_time_string_from_system(),
		"event": event_type,
		"old_owner": old_owner,
		"new_owner": new_owner,
		"reason": reason,
	}
	audit_log.append(entry)
	if audit_log.size() > 40:
		audit_log.pop_front()
	audit_event_logged.emit(entry)


func world_to_grid(pos_xz: Vector2) -> Vector2i:
	var half_m: float = get_grid_half_m()
	var local: Vector2 = pos_xz - map_center_xz
	var gx: int = int(floor((local.x + half_m) / cell_size_m))
	var gz: int = int(floor((local.y + half_m) / cell_size_m))
	return Vector2i(clampi(gx, 0, GRID_SIZE - 1), clampi(gz, 0, GRID_SIZE - 1))


func grid_to_world(cell: Vector2i) -> Vector2:
	var half_m: float = get_grid_half_m()
	return map_center_xz + Vector2(
		(float(cell.x) + 0.5) * cell_size_m - half_m,
		(float(cell.y) + 0.5) * cell_size_m - half_m
	)


func bind_sensor_bus(bus: SensorBus) -> void:
	_sensor_bus = bus
	if not _sensor_bus.registry_updated.is_connected(_on_sensor_registry_updated):
		_sensor_bus.registry_updated.connect(_on_sensor_registry_updated)
	if not _sensor_bus.range_scan_published.is_connected(ingest_range_scan_packet):
		_sensor_bus.range_scan_published.connect(ingest_range_scan_packet)
	if not _sensor_bus.glass_barrier_published.is_connected(_on_bus_glass_barriers):
		_sensor_bus.glass_barrier_published.connect(_on_bus_glass_barriers)
	if not _sensor_bus.odometry_published.is_connected(_on_bus_odometry):
		_sensor_bus.odometry_published.connect(_on_bus_odometry)
	_on_sensor_registry_updated(_sensor_bus.active_modules, _sensor_bus.get_slam_modules())


func _on_bus_odometry(packet: Dictionary) -> void:
	_tof_alt_m = float(packet.get("tof_alt_m", _tof_alt_m))
	_tof_max_range_m = float(packet.get("tof_max_range_m", _tof_max_range_m))
	_has_tof_sensor = bool(packet.get("has_tof", _has_tof_sensor))


func _on_sensor_registry_updated(_active_mods: Array[DroneModuleConfig], slam_mods: Array[DroneModuleConfig]) -> void:
	var valid_ids: Dictionary = {}
	_fused_module_ids.clear()
	for sm in slam_mods:
		valid_ids[sm.id] = true
		_fused_module_ids.append(sm.id)
	for existing_id in _latest_scans_by_module.keys():
		if not valid_ids.has(existing_id):
			_latest_scans_by_module.erase(existing_id)
	if _sensor_bus != null:
		_scan_fov_rad = _sensor_bus.combined_fov_rad
	if slam_mods.is_empty():
		_last_lidar_angles.clear()
		_last_lidar_ranges.clear()
	else:
		_rebuild_fused_vfh_rays()


func _on_bus_glass_barriers(_module_id: String, hit_points_xz: PackedVector2Array, hit_normals_xz: PackedVector2Array) -> void:
	register_glass_hits(hit_points_xz, hit_normals_xz)


func ingest_range_scan_packet(packet: Dictionary) -> void:
	## Central SLAM multi-sensor fusion entry point:
	## Accepts canonical RangeScanPackets from ANY SLAM-capable module (Gemini 2, OAK-D, mmWave, LiDAR)
	## and fuses them into the shared occupancy grid weighted by each module's `trust_weight`.
	var mod_id: String = str(packet.get("module_id", "default"))
	var origin_xz: Vector2 = packet["origin_xz"]
	var yaw_rad: float = float(packet["yaw_rad"])
	var angles: PackedFloat32Array = packet["angles"]
	var ranges: PackedFloat32Array = packet["ranges"]
	var max_range_m: float = float(packet["max_range_m"])
	var trust_weight: float = clampf(float(packet.get("trust_weight", 1.0)), 0.25, 1.5)

	_drone_pos_xz = origin_xz
	_drone_yaw = yaw_rad
	_latest_scans_by_module[mod_id] = packet
	if _sensor_bus != null:
		_scan_fov_rad = _sensor_bus.combined_fov_rad
	else:
		_scan_fov_rad = float(packet.get("fov_rad", TAU))
	_rebuild_fused_vfh_rays()

	## Pause stamping 2D floor plans while mid-flight inside the sloped stairwell (indoor multi-floor only)
	if not outdoor_terrain_mode and _drone_y > 2.2 and _drone_y < 4.0:
		return

	var fm: Dictionary = get_floor_map(current_floor)
	var trail: PackedVector2Array = fm["trail_points"]
	if trail.is_empty():
		trail.append(origin_xz)
	else:
		var last_pt: Vector2 = trail[trail.size() - 1]
		if last_pt.distance_to(origin_xz) >= 0.25:
			trail.append(origin_xz)
			if trail.size() > 600:
				trail.remove_at(0)
	fm["trail_points"] = trail

	var t0_us: int = Time.get_ticks_usec()
	var start_cell: Vector2i = world_to_grid(origin_xz)
	_mark_cell(fm, start_cell.x, start_cell.y, -0.7 * trust_weight)

	var hit_tops: PackedFloat32Array = packet.get("hit_top_y", PackedFloat32Array())
	var clr_above: PackedByteArray = packet.get("clear_above", PackedByteArray())
	var has_25d: bool = (hit_tops.size() == angles.size() and clr_above.size() == angles.size())
	var grid_tops: PackedFloat32Array = fm["grid_obs_top_y"]
	var grid_clr: PackedByteArray = fm["grid_clear_above"]

	for i in range(angles.size()):
		var a: float = angles[i]
		var r: float = ranges[i]
		var hit_obstacle: bool = r < (max_range_m - 0.15)
		var end_pos: Vector2 = origin_xz + Vector2(-sin(a), -cos(a)) * r
		var end_cell: Vector2i = world_to_grid(end_pos)
		_raytrace_bresenham(fm, start_cell, end_cell, hit_obstacle, trust_weight)
		if hit_obstacle and has_25d:
			var e_idx: int = end_cell.y * GRID_SIZE + end_cell.x
			var prev_top: float = grid_tops[e_idx]
			var meas_top: float = hit_tops[i]
			if prev_top < -50.0:
				grid_tops[e_idx] = meas_top
				grid_clr[e_idx] = clr_above[i]
			else:
				grid_tops[e_idx] = maxf(prev_top, meas_top)
				if clr_above[i] == 0:
					grid_clr[e_idx] = 0
				elif grid_tops[e_idx] < _get_max_flyover_y() - 0.85:
					grid_clr[e_idx] = 1

	fm["frontiers_dirty"] = true
	last_slam_ingest_ms = float(Time.get_ticks_usec() - t0_us) * 0.001
	map_updated.emit()


func _rebuild_fused_vfh_rays() -> void:
	## Merges live polar obstacle ranges across ALL plugged-in SLAM modules into a single
	## unified polar histogram (72 bins for 360° fusion, or direct single-sensor wedge when <360°).
	if _latest_scans_by_module.is_empty():
		return
	if _latest_scans_by_module.size() == 1:
		var only_pkt: Dictionary = _latest_scans_by_module.values()[0]
		_last_lidar_angles = only_pkt["angles"]
		_last_lidar_ranges = only_pkt["ranges"]
		return

	## Multi-sensor fusion: merge into a 72-bin (5°) world-angle polar array taking minimum range per bin!
	const FUSED_BINS: int = 72
	var bin_ranges := PackedFloat32Array()
	var bin_angles := PackedFloat32Array()
	bin_ranges.resize(FUSED_BINS)
	bin_angles.resize(FUSED_BINS)
	bin_ranges.fill(32.0)
	for b in range(FUSED_BINS):
		bin_angles[b] = (TAU * float(b)) / float(FUSED_BINS)

	for pkt_val in _latest_scans_by_module.values():
		var pkt: Dictionary = pkt_val
		var p_angles: PackedFloat32Array = pkt["angles"]
		var p_ranges: PackedFloat32Array = pkt["ranges"]
		for i in range(p_angles.size()):
			var a_norm: float = fposmod(p_angles[i], TAU)
			var bi: int = clampi(int(round(a_norm / TAU * float(FUSED_BINS))) % FUSED_BINS, 0, FUSED_BINS - 1)
			if p_ranges[i] < bin_ranges[bi]:
				bin_ranges[bi] = p_ranges[i]

	_last_lidar_angles = bin_angles
	_last_lidar_ranges = bin_ranges


func ingest_lidar_scan(
	origin_xz: Vector2,
	yaw_rad: float,
	angles: PackedFloat32Array,
	ranges: PackedFloat32Array,
	max_range_m: float,
	scan_fov_rad: float = TAU
) -> void:
	ingest_range_scan_packet({
		"module_id": "legacy_direct",
		"origin_xz": origin_xz,
		"yaw_rad": yaw_rad,
		"angles": angles,
		"ranges": ranges,
		"max_range_m": max_range_m,
		"fov_rad": scan_fov_rad,
		"trust_weight": 1.0,
	})


func report_motion_and_contact(actual_vel_xz: Vector2, contact_normal_xz: Vector2, has_contact: bool) -> void:
	_actual_vel_xz = actual_vel_xz
	_bumper_contact_normal_xz = contact_normal_xz
	_bumper_contact_fresh = has_contact


func register_glass_hits(hit_points_xz: PackedVector2Array, hit_normals_xz: PackedVector2Array) -> void:
	## Stamps confirmed transparent glass barriers (from Ultrasonic array or specular glints)
	## as protected state=2 cells so LiDAR free-space raytracing never erases them.
	if _drone_y > 2.2 and _drone_y < 4.0:
		return
	var fm: Dictionary = get_floor_map(current_floor)
	var stamped_new: int = 0
	for i in range(hit_points_xz.size()):
		var pt: Vector2 = hit_points_xz[i]
		var norm: Vector2 = hit_normals_xz[i] if i < hit_normals_xz.size() else Vector2(0.0, 1.0)
		stamped_new += _stamp_glass_segment(fm, pt, norm, 1)
		stamped_new += _bridge_glass_to_jambs(fm, pt, norm, 10)

	if stamped_new > 0:
		_refresh_frontiers(fm)
		map_updated.emit()
		if _glass_seal_log_cooldown_s <= 0.0:
			_glass_seal_log_cooldown_s = 2.0
			_log_audit("GLASS_SEALED", "SONAR_FUSION", "AUTONOMY", "Sealed F%d window pane (%d cells)" % [current_floor + 1, stamped_new])
		## Immediately re-evaluate current path if a newly sealed glass pane intersects it
		if current_mode == FlightMode.AUTO_RECON and _floor_transition_target < 0 and _is_path_blocked_by_glass(fm["grid_state"]):
			if has_active_target:
				(fm["unreachable"] as Array).append(world_to_grid(active_target_world))
			has_active_target = false
			current_path_world.clear()


func _stamp_glass_segment(fm: Dictionary, center_world: Vector2, normal_xz: Vector2, half_width_cells: int) -> int:
	var states: PackedInt32Array = fm["grid_state"]
	var n: Vector2 = normal_xz.normalized() if normal_xz.length_squared() > 0.001 else Vector2(0.0, 1.0)
	var tangent := Vector2(-n.y, n.x)
	var newly_stamped: int = 0
	for k in range(-half_width_cells, half_width_cells + 1):
		var sample_pt: Vector2 = center_world + tangent * (float(k) * cell_size_m)
		var cell: Vector2i = world_to_grid(sample_pt)
		var idx: int = cell.y * GRID_SIZE + cell.x
		var old_st: int = states[idx]
		if old_st == 2:
			continue
		if old_st == 0:
			fm["explored_free"] = int(fm["explored_free"]) - 1
		if old_st != 1:
			fm["occupied_count"] = int(fm["occupied_count"]) + 1
		states[idx] = 2
		newly_stamped += 1
	return newly_stamped


func _bridge_glass_to_jambs(fm: Dictionary, center_world: Vector2, normal_xz: Vector2, max_reach_cells: int) -> int:
	## Walks along both tangent directions from a confirmed glass hit to find left & right solid wall jambs.
	## If both jambs are found within max_reach_cells (<=2.5m each side), seals the full window span cleanly!
	var states: PackedInt32Array = fm["grid_state"]
	var n: Vector2 = normal_xz.normalized() if normal_xz.length_squared() > 0.001 else Vector2(0.0, 1.0)
	var tangent := Vector2(-n.y, n.x)

	var left_jamb: int = -1
	var right_jamb: int = -1
	for k in range(1, max_reach_cells + 1):
		var c_pos: Vector2i = world_to_grid(center_world + tangent * (float(k) * cell_size_m))
		if states[c_pos.y * GRID_SIZE + c_pos.x] == 1:
			right_jamb = k
			break
	for k in range(1, max_reach_cells + 1):
		var c_neg: Vector2i = world_to_grid(center_world - tangent * (float(k) * cell_size_m))
		if states[c_neg.y * GRID_SIZE + c_neg.x] == 1:
			left_jamb = k
			break

	if left_jamb < 0 or right_jamb < 0:
		return 0

	var newly_stamped: int = 0
	for k in range(-left_jamb + 1, right_jamb):
		var sample_pt: Vector2 = center_world + tangent * (float(k) * cell_size_m)
		var cell: Vector2i = world_to_grid(sample_pt)
		var idx: int = cell.y * GRID_SIZE + cell.x
		var old_st: int = states[idx]
		if old_st == 2 or old_st == 1:
			continue
		if old_st == 0:
			fm["explored_free"] = int(fm["explored_free"]) - 1
		fm["occupied_count"] = int(fm["occupied_count"]) + 1
		states[idx] = 2
		newly_stamped += 1
	return newly_stamped


func _is_path_blocked_by_glass(states: PackedInt32Array) -> bool:
	if current_path_world.is_empty():
		return false
	for p in current_path_world:
		var c: Vector2i = world_to_grid(p)
		if not _is_cell_safe(states, c.x, c.y, 1):
			return true
	return false


func _mark_cell(fm: Dictionary, gx: int, gz: int, log_delta: float) -> void:
	if gx < 0 or gx >= GRID_SIZE or gz < 0 or gz >= GRID_SIZE:
		return
	var states: PackedInt32Array = fm["grid_state"]
	var log_odds: PackedFloat32Array = fm["grid_log_odds"]
	var idx: int = gz * GRID_SIZE + gx
	var old_state: int = states[idx]
	## Never let LiDAR rays penetrating clear glass erase a sealed glass barrier!
	if old_state == 2:
		return
	var lo: float = clampf(log_odds[idx] + log_delta, -3.5, 4.5)
	log_odds[idx] = lo

	var new_state: int = old_state
	if lo >= 0.85:
		new_state = 1
	elif lo <= -0.35:
		new_state = 0

	if new_state != old_state:
		if old_state == 0:
			fm["explored_free"] = int(fm["explored_free"]) - 1
		elif old_state == 1:
			fm["occupied_count"] = int(fm["occupied_count"]) - 1
		if new_state == 0:
			fm["explored_free"] = int(fm["explored_free"]) + 1
			if gx < int(fm["min_gx"]): fm["min_gx"] = gx
			if gx > int(fm["max_gx"]): fm["max_gx"] = gx
			if gz < int(fm["min_gz"]): fm["min_gz"] = gz
			if gz > int(fm["max_gz"]): fm["max_gz"] = gz
		elif new_state == 1:
			fm["occupied_count"] = int(fm["occupied_count"]) + 1
		states[idx] = new_state


func _raytrace_bresenham(fm: Dictionary, p0: Vector2i, p1: Vector2i, mark_end_occupied: bool, trust_weight: float = 1.0) -> void:
	var states: PackedInt32Array = fm["grid_state"]
	var x0: int = p0.x
	var y0: int = p0.y
	var x1: int = p1.x
	var y1: int = p1.y
	var dx: int = absi(x1 - x0)
	var dy: int = -absi(y1 - y0)
	var sx: int = 1 if x0 < x1 else -1
	var sy: int = 1 if y0 < y1 else -1
	var err: int = dx + dy
	var occ_delta: float = 1.35 * trust_weight
	var free_delta: float = -0.45 * trust_weight

	while true:
		## Clip sensor rays at confirmed sealed glass barriers so they stop painting outdoor ghost rooms!
		if (x0 != p0.x or y0 != p0.y) and x0 >= 0 and x0 < GRID_SIZE and y0 >= 0 and y0 < GRID_SIZE:
			if states[y0 * GRID_SIZE + x0] == 2:
				break
		if x0 == x1 and y0 == y1:
			if mark_end_occupied:
				_mark_cell(fm, x0, y0, occ_delta)
			else:
				_mark_cell(fm, x0, y0, free_delta)
			break
		_mark_cell(fm, x0, y0, free_delta)
		var e2: int = 2 * err
		if e2 >= dy:
			err += dy
			x0 += sx
		if e2 <= dx:
			err += dx
			y0 += sy


func _get_hard_inflate_cells() -> int:
	## Physical hard wall clearance (~0.35 m) converted to grid cells so coarse grids never seal doorways.
	return 1 if cell_size_m <= 0.38 else 0


func _get_soft_inflate_cells() -> int:
	## Soft centerline-preference margin (~0.65 m) converted to grid cells.
	if cell_size_m <= 0.35:
		return 2
	if cell_size_m <= 1.0:
		return 1
	return 0


func _get_frontier_safe_cells() -> int:
	if cell_size_m <= 0.35:
		return 2
	if cell_size_m <= 1.0:
		return 1
	return 0


func _get_blacklist_radius_cells() -> float:
	## Always ~1.5 m physical radius regardless of macro cell size.
	return clampf(1.5 / maxf(cell_size_m, 0.15), 1.2, 7.0)


func _refresh_frontiers(fm: Dictionary) -> void:
	var t0_us: int = Time.get_ticks_usec()
	var states: PackedInt32Array = fm["grid_state"]
	var f_list: Array[Vector2i] = []
	var safe_r: int = _get_frontier_safe_cells()
	var margin: int = maxi(2, safe_r + 1)
	var min_x: int = maxi(margin, int(fm["min_gx"]) - 1)
	var max_x: int = mini(GRID_SIZE - margin - 1, int(fm["max_gx"]) + 1)
	var min_z: int = maxi(margin, int(fm["min_gz"]) - 1)
	var max_z: int = mini(GRID_SIZE - margin - 1, int(fm["max_gz"]) + 1)

	if min_x <= max_x and min_z <= max_z:
		for gz in range(min_z, max_z + 1):
			var row_off: int = gz * GRID_SIZE
			for gx in range(min_x, max_x + 1):
				var idx: int = row_off + gx
				if states[idx] != 0:
					continue
				if (
					states[idx - 1] != -1
					and states[idx + 1] != -1
					and states[idx - GRID_SIZE] != -1
					and states[idx + GRID_SIZE] != -1
				):
					continue
				if safe_r == 0 or _is_cell_safe(states, gx, gz, safe_r):
					f_list.append(Vector2i(gx, gz))

	fm["frontier_cells"] = f_list
	fm["frontiers_dirty"] = false
	last_frontier_ms = float(Time.get_ticks_usec() - t0_us) * 0.001


func _is_cell_safe(states: PackedInt32Array, gx: int, gz: int, radius_cells: int) -> bool:
	for dz in range(-radius_cells, radius_cells + 1):
		var nz: int = gz + dz
		if nz < 0 or nz >= GRID_SIZE:
			return false
		var row_off: int = nz * GRID_SIZE
		for dx in range(-radius_cells, radius_cells + 1):
			var nx: int = gx + dx
			if nx < 0 or nx >= GRID_SIZE:
				return false
			if states[row_off + nx] >= 1:
				return false
	return true


func compute_autonomy_velocity(
	delta: float,
	drone_pos: Vector3,
	drone_yaw: float,
	battery_pct: float
) -> Dictionary:
	_drone_pos_xz = Vector2(drone_pos.x, drone_pos.z)
	_drone_y = drone_pos.y
	_drone_yaw = drone_yaw
	if _glass_seal_log_cooldown_s > 0.0:
		_glass_seal_log_cooldown_s = maxf(0.0, _glass_seal_log_cooldown_s - delta)
	if _path_blocked_log_cooldown_s > 0.0:
		_path_blocked_log_cooldown_s = maxf(0.0, _path_blocked_log_cooldown_s - delta)
	if _flyover_log_cooldown_s > 0.0:
		_flyover_log_cooldown_s = maxf(0.0, _flyover_log_cooldown_s - delta)

	## Throttled 4 Hz frontier refresh over explored bounding box (eliminates 15 Hz full-grid scan)
	_frontier_refresh_accum_s += delta
	if _frontier_refresh_accum_s >= 0.25:
		_frontier_refresh_accum_s = 0.0
		var active_fm: Dictionary = get_floor_map(current_floor)
		if bool(active_fm.get("frontiers_dirty", false)):
			_refresh_frontiers(active_fm)

	## Track active floor from altitude (stays Floor 0 in Mountain or outdoor Neighborhood street-sweep!)
	var lock_outdoor_floor0: bool = outdoor_terrain_mode or (recon_policy == ReconPolicy.NEIGHBORHOOD_STREET_SWEEP and current_mode == FlightMode.AUTO_RECON)
	var detected_floor: int = 0 if lock_outdoor_floor0 else (1 if drone_pos.y >= FLOOR_SPLIT_Y else 0)
	if detected_floor != current_floor:
		current_floor = detected_floor
		floor_changed.emit(current_floor)

	var floor_alt: float = get_cruise_altitude_for_floor(current_floor)

	## Tier 1 Failsafe: Low battery auto-RTH (descends stairs automatically if on Floor 2!)
	if battery_pct <= 18.0 and current_mode in [FlightMode.AUTO_RECON, FlightMode.CLICK_TO_MOVE]:
		request_mode(FlightMode.RETURN_TO_ORIGIN, "FC_FAILSAFE", 1, "Low Battery (%.0f%%)" % battery_pct)

	match current_mode:
		FlightMode.DISARMED, FlightMode.EMERGENCY_STOP:
			return {
				"vel_xz": Vector2.ZERO,
				"target_alt": drone_pos.y,
				"target_yaw": drone_yaw,
				"motors_armed": false,
			}

		FlightMode.TAKEOFF:
			if drone_pos.y >= floor_alt - 0.12:
				if _has_pending_click:
					var click_pt: Vector2 = _pending_click_target
					var click_floor: int = active_target_floor
					_has_pending_click = false
					set_click_to_move_target(click_pt, click_floor, active_owner_id, active_owner_tier)
				else:
					request_mode(FlightMode.HOVER_MANUAL, "SYSTEM", active_owner_tier, "Takeoff complete", true)
			return {
				"vel_xz": Vector2.ZERO,
				"target_alt": floor_alt,
				"target_yaw": drone_yaw,
				"motors_armed": true,
			}

		FlightMode.LANDING:
			var has_tof_surface: bool = _has_tof_sensor and _tof_alt_m < (_tof_max_range_m - 0.15)
			var fallback_ground_y: float = get_terrain_ground_y(_drone_pos_xz) if outdoor_terrain_mode else HouseBuilder.FLOOR1_Y
			var floor_surface_y: float = ((drone_pos.y - 0.04) - _tof_alt_m) if has_tof_surface else fallback_ground_y
			var clearance_m: float = _tof_alt_m if has_tof_surface else (drone_pos.y - floor_surface_y)
			if clearance_m <= 0.16:
				request_mode(FlightMode.DISARMED, "SYSTEM", active_owner_tier, "Touchdown confirmed", true)
				return {
					"vel_xz": Vector2.ZERO,
					"target_alt": floor_surface_y,
					"target_yaw": drone_yaw,
					"motors_armed": false,
				}
			return {
				"vel_xz": Vector2.ZERO,
				"target_alt": maxf(floor_surface_y + 0.02, drone_pos.y - 0.90),
				"target_yaw": drone_yaw,
				"motors_armed": true,
			}

		FlightMode.HOVER_MANUAL:
			return {
				"vel_xz": Vector2.ZERO,
				"target_alt": floor_alt,
				"target_yaw": drone_yaw,
				"motors_armed": true,
			}

		FlightMode.CLICK_TO_MOVE:
			if _floor_transition_target >= 0:
				return _step_stair_transition(delta, drone_pos, drone_yaw)
			return _step_waypoint_follow(delta, drone_pos, drone_yaw, false)

		FlightMode.AUTO_RECON:
			if _floor_transition_target >= 0:
				return _step_stair_transition(delta, drone_pos, drone_yaw)
			return _step_auto_recon(delta, drone_pos, drone_yaw)

		FlightMode.RETURN_TO_ORIGIN:
			if _floor_transition_target >= 0:
				return _step_stair_transition(delta, drone_pos, drone_yaw)
			if current_floor > 0:
				_begin_floor_transition(0, "Descend stairs for RTH")
				return _step_stair_transition(delta, drone_pos, drone_yaw)
			return _step_waypoint_follow(delta, drone_pos, drone_yaw, true)

	return {
		"vel_xz": Vector2.ZERO,
		"target_alt": floor_alt,
		"target_yaw": drone_yaw,
		"motors_armed": false,
	}


func _step_stair_transition(delta: float, drone_pos: Vector3, drone_yaw: float) -> Dictionary:
	var dest_floor: int = _floor_transition_target
	var entry_pt: Vector2 = _get_stair_entry_for(dest_floor)
	var exit_pt: Vector2 = _get_stair_exit_for(dest_floor)

	## Stage 0: Fly via A* on current floor to the stairwell entry landing
	if _stair_stage == 0:
		var start_alt: float = get_cruise_altitude_for_floor(0 if dest_floor == 1 else 1)
		if drone_pos.y < start_alt - 0.30 and dest_floor == 1:
			return {
				"vel_xz": Vector2.ZERO,
				"target_alt": start_alt,
				"target_yaw": drone_yaw,
				"motors_armed": true,
			}
		if _drone_pos_xz.distance_to(entry_pt) < 0.72:
			_stair_stage = 1
			current_path_world = PackedVector2Array([exit_pt])
			active_target_world = exit_pt
			has_active_target = true
		else:
			active_target_world = entry_pt
			has_active_target = true
			return _step_waypoint_follow(delta, drone_pos, drone_yaw, false)

	## Stage 1: Smooth sloped flight straight up or down the stairwell shaft (x = STAIR_X)
	var to_exit: Vector2 = exit_pt - _drone_pos_xz
	var dist_exit: float = to_exit.length()
	var target_alt: float = _compute_stair_slope_altitude(drone_pos.z)

	if dist_exit < 0.45 and absf(drone_pos.y - get_cruise_altitude_for_floor(dest_floor)) < 0.45:
		_floor_transition_target = -1
		_stair_stage = 0
		current_path_world.clear()
		has_active_target = false
		_log_audit("FLOOR_ARRIVED", "AUTONOMY", "AUTONOMY", "Arrived on Floor %d" % (dest_floor + 1))
		if current_mode == FlightMode.AUTO_RECON and _scan_fov_rad < 5.5:
			_vision_scan_yaw_remaining = TAU

		if current_mode == FlightMode.CLICK_TO_MOVE and _has_pending_click:
			active_target_world = _pending_click_target
			active_target_floor = dest_floor
			_has_pending_click = false
			has_active_target = true
			_plan_path_to(active_target_world, dest_floor)
		elif current_mode == FlightMode.RETURN_TO_ORIGIN:
			active_target_world = Vector2.ZERO
			active_target_floor = 0
			has_active_target = true
			_plan_path_to(Vector2.ZERO, 0)
		return {
			"vel_xz": Vector2.ZERO,
			"target_alt": get_cruise_altitude_for_floor(dest_floor),
			"target_yaw": drone_yaw,
			"motors_armed": true,
		}

	## Keep centered tightly on x = STAIR_X while gliding along Z
	var lateral_corr_x: float = clampf((HouseBuilder.STAIR_X - _drone_pos_xz.x) * 2.2, -1.0, 1.0)
	var dir_z: float = -1.0 if dest_floor == 1 else 1.0
	var z_speed: float = clampf(absf(exit_pt.y - _drone_pos_xz.y) * 1.2, 0.65, 1.45)
	var vel_xz := Vector2(lateral_corr_x, dir_z * z_speed)
	var yaw_face: float = 0.0 if dest_floor == 1 else PI

	return {
		"vel_xz": vel_xz,
		"target_alt": target_alt,
		"target_yaw": yaw_face,
		"motors_armed": true,
	}


func _compute_stair_slope_altitude(z_pos: float) -> float:
	## Maps Z position along the stairwell run smoothly between Floor 1 cruise alt (1.25m) and Floor 2 cruise alt (4.70m)
	var f1_alt: float = get_cruise_altitude_for_floor(0)
	var f2_alt: float = get_cruise_altitude_for_floor(1)
	var t: float = clampf(
		(HouseBuilder.STAIR_RUN_START_Z - z_pos) / maxf(HouseBuilder.STAIR_RUN_START_Z - HouseBuilder.STAIR_RUN_END_Z, 0.1),
		0.0,
		1.0
	)
	return lerpf(f1_alt, f2_alt, t)


func _build_recon_legs_for_policy() -> void:
	_recon_legs.clear()
	_recon_leg_idx = 0
	if recon_policy == ReconPolicy.NEIGHBORHOOD_STREET_SWEEP:
		## Clean exit from Home Base walkout doorway -> outdoor Maple Ave & Oak Ln sweep -> re-enter Home Base
		## All waypoints sit cleanly inside Neighborhood SLAM grid bounds (x,z in [-18..+46])
		_recon_legs = [
			{"name": "Exit Walkout Portal", "pos": Vector2(2.1, 8.6), "alt": 1.25, "rad": 1.2},
			{"name": "Home Base Driveway", "pos": Vector2(2.1, 14.0), "alt": 2.4, "rad": 1.8},
			{"name": "Maple Ave West", "pos": Vector2(-15.0, 17.5), "alt": 4.8, "rad": 2.5},
			{"name": "Maple / Oak Intersection", "pos": Vector2(21.5, 17.5), "alt": 4.8, "rad": 2.5},
			{"name": "Oak Ln North Sweep", "pos": Vector2(21.5, -15.5), "alt": 4.8, "rad": 2.5},
			{"name": "Oak Ln South Sweep", "pos": Vector2(21.5, 42.0), "alt": 4.8, "rad": 2.5},
			{"name": "Maple Ave East Sweep", "pos": Vector2(42.0, 17.5), "alt": 4.8, "rad": 2.5},
			{"name": "Return to Driveway", "pos": Vector2(2.1, 13.8), "alt": 2.2, "rad": 1.8},
			{"name": "Enter Walkout Portal", "pos": Vector2(2.1, 6.8), "alt": 1.25, "rad": 1.2},
		]
	elif recon_policy == ReconPolicy.MOUNTAIN_CORRIDOR_RECON:
		## Wilderness search & 1 km range corridor sweep
		_recon_legs = [
			{"name": "Valley Entry Overlook", "pos": Vector2(15.0, -140.0), "alt": -1.0, "rad": 6.0},
			{"name": "Alpine Lake Basin", "pos": Vector2(-200.0, -330.0), "alt": -1.0, "rad": 8.0},
			{"name": "500m Valley Relay Beacon", "pos": Vector2(20.0, -500.0), "alt": -1.0, "rad": 7.0},
			{"name": "1.0km Fire Lookout Tower", "pos": Vector2(0.0, -1000.0), "alt": -1.0, "rad": 8.0},
		]


func _step_corridor_recon(delta: float, drone_pos: Vector3, drone_yaw: float) -> Dictionary:
	if _recon_leg_idx >= _recon_legs.size():
		request_mode(FlightMode.RETURN_TO_ORIGIN, "AUTONOMY", active_owner_tier, "Recon legs complete -> RTH (0,0,0)", true)
		return {
			"vel_xz": Vector2.ZERO,
			"target_alt": get_cruise_altitude_for_floor(0),
			"target_yaw": drone_yaw,
			"motors_armed": true,
		}

	var leg: Dictionary = _recon_legs[_recon_leg_idx]
	var leg_pos: Vector2 = leg["pos"]
	var leg_rad: float = float(leg.get("rad", 2.5))

	if not has_active_target or active_target_world.distance_to(leg_pos) > 0.1:
		active_target_world = leg_pos
		active_target_floor = 0
		has_active_target = true
		current_path_world.clear()
		_path_replan_timer_s = 0.0
		_log_audit("RECON_LEG", "AUTONOMY", "AUTONOMY", "Leg %d/%d: %s" % [_recon_leg_idx + 1, _recon_legs.size(), str(leg["name"])])

	if _drone_pos_xz.distance_to(leg_pos) <= leg_rad:
		_recon_leg_idx += 1
		has_active_target = false
		current_path_world.clear()
		_path_replan_timer_s = 0.0
		if _recon_leg_idx >= _recon_legs.size():
			request_mode(FlightMode.RETURN_TO_ORIGIN, "AUTONOMY", active_owner_tier, "Corridor recon complete -> RTH", true)
			return {
				"vel_xz": Vector2.ZERO,
				"target_alt": get_cruise_altitude_for_floor(0),
				"target_yaw": drone_yaw,
				"motors_armed": true,
			}
		return {
			"vel_xz": Vector2.ZERO,
			"target_alt": drone_pos.y,
			"target_yaw": drone_yaw,
			"motors_armed": true,
		}

	var cmd: Dictionary = _step_waypoint_follow(delta, drone_pos, drone_yaw, false)
	var leg_alt: float = float(leg.get("alt", -1.0))
	if leg_alt > 0.0:
		cmd["target_alt"] = maxf(float(cmd["target_alt"]), leg_alt) if leg_alt > 2.0 else leg_alt
	return cmd


func _step_auto_recon(delta: float, drone_pos: Vector3, drone_yaw: float) -> Dictionary:
	if recon_policy != ReconPolicy.INDOOR_MULTI_FLOOR:
		return _step_corridor_recon(delta, drone_pos, drone_yaw)

	var floor_alt: float = get_cruise_altitude_for_floor(current_floor)
	if drone_pos.y < floor_alt - 0.25:
		return {
			"vel_xz": Vector2.ZERO,
			"target_alt": floor_alt,
			"target_yaw": drone_yaw,
			"motors_armed": true,
		}

	var fm: Dictionary = get_floor_map(current_floor)
	var unreachable: Array = fm["unreachable"]

	## Vision-SLAM 360° Look-Around Panorama Sweep (used by 91° Orbbec Gemini 2 before flying into blind spots)
	if _scan_fov_rad < 5.5 and _vision_scan_yaw_remaining > 0.0:
		var sweep_rate: float = 1.05 ## rad/s (~6 s full 360° room scan)
		_vision_scan_yaw_remaining = maxf(0.0, _vision_scan_yaw_remaining - sweep_rate * delta)
		return {
			"vel_xz": Vector2.ZERO,
			"target_alt": floor_alt,
			"target_yaw": drone_yaw + 0.55,
			"motors_armed": true,
		}

	## Brief smooth back-off right after bumping an invisible glass barrier (LiDAR-only fallback)
	if _backoff_timer_s > 0.0:
		_backoff_timer_s = maxf(0.0, _backoff_timer_s - delta)
		return {
			"vel_xz": _backoff_vel_xz,
			"target_alt": floor_alt,
			"target_yaw": drone_yaw,
			"motors_armed": true,
		}

	## Fast Bumper / Blocked-Progress Glass Reflex (~0.15s on physical contact, ~0.60s on blocked velocity)
	if has_active_target and _last_desired_dir.length_squared() > 0.5:
		var fwd_speed: float = _actual_vel_xz.dot(_last_desired_dir)
		var opposing_contact: bool = _bumper_contact_fresh and (_bumper_contact_normal_xz.dot(_last_desired_dir) < -0.45)
		if opposing_contact or fwd_speed < 0.14:
			_blocked_motion_timer_s += delta * (3.5 if opposing_contact else 1.0)
			if _blocked_motion_timer_s >= 0.60:
				var barrier_norm: Vector2 = _bumper_contact_normal_xz if opposing_contact else -_last_desired_dir
				var barrier_pt: Vector2 = _drone_pos_xz + _last_desired_dir * 0.30
				_stamp_glass_segment(fm, barrier_pt, barrier_norm, 3)
				_refresh_frontiers(fm)
				map_updated.emit()
				unreachable.append(world_to_grid(active_target_world))
				_log_audit("GLASS_SEALED", "BUMPER_REFLEX", "AUTONOMY", "Sealed invisible barrier at (%.1f, %.1f)" % [barrier_pt.x, barrier_pt.y])
				has_active_target = false
				current_path_world.clear()
				_blocked_motion_timer_s = 0.0
				_goal_progress_timer_s = 0.0
				_best_goal_dist_m = 1e9
				_backoff_vel_xz = barrier_norm.normalized() * 0.95
				_backoff_timer_s = 0.40
				return {
					"vel_xz": _backoff_vel_xz,
					"target_alt": floor_alt,
					"target_yaw": drone_yaw,
					"motors_armed": true,
				}
		else:
			_blocked_motion_timer_s = maxf(0.0, _blocked_motion_timer_s - delta * 2.0)

	## Release current frontier early if LiDAR has already revealed the unknown area around it
	if has_active_target:
		var tgt_cell: Vector2i = world_to_grid(active_target_world)
		if _count_unknown_around(fm["grid_state"], tgt_cell, 2) < 3 or _is_blacklisted(unreachable, tgt_cell):
			has_active_target = false
			current_path_world.clear()

	## Detect lack of net progress toward the active frontier
	if has_active_target:
		var dist_to_goal: float = _drone_pos_xz.distance_to(active_target_world)
		if dist_to_goal < _best_goal_dist_m - 0.25:
			_best_goal_dist_m = dist_to_goal
			_goal_progress_timer_s = 0.0
		else:
			_goal_progress_timer_s += delta
			if _goal_progress_timer_s > 2.4:
				var bad_cell: Vector2i = world_to_grid(active_target_world)
				unreachable.append(bad_cell)
				_log_audit("FRONTIER_SKIPPED", "AUTONOMY", "AUTONOMY", "Unreachable F%d pocket (%.1f, %.1f)" % [
					current_floor + 1, active_target_world.x, active_target_world.y
				])
				has_active_target = false
				current_path_world.clear()
				_goal_progress_timer_s = 0.0
				_best_goal_dist_m = 1e9

	## Select at most ONE reachable frontier cluster per physics tick (prevents multi-A* frame hitches)
	if not has_active_target:
		if bool(fm.get("frontiers_dirty", false)):
			_refresh_frontiers(fm)
		var chosen: Variant = _select_best_frontier_cluster(fm)
		if chosen == null:
			if int(fm["explored_free"]) > 60:
				_floor_recon_done[current_floor] = true
				## Climb Home Base stairs ONLY in indoor House mode (never loop stairs in Neighborhood/Mountain)
				if enable_indoor_stair_recon and not outdoor_terrain_mode and current_floor == 0 and not _floor_recon_done[1]:
					_begin_floor_transition(1, "Floor 1 mapped -> Climbing to Floor 2")
					return _step_stair_transition(delta, drone_pos, drone_yaw)
				request_mode(FlightMode.RETURN_TO_ORIGIN, "AUTONOMY", active_owner_tier, "Recon complete -> RTH (0,0,0)", true)
				return {
					"vel_xz": Vector2.ZERO,
					"target_alt": floor_alt,
					"target_yaw": drone_yaw,
					"motors_armed": true,
				}
			return {
				"vel_xz": Vector2.ZERO,
				"target_alt": floor_alt,
				"target_yaw": drone_yaw + 0.4,
				"motors_armed": true,
			}
		var target_cell: Vector2i = chosen as Vector2i
		active_target_world = grid_to_world(target_cell)
		active_target_floor = current_floor
		var ok: bool = _plan_path_to(active_target_world, current_floor)
		if ok:
			has_active_target = true
			_goal_progress_timer_s = 0.0
			_blocked_motion_timer_s = 0.0
			_best_goal_dist_m = _drone_pos_xz.distance_to(active_target_world)
			_path_replan_timer_s = 2.5
		else:
			unreachable.append(target_cell)
			has_active_target = false

	if not has_active_target:
		return {
			"vel_xz": Vector2.ZERO,
			"target_alt": floor_alt,
			"target_yaw": drone_yaw,
			"motors_armed": true,
		}

	return _step_waypoint_follow(delta, drone_pos, drone_yaw, false)


func _step_waypoint_follow(delta: float, drone_pos: Vector3, drone_yaw: float, is_rth: bool) -> Dictionary:
	var floor_alt: float = get_cruise_altitude_for_floor(current_floor)
	if drone_pos.y < floor_alt - 0.25 and _floor_transition_target < 0:
		return {
			"vel_xz": Vector2.ZERO,
			"target_alt": floor_alt,
			"target_yaw": drone_yaw,
			"motors_armed": true,
		}

	var goal: Vector2 = Vector2.ZERO if is_rth else active_target_world
	var arrival_radius: float = 2.5 if (outdoor_terrain_mode and not is_rth) else (0.65 if (current_mode == FlightMode.AUTO_RECON and _floor_transition_target < 0) else 0.35)
	if _drone_pos_xz.distance_to(goal) < arrival_radius:
		current_path_world.clear()
		has_active_target = false
		if is_rth:
			request_mode(FlightMode.LANDING, "AUTONOMY", active_owner_tier, "Arrived at origin (0,0,0)", true)
			return {
				"vel_xz": Vector2.ZERO,
				"target_alt": 0.02,
				"target_yaw": 0.0,
				"motors_armed": true,
			}
		elif current_mode == FlightMode.CLICK_TO_MOVE and _floor_transition_target < 0:
			request_mode(FlightMode.HOVER_MANUAL, "SYSTEM", active_owner_tier, "Reached waypoint (F%d)" % (current_floor + 1), true)
		return {
			"vel_xz": Vector2.ZERO,
			"target_alt": floor_alt,
			"target_yaw": drone_yaw,
			"motors_armed": true,
		}

	## Replan A* strictly on timer cooldown (NEVER spin 2400-node A* at 60 Hz if a path fails!)
	_path_replan_timer_s -= delta
	if _path_replan_timer_s <= 0.0:
		_path_replan_timer_s = 2.5
		var is_critical_nav: bool = is_rth or (_floor_transition_target >= 0) or (current_mode == FlightMode.CLICK_TO_MOVE)
		var ok: bool = _plan_path_to(goal, current_floor, is_critical_nav)
		if not ok:
			var is_outdoor_corridor: bool = (recon_policy != ReconPolicy.INDOOR_MULTI_FLOOR and current_mode == FlightMode.AUTO_RECON)
			if is_outdoor_corridor:
				## Outdoor Neighborhood/Mountain corridor legs: guide directly under VFH+ avoidance instead of freezing
				current_path_world = PackedVector2Array([goal])
				_path_replan_timer_s = 2.0
			elif current_mode == FlightMode.AUTO_RECON and _floor_transition_target < 0:
				(get_floor_map(current_floor)["unreachable"] as Array).append(world_to_grid(goal))
				has_active_target = false
				current_path_world.clear()
				return {
					"vel_xz": Vector2.ZERO,
					"target_alt": floor_alt,
					"target_yaw": drone_yaw,
					"motors_armed": true,
				}
			elif is_critical_nav:
				## Tier 4 Recovery (RTH / Stair Transition / Click-to-Move): never freeze indefinitely!
				## Guide reactively under VFH+ obstacle avoidance while periodically retrying A*.
				current_path_world = PackedVector2Array([goal])
				_path_replan_timer_s = 1.8
				if _path_blocked_log_cooldown_s <= 0.0:
					_path_blocked_log_cooldown_s = 3.0
					_log_audit("PATH_RECOVERY", "AUTONOMY", "AUTONOMY", "VFH+ reactive recovery toward (%.1f, %.1f)" % [goal.x, goal.y])
			elif not outdoor_terrain_mode and not _has_clear_lidar_los(goal):
				current_path_world.clear()
				_path_replan_timer_s = 1.5
				if _path_blocked_log_cooldown_s <= 0.0:
					_path_blocked_log_cooldown_s = 2.5
					_log_audit("PATH_BLOCKED", "AUTONOMY", "AUTONOMY", "No obstacle-free path to (%.1f, %.1f)" % [goal.x, goal.y])
				return {
					"vel_xz": Vector2.ZERO,
					"target_alt": floor_alt,
					"target_yaw": drone_yaw,
					"motors_armed": true,
				}
	elif current_path_world.is_empty() and not outdoor_terrain_mode and recon_policy == ReconPolicy.INDOOR_MULTI_FLOOR and not _has_clear_lidar_los(goal):
		## Holding smoothly during A* failure backoff cooldown (zero CPU burn!)
		return {
			"vel_xz": Vector2.ZERO,
			"target_alt": floor_alt,
			"target_yaw": drone_yaw,
			"motors_armed": true,
		}

	## Advance past passed waypoints along path
	var wp_pop_dist: float = maxf(0.55, cell_size_m * 0.9)
	while current_path_world.size() > 1 and _drone_pos_xz.distance_to(current_path_world[0]) < wp_pop_dist:
		current_path_world.remove_at(0)

	## Pure-pursuit lookahead scaled to cruise speed so turns are smooth at both 2 m/s and 8 m/s
	var lookahead_m: float = clampf(1.25 + max_auto_speed_mps * 0.35, 1.25, 6.0)
	var lookahead: Vector2 = _get_pure_pursuit_point(lookahead_m, goal)
	var to_lookahead: Vector2 = lookahead - _drone_pos_xz
	var dist_lookahead: float = to_lookahead.length()
	var desired_dir: Vector2 = to_lookahead / maxf(dist_lookahead, 0.001)
	_last_desired_dir = desired_dir

	var dist_to_goal: float = _drone_pos_xz.distance_to(goal)
	var speed: float = max_auto_speed_mps
	if is_rth or current_mode == FlightMode.CLICK_TO_MOVE or _floor_transition_target >= 0:
		speed = clampf(dist_to_goal * 1.15, 0.45, max_auto_speed_mps)
	else:
		speed = clampf(dist_to_goal * 1.35, 0.85, max_auto_speed_mps)

	## Vision-SLAM Turn-Before-Fly: with a forward 91° camera, rotate nose into travel direction
	## before accelerating so we never fly blindly sideways/backwards into unmapped obstacles!
	var desired_yaw_rad: float = atan2(-desired_dir.x, -desired_dir.y)
	if _scan_fov_rad < 5.5 and dist_lookahead > 0.40:
		var yaw_err: float = absf(wrapf(desired_yaw_rad - drone_yaw, -PI, PI))
		if yaw_err > deg_to_rad(36.0):
			speed *= clampf(cos(yaw_err), 0.10, 0.55)

	var desired_vel: Vector2 = desired_dir * speed

	## Speed-scaled VFH+ Polar Histogram steering + stopping-distance braking
	var final_vel: Vector2 = _apply_vfh_avoidance(desired_vel, dist_to_goal)

	var target_yaw: float = drone_yaw
	if _scan_fov_rad < 5.5 and dist_lookahead > 0.30:
		## Always keep the Gemini 2 3D camera pointed along our planned direction of travel
		var yaw_dir_v: Vector2 = final_vel.normalized() if (final_vel.length() > 0.45 and final_vel.dot(desired_dir) > 0.35) else desired_dir
		target_yaw = atan2(-yaw_dir_v.x, -yaw_dir_v.y)
	elif dist_lookahead > 0.35 and final_vel.length() > 0.35:
		var yaw_dir: Vector2 = final_vel.normalized() if final_vel.dot(desired_dir) > 0.25 else desired_dir
		target_yaw = atan2(-yaw_dir.x, -yaw_dir.y)

	## 2.5D Altitude-Aware Fly-Over: inspect upcoming path for low obstacles (cars, fences, tables)
	## and smoothly climb over them instead of treating every low object as an infinite-height wall!
	var target_alt_out: float = floor_alt
	if outdoor_terrain_mode:
		var ahead_xz: Vector2 = _drone_pos_xz + desired_dir * minf(dist_lookahead, 14.0)
		var ground_max: float = maxf(get_terrain_ground_y(_drone_pos_xz), get_terrain_ground_y(ahead_xz))
		target_alt_out = ground_max + outdoor_agl_m
	var flyover_y: float = _compute_path_flyover_altitude(current_floor, desired_dir)
	if flyover_y > target_alt_out + 0.15:
		target_alt_out = flyover_y
		if _flyover_log_cooldown_s <= 0.0:
			_flyover_log_cooldown_s = 4.0
			_log_audit("FLY_OVER_ALT", "AUTONOMY", "AUTONOMY", "Climbing to %.1fm to clear low obstacle" % target_alt_out)

	return {
		"vel_xz": final_vel,
		"target_alt": target_alt_out,
		"target_yaw": target_yaw,
		"motors_armed": true,
	}


func _get_max_flyover_y() -> float:
	if recon_policy == ReconPolicy.INDOOR_MULTI_FLOOR:
		return (HouseBuilder.FLOOR2_Y + 2.55) if current_floor == 1 else (HouseBuilder.FLOOR1_Y + 2.55)
	if outdoor_terrain_mode:
		return get_terrain_ground_y(_drone_pos_xz) + 32.0
	return 16.0


func _compute_path_flyover_altitude(floor_idx: int, move_dir: Vector2) -> float:
	var fm: Dictionary = get_floor_map(floor_idx)
	var states: PackedInt32Array = fm["grid_state"]
	var obs_tops: PackedFloat32Array = fm["grid_obs_top_y"]
	var clr_abv: PackedByteArray = fm["grid_clear_above"]
	var max_fly_y: float = _get_max_flyover_y()
	var needed_y: float = -100.0

	var sample_pts: Array[Vector2] = [_drone_pos_xz, _drone_pos_xz + move_dir * 0.9, _drone_pos_xz + move_dir * 2.0, _drone_pos_xz + move_dir * 3.2]
	var accum_d: float = 0.0
	var prev_p: Vector2 = _drone_pos_xz
	for wp in current_path_world:
		sample_pts.append(wp)
		accum_d += prev_p.distance_to(wp)
		prev_p = wp
		if accum_d > 4.2:
			break

	for pt in sample_pts:
		var c: Vector2i = world_to_grid(pt)
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				var nx: int = c.x + dx
				var nz: int = c.y + dz
				if nx < 0 or nx >= GRID_SIZE or nz < 0 or nz >= GRID_SIZE:
					continue
				var idx: int = nz * GRID_SIZE + nx
				if states[idx] == 1 and clr_abv[idx] == 1:
					var top_y: float = obs_tops[idx]
					if top_y > -50.0 and top_y + 0.85 <= max_fly_y:
						needed_y = maxf(needed_y, top_y + 0.85)
	return needed_y


func _has_clear_lidar_los(goal: Vector2) -> bool:
	if _last_lidar_ranges.is_empty():
		return false
	var to_g: Vector2 = goal - _drone_pos_xz
	var dist_g: float = to_g.length()
	if dist_g < 0.4:
		return true
	var dir_g: Vector2 = to_g / dist_g
	var min_ray: float = 1e9
	for i in range(_last_lidar_ranges.size()):
		var a: float = _last_lidar_angles[i]
		var rdir := Vector2(-sin(a), -cos(a))
		if rdir.dot(dir_g) > 0.92: ## Within ~23 deg of goal direction
			min_ray = minf(min_ray, _last_lidar_ranges[i])
	return min_ray > minf(dist_g - 0.35, 3.0)


func _get_pure_pursuit_point(lookahead_m: float, fallback_goal: Vector2) -> Vector2:
	if current_path_world.is_empty():
		return fallback_goal
	var accum: float = 0.0
	var prev: Vector2 = _drone_pos_xz
	for i in range(current_path_world.size()):
		var pt: Vector2 = current_path_world[i]
		var seg_len: float = prev.distance_to(pt)
		if accum + seg_len >= lookahead_m and seg_len > 0.001:
			var t: float = clampf((lookahead_m - accum) / seg_len, 0.0, 1.0)
			return prev.lerp(pt, t)
		accum += seg_len
		prev = pt
	return current_path_world[current_path_world.size() - 1]


func _apply_vfh_avoidance(desired_vel: Vector2, dist_to_goal: float) -> Vector2:
	## True speed-scaled Polar Histogram VFH+ obstacle avoidance:
	## - Inflates every LiDAR obstacle by drone safety radius (0.55 m) in angular space
	## - Scales braking/steering horizon dynamically with speed (works from 1.5 m/s indoor to 10+ m/s forest!)
	## - Steers cleanly into the nearest clear polar gap and caps speed to safe stopping distance
	var des_speed: float = desired_vel.length()
	if des_speed < 0.05 or _last_lidar_ranges.is_empty():
		return desired_vel

	var n_rays: int = _last_lidar_ranges.size()
	var desired_dir: Vector2 = desired_vel / des_speed
	var v_ref: float = maxf(des_speed, _actual_vel_xz.length())

	var drone_clearance_r: float = 0.56
	var hard_stop_r: float = 0.62
	var lookahead_dist: float = clampf(0.85 + v_ref * 0.55 + (v_ref * v_ref) / 8.0, 0.95, 11.5)
	var check_dist: float = minf(lookahead_dist, maxf(dist_to_goal, 1.0))

	## 1. Build per-bin inflated clearance (supports both 360° LiDAR/mmWave and limited-FOV 91° Gemini 2 RGB-D)
	var bin_clear := PackedFloat32Array()
	bin_clear.resize(n_rays)
	bin_clear.fill(32.0)

	var is_full_360: bool = _scan_fov_rad >= 5.5
	var bin_step_rad: float = (TAU / float(n_rays)) if is_full_360 else (_scan_fov_rad / float(maxi(1, n_rays - 1)))
	var closest_dist: float = 999.0
	var closest_dir: Vector2 = Vector2.ZERO

	for i in range(n_rays):
		var r: float = _last_lidar_ranges[i]
		if r < 0.06:
			continue
		if r < closest_dist:
			closest_dist = r
			var a_c: float = _last_lidar_angles[i]
			closest_dir = Vector2(-sin(a_c), -cos(a_c))

		## Inflate obstacle angularly by drone radius so we never clip door jambs or tree branches
		var half_angle: float = atan2(drone_clearance_r, maxf(r, 0.30))
		var span_bins: int = clampi(int(ceil(half_angle / maxf(bin_step_rad, 0.02))), 1, 14)
		for k in range(-span_bins, span_bins + 1):
			var j: int = (i + k + n_rays) % n_rays if is_full_360 else (i + k)
			if j < 0 or j >= n_rays:
				continue
			if r < bin_clear[j]:
				bin_clear[j] = r

	## 2. Check clearance straight along desired_dir
	var best_des_bin: int = 0
	var best_des_dot: float = -2.0
	for i in range(n_rays):
		var a: float = _last_lidar_angles[i]
		var rdir := Vector2(-sin(a), -cos(a))
		var d_dot: float = rdir.dot(desired_dir)
		if d_dot > best_des_dot:
			best_des_dot = d_dot
			best_des_bin = i

	## If desired heading is outside a forward-only camera's FOV, crawl gently while yaw rotates onto target
	if not is_full_360 and best_des_dot < 0.85:
		var crawl_vel: Vector2 = desired_dir * minf(des_speed, 0.30)
		if closest_dist < 0.58:
			crawl_vel -= closest_dir * clampf((0.58 - closest_dist) / 0.58, 0.0, 1.0) * 1.4
		return crawl_vel

	var fwd_clear: float = bin_clear[best_des_bin]
	var chosen_dir: Vector2 = desired_dir
	var chosen_clear: float = fwd_clear

	## 3. If desired heading is obstructed within stopping horizon, pick the best clear polar gap!
	if fwd_clear < check_dist:
		var best_score: float = -1e9
		var found_gap: bool = false
		for i in range(n_rays):
			var c_dist: float = bin_clear[i]
			if c_dist < hard_stop_r + 0.25:
				continue
			var a: float = _last_lidar_angles[i]
			var cand_dir := Vector2(-sin(a), -cos(a))
			var align: float = cand_dir.dot(desired_dir)
			## Prefer forward-hemisphere gaps (up to ~110 deg deflection around big obstacles/trees)
			if align < -0.35:
				continue
			var clear_score: float = minf(c_dist, check_dist * 1.25) / maxf(check_dist, 1.0)
			var hyst_bonus: float = 0.22 * cand_dir.dot(_last_vfh_steer_dir) if _last_vfh_steer_dir.length_squared() > 0.5 else 0.0
			var score: float = align * 1.65 + clear_score * 1.35 + hyst_bonus
			if score > best_score:
				best_score = score
				chosen_dir = cand_dir
				chosen_clear = c_dist
				found_gap = true

		if not found_gap:
			## Boxed in: brake and push gently away from the nearest obstacle
			if closest_dist < hard_stop_r + 0.25:
				return -closest_dir * minf(1.2, max_auto_speed_mps)
			return Vector2.ZERO
		_last_vfh_steer_dir = chosen_dir
	else:
		_last_vfh_steer_dir = desired_dir

	## 4. Cap cruise speed dynamically to safe stopping distance along chosen heading
	var safe_stop_speed: float = sqrt(2.0 * 4.0 * maxf(0.0, chosen_clear - hard_stop_r))
	var out_speed: float = minf(des_speed, maxf(safe_stop_speed, 0.20 if chosen_clear > hard_stop_r else 0.0))
	var out_vel: Vector2 = chosen_dir * out_speed

	## 5. Gentle close-proximity lateral cushion if anything is within 0.58 m on the sides
	if closest_dist < 0.58:
		var push: float = clampf((0.58 - closest_dist) / 0.58, 0.0, 1.0) * 1.6
		out_vel -= closest_dir * push
		if out_vel.length() > max_auto_speed_mps:
			out_vel = out_vel.normalized() * max_auto_speed_mps

	return out_vel


func _count_unknown_around(states: PackedInt32Array, cell: Vector2i, radius: int) -> int:
	var count: int = 0
	for dz in range(-radius, radius + 1):
		var nz: int = cell.y + dz
		if nz < 0 or nz >= GRID_SIZE:
			continue
		var row_off: int = nz * GRID_SIZE
		for dx in range(-radius, radius + 1):
			var nx: int = cell.x + dx
			if nx >= 0 and nx < GRID_SIZE and states[row_off + nx] == -1:
				count += 1
	return count


func _select_best_frontier_cluster(fm: Dictionary) -> Variant:
	var f_cells: Array = fm["frontier_cells"]
	if f_cells.is_empty():
		return null

	var unreachable: Array = fm["unreachable"]
	var states: PackedInt32Array = fm["grid_state"]
	var frontier_set: Dictionary = {}
	for c in f_cells:
		if not _is_blacklisted(unreachable, c):
			frontier_set[c] = true
	if frontier_set.is_empty():
		return null

	var visited: Dictionary = {}
	var best_cell: Vector2i = Vector2i(-1, -1)
	var best_score: float = -1e9
	var drone_cell: Vector2i = world_to_grid(_drone_pos_xz)
	var dirs: Array[Vector2i] = [
		Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1),
	]

	for start_cell in frontier_set.keys():
		if visited.has(start_cell):
			continue
		var cluster: Array[Vector2i] = []
		var queue: Array[Vector2i] = [start_cell]
		visited[start_cell] = true
		while not queue.is_empty():
			var cur: Vector2i = queue.pop_front()
			cluster.append(cur)
			for d in dirs:
				var nb: Vector2i = cur + d
				if frontier_set.has(nb) and not visited.has(nb):
					visited[nb] = true
					queue.append(nb)

		if cluster.size() < 4:
			continue

		var centroid := Vector2.ZERO
		for c in cluster:
			centroid += Vector2(c)
		centroid /= float(cluster.size())

		var rep_cell: Vector2i = cluster[0]
		var best_c_dist: float = 1e9
		for c in cluster:
			var d_cent: float = Vector2(c).distance_to(centroid)
			if d_cent < best_c_dist:
				best_c_dist = d_cent
				rep_cell = c

		var dist_m: float = Vector2(rep_cell - drone_cell).length() * cell_size_m
		if dist_m < 0.65:
			continue

		var unknown_gain: float = float(_count_unknown_around(states, rep_cell, 3))
		if unknown_gain < 5.0:
			continue

		var score: float = (float(cluster.size()) * 1.6 + unknown_gain * 1.2) / (dist_m + 2.2)
		if score > best_score:
			best_score = score
			best_cell = rep_cell

	if best_cell.x < 0:
		return null
	return best_cell


func _is_blacklisted(unreachable: Array, c: Vector2i) -> bool:
	var rad_cells: float = _get_blacklist_radius_cells()
	for bad in unreachable:
		if Vector2(c - bad).length() < rad_cells:
			return true
	return false


func _heap_push(node_idx: int, f_val: float) -> void:
	var pos: int = _heap_size
	_heap_size += 1
	_heap_nodes[pos] = node_idx
	_heap_f[pos] = f_val
	while pos > 0:
		var parent: int = (pos - 1) >> 1
		if _heap_f[parent] <= f_val:
			break
		_heap_nodes[pos] = _heap_nodes[parent]
		_heap_f[pos] = _heap_f[parent]
		pos = parent
	_heap_nodes[pos] = node_idx
	_heap_f[pos] = f_val


func _heap_pop() -> int:
	var top: int = _heap_nodes[0]
	_heap_size -= 1
	if _heap_size > 0:
		var last_node: int = _heap_nodes[_heap_size]
		var last_f: float = _heap_f[_heap_size]
		var pos: int = 0
		while true:
			var left: int = (pos << 1) + 1
			if left >= _heap_size:
				break
			var smallest: int = left
			var right: int = left + 1
			if right < _heap_size and _heap_f[right] < _heap_f[left]:
				smallest = right
			if last_f <= _heap_f[smallest]:
				break
			_heap_nodes[pos] = _heap_nodes[smallest]
			_heap_f[pos] = _heap_f[smallest]
			pos = smallest
		_heap_nodes[pos] = last_node
		_heap_f[pos] = last_f
	return top


func _plan_path_to(goal_world: Vector2, floor_idx: int, allow_fallback: bool = false) -> bool:
	var t0_us: int = Time.get_ticks_usec()
	var fm: Dictionary = get_floor_map(floor_idx)
	var raw_start: Vector2i = world_to_grid(_drone_pos_xz)
	var raw_goal: Vector2i = world_to_grid(goal_world)
	## Always clamp inside [1..GRID_SIZE-2] so border targets never trigger unsolvable 2400-node searches!
	var start := Vector2i(clampi(raw_start.x, 1, GRID_SIZE - 2), clampi(raw_start.y, 1, GRID_SIZE - 2))
	var goal := Vector2i(clampi(raw_goal.x, 1, GRID_SIZE - 2), clampi(raw_goal.y, 1, GRID_SIZE - 2))
	if start == goal:
		current_path_world = PackedVector2Array([goal_world])
		last_astar_ms = float(Time.get_ticks_usec() - t0_us) * 0.001
		return true

	var is_critical: bool = allow_fallback or (current_mode in [FlightMode.CLICK_TO_MOVE, FlightMode.RETURN_TO_ORIGIN]) or (_floor_transition_target >= 0)
	var allow_unknown_t1: bool = is_critical or (recon_policy != ReconPolicy.INDOOR_MULTI_FLOOR)
	var hard_r: int = _get_hard_inflate_cells()

	## Tier 1: Strict obstacle-inflated A* (with start/goal escape so hugging a wall never traps the planner)
	var path: PackedVector2Array = _run_astar_search(fm, start, goal, hard_r, allow_unknown_t1, is_critical)
	if not path.is_empty():
		current_path_world = path
		last_astar_ms = float(Time.get_ticks_usec() - t0_us) * 0.001
		return true

	if is_critical:
		## Tier 2: Relaxed tight-clearance A* (hard_r = 0, heavily penalizes wall-adjacent cells to thread narrow stairs/doors)
		path = _run_astar_search(fm, start, goal, 0, true, true)
		if not path.is_empty():
			current_path_world = path
			if _path_blocked_log_cooldown_s <= 0.0:
				_path_blocked_log_cooldown_s = 3.0
				_log_audit("PATH_FALLBACK", "AUTONOMY", "AUTONOMY", "Tight-clearance A* route to (%.1f, %.1f)" % [goal_world.x, goal_world.y])
			last_astar_ms = float(Time.get_ticks_usec() - t0_us) * 0.001
			return true

		## Tier 3: Proven-traversable Breadcrumb Trail Backtrack (walks the drone's own flight trail back toward goal)
		var crumb_path: PackedVector2Array = _build_breadcrumb_fallback_path(fm, goal_world)
		if not crumb_path.is_empty():
			current_path_world = crumb_path
			if _path_blocked_log_cooldown_s <= 0.0:
				_path_blocked_log_cooldown_s = 3.0
				_log_audit("PATH_FALLBACK", "AUTONOMY", "AUTONOMY", "Backtracking visited breadcrumb trail (%d pts)" % crumb_path.size())
			last_astar_ms = float(Time.get_ticks_usec() - t0_us) * 0.001
			return true

	last_astar_ms = float(Time.get_ticks_usec() - t0_us) * 0.001
	return false


func _build_breadcrumb_fallback_path(fm: Dictionary, goal_world: Vector2) -> PackedVector2Array:
	var trail: PackedVector2Array = fm.get("trail_points", PackedVector2Array())
	if trail.size() < 4:
		return PackedVector2Array()

	var best_start_i: int = -1
	var best_start_d: float = 1e9
	var best_goal_i: int = -1
	var best_goal_d: float = 1e9
	for i in range(trail.size()):
		var ds: float = trail[i].distance_to(_drone_pos_xz)
		if ds < best_start_d:
			best_start_d = ds
			best_start_i = i
		var dg: float = trail[i].distance_to(goal_world)
		if dg < best_goal_d:
			best_goal_d = dg
			best_goal_i = i

	if best_start_i < 0 or best_goal_i < 0 or best_start_d > 3.0 or best_goal_d > 4.5 or best_start_i == best_goal_i:
		return PackedVector2Array()

	var out := PackedVector2Array()
	var step_dir: int = 1 if best_goal_i > best_start_i else -1
	var idx: int = best_start_i
	var last_added: Vector2 = _drone_pos_xz
	while true:
		var pt: Vector2 = trail[idx]
		if pt.distance_to(last_added) >= 0.70 or idx == best_goal_i:
			out.append(pt)
			last_added = pt
		if idx == best_goal_i:
			break
		idx += step_dir
	if out.is_empty() or out[out.size() - 1].distance_to(goal_world) > 0.35:
		out.append(goal_world)
	return out


func _run_astar_search(
	fm: Dictionary,
	start: Vector2i,
	goal: Vector2i,
	hard_r: int,
	allow_unknown: bool,
	allow_escape: bool
) -> PackedVector2Array:
	var states: PackedInt32Array = fm["grid_state"]
	var obs_tops: PackedFloat32Array = fm["grid_obs_top_y"]
	var clr_abv: PackedByteArray = fm["grid_clear_above"]
	var max_fly_y: float = _get_max_flyover_y()

	## O(1) stamp reset of zero-allocation flat scratch buffers + O(log N) binary min-heap
	_astar_stamp += 1
	var stamp: int = _astar_stamp
	_heap_size = 0

	var start_idx: int = start.y * GRID_SIZE + start.x
	var goal_idx: int = goal.y * GRID_SIZE + goal.x
	var start_x: int = start.x
	var start_y: int = start.y
	var goal_x: int = goal.x
	var goal_y: int = goal.y

	_astar_visit_stamp[start_idx] = stamp
	_astar_g[start_idx] = 0.0
	_astar_came_from[start_idx] = -1
	var h0: float = Vector2(goal - start).length()
	_heap_push(start_idx, h0)

	var dx_arr: PackedInt32Array = PackedInt32Array([1, -1, 0, 0, 1, -1, 1, -1])
	var dy_arr: PackedInt32Array = PackedInt32Array([0, 0, 1, -1, 1, 1, -1, -1])
	var step_costs: PackedFloat32Array = PackedFloat32Array([1.0, 1.0, 1.0, 1.0, 1.4142, 1.4142, 1.4142, 1.4142])

	var soft_r: int = _get_soft_inflate_cells()
	var expansions: int = 0
	var max_expansions: int = 2800
	var found: bool = false
	var reached_idx: int = goal_idx

	while _heap_size > 0 and expansions < max_expansions:
		var cur_idx: int = _heap_pop()
		if _astar_closed_stamp[cur_idx] == stamp:
			continue
		_astar_closed_stamp[cur_idx] = stamp
		expansions += 1

		var cx: int = cur_idx % GRID_SIZE
		var cy: int = cur_idx / GRID_SIZE
		if cur_idx == goal_idx or (absi(cx - goal_x) <= 1 and absi(cy - goal_y) <= 1):
			reached_idx = cur_idx
			found = true
			break

		var cur_g: float = _astar_g[cur_idx]
		for di in range(8):
			var nx: int = cx + dx_arr[di]
			var ny: int = cy + dy_arr[di]
			if nx <= 0 or nx >= GRID_SIZE - 1 or ny <= 0 or ny >= GRID_SIZE - 1:
				continue
			var n_idx: int = ny * GRID_SIZE + nx
			if _astar_closed_stamp[n_idx] == stamp:
				continue
			var st: int = states[n_idx]
			var is_flyover: bool = false
			if st == 2:
				continue
			if st == 1:
				if clr_abv[n_idx] == 1 and obs_tops[n_idx] > -50.0 and obs_tops[n_idx] + 0.85 <= max_fly_y:
					is_flyover = true
				else:
					continue
			var near_goal: bool = (absi(nx - goal_x) <= 2 and absi(ny - goal_y) <= 2)
			var near_start: bool = (absi(nx - start_x) <= 2 and absi(ny - start_y) <= 2)
			if st == -1 and not allow_unknown and not near_goal:
				continue

			var penalty: float = 2.2 if is_flyover else 0.0
			if not is_flyover and hard_r > 0 and n_idx != start_idx and n_idx != goal_idx and not _is_cell_safe(states, nx, ny, hard_r):
				## Allow escaping a wall-adjacent start/goal pocket during critical RTH/Stair nav with steep penalty
				if allow_escape and (near_start or near_goal):
					penalty += 6.5
				else:
					continue
			elif not is_flyover and hard_r == 0 and not _is_cell_safe(states, nx, ny, 1):
				penalty += 5.5
			elif not is_flyover and soft_r > 0 and not _is_cell_safe(states, nx, ny, soft_r):
				penalty += 3.2
			if st == -1:
				penalty += 1.4

			var tent_g: float = cur_g + step_costs[di] + penalty
			if _astar_visit_stamp[n_idx] != stamp or tent_g < _astar_g[n_idx]:
				_astar_visit_stamp[n_idx] = stamp
				_astar_g[n_idx] = tent_g
				_astar_came_from[n_idx] = cur_idx
				var h_est: float = sqrt(float((goal_x - nx) * (goal_x - nx) + (goal_y - ny) * (goal_y - ny)))
				_heap_push(n_idx, tent_g + h_est)

	if not found:
		return PackedVector2Array()

	var raw_path: Array[Vector2] = []
	var trace_idx: int = reached_idx
	while trace_idx >= 0 and trace_idx != start_idx:
		raw_path.append(grid_to_world(Vector2i(trace_idx % GRID_SIZE, trace_idx / GRID_SIZE)))
		trace_idx = _astar_came_from[trace_idx]
	raw_path.reverse()

	var smoothed: PackedVector2Array = PackedVector2Array()
	if raw_path.size() <= 2:
		for p in raw_path:
			smoothed.append(p)
	else:
		smoothed.append(raw_path[0])
		for i in range(1, raw_path.size() - 1):
			var prev_p: Vector2 = smoothed[smoothed.size() - 1]
			var curr_p: Vector2 = raw_path[i]
			var next_p: Vector2 = raw_path[i + 1]
			var d1: Vector2 = (curr_p - prev_p).normalized()
			var d2: Vector2 = (next_p - curr_p).normalized()
			if d1.dot(d2) < 0.96 or prev_p.distance_to(curr_p) >= 1.5:
				smoothed.append(curr_p)
		smoothed.append(raw_path[raw_path.size() - 1])
	return smoothed
