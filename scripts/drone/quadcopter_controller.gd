class_name QuadcopterController
extends RigidBody3D
## Physically simulated modular quadcopter digital twin (Jolt Physics).
## Dynamically constructs airframe geometry & ID EEPROM bay modules, runs 4-rotor flight dynamics,
## onboard cascaded PID stabilization, battery sag/drain/inductive charging, and optional SITL UDP bridge.

signal configuration_changed(trade_study: Dictionary, active_modules: Array[DroneModuleConfig])
signal telemetry_updated(telemetry: Dictionary)
signal hardware_catalog_reloaded(summary: Dictionary)

@export var manual_max_speed_mps: float = 4.2
@export var manual_yaw_rate_rad: float = 1.8
@export var manual_vert_speed_mps: float = 2.0
var max_manual_altitude_m: float = 6.30

var airframe: AirframeConfig
var module_catalog: Array[DroneModuleConfig] = []
var enabled_module_ids: Dictionary = {} ## id -> bool
var module_hardpoints: Dictionary = {} ## module_id -> hardpoint_id
var extra_payload_g: float = 0.0

var sensor_bus: SensorBus
var sensor_suite: SensorSuite
var navigator: AutonomyNavigator
var sitl_bridge: SitlUdpBridge

## Live telemetry state
var battery_pct: float = 100.0
var battery_voltage_v: float = 16.4
var instant_power_w: float = 16.0
var motor_outputs: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var is_charging_on_dock: bool = false
var last_trade_study: Dictionary = {}
var _last_propulsion: Dictionary = {}

var _visual_root: Node3D
var _workbench_overlay_root: Node3D
var _workbench_overlays_visible: bool = false
var stress_heatmap_mode: int = 0 ## 0 = Off, 1 = 2.5G Maneuver, 2 = 5.0G Crash
var _imported_cad_mesh: ArrayMesh = null
var _prop_nodes: Array[Node3D] = []
var _arm_tip_positions: Array[Vector3] = []
var _collision_shape: CollisionShape3D
var _sim_time_s: float = 0.0
var _telemetry_accum_s: float = 0.0
var _target_alt_m: float = 1.25
var _target_yaw_rad: float = 0.0
var _smoothed_yaw_rad: float = 0.0
var _smoothed_acc_xz: Vector2 = Vector2.ZERO
var _att_integral_local: Vector3 = Vector3.ZERO
var _usable_wh_capacity: float = 26.0
var _remaining_wh: float = 26.0
var _last_contact_normal_xz: Vector2 = Vector2.ZERO
var _has_horiz_contact: bool = false


func _ready() -> void:
	can_sleep = false
	contact_monitor = true
	max_contacts_reported = 4
	linear_damp = 0.55
	angular_damp = 0.40

	_visual_root = Node3D.new()
	_visual_root.name = "AirframeVisuals"
	add_child(_visual_root)

	_collision_shape = CollisionShape3D.new()
	_collision_shape.name = "BodyCollider"
	add_child(_collision_shape)

	sensor_bus = SensorBus.new()
	sensor_bus.name = "SensorBus"
	add_child(sensor_bus)

	sensor_suite = SensorSuite.new()
	sensor_suite.name = "SensorSuite"
	add_child(sensor_suite)
	sensor_suite.bind_sensor_bus(sensor_bus)

	navigator = AutonomyNavigator.new()
	navigator.name = "AutonomyNavigator"
	add_child(navigator)
	navigator.bind_sensor_bus(sensor_bus)

	sitl_bridge = SitlUdpBridge.new()
	sitl_bridge.name = "SitlUdpBridge"
	add_child(sitl_bridge)

	## Load default Phase 1 Cardboard Box-Beam preset & ID EEPROM module catalog
	var presets: Array[AirframeConfig] = SimulatorCatalog.create_airframe_presets()
	airframe = presets[0] if not presets.is_empty() else AirframeConfig.new()
	module_catalog = SimulatorCatalog.create_module_catalog()
	for mod in module_catalog:
		enabled_module_ids[mod.id] = mod.enabled_by_default
		module_hardpoints[mod.id] = mod.preferred_hardpoint

	rebuild_drone_configuration("Boot Hardware Discovery Daemon")


func set_workbench_overlays_visible(vis: bool) -> void:
	_workbench_overlays_visible = vis
	if _workbench_overlay_root != null:
		_workbench_overlay_root.visible = vis


func set_stress_heatmap_mode(mode: int) -> void:
	stress_heatmap_mode = clampi(mode, 0, 2)
	rebuild_drone_configuration("Stress heatmap -> %s" % (["OFF", "2.5G Maneuver", "5.0G Crash"][stress_heatmap_mode]))


func set_imported_cad_preview(mesh: ArrayMesh) -> void:
	_imported_cad_mesh = mesh
	rebuild_drone_configuration("CAD preview mesh %s" % ("loaded" if mesh != null else "cleared"))


func get_module_hardpoint(module_id: String) -> String:
	if module_hardpoints.has(module_id):
		return str(module_hardpoints[module_id])
	for mod in module_catalog:
		if mod.id == module_id:
			return mod.preferred_hardpoint
	return "NOSE_BAY"


func set_module_hardpoint(module_id: String, hardpoint_id: String) -> void:
	module_hardpoints[module_id] = hardpoint_id
	rebuild_drone_configuration("Hardpoint %s -> %s" % [module_id, hardpoint_id])


func reload_hardware_catalog() -> Dictionary:
	var summary: Dictionary = HardwareRegistry.reload_all()
	module_catalog = SimulatorCatalog.create_module_catalog()
	var valid_ids: Dictionary = {}
	for mod in module_catalog:
		valid_ids[mod.id] = true
		if not enabled_module_ids.has(mod.id):
			enabled_module_ids[mod.id] = mod.enabled_by_default
		if not module_hardpoints.has(mod.id):
			module_hardpoints[mod.id] = mod.preferred_hardpoint
	for existing_id in enabled_module_ids.keys():
		if not valid_ids.has(existing_id):
			enabled_module_ids.erase(existing_id)
			module_hardpoints.erase(existing_id)

	if airframe != null:
		var updated_af: AirframeConfig = HardwareRegistry.get_frame(airframe.id)
		if updated_af != null:
			airframe = updated_af
	else:
		var presets: Array[AirframeConfig] = SimulatorCatalog.create_airframe_presets()
		if not presets.is_empty():
			airframe = presets[0]

	rebuild_drone_configuration("Hardware Registry reloaded (%d custom)" % int(summary.get("custom_count", 0)))
	hardware_catalog_reloaded.emit(summary)
	return summary


