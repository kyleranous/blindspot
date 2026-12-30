class_name SensorSuite
extends Node3D
## Synthetic sensor suite: 360° planar 2D LiDAR with Gaussian noise, RGB + Metric Depth SubViewports,
## downward Optical Flow + ToF altimeter, auxiliary IR/LED spotlight, and toggleable GPS emulator.

signal lidar_scan_ready(origin_xz: Vector2, yaw_rad: float, angles: PackedFloat32Array, ranges: PackedFloat32Array, hit_points: PackedVector3Array)
signal glass_barriers_detected(hit_points_xz: PackedVector2Array, hit_normals_xz: PackedVector2Array)

@export var lidar_ray_count: int = 72
@export var lidar_max_range_m: float = 10.0
@export var lidar_noise_std_m: float = 0.015
@export var lidar_rate_hz: float = 15.0
@export var mmwave_ray_count: int = 48
@export var mmwave_max_range_m: float = 14.0
@export var mmwave_noise_std_m: float = 0.045
@export var gemini2_hfov_deg: float = 91.0 ## Orbbec Gemini 2 real Depth HFOV: 91° x 66°
@export var gemini2_cols: int = 37        ## ~2.5° horizontal spacing across 91° forward wedge
@export var gemini2_max_range_m: float = 8.5 ## Full 0.15-10m range (optimal 0.2-5m, SLAM usable to 8.5m)
@export var oakd_hfov_deg: float = 73.0   ## OAK-D Lite real Depth HFOV: 73° x 58° (passive stereo)
@export var oakd_cols: int = 31           ## ~2.4° horizontal spacing across 73° forward wedge
@export var oakd_max_range_m: float = 7.5 ## Passive stereo usable range (0.3-7.5m lit; degrades in dark)
@export var ultrasonic_max_range_m: float = 2.4
@export var tof_max_range_m: float = 6.0
@export var show_lidar_rays_3d: bool = true

## Module availability flags (updated by virtual Hardware Discovery Daemon)
var has_gemini2: bool = true
var has_lidar: bool = false
var has_mmwave_radar: bool = false
var has_depth_cam: bool = false
var has_optical_flow_tof: bool = true
var has_ultrasonic_glass: bool = true
var has_spotlight_ir: bool = true
var has_gps_rtk: bool = false
var has_wireless_dock: bool = true
var active_range_sensor_name: String = "Gemini2"
var active_scan_fov_rad: float = deg_to_rad(91.0)

## Environment / simulation toggles
var gps_denied_mode: bool = true
var auto_sky_gps: bool = false ## When true (outdoor environments), raycasts sky to auto-toggle GPS indoors vs outdoors
var is_outdoors_sky: bool = false
var ambient_dark_mode: bool = false
var spotlight_enabled: bool = true

## Latest sensor readings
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
var last_lidar_ray_flags: PackedInt32Array = PackedInt32Array() ## 0=normal, 1=glass_transmitted, 2=glass_glint

var _drone_body: RigidBody3D
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _lidar_accum_s: float = 0.0
var _cam_accum_s: float = 0.0

var _rgb_viewport: SubViewport
var _rgb_camera: Camera3D
var _depth_viewport: SubViewport
var _depth_camera: Camera3D
var _spotlight: SpotLight3D
var _lidar_mesh_inst: MeshInstance3D
var _lidar_mesh: ImmediateMesh


func _ready() -> void:
	_rng.randomize()
	_drone_body = get_parent() as RigidBody3D
	_setup_cameras()
	_setup_spotlight()
	_setup_lidar_visualizer()


