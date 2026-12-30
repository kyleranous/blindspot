class_name SensorSuite
extends Node3D
## Pure data-driven synthetic sensor hardware producer.
## Reads declarative `capabilities` & `slam_profile` manifests from every active ID EEPROM module
## registered on `SensorBus`, samples each SLAM-capable sensor independently, renders 3D rays,
## and publishes canonical RangeScan / GlassBarrier / Odometry packets onto `SensorBus`.
## Contains ZERO SLAM or navigation logic.

@export var lidar_max_range_m: float = 10.0 ## Environment ceiling cap (10m House, 18m Neighborhood, 32m Mountain)
@export var scan_rate_hz: float = 15.0
@export var ultrasonic_max_range_m: float = 2.4
@export var tof_max_range_m: float = 6.0
@export var show_lidar_rays_3d: bool = true

var sensor_bus: SensorBus

## Capability flags derived purely from SensorBus registry (never hardcoded per model!)
var has_gemini2: bool = true
var has_depth_cam: bool = false
var has_optical_flow_tof: bool = true
var has_ultrasonic_glass: bool = true
var has_spotlight_ir: bool = true
var has_gps_rtk: bool = false
var has_wireless_dock: bool = true
var has_active_ir_vio: bool = true
var active_range_sensor_name: String = "Gemini2"
var active_scan_fov_rad: float = deg_to_rad(91.0)

## Environment / simulation toggles
var gps_denied_mode: bool = true
var auto_sky_gps: bool = false
var is_outdoors_sky: bool = false
var ambient_dark_mode: bool = false
var spotlight_enabled: bool = true

## Latest sensor readings (for telemetry / UI / profiler)
var tof_altitude_m: float = 0.0
var optical_flow_vel_xz: Vector2 = Vector2.ZERO
var odometry_confidence: float = 1.0
var forward_clearance_m: float = 10.0
var gps_status_text: String = "DENIED (BASEMENT)"
var glass_leak_ray_count: int = 0
var last_lidar_ms: float = 0.0
var last_lidar_ranges: PackedFloat32Array = PackedFloat32Array()
var last_lidar_angles: PackedFloat32Array = PackedFloat32Array()
var last_lidar_hits: PackedVector3Array = PackedVector3Array()
var last_lidar_ray_flags: PackedInt32Array = PackedInt32Array()

var _drone_body: RigidBody3D
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _scan_accum_s: float = 0.0
var _cam_accum_s: float = 0.0

var _rgb_viewport: SubViewport
var _rgb_camera: Camera3D
var _depth_viewport: SubViewport
var _depth_camera: Camera3D
var _spotlight: SpotLight3D
var _ray_mesh_inst: MeshInstance3D
var _ray_mesh: ImmediateMesh


func _ready() -> void:
	_rng.randomize()
	_drone_body = get_parent() as RigidBody3D
	_setup_cameras()
	_setup_spotlight()
	_setup_ray_visualizer()


func bind_sensor_bus(bus: SensorBus) -> void:
	sensor_bus = bus


func _setup_cameras() -> void:
	_rgb_viewport = SubViewport.new()
	_rgb_viewport.name = "RgbViewport"
	_rgb_viewport.size = Vector2i(224, 126)
	_rgb_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_rgb_viewport)

	_rgb_camera = Camera3D.new()
	_rgb_camera.name = "RgbCamera"
	_rgb_camera.fov = 55.0
	_rgb_camera.near = 0.08
	_rgb_camera.far = 900.0
	_rgb_camera.cull_mask = 1
	_rgb_viewport.add_child(_rgb_camera)

	_depth_viewport = SubViewport.new()
	_depth_viewport.name = "DepthViewport"
	_depth_viewport.size = Vector2i(224, 126)
	_depth_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_depth_viewport)

	_depth_camera = Camera3D.new()
	_depth_camera.name = "DepthCamera"
	_depth_camera.fov = 66.0
	_depth_camera.near = 0.08
	_depth_camera.far = 16.0
	_depth_camera.cull_mask = 3
	_depth_viewport.add_child(_depth_camera)

	var depth_quad := MeshInstance3D.new()
	depth_quad.name = "DepthShaderQuad"
	depth_quad.layers = 2
	var quad_mesh := QuadMesh.new()
	quad_mesh.size = Vector2(0.75, 0.50)
	depth_quad.mesh = quad_mesh
	depth_quad.position = Vector3(0.0, 0.0, -0.20)
	depth_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var shader_mat := ShaderMaterial.new()
	shader_mat.shader = load("res://shaders/metric_depth.gdshader")
	depth_quad.material_override = shader_mat
	_depth_camera.add_child(depth_quad)