func get_active_modules() -> Array[DroneModuleConfig]:
	var active: Array[DroneModuleConfig] = []
	for mod in module_catalog:
		if enabled_module_ids.get(mod.id, false):
			active.append(mod)
	return active


func set_airframe(new_airframe: AirframeConfig) -> void:
	airframe = new_airframe.duplicate(true) as AirframeConfig
	rebuild_drone_configuration("Airframe swapped -> %s" % airframe.display_name)


func apply_motor_config(motor: MotorConfig) -> void:
	if airframe == null or motor == null:
		return
	airframe.default_motor_id = motor.id
	airframe.motor_kv = motor.kv
	airframe.motor_mass_each_g = motor.mass_g
	airframe.max_thrust_per_motor_g = motor.max_thrust_g
	airframe.hover_efficiency_g_per_w = motor.hover_efficiency_g_per_w
	airframe.arm_motor_ids = PackedStringArray(["", "", "", ""])
	rebuild_drone_configuration("Motors swapped -> %s" % motor.display_name)


func apply_propeller_config(prop: PropellerConfig) -> void:
	if airframe == null or prop == null:
		return
	airframe.default_prop_id = prop.id
	airframe.prop_diameter_mm = prop.diameter_mm
	if prop.ducted:
		airframe.prop_guards_enabled = true
	airframe.arm_prop_ids = PackedStringArray(["", "", "", ""])
	rebuild_drone_configuration("Props swapped -> %s" % prop.display_name)


func set_arm_motor_override(arm_idx: int, motor_id: String) -> void:
	if airframe == null or arm_idx < 0 or arm_idx >= 4:
		return
	airframe.set_arm_motor_override(arm_idx, motor_id)
	rebuild_drone_configuration("Arm %s motor -> %s" % [PropulsionSolver.ARM_LABELS[arm_idx], motor_id if not motor_id.is_empty() else "default"])


func set_arm_prop_override(arm_idx: int, prop_id: String) -> void:
	if airframe == null or arm_idx < 0 or arm_idx >= 4:
		return
	airframe.set_arm_prop_override(arm_idx, prop_id)
	rebuild_drone_configuration("Arm %s prop -> %s" % [PropulsionSolver.ARM_LABELS[arm_idx], prop_id if not prop_id.is_empty() else "default"])


func reset_arm_overrides() -> void:
	if airframe == null:
		return
	airframe.clear_arm_overrides()
	rebuild_drone_configuration("Reset all 4 arms to symmetric 4x defaults")


func set_module_enabled(module_id: String, enabled: bool) -> void:
	enabled_module_ids[module_id] = enabled
	rebuild_drone_configuration("EEPROM %s %s" % [module_id, "ATTACHED" if enabled else "REMOVED"])


func set_extra_payload_g(grams: float) -> void:
	extra_payload_g = clampf(grams, 0.0, 2000.0)
	rebuild_drone_configuration("Payload updated -> %.0f g" % extra_payload_g)


func apply_profile(profile: Dictionary) -> void:
	var target_af_id: String = str(profile.get("airframe_id", ""))
	if not target_af_id.is_empty():
		for af in SimulatorCatalog.create_airframe_presets():
			if af.id == target_af_id:
				airframe = af
				break
	extra_payload_g = clampf(float(profile.get("extra_payload_g", 0.0)), 0.0, 2000.0)
	var desired_mods: Array = profile.get("modules", [])
	var profile_hps: Dictionary = profile.get("hardpoints", {}) if profile.get("hardpoints", {}) is Dictionary else {}
	for mod in module_catalog:
		enabled_module_ids[mod.id] = desired_mods.has(mod.id)
		module_hardpoints[mod.id] = str(profile_hps.get(mod.id, mod.preferred_hardpoint))
	rebuild_drone_configuration("Profile loaded -> %s" % str(profile.get("name", "Custom")))


func recharge_battery_full() -> void:
	_remaining_wh = _usable_wh_capacity
	battery_pct = 100.0


func reset_to_origin_dock() -> void:
	navigator.request_mode(AutonomyNavigator.FlightMode.DISARMED, "GCS_ADMIN", 2, "Reset to origin dock")
	global_position = Vector3(0.0, 0.10, 0.0)
	global_rotation = Vector3.ZERO
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	_target_yaw_rad = 0.0
	_smoothed_yaw_rad = 0.0
	_smoothed_acc_xz = Vector2.ZERO
	_att_integral_local = Vector3.ZERO
	_target_alt_m = navigator.get_cruise_altitude_for_floor(0)
	recharge_battery_full()