func _setup_cameras() -> void:
	## Forward RGB Camera SubViewport (throttled to 12 Hz for high FPS)
	_rgb_viewport = SubViewport.new()
	_rgb_viewport.name = "RgbViewport"
	_rgb_viewport.size = Vector2i(224, 126)
	_rgb_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_rgb_viewport)

	_rgb_camera = Camera3D.new()
	_rgb_camera.name = "RgbCamera"
	_rgb_camera.fov = 78.0
	_rgb_camera.near = 0.08
	_rgb_camera.far = 900.0
	_rgb_camera.cull_mask = 1 ## Layer 1 only (never sees depth shader quad)
	_rgb_viewport.add_child(_rgb_camera)

	## Forward Metric Depth SubViewport (using DEPTH_TEXTURE shader on visual layer 2)
	_depth_viewport = SubViewport.new()
	_depth_viewport.name = "DepthViewport"
	_depth_viewport.size = Vector2i(224, 126)
	_depth_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(_depth_viewport)

	_depth_camera = Camera3D.new()
	_depth_camera.name = "DepthCamera"
	_depth_camera.fov = 78.0
	_depth_camera.near = 0.08
	_depth_camera.far = 16.0 ## Metric depth shader saturates at 8 m; short far clip culls distant chunks!
	_depth_camera.cull_mask = 3 ## Layers 1 + 2 (world + depth post-process quad)
	_depth_viewport.add_child(_depth_camera)

	var depth_quad := MeshInstance3D.new()
	depth_quad.name = "DepthShaderQuad"
	depth_quad.layers = 2 ## Layer 2 ONLY so MainCamera & RgbCamera never see it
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


func _setup_lidar_visualizer() -> void:
	_lidar_mesh = ImmediateMesh.new()
	_lidar_mesh_inst = MeshInstance3D.new()
	_lidar_mesh_inst.name = "LidarRays3D"
	_lidar_mesh_inst.mesh = _lidar_mesh
	_lidar_mesh_inst.top_level = true
	_lidar_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_lidar_mesh_inst.material_override = mat
	add_child(_lidar_mesh_inst)


func apply_active_modules(active_modules: Array[DroneModuleConfig]) -> void:
	has_gemini2 = false
	has_lidar = false
	has_mmwave_radar = false
	has_depth_cam = false
	has_optical_flow_tof = false
	has_ultrasonic_glass = false
	has_spotlight_ir = false
	has_gps_rtk = false
	has_wireless_dock = false

	for mod in active_modules:
		match mod.module_type:
			"rgbd_slam_cam":
				has_gemini2 = true
			"lidar_360":
				has_lidar = true
			"mmwave_radar":
				has_mmwave_radar = true
			"depth_cam":
				has_depth_cam = true
			"optical_flow_tof":
				has_optical_flow_tof = true
			"ultrasonic_glass":
				has_ultrasonic_glass = true
			"spotlight_ir":
				has_spotlight_ir = true
			"gps_rtk":
				has_gps_rtk = true
			"wireless_charger_dock":
				has_wireless_dock = true

	if has_lidar and has_mmwave_radar:
		active_range_sensor_name = "LiDAR+mmW"
		active_scan_fov_rad = TAU
	elif has_lidar:
		active_range_sensor_name = "LiDAR"
		active_scan_fov_rad = TAU
	elif has_mmwave_radar:
		active_range_sensor_name = "mmWave"
		active_scan_fov_rad = TAU
	elif has_gemini2:
		active_range_sensor_name = "Gemini2"
		active_scan_fov_rad = deg_to_rad(gemini2_hfov_deg)
	elif has_depth_cam:
		active_range_sensor_name = "OAK-D"
		active_scan_fov_rad = deg_to_rad(oakd_hfov_deg)
	else:
		active_range_sensor_name = "NONE"
		active_scan_fov_rad = TAU

	## Match camera vertical FOV to Orbbec Gemini 2 (55°/66° V) or OAK-D Lite (54°/58° V)
	var has_any_cam: bool = has_gemini2 or has_depth_cam
	if _rgb_camera != null:
		_rgb_camera.fov = 55.0 if has_gemini2 else 54.0
	if _depth_camera != null:
		_depth_camera.fov = 66.0 if has_gemini2 else 58.0

	if _spotlight != null:
		_spotlight.visible = has_spotlight_ir and spotlight_enabled
	if _rgb_viewport != null and not has_any_cam:
		_rgb_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if _depth_viewport != null and not has_any_cam:
		_depth_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED


func get_active_range_max_m() -> float:
	if has_lidar:
		return lidar_max_range_m
	if has_mmwave_radar:
		return minf(lidar_max_range_m, mmwave_max_range_m)
	if has_gemini2:
		return minf(lidar_max_range_m, gemini2_max_range_m)
	if has_depth_cam:
		var oak_cap: float = 3.5 if (ambient_dark_mode and not (has_spotlight_ir and spotlight_enabled)) else oakd_max_range_m
		return minf(lidar_max_range_m, oak_cap)
	return lidar_max_range_m


func get_rgb_texture() -> Texture2D:
	return _rgb_viewport.get_texture() if _rgb_viewport != null else null


func get_depth_texture() -> Texture2D:
	return _depth_viewport.get_texture() if _depth_viewport != null else null


func _process(delta: float) -> void:
	if _drone_body == null:
		return
	## Sync nose-mounted RGB & Depth cameras with the drone transform
	var cam_xform: Transform3D = _drone_body.global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.015, -0.09))
	if _rgb_camera != null:
		_rgb_camera.global_transform = cam_xform
	if _depth_camera != null:
		_depth_camera.global_transform = cam_xform
	if _spotlight != null:
		_spotlight.visible = has_spotlight_ir and spotlight_enabled

	## Trigger SubViewport sensor renders at ~12 Hz to keep main 3D viewport smooth
	if has_gemini2 or has_depth_cam:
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

	_lidar_accum_s += delta
	var scan_period: float = 1.0 / maxf(lidar_rate_hz, 1.0)
	if _lidar_accum_s >= scan_period:
		_lidar_accum_s = 0.0
		if has_lidar or has_mmwave_radar:
			_run_lidar_scan()
		elif has_gemini2:
			_run_rgbd_depth_scan(true)
		elif has_depth_cam:
			_run_rgbd_depth_scan(false)
		else:
			glass_leak_ray_count = 0
			last_lidar_ranges.clear()
			last_lidar_angles.clear()
			last_lidar_hits.clear()
			last_lidar_ray_flags.clear()
			_lidar_mesh.clear_surfaces()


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

		## Low-light optical flow confidence drop when dark and IR flood is off.
		## Orbbec Gemini 2 active IR structured-light projector + onboard 6-axis IMU preserves strong VIO in the dark!
		var light_factor: float = 1.0
		if ambient_dark_mode and not (has_spotlight_ir and spotlight_enabled):
			light_factor = 0.86 if has_gemini2 else 0.32
		odometry_confidence = clampf(light_factor * (1.0 - tof_altitude_m / 12.0), 0.15, 0.99)
		var flow_noise: float = 0.015 if light_factor > 0.5 else 0.22
		var vel: Vector3 = _drone_body.linear_velocity
		optical_flow_vel_xz = Vector2(
			vel.x + _rng.randfn(0.0, flow_noise),
			vel.z + _rng.randfn(0.0, flow_noise)
		)
	else:
		tof_altitude_m = maxf(0.0, _drone_body.global_position.y)
		odometry_confidence = 0.72 if has_gemini2 else 0.35
		optical_flow_vel_xz = Vector2.ZERO


func _update_forward_clearance() -> void:
	if not (has_gemini2 or has_depth_cam):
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