func _setup_spotlight() -> void:
	_spotlight = SpotLight3D.new()
	_spotlight.name = "AuxIrSpotlight"
	_spotlight.position = Vector3(0.0, -0.015, -0.075)
	_spotlight.light_color = Color(0.95, 0.98, 1.0)
	_spotlight.light_energy = 4.2
	_spotlight.spot_range = 12.0
	_spotlight.spot_angle = 52.0
	_spotlight.shadow_enabled = false
	add_child(_spotlight)


func _setup_ray_visualizer() -> void:
	_ray_mesh = ImmediateMesh.new()
	_ray_mesh_inst = MeshInstance3D.new()
	_ray_mesh_inst.name = "SensorRays3D"
	_ray_mesh_inst.mesh = _ray_mesh
	_ray_mesh_inst.top_level = true
	_ray_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ray_mesh_inst.material_override = mat
	add_child(_ray_mesh_inst)


func apply_active_modules(active_modules: Array[DroneModuleConfig]) -> void:
	if sensor_bus != null:
		sensor_bus.register_active_modules(active_modules)
		has_optical_flow_tof = sensor_bus.has_capability("odometry_flow")
		has_ultrasonic_glass = sensor_bus.has_capability("glass_barrier")
		has_spotlight_ir = sensor_bus.has_capability("ir_spotlight")
		has_gps_rtk = sensor_bus.has_capability("gnss")
		has_wireless_dock = sensor_bus.has_capability("charging_dock")
		has_active_ir_vio = sensor_bus.has_capability("active_ir")
		has_depth_cam = sensor_bus.has_capability("depth_cam")
		has_gemini2 = sensor_bus.get_module("orbbec_gemini2") != null
		active_range_sensor_name = sensor_bus.active_slam_label
		active_scan_fov_rad = sensor_bus.combined_fov_rad

		## Configure nose RGB & Depth camera VFOV from highest-priority plugged-in depth camera manifest
		var rgb_vfov: float = 55.0
		var depth_vfov: float = 66.0
		for sm in sensor_bus.get_slam_modules():
			if sm.has_capability("depth_cam"):
				rgb_vfov = float(sm.slam_profile.get("rgb_vfov_deg", rgb_vfov))
				depth_vfov = float(sm.slam_profile.get("depth_vfov_deg", depth_vfov))
				break
		if _rgb_camera != null:
			_rgb_camera.fov = rgb_vfov
		if _depth_camera != null:
			_depth_camera.fov = depth_vfov
	else:
		has_depth_cam = false
		has_gemini2 = false
		active_range_sensor_name = "NONE"

	if _spotlight != null:
		_spotlight.visible = has_spotlight_ir and spotlight_enabled
	var has_cam: bool = has_depth_cam
	if _rgb_viewport != null and not has_cam:
		_rgb_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if _depth_viewport != null and not has_cam:
		_depth_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED


func get_active_range_max_m() -> float:
	if sensor_bus == null:
		return lidar_max_range_m
	var best_r: float = 0.0
	for mod in sensor_bus.get_slam_modules():
		best_r = maxf(best_r, _resolve_module_max_range(mod))
	return best_r if best_r > 0.0 else lidar_max_range_m


func _resolve_module_max_range(mod: DroneModuleConfig) -> float:
	var prof: Dictionary = mod.slam_profile
	var max_r: float = minf(lidar_max_range_m, float(prof.get("max_range_m", lidar_max_range_m)))
	var dark_capable: bool = bool(prof.get("dark_capable", true))
	if not dark_capable and ambient_dark_mode and not (has_spotlight_ir and spotlight_enabled):
		max_r = minf(max_r, float(prof.get("dark_max_range_m", 3.5)))
	return max_r