func rebuild_drone_configuration(log_reason: String = "") -> void:
	if airframe == null:
		return
	var active_mods: Array[DroneModuleConfig] = get_active_modules()
	last_trade_study = TradeStudySolver.sweep_max_payload(airframe, active_mods, module_hardpoints)
	var current_eval: Dictionary = TradeStudySolver.evaluate(airframe, active_mods, extra_payload_g, module_hardpoints)
	last_trade_study["current"] = current_eval
	_last_propulsion = current_eval.get("propulsion", {})

	## Update RigidBody mass, true 3D Center of Mass (Jolt Physics), inertia tensor, & battery capacity
	mass = maxf(float(current_eval["total_mass_g"]) / 1000.0, 0.25)
	var cg_offset_m: Vector3 = (current_eval.get("cg_offset_mm", Vector3.ZERO) as Vector3) / 1000.0
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = cg_offset_m
	_att_integral_local = Vector3.ZERO

	var arm_r_m: float = airframe.get_effective_arm_length_mm() / 1000.0
	var prop_r_m: float = (airframe.prop_diameter_mm / 1000.0) * 0.5
	var eff_r: float = arm_r_m + prop_r_m * 0.5
	var i_xz: float = maxf(0.25 * mass * eff_r * eff_r + (1.0 / 12.0) * mass * 0.008, 0.006)
	var i_y: float = maxf(0.45 * mass * eff_r * eff_r, 0.010)
	inertia = Vector3(i_xz, i_y, i_xz)
	var old_frac: float = clampf(battery_pct / 100.0, 0.0, 1.0)
	_usable_wh_capacity = maxf(float(current_eval["usable_energy_wh"]), 5.0)
	_remaining_wh = _usable_wh_capacity * old_frac

	sensor_suite.apply_active_modules(active_mods)
	_rebuild_airframe_meshes(active_mods, current_eval)

	if not log_reason.is_empty():
		navigator.log_discovery_event("%s | %d modules | %.0fg | T/W %.2f" % [
			log_reason, active_mods.size(), current_eval["total_mass_g"], current_eval["tw_ratio"]
		])

	configuration_changed.emit(last_trade_study, active_mods)


