class_name MainSimulator
extends Node3D
## Root scene orchestrator for the step_sister Godot 4.8 Digital Twin Simulator.
## Supports live environment switching between House (M1) and Two-Street Neighborhood.

enum CameraMode {
	CHASE,
	TOP_DOWN_PLAN,
	FPV_NOSE,
	ORBIT,
}

enum SimEnvironment {
	HOUSE_M1,
	NEIGHBORHOOD,
	MOUNTAIN_5KM,
}

const GCS_HUD_SCENE: PackedScene = preload("res://scenes/ui/gcs_hud.tscn")
const MAIN_MENU_SCENE: PackedScene = preload("res://scenes/ui/main_menu.tscn")
const FEEDBACK_MODAL_SCENE: PackedScene = preload("res://scenes/ui/feedback_modal.tscn")
const DESIGNER_MODAL_SCENE: PackedScene = preload("res://scenes/ui/workbench_designer_modal.tscn")

var current_env: SimEnvironment = SimEnvironment.HOUSE_M1
var world_node: Node3D
var drone: QuadcopterController
var hud: GcsHud
var main_menu: MainMenu
var feedback_modal: FeedbackModal
var designer_modal: WorkbenchDesignerModal
var update_checker: UpdateChecker
var main_camera: Camera3D

var camera_mode: CameraMode = CameraMode.CHASE
var _in_main_menu: bool = true
var _menu_orbit_angle: float = 0.65
var _viewed_floor: int = 0
var _orbit_yaw: float = 0.65
var _orbit_pitch: float = -0.45
var _orbit_dist: float = 4.2
var _dragging_orbit: bool = false
var _dark_mode: bool = false


func _ready() -> void:
	drone = QuadcopterController.new()
	drone.name = "QuadcopterTwin"
	drone.position = Vector3(0.0, 0.10, 0.0)
	add_child(drone)

	main_camera = Camera3D.new()
	main_camera.name = "MainCamera"
	main_camera.fov = 68.0
	main_camera.near = 0.05
	main_camera.far = 320.0
	main_camera.cull_mask = 1 ## Layer 1 only (excludes DepthShaderQuad on layer 2)
	main_camera.current = true
	add_child(main_camera)

	hud = GCS_HUD_SCENE.instantiate() as GcsHud
	hud.name = "GcsHud"
	add_child(hud)
	hud.bind_drone(drone)
	hud.camera_mode_cycled.connect(_cycle_camera_mode)
	hud.dark_mode_toggled.connect(_on_dark_mode_toggled)
	hud.viewed_floor_changed.connect(_on_viewed_floor_changed)
	hud.blinds_mode_cycled.connect(_cycle_blinds_mode)
	hud.environment_cycled.connect(_cycle_environment)
	hud.environment_selected.connect(_on_environment_selected)
	hud.main_menu_requested.connect(_open_main_menu)
	hud.feedback_requested.connect(_on_feedback_requested)

	main_menu = MAIN_MENU_SCENE.instantiate() as MainMenu
	main_menu.name = "MainMenu"
	add_child(main_menu)
	main_menu.bind_drone(drone)
	main_menu.launch_mission_requested.connect(_on_launch_mission_from_menu)
	main_menu.environment_preview_requested.connect(_on_environment_selected)
	main_menu.profile_selected.connect(_on_menu_profile_selected)
	main_menu.custom_designer_requested.connect(func(tab_idx: int) -> void:
		if designer_modal != null:
			designer_modal.open_modal(tab_idx)
	)
	main_menu.feedback_requested.connect(_on_feedback_requested)
	main_menu.help_requested.connect(func() -> void: hud.toggle_help_overlay())
	main_menu.quit_requested.connect(func() -> void: get_tree().quit())

	designer_modal = DESIGNER_MODAL_SCENE.instantiate() as WorkbenchDesignerModal
	designer_modal.name = "WorkbenchDesignerModal"
	add_child(designer_modal)
	designer_modal.bind_drone(drone)
	designer_modal.hardware_saved.connect(func(category: String, item_id: String) -> void:
		if main_menu != null:
			main_menu.reload_from_registry()
		if drone != null:
			if category == "motors":
				var mt: MotorConfig = HardwareRegistry.get_motor(item_id)
				if mt != null:
					drone.apply_motor_config(mt)
			elif category == "props":
				var pr: PropellerConfig = HardwareRegistry.get_prop(item_id)
				if pr != null:
					drone.apply_propeller_config(pr)
			elif category == "frames":
				var fr: AirframeConfig = HardwareRegistry.get_frame(item_id)
				if fr != null:
					drone.set_airframe(fr)
	)
	designer_modal.hardware_deleted.connect(func(_cat: String, _id: String) -> void:
		if main_menu != null:
			main_menu.reload_from_registry()
	)

	feedback_modal = FEEDBACK_MODAL_SCENE.instantiate() as FeedbackModal
	feedback_modal.name = "FeedbackModal"
	add_child(feedback_modal)
	feedback_modal.submitted.connect(func(issue_num: int, _issue_url: String) -> void:
		if drone != null and drone.navigator != null:
			drone.navigator.log_discovery_event("Feedback submitted -> GitHub Issue #%d" % issue_num)
	)

	update_checker = UpdateChecker.new()
	update_checker.name = "UpdateChecker"
	add_child(update_checker)
	update_checker.update_available.connect(func(latest_tag: String, release_url: String, _title: String) -> void:
		main_menu.show_update_available(latest_tag, release_url)
		hud.show_update_banner("Blindspot %s available" % latest_tag, release_url)
	)
	update_checker.check_completed.connect(func(is_up_to_date: bool, _latest_tag: String, status_text: String) -> void:
		if is_up_to_date:
			main_menu.set_update_status_text(status_text)
	)
	update_checker.check_for_updates()

	load_environment(SimEnvironment.HOUSE_M1)
	_open_main_menu()