func get_rgb_texture() -> Texture2D:
	return _rgb_viewport.get_texture() if _rgb_viewport != null else null


func get_depth_texture() -> Texture2D:
	return _depth_viewport.get_texture() if _depth_viewport != null else null


func _process(delta: float) -> void:
	if _drone_body == null:
		return
	var cam_xform: Transform3D = _drone_body.global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.015, -0.09))
	if _rgb_camera != null:
		_rgb_camera.global_transform = cam_xform
	if _depth_camera != null:
		_depth_camera.global_transform = cam_xform
	if _spotlight != null:
		_spotlight.visible = has_spotlight_ir and spotlight_enabled

	if has_depth_cam:
		_cam_accum_s += delta
		if _cam_accum_s >= 0.083:
			_cam_accum_s = 0.0
			if _rgb_viewport != null:
				_rgb_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
			if _depth_viewport != null:
				_depth_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _physics_process(delta: float) -> void:
	if _drone_body == null:
		return

	_update_gps_status()
	_update_downward_tof_and_flow()
	_update_forward_clearance()

	if sensor_bus != null:
		sensor_bus.publish_odometry({
			"tof_alt_m": tof_altitude_m,
			"tof_max_range_m": tof_max_range_m,
			"has_tof": has_optical_flow_tof,
			"vel_xz": optical_flow_vel_xz,
			"confidence": odometry_confidence,
			"gps_status": gps_status_text,
			"is_outdoors_sky": is_outdoors_sky,
		})

	_scan_accum_s += delta
	var scan_period: float = 1.0 / maxf(scan_rate_hz, 1.0)
	if _scan_accum_s >= scan_period:
		_scan_accum_s = 0.0
		run_all_slam_scans()


func _update_gps_status() -> void:
	if auto_sky_gps and _drone_body != null:
		var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
		var origin: Vector3 = _drone_body.global_position + Vector3(0.0, 0.12, 0.0)
		var q := PhysicsRayQueryParameters3D.create(origin, origin + Vector3(0.0, 18.0, 0.0))
		q.collision_mask = HouseBuilder.LAYER_PHYSICAL
		q.exclude = [_drone_body.get_rid()]
		is_outdoors_sky = space_state.intersect_ray(q).is_empty()
	else:
		is_outdoors_sky = false

	if not has_gps_rtk:
		gps_status_text = "NO GPS (VIO/SLAM)"
	elif gps_denied_mode and not (auto_sky_gps and is_outdoors_sky):
		gps_status_text = "DENIED (INDOORS)"
	else:
		gps_status_text = "RTK 3D FIX (14 SAT)"


func _update_downward_tof_and_flow() -> void:
	var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var origin: Vector3 = _drone_body.global_position + Vector3(0.0, -0.04, 0.0)
	var query := PhysicsRayQueryParameters3D.create(origin, origin + Vector3(0.0, -tof_max_range_m, 0.0))
	query.exclude = [_drone_body.get_rid()]
	var hit: Dictionary = space_state.intersect_ray(query)

	if has_optical_flow_tof:
		if not hit.is_empty():
			var true_alt: float = origin.distance_to(hit["position"])
			tof_altitude_m = maxf(0.0, true_alt + _rng.randfn(0.0, 0.012))
		else:
			tof_altitude_m = tof_max_range_m

		var light_factor: float = 1.0
		if ambient_dark_mode and not (has_spotlight_ir and spotlight_enabled):
			light_factor = 0.86 if has_active_ir_vio else 0.32
		odometry_confidence = clampf(light_factor * (1.0 - tof_altitude_m / 12.0), 0.15, 0.99)
		var flow_noise: float = 0.015 if light_factor > 0.5 else 0.22
		var vel: Vector3 = _drone_body.linear_velocity
		optical_flow_vel_xz = Vector2(
			vel.x + _rng.randfn(0.0, flow_noise),
			vel.z + _rng.randfn(0.0, flow_noise)
		)
	else:
		tof_altitude_m = maxf(0.0, _drone_body.global_position.y)
		odometry_confidence = 0.72 if has_active_ir_vio else 0.35
		optical_flow_vel_xz = Vector2.ZERO