func _rebuild_airframe_meshes(active_mods: Array[DroneModuleConfig], eval_data: Dictionary = {}) -> void:
	for child in _visual_root.get_children():
		child.queue_free()
	_workbench_overlay_root = null
	_prop_nodes.clear()
	_arm_tip_positions.clear()

	var arm_m: float = airframe.get_effective_arm_length_mm() / 1000.0
	var prop_r: float = (airframe.prop_diameter_mm / 1000.0) * 0.5
	var arm_w: float = airframe.arm_width_mm / 1000.0
	var arm_h: float = airframe.arm_height_mm / 1000.0

	## Update bounding collider to match arm span + guards
	var outer_r: float = arm_m + prop_r + (0.015 if airframe.prop_guards_enabled else 0.0)
	var cyl_shape := CylinderShape3D.new()
	cyl_shape.radius = outer_r
	cyl_shape.height = 0.14
	_collision_shape.shape = cyl_shape

	var frame_mat := StandardMaterial3D.new()
	frame_mat.albedo_color = airframe.frame_color
	frame_mat.roughness = 0.85 if airframe.frame_material.begins_with("cardboard") else 0.35
	frame_mat.metallic = 0.0 if airframe.frame_material.begins_with("cardboard") else 0.35

	var hub_mat := StandardMaterial3D.new()
	hub_mat.albedo_color = Color(0.18, 0.21, 0.26)
	hub_mat.roughness = 0.45

	var sled_mat := StandardMaterial3D.new()
	sled_mat.albedo_color = Color(0.10, 0.14, 0.20)
	sled_mat.roughness = 0.35
	sled_mat.metallic = 0.2

	var motor_mat := StandardMaterial3D.new()
	motor_mat.albedo_color = Color(0.24, 0.26, 0.30)
	motor_mat.metallic = 0.75
	motor_mat.roughness = 0.28

	## Gusseted Center Hub (double-deck sandwich)
	var hub := MeshInstance3D.new()
	var hub_mesh := CylinderMesh.new()
	hub_mesh.top_radius = 0.072
	hub_mesh.bottom_radius = 0.078
	hub_mesh.height = 0.032
	hub_mesh.radial_segments = 8
	hub.mesh = hub_mesh
	hub.material_override = frame_mat if airframe.frame_material.begins_with("cardboard") else hub_mat
	_visual_root.add_child(hub)

	## Universal "Brain" Carrier Sled (vibration-isolated top deck)
	var sled := MeshInstance3D.new()
	var sled_mesh := BoxMesh.new()
	sled_mesh.size = Vector3(0.105, 0.022, 0.125)
	sled.mesh = sled_mesh
	sled.position = Vector3(0.0, 0.028, 0.0)
	sled.material_override = sled_mat
	_visual_root.add_child(sled)

	## 4S LiPo Battery pack slung beneath hub
	var batt := MeshInstance3D.new()
	var batt_mesh := BoxMesh.new()
	batt_mesh.size = Vector3(0.044, 0.032, 0.108)
	batt.mesh = batt_mesh
	batt.position = Vector3(0.0, -0.028, 0.0)
	var batt_mat := StandardMaterial3D.new()
	batt_mat.albedo_color = Color(0.12, 0.36, 0.68)
	batt.material_override = batt_mat
	_visual_root.add_child(batt)

	## Landing skids
	for sx in [-0.065, 0.065]:
		var skid := MeshInstance3D.new()
		var skid_mesh := BoxMesh.new()
		skid_mesh.size = Vector3(0.010, 0.045, 0.14)
		skid.mesh = skid_mesh
		skid.position = Vector3(sx, -0.046, 0.0)
		skid.material_override = hub_mat
		_visual_root.add_child(skid)

	## 4 Arms (supports true_x, wide_x, deadcat, h_frame + per-arm asymmetric motors/props!)
	var arm_tips: Array[Vector3] = PropulsionSolver.get_arm_positions_m(airframe)
	var prop_sol: Dictionary = eval_data.get("propulsion", _last_propulsion)
	var arms_info: Array = prop_sol.get("arms", [])

	if airframe.topology == "h_frame":
		## Longitudinal side rails + twin crossbars for H-frame chassis
		var rail_x: float = absf(arm_tips[0].x)
		var rail_len: float = absf(arm_tips[1].z - arm_tips[0].z)
		for sx in [-rail_x, rail_x]:
			var side_rail := MeshInstance3D.new()
			var sbox := BoxMesh.new()
			sbox.size = Vector3(arm_w, arm_h, rail_len + arm_w)
			side_rail.mesh = sbox
			side_rail.position = Vector3(sx, 0.0, 0.0)
			side_rail.material_override = frame_mat
			_visual_root.add_child(side_rail)
		for sz in [-absf(arm_tips[0].z) * 0.48, absf(arm_tips[0].z) * 0.48]:
			var xbar := MeshInstance3D.new()
			var xbox := BoxMesh.new()
			xbox.size = Vector3(rail_x * 2.0, arm_h * 0.9, arm_w)
			xbar.mesh = xbox
			xbar.position = Vector3(0.0, 0.0, sz)
			xbar.material_override = frame_mat
			_visual_root.add_child(xbar)

	for i in range(4):
		var tip: Vector3 = arm_tips[i]
		var tip_len: float = maxf(tip.length(), 0.05)
		var dir: Vector3 = tip / tip_len
		var arm_yaw: float = atan2(dir.x, -dir.z)
		_arm_tip_positions.append(tip)

		var arm_info: Dictionary = arms_info[i] if i < arms_info.size() else {}
		var arm_prop_r: float = (float(arm_info.get("prop_diam_mm", airframe.prop_diameter_mm)) / 1000.0) * 0.5
		var arm_blades: int = clampi(int(arm_info.get("prop_blades", 3)), 2, 4)
		var arm_ducted: bool = bool(arm_info.get("prop_ducted", false))
		var is_spare_arm: bool = (
			not airframe.arm_motor_ids[i].is_empty() and airframe.arm_motor_ids[i] != airframe.default_motor_id
		) or (
			not airframe.arm_prop_ids[i].is_empty() and airframe.arm_prop_ids[i] != airframe.default_prop_id
		)

		if airframe.topology != "h_frame":
			var arm_node := MeshInstance3D.new()
			if airframe.frame_material == "carbon_tube_16mm":
				var tube := CylinderMesh.new()
				tube.top_radius = arm_w * 0.5
				tube.bottom_radius = arm_w * 0.5
				tube.height = tip_len
				arm_node.mesh = tube
				arm_node.position = tip * 0.5
				arm_node.rotation = Vector3(PI * 0.5, -arm_yaw, 0.0)
			else:
				var box := BoxMesh.new()
				box.size = Vector3(arm_w, arm_h, tip_len)
				arm_node.mesh = box
				arm_node.position = tip * 0.5
				arm_node.rotation.y = -arm_yaw
			arm_node.material_override = frame_mat
			_visual_root.add_child(arm_node)

		## Motor mount backing plate + brushless motor bell (highlight spare motor bell in amber-gold)
		var motor := MeshInstance3D.new()
		var motor_mesh := CylinderMesh.new()
		motor_mesh.top_radius = 0.014
		motor_mesh.bottom_radius = 0.015
		motor_mesh.height = 0.024
		motor.mesh = motor_mesh
		motor.position = tip + Vector3(0.0, 0.018, 0.0)
		if is_spare_arm:
			var spare_m_mat := StandardMaterial3D.new()
			spare_m_mat.albedo_color = Color(0.95, 0.62, 0.16)
			spare_m_mat.metallic = 0.72
			spare_m_mat.roughness = 0.28
			motor.material_override = spare_m_mat
		else:
			motor.material_override = motor_mat
		_visual_root.add_child(motor)

		## Orientation Nav LED (Front arms = bright green, Rear arms = red)
		var is_front: bool = (i == 0 or i == 3)
		var led := MeshInstance3D.new()
		var led_mesh := SphereMesh.new()
		led_mesh.radius = 0.008
		led_mesh.height = 0.016
		led.mesh = led_mesh
		led.position = tip + Vector3(0.0, 0.005, 0.0) + dir * 0.016
		var led_mat := StandardMaterial3D.new()
		led_mat.albedo_color = Color(0.15, 1.0, 0.35) if is_front else Color(1.0, 0.22, 0.18)
		led_mat.emission_enabled = true
		led_mat.emission = led_mat.albedo_color
		led_mat.emission_energy_multiplier = 2.6
		led.material_override = led_mat
		_visual_root.add_child(led)

		## Spinning Propeller assembly (individual per-arm radius & blade count; spare arm tinted magenta!)
		var prop_pivot := Node3D.new()
		prop_pivot.position = tip + Vector3(0.0, 0.034, 0.0)
		var blade_mat := StandardMaterial3D.new()
		if is_spare_arm:
			blade_mat.albedo_color = Color(0.96, 0.26, 0.64)
		else:
			blade_mat.albedo_color = Color(0.92, 0.45, 0.12) if is_front else Color(0.18, 0.20, 0.24)
		for b in range(arm_blades):
			var blade := MeshInstance3D.new()
			var bmesh := BoxMesh.new()
			bmesh.size = Vector3(0.014, 0.003, arm_prop_r)
			blade.mesh = bmesh
			var b_angle: float = (TAU / float(arm_blades)) * float(b)
			blade.rotation.y = b_angle
			blade.position = Vector3(sin(b_angle), 0.0, cos(b_angle)) * (arm_prop_r * 0.5)
			blade.material_override = blade_mat
			prop_pivot.add_child(blade)
		_visual_root.add_child(prop_pivot)
		_prop_nodes.append(prop_pivot)

		## Protective Prop Guard Ring (or per-arm cinewhoop duct)
		if airframe.prop_guards_enabled or arm_ducted:
			var guard := MeshInstance3D.new()
			var torus := TorusMesh.new()
			torus.inner_radius = arm_prop_r + 0.006
			torus.outer_radius = arm_prop_r + 0.014
			torus.rings = 24
			torus.ring_segments = 8
			guard.mesh = torus
			guard.position = tip + Vector3(0.0, 0.028, 0.0)
			var g_mat := StandardMaterial3D.new()
			g_mat.albedo_color = Color(0.75, 0.30, 0.52) if (arm_ducted and is_spare_arm) else Color(0.25, 0.28, 0.33)
			guard.material_override = g_mat
			_visual_root.add_child(guard)

	## Attach 3D visuals for every active ID EEPROM module at its resolved physical hardpoint
	var mod_positions: Dictionary = eval_data.get("module_positions_m", {})
	for mod in active_mods:
		var resolved_pos: Vector3 = mod_positions.get(mod.id, mod.calibration_offset) as Vector3
		var m_inst := MeshInstance3D.new()
		m_inst.name = "Mod_" + mod.id
		if mod.module_type == "lidar_360" or mod.module_type == "wireless_charger_dock" or mod.module_type == "mmwave_radar":
			var cyl := CylinderMesh.new()
			cyl.top_radius = mod.visual_size.x * 0.5
			cyl.bottom_radius = mod.visual_size.x * 0.5
			cyl.height = mod.visual_size.y
			if mod.module_type == "mmwave_radar":
				cyl.radial_segments = 8 ## Low-profile octagonal solid-state 60GHz RF array
			m_inst.mesh = cyl
		else:
			var box := BoxMesh.new()
			box.size = mod.visual_size
			m_inst.mesh = box
		m_inst.position = resolved_pos
		var m_mat := StandardMaterial3D.new()
		m_mat.albedo_color = mod.visual_color
		m_mat.roughness = 0.25 if mod.module_type in ["mmwave_radar", "rgbd_slam_cam"] else 0.35
		m_mat.metallic = 0.55 if mod.module_type in ["mmwave_radar", "rgbd_slam_cam"] else 0.25
		m_inst.material_override = m_mat
		_visual_root.add_child(m_inst)

		## Add distinctive Orbbec Gemini 2 dark faceplate + twin IR stereo & central RGB lens rings
		if mod.module_type == "rgbd_slam_cam":
			var face := MeshInstance3D.new()
			var fbox := BoxMesh.new()
			fbox.size = Vector3(mod.visual_size.x * 0.92, mod.visual_size.y * 0.72, 0.004)
			face.mesh = fbox
			face.position = resolved_pos + Vector3(0.0, 0.0, -mod.visual_size.z * 0.5 - 0.001)
			var f_mat := StandardMaterial3D.new()
			f_mat.albedo_color = Color(0.06, 0.08, 0.11)
			f_mat.roughness = 0.15
			face.material_override = f_mat
			_visual_root.add_child(face)

	## Live 3D Structural Stress Heatmap overlay (2.5G Maneuver or 5.0G Crash)
	if stress_heatmap_mode > 0:
		var load_g: float = 5.0 if stress_heatmap_mode == 2 else 2.5
		var total_m_g: float = float(eval_data.get("total_mass_g", mass * 1000.0))
		var fea: Dictionary = FrameCadEngine.analyze_frame(airframe, total_m_g, load_g)
		var hm_inst := MeshInstance3D.new()
		hm_inst.name = "StressHeatmapMesh"
		hm_inst.mesh = FrameCadEngine.build_stress_heatmap_mesh(airframe, fea)
		hm_inst.material_override = FrameCadEngine.create_heatmap_material()
		_visual_root.add_child(hm_inst)

	## Optional Imported External CAD Mesh Overlay (.step / .dxf / .stl / .obj)
	if _imported_cad_mesh != null:
		var cad_inst := MeshInstance3D.new()
		cad_inst.name = "ImportedCadPreview"
		cad_inst.mesh = _imported_cad_mesh
		var cad_mat := StandardMaterial3D.new()
		cad_mat.albedo_color = Color(0.22, 0.88, 0.98, 0.45)
		cad_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		cad_mat.emission_enabled = true
		cad_mat.emission = Color(0.18, 0.78, 0.95)
		cad_mat.emission_energy_multiplier = 0.65
		cad_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		cad_inst.material_override = cad_mat
		_visual_root.add_child(cad_inst)

	## Workbench-only hardpoint slot pads & live 3D CG marker
	_workbench_overlay_root = Node3D.new()
	_workbench_overlay_root.name = "WorkbenchOverlays"
	_workbench_overlay_root.visible = _workbench_overlays_visible
	_visual_root.add_child(_workbench_overlay_root)

	var hp_usage: Dictionary = eval_data.get("hardpoint_usage", {})
	for hp in airframe.get_effective_hardpoints():
		var hid: String = str(hp.get("id", ""))
		var hp_pos_arr: Variant = hp.get("pos_m", [0.0, 0.0, 0.0])
		var hp_pos := Vector3(float(hp_pos_arr[0]), float(hp_pos_arr[1]), float(hp_pos_arr[2])) if hp_pos_arr is Array and (hp_pos_arr as Array).size() >= 3 else Vector3.ZERO
		var u: Dictionary = hp_usage.get(hid, {})
		var is_conflict: bool = bool(u.get("has_conflict", false))
		var is_occupied: bool = int(u.get("count", 0)) > 0

		var pad := MeshInstance3D.new()
		pad.name = "HP_" + hid
		var p_box := BoxMesh.new()
		p_box.size = Vector3(0.024, 0.004, 0.024)
		pad.mesh = p_box
		pad.position = hp_pos
		var p_mat := StandardMaterial3D.new()
		p_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		p_mat.emission_enabled = true
		if is_conflict:
			p_mat.albedo_color = Color(0.98, 0.28, 0.26, 0.78)
			p_mat.emission = Color(0.98, 0.28, 0.26)
			p_mat.emission_energy_multiplier = 2.0
		elif is_occupied:
			p_mat.albedo_color = Color(0.24, 0.88, 0.56, 0.35)
			p_mat.emission = Color(0.24, 0.88, 0.56)
			p_mat.emission_energy_multiplier = 0.9
		else:
			p_mat.albedo_color = Color(0.28, 0.78, 0.96, 0.42)
			p_mat.emission = Color(0.28, 0.78, 0.96)
			p_mat.emission_energy_multiplier = 1.1
		pad.material_override = p_mat
		_workbench_overlay_root.add_child(pad)

	## Live 3D Center-of-Gravity sphere indicator
	var cg_sphere := MeshInstance3D.new()
	cg_sphere.name = "CGMarker"
	var s_mesh := SphereMesh.new()
	s_mesh.radius = 0.011
	s_mesh.height = 0.022
	cg_sphere.mesh = s_mesh
	cg_sphere.position = center_of_mass
	var cg_ok: bool = bool(eval_data.get("cg_pass", true))
	var cg_mat := StandardMaterial3D.new()
	cg_mat.albedo_color = Color(0.98, 0.76, 0.18) if cg_ok else Color(0.98, 0.26, 0.24)
	cg_mat.emission_enabled = true
	cg_mat.emission = cg_mat.albedo_color
	cg_mat.emission_energy_multiplier = 2.4
	cg_mat.no_depth_test = true
	cg_sphere.material_override = cg_mat
	_workbench_overlay_root.add_child(cg_sphere)


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	_has_horiz_contact = false
	_last_contact_normal_xz = Vector2.ZERO
	var best_horiz: float = 0.0
	for i in range(state.get_contact_count()):
		var n: Vector3 = state.get_contact_local_normal(i)
		var horiz := Vector2(n.x, n.z)
		var h_len: float = horiz.length()
		if h_len > 0.45 and h_len > best_horiz:
			best_horiz = h_len
			_last_contact_normal_xz = horiz / h_len
			_has_horiz_contact = true