func load_environment(env_type: SimEnvironment) -> void:
	current_env = env_type
	if world_node != null:
		world_node.queue_free()
		remove_child(world_node)
		world_node = null

	match env_type:
		SimEnvironment.HOUSE_M1:
			world_node = HouseBuilder.new()
			world_node.name = "ResidentialBasement"
			add_child(world_node)
			main_camera.far = 200.0
			drone.manual_max_speed_mps = 3.6
			drone.manual_vert_speed_mps = 1.8
			drone.max_manual_altitude_m = 6.30
			drone.sensor_suite.lidar_max_range_m = 10.0
			drone.sensor_suite.tof_max_range_m = 6.0
			drone.sensor_suite.auto_sky_gps = false
			drone.navigator.outdoor_terrain_mode = false
			drone.navigator.enable_indoor_stair_recon = true
			drone.navigator.recon_policy = AutonomyNavigator.ReconPolicy.INDOOR_MULTI_FLOOR
			drone.navigator.terrain_height_provider = Callable()
			drone.navigator.max_auto_speed_mps = 2.0
			drone.navigator.configure_map_bounds(0.25, Vector2.ZERO)
			hud.set_environment_button_label("House")
			_orbit_dist = 4.2

		SimEnvironment.NEIGHBORHOOD:
			world_node = NeighborhoodBuilder.new()
			world_node.name = "SuburbanNeighborhood"
			add_child(world_node)
			main_camera.far = 450.0
			drone.manual_max_speed_mps = 5.5
			drone.manual_vert_speed_mps = 2.5
			drone.max_manual_altitude_m = 28.0
			drone.sensor_suite.lidar_max_range_m = 18.0
			drone.sensor_suite.tof_max_range_m = 12.0
			drone.sensor_suite.auto_sky_gps = true
			drone.navigator.outdoor_terrain_mode = false
			drone.navigator.enable_indoor_stair_recon = false
			drone.navigator.recon_policy = AutonomyNavigator.ReconPolicy.NEIGHBORHOOD_STREET_SWEEP
			drone.navigator.terrain_height_provider = Callable()
			drone.navigator.max_auto_speed_mps = 3.2
			drone.navigator.configure_map_bounds(0.55, Vector2(14.0, 14.0))
			hud.set_environment_button_label("Neighborhood")
			_orbit_dist = 14.0

		SimEnvironment.MOUNTAIN_5KM:
			var mtn := MountainBuilder.new()
			mtn.name = "WoodedMountains5km"
			world_node = mtn
			add_child(world_node)
			main_camera.far = 4200.0
			drone.manual_max_speed_mps = 12.0
			drone.manual_vert_speed_mps = 6.0
			drone.max_manual_altitude_m = 900.0
			drone.sensor_suite.lidar_max_range_m = 32.0
			drone.sensor_suite.tof_max_range_m = 25.0
			drone.sensor_suite.auto_sky_gps = true
			drone.navigator.outdoor_terrain_mode = true
			drone.navigator.enable_indoor_stair_recon = false
			drone.navigator.recon_policy = AutonomyNavigator.ReconPolicy.MOUNTAIN_CORRIDOR_RECON
			drone.navigator.outdoor_agl_m = 10.0
			drone.navigator.terrain_height_provider = Callable(mtn, "sample_height")
			drone.navigator.max_auto_speed_mps = 8.0
			drone.navigator.configure_map_bounds(12.0, Vector2(0.0, -450.0))
			hud.set_environment_button_label("Mountain 5km")
			_orbit_dist = 18.0

	if world_node.has_method("set_dark_basement_mode"):
		world_node.call("set_dark_basement_mode", _dark_mode)
	if world_node.has_method("get_blinds_state_name"):
		hud.set_blinds_button_label(str(world_node.call("get_blinds_state_name")))
	else:
		hud.set_blinds_button_label("N/A")

	drone.reset_to_origin_dock()
	if env_type == SimEnvironment.MOUNTAIN_5KM:
		drone.global_position = Vector3(0.0, 0.16, 0.0)
	_viewed_floor = 0
	_apply_camera_mode()
	var env_title: String = "House (M1)"
	if env_type == SimEnvironment.NEIGHBORHOOD:
		env_title = "Neighborhood (2 Streets)"
	elif env_type == SimEnvironment.MOUNTAIN_5KM:
		env_title = "Wooded Mountains (5km x 5km)"
	drone.navigator.log_discovery_event("Loaded environment -> %s" % env_title)