func _run_lidar_scan() -> void:
	## Unified 360° planar rangefinder supporting:
	## - Optical 2D LiDAR (72 rays, 0.015m noise, transmits through clear glass unless CH101/glint catches it)
	## - 60GHz mmWave Radar replacement (48 beams / 7.5° azimuth, 0.045m noise, reflects directly off glass panes!)
	## - Fused LiDAR + mmWave (72 rays high-res + radar all-angle glass reflection)
	var t0_us: int = Time.get_ticks_usec()
	var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var mmwave_only: bool = has_mmwave_radar and not has_lidar
	var ray_count: int = mmwave_ray_count if mmwave_only else lidar_ray_count
	var max_range_m: float = get_active_range_max_m()
	var noise_std_m: float = mmwave_noise_std_m if mmwave_only else lidar_noise_std_m
	var sensor_y_off: float = 0.058 if mmwave_only else 0.075
	var scan_origin: Vector3 = _drone_body.global_position + Vector3(0.0, sensor_y_off, 0.0)
	var yaw: float = _drone_body.global_rotation.y

	var angles: PackedFloat32Array = PackedFloat32Array()
	var ranges: PackedFloat32Array = PackedFloat32Array()
	var hits: PackedVector3Array = PackedVector3Array()
	var ray_flags: PackedInt32Array = PackedInt32Array()
	angles.resize(ray_count)
	ranges.resize(ray_count)
	hits.resize(ray_count)
	ray_flags.resize(ray_count)

	var exclude_rids: Array[RID] = [_drone_body.get_rid()]
	var leak_count: int = 0
	var glass_pts_xz: PackedVector2Array = PackedVector2Array()
	var glass_norms_xz: PackedVector2Array = PackedVector2Array()

	for i in range(ray_count):
		var rel_angle: float = (TAU * float(i)) / float(ray_count)
		var world_angle: float = yaw + rel_angle
		## Convention: angle 0 = -Z (forward), rotated around +Y
		var dir: Vector3 = Vector3(-sin(world_angle), 0.0, -cos(world_angle))
		var target: Vector3 = scan_origin + dir * max_range_m

		## 1. Query solid opaque geometry (walls, furniture, frames, closed/tilted blinds, outdoor yard)
		var opaque_q := PhysicsRayQueryParameters3D.create(scan_origin, target)
		opaque_q.collision_mask = HouseBuilder.LAYER_LIDAR_OPAQUE
		opaque_q.exclude = exclude_rids
		var opaque_res: Dictionary = space_state.intersect_ray(opaque_q)
		var opaque_dist: float = max_range_m
		if not opaque_res.is_empty():
			opaque_dist = scan_origin.distance_to(opaque_res["position"])

		## 2. Query clear window glass panes (Layer 3) between drone and opaque hit
		var glass_q := PhysicsRayQueryParameters3D.create(scan_origin, scan_origin + dir * opaque_dist)
		glass_q.collision_mask = HouseBuilder.LAYER_GLASS
		glass_q.exclude = exclude_rids
		var glass_res: Dictionary = space_state.intersect_ray(glass_q)

		var final_dist: float = opaque_dist
		## 0=normal LiDAR, 1=glass leaked, 2=specular glint, 3=ultrasonic glass, 4=mmWave normal, 5=mmWave glass bounce
		var flag: int = 4 if mmwave_only else 0

		if not glass_res.is_empty():
			var glass_hit_pos: Vector3 = glass_res["position"]
			var glass_dist: float = scan_origin.distance_to(glass_hit_pos)
			if glass_dist < opaque_dist - 0.02:
				var g_norm: Vector3 = glass_res["normal"]
				var cos_inc: float = absf(dir.dot(g_norm))
				var n2 := Vector2(g_norm.x, g_norm.z)
				var norm_xz: Vector2 = n2.normalized() if n2.length_squared() > 0.001 else Vector2(-dir.x, -dir.z)

				## 60GHz mmWave Fresnel reflection off glass dielectric (works out to mmwave_max_range_m up to ~70° incidence!)
				if has_mmwave_radar and glass_dist <= mmwave_max_range_m and (cos_inc > 0.35 or _rng.randf() < 0.75):
					final_dist = glass_dist
					flag = 5
					glass_pts_xz.append(Vector2(glass_hit_pos.x, glass_hit_pos.z))
					glass_norms_xz.append(norm_xz)
				## 4x CH101 Ultrasonic Glass Array reflection within 2.4 m
				elif has_ultrasonic_glass and glass_dist <= ultrasonic_max_range_m and (opaque_dist - glass_dist) > 0.40:
					final_dist = glass_dist
					flag = 3
					glass_pts_xz.append(Vector2(glass_hit_pos.x, glass_hit_pos.z))
					glass_norms_xz.append(norm_xz)
				elif has_lidar and cos_inc > 0.97 and _rng.randf() < 0.45:
					## Perpendicular specular IR glint off glass surface
					final_dist = glass_dist
					flag = 2
					glass_pts_xz.append(Vector2(glass_hit_pos.x, glass_hit_pos.z))
					glass_norms_xz.append(norm_xz)
				else:
					flag = 1
					leak_count += 1

		angles[i] = world_angle
		ray_flags[i] = flag
		if final_dist < max_range_m - 0.01:
			var jitter: float = _rng.randfn(0.0, noise_std_m)
			## Mild indoor multipath tail on ~2.5% of mmWave wall returns
			if mmwave_only and flag == 4 and _rng.randf() < 0.025:
				jitter += _rng.randf_range(0.10, 0.32)
			var noisy_dist: float = clampf(final_dist + jitter, 0.08, max_range_m)
			ranges[i] = noisy_dist
			hits[i] = scan_origin + dir * noisy_dist
		else:
			ranges[i] = max_range_m
			hits[i] = target

	glass_leak_ray_count = leak_count
	last_lidar_angles = angles
	last_lidar_ranges = ranges
	last_lidar_hits = hits
	last_lidar_ray_flags = ray_flags

	_draw_lidar_rays(scan_origin, ranges, hits, ray_flags, max_range_m)
	last_lidar_ms = float(Time.get_ticks_usec() - t0_us) * 0.001
	if not glass_pts_xz.is_empty():
		glass_barriers_detected.emit(glass_pts_xz, glass_norms_xz)
	lidar_scan_ready.emit(Vector2(scan_origin.x, scan_origin.z), yaw, angles, ranges, hits)