func _is_ui_text_focused() -> bool:
	var vp: Viewport = get_viewport()
	if vp == null:
		return false
	var focus_owner: Control = vp.gui_get_focus_owner()
	return focus_owner is LineEdit or focus_owner is TextEdit


func _unhandled_key_input(event: InputEvent) -> void:
	if _is_ui_text_focused():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE:
			## Tier 0 Hardware Kill Switch (ELRS)
			navigator.request_mode(AutonomyNavigator.FlightMode.EMERGENCY_STOP, "ELRS_KILL_SW", 0, "Spacebar E-Stop")


func _physics_process(delta: float) -> void:
	_sim_time_s += delta
	navigator.report_motion_and_contact(
		Vector2(linear_velocity.x, linear_velocity.z),
		_last_contact_normal_xz,
		_has_horiz_contact
	)
	var nav_cmd: Dictionary = navigator.compute_autonomy_velocity(delta, global_position, global_rotation.y, battery_pct)
	var motors_armed: bool = bool(nav_cmd["motors_armed"])
	var desired_vel_xz: Vector2 = nav_cmd["vel_xz"]
	var target_alt: float = float(nav_cmd["target_alt"])
	var target_yaw: float = float(nav_cmd["target_yaw"])

	## Manual pilot override in HOVER_MANUAL mode (WASD + Q/E + R/F)
	if navigator.current_mode == AutonomyNavigator.FlightMode.HOVER_MANUAL and not _is_ui_text_focused():
		var manual_in: Vector2 = Vector2.ZERO
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			manual_in.y -= 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			manual_in.y += 1.0
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			manual_in.x -= 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			manual_in.x += 1.0
		if manual_in.length() > 0.01:
			manual_in = manual_in.normalized()
			var yaw: float = global_rotation.y
			var fwd_xz: Vector2 = Vector2(-sin(yaw), -cos(yaw))
			var right_xz: Vector2 = Vector2(cos(yaw), -sin(yaw))
			desired_vel_xz = (right_xz * manual_in.x + fwd_xz * (-manual_in.y)) * manual_max_speed_mps

		if Input.is_key_pressed(KEY_Q):
			_target_yaw_rad += manual_yaw_rate_rad * delta
		if Input.is_key_pressed(KEY_E):
			_target_yaw_rad -= manual_yaw_rate_rad * delta
		if Input.is_key_pressed(KEY_R):
			_target_alt_m = clampf(_target_alt_m + manual_vert_speed_mps * delta, -15.0, max_manual_altitude_m)
		if Input.is_key_pressed(KEY_F):
			var min_alt: float = HouseBuilder.FLOOR1_Y + 0.25
			if navigator.outdoor_terrain_mode:
				min_alt = navigator.get_terrain_ground_y(Vector2(global_position.x, global_position.z)) + 0.30
			elif sensor_suite != null and sensor_suite.has_optical_flow_tof and sensor_suite.tof_altitude_m < sensor_suite.tof_max_range_m - 0.15:
				var surface_below_y: float = (global_position.y - 0.04) - sensor_suite.tof_altitude_m
				min_alt = maxf(HouseBuilder.FLOOR1_Y + 0.25, surface_below_y + 0.24)
			_target_alt_m = clampf(_target_alt_m - manual_vert_speed_mps * delta, min_alt, max_manual_altitude_m)

		target_alt = _target_alt_m
		target_yaw = _target_yaw_rad
	else:
		_target_alt_m = target_alt
		_target_yaw_rad = target_yaw

	## Optional SITL UDP co-sim step
	sitl_bridge.step_bridge(
		_sim_time_s,
		global_position,
		linear_velocity,
		angular_velocity,
		global_rotation,
		sensor_suite.tof_altitude_m
	)

	if motors_armed and battery_pct > 0.5:
		if sitl_bridge.is_external_fc_active():
			_apply_external_sitl_motors()
		else:
			_run_internal_pid_and_forces(delta, desired_vel_xz, target_alt, target_yaw)
	else:
		for i in range(4):
			motor_outputs[i] = lerpf(motor_outputs[i], 0.0, delta * 8.0)

	_update_propeller_visuals(delta)
	_update_battery_and_dock(delta, motors_armed)

	_telemetry_accum_s += delta
	if _telemetry_accum_s >= 0.066:
		_telemetry_accum_s = 0.0
		_emit_telemetry()