func _cycle_environment() -> void:
	var next_env: SimEnvironment = ((current_env + 1) % 3) as SimEnvironment
	load_environment(next_env)


func _on_environment_selected(env_idx: int) -> void:
	var target_env: SimEnvironment = clampi(env_idx, 0, 2) as SimEnvironment
	if target_env != current_env:
		load_environment(target_env)


func _on_menu_profile_selected(profile: Dictionary) -> void:
	if drone != null:
		drone.apply_profile(profile)


func _on_feedback_requested() -> void:
	var env_label: String = "House (M1)"
	if current_env == SimEnvironment.NEIGHBORHOOD:
		env_label = "Neighborhood"
	elif current_env == SimEnvironment.MOUNTAIN_5KM:
		env_label = "Wooded Mountains (5km)"
	if feedback_modal != null:
		feedback_modal.open_modal(drone, env_label)


func _open_main_menu() -> void:
	_in_main_menu = true
	if drone != null:
		drone.reset_to_origin_dock()
		if current_env == SimEnvironment.MOUNTAIN_5KM:
			drone.global_position = Vector3(0.0, 0.16, 0.0)
	if hud != null:
		hud.set_flight_hud_visible(false)
	if main_menu != null:
		main_menu.sync_selected_environment(int(current_env))
		main_menu.open_menu(false)


func _on_launch_mission_from_menu(env_idx: int) -> void:
	var target_env: SimEnvironment = clampi(env_idx, 0, 2) as SimEnvironment
	if target_env != current_env:
		load_environment(target_env)
	_in_main_menu = false
	if main_menu != null:
		main_menu.close_menu()
	if hud != null:
		hud.set_flight_hud_visible(true)
	camera_mode = CameraMode.CHASE
	_apply_camera_mode()
	if drone != null:
		drone.reset_to_origin_dock()
		if current_env == SimEnvironment.MOUNTAIN_5KM:
			drone.global_position = Vector3(0.0, 0.16, 0.0)


func _cycle_blinds_mode() -> void:
	if world_node == null or not world_node.has_method("set_blinds_state"):
		return
	var cur_state: int = int(world_node.get("blinds_state"))
	var next_state: HouseBuilder.BlindsState = ((cur_state + 1) % 3) as HouseBuilder.BlindsState
	world_node.call("set_blinds_state", next_state)
	var lbl: String = str(world_node.call("get_blinds_state_name"))
	hud.set_blinds_button_label(lbl)
	drone.navigator.log_discovery_event("Window blinds -> %s" % lbl.to_upper())


func _on_viewed_floor_changed(floor_idx: int) -> void:
	_viewed_floor = floor_idx
	_apply_camera_mode()


func _cycle_camera_mode() -> void:
	camera_mode = ((camera_mode + 1) % 4) as CameraMode
	_apply_camera_mode()


func _apply_camera_mode() -> void:
	if world_node == null:
		return
	match camera_mode:
		CameraMode.CHASE:
			if world_node.has_method("set_cutaway_mode"):
				world_node.call("set_cutaway_mode", false, _viewed_floor)
			hud.set_camera_button_label("Chase")
		CameraMode.TOP_DOWN_PLAN:
			if world_node.has_method("set_cutaway_mode"):
				world_node.call("set_cutaway_mode", true, _viewed_floor)
			hud.set_camera_button_label("Top-Down F%d" % (_viewed_floor + 1))
		CameraMode.FPV_NOSE:
			if world_node.has_method("set_cutaway_mode"):
				world_node.call("set_cutaway_mode", false, _viewed_floor)
			hud.set_camera_button_label("FPV Nose")
		CameraMode.ORBIT:
			if world_node.has_method("set_cutaway_mode"):
				world_node.call("set_cutaway_mode", true, _viewed_floor)
			hud.set_camera_button_label("Orbit F%d" % (_viewed_floor + 1))