func _update_forward_clearance() -> void:
	if not has_depth_cam:
		forward_clearance_m = 10.0
		return
	var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var origin: Vector3 = _drone_body.global_position + Vector3(0.0, 0.02, 0.0)
	var forward: Vector3 = -_drone_body.global_basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.001:
		forward = Vector3.FORWARD
	forward = forward.normalized()

	var min_d: float = 8.0
	for angle_deg in [-24.0, -12.0, 0.0, 12.0, 24.0]:
		var dir: Vector3 = forward.rotated(Vector3.UP, deg_to_rad(angle_deg))
		var query := PhysicsRayQueryParameters3D.create(origin, origin + dir * 8.0)
		query.collision_mask = HouseBuilder.LAYER_LIDAR_OPAQUE
		query.exclude = [_drone_body.get_rid()]
		var hit: Dictionary = space_state.intersect_ray(query)
		if not hit.is_empty():
			min_d = minf(min_d, origin.distance_to(hit["position"]))
	forward_clearance_m = min_d


func run_all_slam_scans() -> void:
	## Samples EVERY plugged-in SLAM-capable module registered on SensorBus using its declarative manifest,
	## publishes each canonical RangeScanPacket onto SensorBus, and renders all active 3D beams together.
	var t0_us: int = Time.get_ticks_usec()
	_ray_mesh.clear_surfaces()
	if sensor_bus == null:
		return

	var slam_mods: Array[DroneModuleConfig] = sensor_bus.get_slam_modules()
	if slam_mods.is_empty():
		glass_leak_ray_count = 0
		last_lidar_ranges.clear()
		last_lidar_angles.clear()
		last_lidar_hits.clear()
		last_lidar_ray_flags.clear()
		last_lidar_ms = 0.0
		return

	var total_leaks: int = 0
	var primary_recorded: bool = false
	var draw_packets: Array[Dictionary] = []

	for mod in slam_mods:
		var pkt: Dictionary = _sample_slam_module(mod)
		total_leaks += int(pkt["glass_leak_count"])
		if not primary_recorded:
			primary_recorded = true
			last_lidar_angles = pkt["angles"]
			last_lidar_ranges = pkt["ranges"]
			last_lidar_hits = pkt["hits"]
			last_lidar_ray_flags = pkt["ray_flags"]
		draw_packets.append(pkt)

		var g_pts: PackedVector2Array = pkt["glass_points_xz"]
		var g_norms: PackedVector2Array = pkt["glass_normals_xz"]
		if not g_pts.is_empty():
			sensor_bus.publish_glass_barriers(mod.id, g_pts, g_norms)
		sensor_bus.publish_range_scan(pkt)

	glass_leak_ray_count = total_leaks
	if show_lidar_rays_3d and not draw_packets.is_empty():
		_draw_all_sensor_rays(draw_packets)
	last_lidar_ms = float(Time.get_ticks_usec() - t0_us) * 0.001