func _apply_external_sitl_motors() -> void:
	var arm_max_n: PackedFloat32Array = _last_propulsion.get("arm_max_thrust_n", PackedFloat32Array())
	var b_mat: Array = _last_propulsion.get("effectiveness_matrix", [])
	var fallback_n: float = (airframe.max_thrust_per_motor_g / 1000.0) * TradeStudySolver.GRAVITY
	var thrusts := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
	for i in range(4):
		motor_outputs[i] = sitl_bridge.last_motor_commands[i]
		var tmax: float = arm_max_n[i] if i < arm_max_n.size() else fallback_n
		thrusts[i] = motor_outputs[i] * tmax
	if b_mat.size() == 4:
		var fy: float = 0.0
		var tx: float = 0.0
		var tz: float = 0.0
		var ty: float = 0.0
		for c in range(4):
			fy += float(b_mat[0][c]) * thrusts[c]
			tx += float(b_mat[1][c]) * thrusts[c]
			tz += float(b_mat[2][c]) * thrusts[c]
			ty += float(b_mat[3][c]) * thrusts[c]
		apply_central_force(global_basis.y * fy)
		apply_torque(global_basis * Vector3(tx, ty, tz))
	else:
		apply_central_force(global_basis.y * (thrusts[0] + thrusts[1] + thrusts[2] + thrusts[3]))