func _on_dark_mode_toggled(dark: bool) -> void:
	_dark_mode = dark
	if world_node != null and world_node.has_method("set_dark_basement_mode"):
		world_node.call("set_dark_basement_mode", dark)
	drone.sensor_suite.ambient_dark_mode = dark


func _unhandled_input(event: InputEvent) -> void:
	if designer_modal != null and designer_modal.is_open():
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			designer_modal.close_modal()
		return
	if feedback_modal != null and feedback_modal.is_open():
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			feedback_modal.close_modal()
		return

	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_H:
			hud.toggle_help_overlay()
			return
		if event.keycode == KEY_ESCAPE:
			if hud != null and hud._help_modal.visible:
				hud.toggle_help_overlay()
			elif not _in_main_menu:
				_open_main_menu()
			elif main_menu != null and main_menu.is_shop_open():
				main_menu.open_menu(false)
			return

	if _in_main_menu:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
			_dragging_orbit = event.pressed
		elif event is InputEventMouseMotion and _dragging_orbit:
			_menu_orbit_angle -= event.relative.x * 0.008
		return

	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_dragging_orbit = event.pressed
			if event.pressed and camera_mode != CameraMode.ORBIT:
				camera_mode = CameraMode.ORBIT
				_apply_camera_mode()
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_orbit_dist = clampf(_orbit_dist * 0.88, 1.0, 350.0)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_orbit_dist = clampf(_orbit_dist * 1.14, 1.0, 350.0)
		elif event.button_index == MOUSE_BUTTON_LEFT and event.pressed and event.shift_pressed:
			_try_3d_floor_click_to_move(event.position)
	elif event is InputEventMouseMotion and _dragging_orbit:
		_orbit_yaw -= event.relative.x * 0.007
		_orbit_pitch = clampf(_orbit_pitch - event.relative.y * 0.007, -1.48, -0.06)
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_C:
			_cycle_camera_mode()
		elif event.keycode == KEY_B:
			_cycle_blinds_mode()
		elif event.keycode == KEY_P:
			hud.toggle_perf_overlay()
		elif event.keycode == KEY_M:
			hud.toggle_slam_expanded()
		elif event.keycode == KEY_TAB:
			hud.toggle_bay_drawer()


func _try_3d_floor_click_to_move(screen_pos: Vector2) -> void:
	var ray_origin: Vector3 = main_camera.project_ray_origin(screen_pos)
	var ray_dir: Vector3 = main_camera.project_ray_normal(screen_pos)
	if absf(ray_dir.y) < 0.001:
		return
	var target_floor: int = _viewed_floor if camera_mode in [CameraMode.TOP_DOWN_PLAN, CameraMode.ORBIT] else drone.navigator.current_floor
	var plane_y: float = HouseBuilder.FLOOR2_Y if target_floor == 1 else HouseBuilder.FLOOR1_Y
	var t: float = (plane_y - ray_origin.y) / ray_dir.y
	if t > 0.0 and t < 180.0:
		var hit_pt: Vector3 = ray_origin + ray_dir * t
		drone.navigator.set_click_to_move_target(Vector2(hit_pt.x, hit_pt.z), target_floor, "GCS_3D_CLICK", 2)