func _run_rgbd_depth_scan(is_gemini2: bool) -> void:
	## Unified 3D Stereo RGB-D -> 2D SLAM projection (ROS 2 depthimage_to_laserscan model):
	## - Orbbec Gemini 2: 91° HFOV x 66° VFOV, 0.15-8.5m, active 850nm IR projector (works in pitch dark!)
	## - OAK-D Lite:      73° HFOV x 58° VFOV, 0.30-7.5m, passive stereo (lighter, degrades in dark w/o floodlight!)
	var t0_us: int = Time.get_ticks_usec()
	var space_state: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var max_range_m: float = get_active_range_max_m()
	var min_range_m: float = 0.15 if is_gemini2 else 0.30
	var hfov_deg: float = gemini2_hfov_deg if is_gemini2 else oakd_hfov_deg
	var cols: int = maxi(gemini2_cols if is_gemini2 else oakd_cols, 9)
	var passive_dark: bool = (not is_gemini2) and ambient_dark_mode and not (has_spotlight_ir and spotlight_enabled)
	var yaw: float = _drone_body.global_rotation.y
	var cam_origin: Vector3 = _drone_body.global_position + Vector3(0.0, 0.015, 0.0) + Vector3(-sin(yaw), 0.0, -cos(yaw)) * 0.08
	var half_fov: float = deg_to_rad(hfov_deg * 0.5)

	var angles: PackedFloat32Array = PackedFloat32Array()
	var ranges: PackedFloat32Array = PackedFloat32Array()
	var hits: PackedVector3Array = PackedVector3Array()
	var ray_flags: PackedInt32Array = PackedInt32Array()
	angles.resize(cols)
	ranges.resize(cols)
	hits.resize(cols)
	ray_flags.resize(cols)

	var exclude_rids: Array[RID] = [_drone_body.get_rid()]
	var p_step: float = deg_to_rad(14.0 if is_gemini2 else 12.0)
	var pitch_rows: PackedFloat32Array = PackedFloat32Array([-p_step, 0.0, p_step])
	var leak_count: int = 0
	var glass_pts_xz: PackedVector2Array = PackedVector2Array()
	var glass_norms_xz: PackedVector2Array = PackedVector2Array()

	for i in range(cols):
		var frac: float = float(i) / float(cols - 1) - 0.5
		var world_angle: float = yaw + frac * (half_fov * 2.0)
		var horiz_dir := Vector3(-sin(world_angle), 0.0, -cos(world_angle))

		var best_horiz_dist: float = max_range_m
		var best_hit_pos: Vector3 = cam_origin + horiz_dir * max_range_m
		## 6 = Orbbec Gemini 2 active-IR RGB-D, 7 = OAK-D Lite passive stereo RGB-D
		var col_flag: int = 6 if is_gemini2 else 7

		## Project 3 vertical elevation slices inside the camera's VFOV and take closest obstacle in drone height band
		for pitch in pitch_rows:
			var cp: float = cos(pitch)
			var sp: float = sin(pitch)
			var ray_dir := Vector3(horiz_dir.x * cp, sp, horiz_dir.z * cp)
			var ray_len: float = max_range_m / maxf(cp, 0.5)
			var target: Vector3 = cam_origin + ray_dir * ray_len

			var opaque_q := PhysicsRayQueryParameters3D.create(cam_origin, target)
			opaque_q.collision_mask = HouseBuilder.LAYER_LIDAR_OPAQUE
			opaque_q.exclude = exclude_rids
			var opaque_res: Dictionary = space_state.intersect_ray(opaque_q)
			if not opaque_res.is_empty():
				var hp: Vector3 = opaque_res["position"]
				var dy: float = hp.y - cam_origin.y
				if dy > -0.42 and dy < 0.52:
					var h_dist: float = Vector2(hp.x - cam_origin.x, hp.z - cam_origin.z).length()
					if h_dist >= min_range_m and h_dist < best_horiz_dist:
						best_horiz_dist = h_dist
						best_hit_pos = hp

		## Check center-plane clear glass pane between camera and closest opaque obstacle
		var glass_q := PhysicsRayQueryParameters3D.create(cam_origin, cam_origin + horiz_dir * best_horiz_dist)
		glass_q.collision_mask = HouseBuilder.LAYER_GLASS
		glass_q.exclude = exclude_rids
		var glass_res: Dictionary = space_state.intersect_ray(glass_q)

		if not glass_res.is_empty():
			var g_pos: Vector3 = glass_res["position"]
			var g_dist: float = Vector2(g_pos.x - cam_origin.x, g_pos.z - cam_origin.z).length()
			if g_dist >= min_range_m and g_dist < best_horiz_dist - 0.02:
				var g_norm: Vector3 = glass_res["normal"]
				var cos_inc: float = absf(horiz_dir.dot(g_norm))
				var n2 := Vector2(g_norm.x, g_norm.z)
				var norm_xz: Vector2 = n2.normalized() if n2.length_squared() > 0.001 else Vector2(-horiz_dir.x, -horiz_dir.z)

				if has_ultrasonic_glass and g_dist <= ultrasonic_max_range_m and (best_horiz_dist - g_dist) > 0.40:
					best_horiz_dist = g_dist
					best_hit_pos = g_pos
					col_flag = 3
					glass_pts_xz.append(Vector2(g_pos.x, g_pos.z))
					glass_norms_xz.append(norm_xz)
				elif is_gemini2 and cos_inc > 0.96 and _rng.randf() < 0.50:
					best_horiz_dist = g_dist
					best_hit_pos = g_pos
					col_flag = 2
					glass_pts_xz.append(Vector2(g_pos.x, g_pos.z))
					glass_norms_xz.append(norm_xz)
				else:
					col_flag = 1
					leak_count += 1

		## Passive stereo (OAK-D Lite) loses feature matching in pitch dark without external illumination
		if passive_dark and col_flag == 7 and _rng.randf() < 0.35:
			best_horiz_dist = max_range_m

		angles[i] = world_angle
		ray_flags[i] = col_flag
		if best_horiz_dist < max_range_m - 0.01:
			var stereo_sigma: float = (0.005 + 0.0028 * best_horiz_dist * best_horiz_dist) if is_gemini2 else (0.008 + 0.0038 * best_horiz_dist * best_horiz_dist)
			if passive_dark:
				stereo_sigma *= 2.8
			var noisy_dist: float = clampf(best_horiz_dist + _rng.randfn(0.0, stereo_sigma), min_range_m, max_range_m)
			ranges[i] = noisy_dist
			hits[i] = Vector3(cam_origin.x + horiz_dir.x * noisy_dist, best_hit_pos.y, cam_origin.z + horiz_dir.z * noisy_dist)
		else:
			ranges[i] = max_range_m
			hits[i] = cam_origin + horiz_dir * max_range_m

	glass_leak_ray_count = leak_count
	last_lidar_angles = angles
	last_lidar_ranges = ranges
	last_lidar_hits = hits
	last_lidar_ray_flags = ray_flags

	_draw_lidar_rays(cam_origin, ranges, hits, ray_flags, max_range_m)
	last_lidar_ms = float(Time.get_ticks_usec() - t0_us) * 0.001
	if not glass_pts_xz.is_empty():
		glass_barriers_detected.emit(glass_pts_xz, glass_norms_xz)
	lidar_scan_ready.emit(Vector2(cam_origin.x, cam_origin.z), yaw, angles, ranges, hits)