func _sample_slam_module(mod: DroneModuleConfig) -> Dictionary:
	var prof: Dictionary = mod.slam_profile
	var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var yaw: float = _drone_body.global_rotation.y

	var mount_h: float = float(prof.get("mount_height_m", 0.05))
	var mount_fwd: float = float(prof.get("mount_fwd_m", 0.0))
	var origin: Vector3 = _drone_body.global_position + Vector3(0.0, mount_h, 0.0) + Vector3(-sin(yaw), 0.0, -cos(yaw)) * mount_fwd

	var fov_deg: float = float(prof.get("fov_deg", 360.0))
	var is_360: bool = fov_deg >= 355.0
	var fov_rad: float = TAU if is_360 else deg_to_rad(fov_deg)
	var ray_count: int = maxi(int(prof.get("ray_count", 48)), 9)
	var min_range_m: float = float(prof.get("min_range_m", 0.08))
	var max_range_m: float = _resolve_module_max_range(mod)
	var noise_base: float = float(prof.get("noise_base_m", 0.015))
	var noise_quad: float = float(prof.get("noise_quad_m", 0.0))
	var trust_weight: float = float(prof.get("trust_weight", 0.85))
	var glass_mode: String = str(prof.get("glass_mode", "specular"))
	var glass_cos_min: float = float(prof.get("glass_cos_min", 0.96))
	var multipath_prob: float = float(prof.get("multipath_prob", 0.0))
	var ray_style: String = str(prof.get("ray_style", "lidar"))

	var dark_capable: bool = bool(prof.get("dark_capable", true))
	var passive_dark: bool = (not dark_capable) and ambient_dark_mode and not (has_spotlight_ir and spotlight_enabled)
	var dark_dropout: float = float(prof.get("dark_dropout_prob", 0.35)) if passive_dark else 0.0

	var raw_slices: Array = prof.get("vfov_slices_deg", [0.0])
	var pitch_rows := PackedFloat32Array()
	for s_deg in raw_slices:
		pitch_rows.append(deg_to_rad(float(s_deg)))
	if pitch_rows.is_empty():
		pitch_rows.append(0.0)
	var is_multi_row_3d: bool = pitch_rows.size() > 1

	var base_flag: int = 0
	if ray_style == "mmwave":
		base_flag = 4
	elif ray_style == "gemini2":
		base_flag = 6
	elif ray_style == "oakd":
		base_flag = 7

	var angles := PackedFloat32Array()
	var ranges := PackedFloat32Array()
	var hits := PackedVector3Array()
	var ray_flags := PackedInt32Array()
	var hit_top_y := PackedFloat32Array()
	var clear_above := PackedByteArray()
	angles.resize(ray_count)
	ranges.resize(ray_count)
	hits.resize(ray_count)
	ray_flags.resize(ray_count)
	hit_top_y.resize(ray_count)
	clear_above.resize(ray_count)
	hit_top_y.fill(-100.0)
	clear_above.fill(0)

	var exclude_rids: Array[RID] = [_drone_body.get_rid()]
	var leak_count: int = 0
	var glass_pts_xz := PackedVector2Array()
	var glass_norms_xz := PackedVector2Array()

	for i in range(ray_count):
		var rel_angle: float
		if is_360:
			rel_angle = (TAU * float(i)) / float(ray_count)
		else:
			rel_angle = (float(i) / float(ray_count - 1) - 0.5) * fov_rad
		var world_angle: float = yaw + rel_angle
		var horiz_dir := Vector3(-sin(world_angle), 0.0, -cos(world_angle))

		var best_dist: float = max_range_m
		var best_hit_pos: Vector3 = origin + horiz_dir * max_range_m
		var flag: int = base_flag
		var top_slice_dist: float = max_range_m
		var top_pitch: float = pitch_rows[pitch_rows.size() - 1]

		## 1. Sample opaque world obstacles across all elevation slices in module's manifest
		for pi in range(pitch_rows.size()):
			var pitch: float = pitch_rows[pi]
			var cp: float = cos(pitch)
			var sp: float = sin(pitch)
			var r_dir := Vector3(horiz_dir.x * cp, sp, horiz_dir.z * cp)
			var target: Vector3 = origin + r_dir * (max_range_m / maxf(cp, 0.5))
			var opaque_q := PhysicsRayQueryParameters3D.create(origin, target)
			opaque_q.collision_mask = HouseBuilder.LAYER_LIDAR_OPAQUE
			opaque_q.exclude = exclude_rids
			var opaque_res: Dictionary = space_state.intersect_ray(opaque_q)
			if not opaque_res.is_empty():
				var hp: Vector3 = opaque_res["position"]
				var h_dist: float = Vector2(hp.x - origin.x, hp.z - origin.z).length()
				if pi == pitch_rows.size() - 1 and top_pitch > 0.05:
					top_slice_dist = h_dist
				if is_multi_row_3d:
					var dy: float = hp.y - origin.y
					if dy <= -0.42 or dy >= 0.52:
						continue
				if h_dist >= min_range_m and h_dist < best_dist:
					best_dist = h_dist
					best_hit_pos = hp

		## For 3D mmWave radar (elevation beamwidth), probe overhead clearance on close hits (<7m)
		var has_elev_probe: bool = is_multi_row_3d and top_pitch > 0.05
		if not has_elev_probe and str(prof.get("sensor_kind", "")) == "mmwave_rf" and best_dist < minf(max_range_m - 0.2, 7.0):
			has_elev_probe = true
			var up_pitch: float = deg_to_rad(16.0)
			var u_dir := Vector3(horiz_dir.x * cos(up_pitch), sin(up_pitch), horiz_dir.z * cos(up_pitch))
			var up_q := PhysicsRayQueryParameters3D.create(origin, origin + u_dir * (best_dist + 1.2))
			up_q.collision_mask = HouseBuilder.LAYER_LIDAR_OPAQUE
			up_q.exclude = exclude_rids
			var up_res: Dictionary = space_state.intersect_ray(up_q)
			if not up_res.is_empty():
				var uhp: Vector3 = up_res["position"]
				top_slice_dist = Vector2(uhp.x - origin.x, uhp.z - origin.z).length()
			else:
				top_slice_dist = max_range_m

		## 2. Check clear window glass pane (Layer 3) between sensor and opaque hit
		var glass_q := PhysicsRayQueryParameters3D.create(origin, origin + horiz_dir * best_dist)
		glass_q.collision_mask = HouseBuilder.LAYER_GLASS
		glass_q.exclude = exclude_rids
		var glass_res: Dictionary = space_state.intersect_ray(glass_q)

		if not glass_res.is_empty():
			var g_pos: Vector3 = glass_res["position"]
			var g_dist: float = Vector2(g_pos.x - origin.x, g_pos.z - origin.z).length()
			if g_dist >= min_range_m and g_dist < best_dist - 0.02:
				var g_norm: Vector3 = glass_res["normal"]
				var cos_inc: float = absf(horiz_dir.dot(g_norm))
				var n2 := Vector2(g_norm.x, g_norm.z)
				var norm_xz: Vector2 = n2.normalized() if n2.length_squared() > 0.001 else Vector2(-horiz_dir.x, -horiz_dir.z)

				if glass_mode == "rf_reflect" and (cos_inc > glass_cos_min or _rng.randf() < 0.75):
					best_dist = g_dist
					best_hit_pos = g_pos
					flag = 5
					glass_pts_xz.append(Vector2(g_pos.x, g_pos.z))
					glass_norms_xz.append(norm_xz)
				elif has_ultrasonic_glass and g_dist <= ultrasonic_max_range_m and (best_dist - g_dist) > 0.40:
					best_dist = g_dist
					best_hit_pos = g_pos
					flag = 3
					glass_pts_xz.append(Vector2(g_pos.x, g_pos.z))
					glass_norms_xz.append(norm_xz)
				elif glass_mode == "specular" and cos_inc > glass_cos_min and _rng.randf() < 0.48:
					best_dist = g_dist
					best_hit_pos = g_pos
					flag = 2
					glass_pts_xz.append(Vector2(g_pos.x, g_pos.z))
					glass_norms_xz.append(norm_xz)
				else:
					flag = 1
					leak_count += 1

		if dark_dropout > 0.0 and flag == base_flag and _rng.randf() < dark_dropout:
			best_dist = max_range_m

		angles[i] = world_angle
		ray_flags[i] = flag
		if best_dist < max_range_m - 0.01:
			var sigma: float = noise_base + noise_quad * best_dist * best_dist
			if passive_dark:
				sigma *= 2.8
			var jitter: float = _rng.randfn(0.0, sigma)
			if multipath_prob > 0.0 and flag == base_flag and _rng.randf() < multipath_prob:
				jitter += _rng.randf_range(0.10, 0.32)
			var noisy_dist: float = clampf(best_dist + jitter, min_range_m, max_range_m)
			ranges[i] = noisy_dist
			hits[i] = Vector3(origin.x + horiz_dir.x * noisy_dist, best_hit_pos.y, origin.z + horiz_dir.z * noisy_dist)
			## 2.5D obstacle-top estimation purely from elevation sensor rays (no world oracle!)
			if has_elev_probe and not (flag in [1, 2, 3, 5]):
				if top_slice_dist > best_dist + 0.65:
					clear_above[i] = 1
					hit_top_y[i] = best_hit_pos.y + 0.35
				else:
					clear_above[i] = 0
					hit_top_y[i] = best_hit_pos.y + 3.2
			else:
				clear_above[i] = 0
				hit_top_y[i] = best_hit_pos.y + 3.2
		else:
			ranges[i] = max_range_m
			hits[i] = origin + horiz_dir * max_range_m

	return {
		"module_id": mod.id,
		"short_label": str(prof.get("short_label", mod.id)),
		"sensor_kind": str(prof.get("sensor_kind", "lidar_2d")),
		"origin_3d": origin,
		"origin_xz": Vector2(origin.x, origin.z),
		"yaw_rad": yaw,
		"angles": angles,
		"ranges": ranges,
		"hits": hits,
		"ray_flags": ray_flags,
		"hit_top_y": hit_top_y,
		"clear_above": clear_above,
		"max_range_m": max_range_m,
		"fov_rad": fov_rad,
		"trust_weight": trust_weight,
		"glass_points_xz": glass_pts_xz,
		"glass_normals_xz": glass_norms_xz,
		"glass_leak_count": leak_count,
		"timestamp_us": Time.get_ticks_usec(),
	}