func _process(delta: float) -> void:
	if drone == null or main_camera == null:
		return

	if world_node != null and world_node.has_method("set_dock_charging_active"):
		world_node.call("set_dock_charging_active", drone.is_charging_on_dock)
	if world_node != null and world_node.has_method("update_near_drone_colliders"):
		world_node.call("update_near_drone_colliders", drone.global_position)

	var d_pos: Vector3 = drone.global_position
	if _in_main_menu:
		## Live 3D showcase turntable orbiting the configured drone on its pad
		if not _dragging_orbit:
			_menu_orbit_angle += delta * 0.35
		var shop_open: bool = main_menu != null and main_menu.is_shop_open()
		var dist: float = 0.68 if shop_open else 0.98
		var elev: float = 0.28 if shop_open else 0.42
		var cam_pos := d_pos + Vector3(sin(_menu_orbit_angle) * dist, elev, cos(_menu_orbit_angle) * dist)
		main_camera.global_position = main_camera.global_position.lerp(cam_pos, clampf(delta * 6.0, 0.0, 1.0))
		## Offset look target slightly right when Drone Shop panel is open on the right so drone centers cleanly on left!
		var look_target: Vector3 = d_pos + Vector3(0.0, 0.04, 0.0)
		main_camera.look_at(look_target, Vector3.UP)
		return

	match camera_mode:
		CameraMode.CHASE:
			var yaw: float = drone.global_rotation.y
			var back_dir: Vector3 = Vector3(sin(yaw), 0.0, cos(yaw))
			var cam_dist: float = 3.6 if current_env == SimEnvironment.MOUNTAIN_5KM else (2.8 if (current_env == SimEnvironment.NEIGHBORHOOD and drone.sensor_suite.is_outdoors_sky) else 2.1)
			var desired_pos: Vector3 = d_pos + back_dir * cam_dist + Vector3(0.0, 1.18, 0.0)
			if current_env == SimEnvironment.MOUNTAIN_5KM:
				var ground_at_cam: float = drone.navigator.get_terrain_ground_y(Vector2(desired_pos.x, desired_pos.z))
				desired_pos.y = maxf(desired_pos.y, ground_at_cam + 0.90)
			elif current_env == SimEnvironment.HOUSE_M1 or not drone.sensor_suite.is_outdoors_sky:
				var in_stair_shaft: bool = (d_pos.x > 6.8 and d_pos.x < 10.2 and d_pos.z > -1.4 and d_pos.z < 5.4)
				if not in_stair_shaft:
					if d_pos.y < AutonomyNavigator.FLOOR_SPLIT_Y:
						desired_pos.y = clampf(desired_pos.y, 0.45, 2.85)
					else:
						desired_pos.y = clampf(desired_pos.y, HouseBuilder.FLOOR2_Y + 0.45, HouseBuilder.ROOF_Y - 0.30)
				else:
					desired_pos.y = clampf(desired_pos.y, 0.45, HouseBuilder.ROOF_Y - 0.30)
			else:
				desired_pos.y = maxf(desired_pos.y, 0.65)
			main_camera.global_position = main_camera.global_position.lerp(desired_pos, clampf(delta * 7.0, 0.0, 1.0))
			main_camera.look_at(d_pos + Vector3(0.0, 0.08, 0.0), Vector3.UP)

		CameraMode.TOP_DOWN_PLAN:
			if current_env == SimEnvironment.MOUNTAIN_5KM:
				var desired_top_mtn: Vector3 = Vector3(d_pos.x, d_pos.y + 185.0, d_pos.z + 1.0)
				main_camera.global_position = main_camera.global_position.lerp(desired_top_mtn, clampf(delta * 5.0, 0.0, 1.0))
				main_camera.look_at(d_pos, Vector3.FORWARD)
			elif current_env == SimEnvironment.NEIGHBORHOOD:
				var desired_top_nb: Vector3 = Vector3(d_pos.x * 0.55 + 8.0, 62.0, d_pos.z * 0.55 + 10.0)
				main_camera.global_position = main_camera.global_position.lerp(desired_top_nb, clampf(delta * 5.0, 0.0, 1.0))
				main_camera.look_at(Vector3(d_pos.x * 0.55 + 8.0, 0.0, d_pos.z * 0.55 + 9.9), Vector3.FORWARD)
			else:
				var top_y: float = 19.8 if _viewed_floor == 1 else 16.5
				var look_y: float = HouseBuilder.FLOOR2_Y if _viewed_floor == 1 else 0.0
				var desired_top: Vector3 = Vector3(d_pos.x * 0.35, top_y, d_pos.z * 0.35 + 0.05)
				main_camera.global_position = main_camera.global_position.lerp(desired_top, clampf(delta * 5.0, 0.0, 1.0))
				main_camera.look_at(Vector3(d_pos.x * 0.35, look_y, d_pos.z * 0.35), Vector3.FORWARD)

		CameraMode.FPV_NOSE:
			var fpv_xform: Transform3D = drone.global_transform * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.03, -0.10))
			main_camera.global_transform = fpv_xform

		CameraMode.ORBIT:
			var offset := Vector3(
				cos(_orbit_pitch) * sin(_orbit_yaw),
				-sin(_orbit_pitch),
				cos(_orbit_pitch) * cos(_orbit_yaw)
			) * _orbit_dist
			main_camera.global_position = d_pos + offset
			main_camera.look_at(d_pos + Vector3(0.0, 0.05, 0.0), Vector3.UP)