func _run_internal_pid_and_forces(delta: float, desired_vel_xz: Vector2, target_alt: float, target_yaw: float) -> void:
	var g: float = TradeStudySolver.GRAVITY
	var total_max_g: float = float(_last_propulsion.get("total_max_thrust_g", 4.0 * airframe.max_thrust_per_motor_g))
	var max_total_thrust_n: float = (total_max_g / 1000.0) * g
	var max_tilt_deg: float = clampf(float(_last_propulsion.get("max_tilt_deg", 24.0)), 8.0, 24.0)

	## Altitude PID (smooth, critically damped vertical hold)
	var alt_err: float = target_alt - global_position.y
	var vel_y_err: float = clampf(alt_err * 2.4, -1.8, 2.2) - linear_velocity.y
	var req_ay: float = g + vel_y_err * 5.8

	## Ground-effect lift boost below 0.45 m
	var ground_effect: float = 1.0
	if sensor_suite.tof_altitude_m < 0.45:
		ground_effect = 1.0 + 0.14 * (1.0 - sensor_suite.tof_altitude_m / 0.45)

	## Horizontal velocity PID -> smoothly filtered acceleration & auto-derated body tilt
	var vel_err_x: float = desired_vel_xz.x - linear_velocity.x
	var vel_err_z: float = desired_vel_xz.y - linear_velocity.z
	var max_horiz_acc: float = g * tan(deg_to_rad(max_tilt_deg))
	var raw_acc_xz := Vector2(vel_err_x * 3.2, vel_err_z * 3.2)
	if raw_acc_xz.length() > max_horiz_acc:
		raw_acc_xz = raw_acc_xz.normalized() * max_horiz_acc
	_smoothed_acc_xz = _smoothed_acc_xz.lerp(raw_acc_xz, clampf(delta * 6.5, 0.0, 1.0))

	## Smooth yaw setpoint across +/-PI wraparound
	_smoothed_yaw_rad = lerp_angle(_smoothed_yaw_rad, target_yaw, clampf(delta * 5.0, 0.0, 1.0))

	## Convert desired world acceleration into desired thrust vector
	var desired_force: Vector3 = Vector3(_smoothed_acc_xz.x, maxf(req_ay, 1.5), _smoothed_acc_xz.y) * mass
	var force_mag: float = minf(desired_force.length() / ground_effect, max_total_thrust_n)
	var thrust_dir: Vector3 = desired_force.normalized()

	## Compute desired attitude basis matching thrust_dir (+Y) and smoothed target yaw
	var desired_fwd: Vector3 = Vector3(-sin(_smoothed_yaw_rad), 0.0, -cos(_smoothed_yaw_rad))
	var desired_right: Vector3 = desired_fwd.cross(thrust_dir)
	if desired_right.length_squared() < 0.001:
		desired_right = Vector3.RIGHT
	else:
		desired_right = desired_right.normalized()
	var ortho_fwd: Vector3 = thrust_dir.cross(desired_right).normalized()
	var target_basis: Basis = Basis(desired_right, thrust_dir, -ortho_fwd).orthonormalized()

	## Inertia-scaled, critically damped Attitude PD+I torque controller
	var q_cur: Quaternion = global_basis.get_rotation_quaternion().normalized()
	var q_tgt: Quaternion = target_basis.get_rotation_quaternion().normalized()
	var q_err: Quaternion = q_tgt * q_cur.inverse()
	if q_err.w < 0.0:
		q_err = -q_err
	var sin_half: float = Vector3(q_err.x, q_err.y, q_err.z).length()
	var angle_err_world: Vector3 = Vector3.ZERO
	if sin_half > 0.0001:
		var angle_rad: float = 2.0 * atan2(sin_half, q_err.w)
		angle_err_world = (Vector3(q_err.x, q_err.y, q_err.z) / sin_half) * angle_rad

	var inv_b: Basis = global_basis.inverse()
	var err_local: Vector3 = inv_b * angle_err_world
	var omega_local: Vector3 = inv_b * angular_velocity

	var wn_rp: float = 10.0
	var wn_yaw: float = 7.0
	var zeta: float = 1.05
	_att_integral_local = Vector3(
		clampf(_att_integral_local.x + err_local.x * delta * 3.2, -0.35, 0.35),
		0.0,
		clampf(_att_integral_local.z + err_local.z * delta * 3.2, -0.35, 0.35)
	)
	var alpha_local := Vector3(
		wn_rp * wn_rp * (err_local.x + _att_integral_local.x) - 2.0 * zeta * wn_rp * omega_local.x,
		wn_yaw * wn_yaw * err_local.y - 2.0 * zeta * wn_yaw * omega_local.y,
		wn_rp * wn_rp * (err_local.z + _att_integral_local.z) - 2.0 * zeta * wn_rp * omega_local.z
	)
	var torque_local: Vector3 = alpha_local * inertia
	var max_t_rp: float = max_total_thrust_n * (airframe.get_effective_arm_length_mm() / 1000.0) * 0.35
	## Scale yaw torque cap to realistic physical prop drag authority (~k_yaw * hover weight)
	var avg_k_yaw: float = 0.011
	var arm_k_arr: PackedFloat32Array = _last_propulsion.get("arm_k_yaw", PackedFloat32Array())
	if arm_k_arr.size() == 4:
		avg_k_yaw = (arm_k_arr[0] + arm_k_arr[1] + arm_k_arr[2] + arm_k_arr[3]) * 0.25
	var max_t_y: float = clampf(force_mag * avg_k_yaw * 0.85, 0.025, max_t_rp * 0.25)
	torque_local = Vector3(
		clampf(torque_local.x, -max_t_rp, max_t_rp),
		clampf(torque_local.y, -max_t_y, max_t_y),
		clampf(torque_local.z, -max_t_rp, max_t_rp)
	)

	## Exact 4x4 per-arm control allocation with physical motor thrust saturation clamping!
	var b_mat: Array = _last_propulsion.get("effectiveness_matrix", [])
	var arm_max_n: PackedFloat32Array = _last_propulsion.get("arm_max_thrust_n", PackedFloat32Array())
	if b_mat.size() == 4 and arm_max_n.size() == 4:
		var desired_wrench := PackedFloat32Array([force_mag, torque_local.x, torque_local.z, torque_local.y])
		var alloc: Dictionary = PropulsionSolver.allocate_wrench(b_mat, arm_max_n, desired_wrench)
		var achieved: PackedFloat32Array = alloc["achieved_wrench"]
		apply_central_force(thrust_dir * achieved[0] * ground_effect)
		apply_torque(global_basis * Vector3(achieved[1], achieved[3], achieved[2]))
		motor_outputs = alloc["motor_outputs"]
	else:
		apply_central_force(thrust_dir * force_mag * ground_effect)
		var cg_disturbance_torque_local: Vector3 = (-center_of_mass).cross(Vector3(0.0, force_mag * ground_effect, 0.0))
		apply_torque(global_basis * (torque_local + cg_disturbance_torque_local))
		var base_throttle: float = clampf(force_mag / maxf(max_total_thrust_n, 1.0), 0.12, 1.0)
		var roll_mix: float = clampf(torque_local.z / maxf(max_t_rp, 0.1) * 0.18, -0.18, 0.18)
		var pitch_mix: float = clampf(torque_local.x / maxf(max_t_rp, 0.1) * 0.18, -0.18, 0.18)
		motor_outputs[0] = clampf(base_throttle - roll_mix + pitch_mix, 0.08, 1.0)
		motor_outputs[1] = clampf(base_throttle + roll_mix - pitch_mix, 0.08, 1.0)
		motor_outputs[2] = clampf(base_throttle + roll_mix + pitch_mix, 0.08, 1.0)
		motor_outputs[3] = clampf(base_throttle - roll_mix - pitch_mix, 0.08, 1.0)