func _draw_all_sensor_rays(packets: Array[Dictionary]) -> void:
	_ray_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for pkt in packets:
		var origin: Vector3 = pkt["origin_3d"]
		var ranges: PackedFloat32Array = pkt["ranges"]
		var hits: PackedVector3Array = pkt["hits"]
		var ray_flags: PackedInt32Array = pkt["ray_flags"]
		var max_range_m: float = float(pkt["max_range_m"])

		for i in range(ranges.size()):
			var r: float = ranges[i]
			var fl: int = ray_flags[i]
			var col: Color
			if fl == 7:
				col = Color(1.0, 0.28, 0.24, 0.78) if r < 1.1 else (Color(0.28, 0.68, 1.0, 0.58) if r < 4.5 else (Color(0.24, 0.50, 0.88, 0.34) if r < max_range_m - 0.1 else Color(0.20, 0.38, 0.65, 0.14)))
			elif fl == 6:
				col = Color(1.0, 0.28, 0.24, 0.78) if r < 1.1 else (Color(0.16, 0.94, 0.72, 0.58) if r < 5.0 else (Color(0.14, 0.72, 0.78, 0.34) if r < max_range_m - 0.1 else Color(0.12, 0.56, 0.58, 0.14)))
			elif fl == 5:
				col = Color(1.0, 0.88, 0.28, 0.95)
			elif fl == 4:
				col = Color(1.0, 0.25, 0.22, 0.75) if r < 1.1 else (Color(1.0, 0.56, 0.14, 0.48) if r < max_range_m - 0.1 else Color(0.85, 0.45, 0.12, 0.12))
			elif fl == 3:
				col = Color(0.35, 0.92, 1.0, 0.95)
			elif fl == 1:
				col = Color(0.95, 0.28, 1.0, 0.82)
			elif fl == 2:
				col = Color(1.0, 0.94, 0.30, 0.95)
			elif r < 1.1:
				col = Color(1.0, 0.25, 0.22, 0.72)
			elif r < max_range_m - 0.1:
				col = Color(0.15, 0.88, 0.96, 0.42)
			else:
				col = Color(0.20, 0.55, 0.70, 0.12)
			_ray_mesh.surface_set_color(Color(col.r, col.g, col.b, col.a * 0.35))
			_ray_mesh.surface_add_vertex(origin)
			_ray_mesh.surface_set_color(col)
			_ray_mesh.surface_add_vertex(hits[i])
	_ray_mesh.surface_end()