func _draw_lidar_rays(
	origin: Vector3,
	ranges: PackedFloat32Array,
	hits: PackedVector3Array,
	ray_flags: PackedInt32Array,
	max_range_m: float
) -> void:
	_lidar_mesh.clear_surfaces()
	if not show_lidar_rays_3d or ranges.is_empty():
		return

	_lidar_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for i in range(ranges.size()):
		var r: float = ranges[i]
		var fl: int = ray_flags[i]
		var col: Color
		if fl == 7:
			## Sky-blue 73° passive stereo vision wedge (OAK-D Lite)
			if r < 1.1:
				col = Color(1.0, 0.28, 0.24, 0.80)
			elif r < 4.5:
				col = Color(0.28, 0.68, 1.0, 0.62)
			elif r < max_range_m - 0.1:
				col = Color(0.24, 0.50, 0.88, 0.36)
			else:
				col = Color(0.20, 0.38, 0.65, 0.14)
		elif fl == 6:
			## Emerald-teal 91° 3D RGB-D vision wedge (Orbbec Gemini 2)
			if r < 1.1:
				col = Color(1.0, 0.28, 0.24, 0.80)
			elif r < 5.0:
				## Optimal Gemini 2 stereo zone (0.2 - 5.0 m)
				col = Color(0.16, 0.94, 0.72, 0.62)
			elif r < max_range_m - 0.1:
				## Extended stereo zone (5.0 - 8.5 m)
				col = Color(0.14, 0.72, 0.78, 0.36)
			else:
				col = Color(0.12, 0.56, 0.58, 0.14)
		elif fl == 5:
			## Bright warm gold = 60GHz mmWave radar reflected cleanly off window glass!
			col = Color(1.0, 0.88, 0.28, 0.95)
		elif fl == 4:
			## Amber/orange RF beams = 60GHz mmWave radar return
			if r < 1.1:
				col = Color(1.0, 0.25, 0.22, 0.78)
			elif r < max_range_m - 0.1:
				col = Color(1.0, 0.56, 0.14, 0.52)
			else:
				col = Color(0.85, 0.45, 0.12, 0.14)
		elif fl == 3:
			## Ice-blue = Ultrasonic array caught transparent glass barrier!
			col = Color(0.35, 0.92, 1.0, 0.95)
		elif fl == 1:
			## Magenta rays = LiDAR beam passed straight through clear glass window!
			col = Color(0.95, 0.28, 1.0, 0.85)
		elif fl == 2:
			## Bright yellow = perpendicular specular glass glint
			col = Color(1.0, 0.94, 0.30, 0.95)
		elif r < 1.1:
			col = Color(1.0, 0.25, 0.22, 0.72)
		elif r < max_range_m - 0.1:
			col = Color(0.15, 0.88, 0.96, 0.42)
		else:
			col = Color(0.20, 0.55, 0.70, 0.12)
		_lidar_mesh.surface_set_color(Color(col.r, col.g, col.b, col.a * 0.38))
		_lidar_mesh.surface_add_vertex(origin)
		_lidar_mesh.surface_set_color(col)
		_lidar_mesh.surface_add_vertex(hits[i])
	_lidar_mesh.surface_end()