func _update_propeller_visuals(delta: float) -> void:
	for i in range(mini(_prop_nodes.size(), 4)):
		var spin_dir: float = 1.0 if (i % 2 == 0) else -1.0
		var rpm_rad_s: float = motor_outputs[i] * 78.0
		_prop_nodes[i].rotate_y(spin_dir * rpm_rad_s * delta)


func _update_battery_and_dock(delta: float, motors_armed: bool) -> void:
	var eval: Dictionary = last_trade_study.get("current", {})
	var avionics_w: float = float(eval.get("avionics_power_w", 18.0))
	var avg_throttle: float = (motor_outputs[0] + motor_outputs[1] + motor_outputs[2] + motor_outputs[3]) * 0.25
	var prop_w: float = 0.0
	if motors_armed:
		var hover_w: float = float(eval.get("hover_power_w", 160.0)) - avionics_w
		prop_w = hover_w * clampf(avg_throttle / 0.35, 0.4, 2.6)
	instant_power_w = avionics_w + prop_w

	## Check inductive charging dock at (0,0,0)
	var on_dock: bool = (
		not motors_armed
		and sensor_suite.has_wireless_dock
		and Vector2(global_position.x, global_position.z).length() < 0.55
		and global_position.y < 0.25
	)
	is_charging_on_dock = on_dock

	if is_charging_on_dock:
		## 25W inductive dock recharge (sped up 15x for interactive simulation convenience)
		var charge_wh: float = (25.0 * 15.0 * delta) / 3600.0
		_remaining_wh = minf(_usable_wh_capacity, _remaining_wh + charge_wh)
	else:
		var used_wh: float = (instant_power_w * delta) / 3600.0
		_remaining_wh = maxf(0.0, _remaining_wh - used_wh)

	battery_pct = clampf((_remaining_wh / maxf(_usable_wh_capacity, 0.1)) * 100.0, 0.0, 100.0)
	var v_open: float = float(airframe.battery_cells) * lerpf(3.45, 4.18, battery_pct / 100.0)
	var current_a: float = instant_power_w / maxf(v_open, 10.0)
	battery_voltage_v = maxf(v_open - current_a * airframe.battery_internal_resistance_ohm, 10.0)


func _emit_telemetry() -> void:
	telemetry_updated.emit({
		"position": global_position,
		"velocity": linear_velocity,
		"speed_mps": linear_velocity.length(),
		"yaw_deg": rad_to_deg(global_rotation.y),
		"tof_alt_m": sensor_suite.tof_altitude_m,
		"forward_clear_m": sensor_suite.forward_clearance_m,
		"odometry_conf": sensor_suite.odometry_confidence,
		"gps_status": sensor_suite.gps_status_text,
		"battery_pct": battery_pct,
		"battery_v": battery_voltage_v,
		"power_w": instant_power_w,
		"is_charging": is_charging_on_dock,
		"mode": navigator.get_mode_name(),
		"owner_tier": navigator.active_owner_tier,
		"owner_id": navigator.active_owner_id,
		"motors": motor_outputs,
		"floor": navigator.current_floor + 1,
		"range_sensor": sensor_suite.active_range_sensor_name,
		"glass_leak_rays": sensor_suite.glass_leak_ray_count,
		"explored_m2": navigator.get_total_explored_m2(),
		"frontiers_count": navigator.get_active_frontiers_count(),
		"sitl_active": sitl_bridge.is_external_fc_active(),
		"sitl_tx": sitl_bridge.packets_sent,
	})
