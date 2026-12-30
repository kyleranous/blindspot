class_name SimulatorCatalog
extends RefCounted
## Built-in presets for Phase 1/2 Airframes and Virtual ID EEPROM Payload Bay Modules.


static func create_airframe_presets() -> Array[AirframeConfig]:
	var list: Array[AirframeConfig] = []

	## 1. Phase 1: Folded Cardboard Box-Beam Mule (5" Class-B)
	var cb_box := AirframeConfig.new()
	cb_box.id = "cardboard_box_5in"
	cb_box.display_name = "Phase 1: Cardboard Box-Beam (5\" Class-B)"
	cb_box.class_profile = "Class-B: 5\" Recon"
	cb_box.frame_material = "cardboard_box_beam"
	cb_box.frame_mass_g = 175.0
	cb_box.sled_base_mass_g = 145.0
	cb_box.avionics_base_power_w = 16.0
	cb_box.prop_diameter_mm = 127.0
	cb_box.tip_clearance_mm = 18.0
	cb_box.arm_length_mm = 135.0
	cb_box.arm_width_mm = 28.0
	cb_box.arm_height_mm = 24.0
	cb_box.wall_thickness_mm = 5.0
	cb_box.rib_spacing_mm = 45.0
	cb_box.youngs_modulus_mpa = 380.0
	cb_box.yield_stress_mpa = 14.0
	cb_box.motor_mass_each_g = 34.0
	cb_box.max_thrust_per_motor_g = 950.0
	cb_box.hover_efficiency_g_per_w = 6.2
	cb_box.battery_cells = 4
	cb_box.battery_capacity_mah = 2200.0
	cb_box.battery_mass_g = 245.0
	cb_box.cruise_speed_mps = 5.0
	cb_box.prop_guards_enabled = true
	cb_box.frame_color = Color(0.76, 0.58, 0.38)
	list.append(cb_box)

	## 2. Phase 1b: Flat Cardboard Sheet (Educational failure comparison)
	var cb_flat := cb_box.duplicate() as AirframeConfig
	cb_flat.id = "cardboard_flat_5in"
	cb_flat.display_name = "Phase 1b: Flat Cardboard Sheet (Deflection Demo)"
	cb_flat.frame_material = "cardboard_flat"
	cb_flat.frame_mass_g = 130.0
	cb_flat.arm_height_mm = 6.0
	cb_flat.wall_thickness_mm = 6.0
	cb_flat.frame_color = Color(0.68, 0.49, 0.30)
	list.append(cb_flat)

	## 3. Phase 2: 3D-Printed Hub + 16mm Carbon Tube (5" Recon)
	var carbon_5 := AirframeConfig.new()
	carbon_5.id = "carbon_tube_5in"
	carbon_5.display_name = "Phase 2: PETG Hub + 16mm Carbon (5\" Recon)"
	carbon_5.class_profile = "Class-B: 5\" Recon"
	carbon_5.frame_material = "carbon_tube_16mm"
	carbon_5.frame_mass_g = 210.0
	carbon_5.sled_base_mass_g = 145.0
	carbon_5.avionics_base_power_w = 16.0
	carbon_5.prop_diameter_mm = 127.0
	carbon_5.tip_clearance_mm = 18.0
	carbon_5.arm_length_mm = 140.0
	carbon_5.arm_width_mm = 16.0
	carbon_5.arm_height_mm = 16.0
	carbon_5.wall_thickness_mm = 1.5
	carbon_5.rib_spacing_mm = 0.0
	carbon_5.youngs_modulus_mpa = 70000.0
	carbon_5.yield_stress_mpa = 450.0
	carbon_5.motor_mass_each_g = 34.0
	carbon_5.max_thrust_per_motor_g = 1050.0
	carbon_5.hover_efficiency_g_per_w = 6.5
	carbon_5.battery_cells = 4
	carbon_5.battery_capacity_mah = 3000.0
	carbon_5.battery_mass_g = 310.0
	carbon_5.cruise_speed_mps = 5.5
	carbon_5.prop_guards_enabled = true
	carbon_5.frame_color = Color(0.16, 0.18, 0.21)
	list.append(carbon_5)

	## 4. Phase 2b: Carbon Endurance Lifter (7" Class-C)
	var carbon_7 := AirframeConfig.new()
	carbon_7.id = "carbon_lifter_7in"
	carbon_7.display_name = "Phase 2b: Carbon Endurance Lifter (7\" Class-C)"
	carbon_7.class_profile = "Class-C: 7\" Lifter"
	carbon_7.frame_material = "carbon_tube_16mm"
	carbon_7.frame_mass_g = 320.0
	carbon_7.sled_base_mass_g = 145.0
	carbon_7.avionics_base_power_w = 18.0
	carbon_7.prop_diameter_mm = 178.0 ## 7 inch
	carbon_7.tip_clearance_mm = 22.0
	carbon_7.arm_length_mm = 185.0
	carbon_7.arm_width_mm = 16.0
	carbon_7.arm_height_mm = 16.0
	carbon_7.wall_thickness_mm = 2.0
	carbon_7.rib_spacing_mm = 0.0
	carbon_7.youngs_modulus_mpa = 70000.0
	carbon_7.yield_stress_mpa = 450.0
	carbon_7.motor_mass_each_g = 58.0
	carbon_7.max_thrust_per_motor_g = 1650.0
	carbon_7.hover_efficiency_g_per_w = 8.4
	carbon_7.battery_cells = 4
	carbon_7.battery_capacity_mah = 4500.0
	carbon_7.battery_mass_g = 430.0
	carbon_7.cruise_speed_mps = 6.5
	carbon_7.prop_guards_enabled = false
	carbon_7.frame_color = Color(0.12, 0.14, 0.17)
	list.append(carbon_7)

	return list


static func create_module_catalog() -> Array[DroneModuleConfig]:
	var mods: Array[DroneModuleConfig] = []

	mods.append(_make_module(
		"orbbec_gemini2", "Orbbec Gemini 2 (91° 3D RGB-D + IMU)", "rgbd_slam_cam", "usb_cdc",
		98.0, 2.5, Vector3(0.0, 0.014, -0.078), Vector3(0.090, 0.025, 0.030),
		Color(0.14, 0.72, 0.88), true, "0x5A",
		PackedStringArray(["slam_range", "rgb_cam", "depth_cam", "active_ir", "imu_vio"]),
		{
			"sensor_kind": "rgbd_3d",
			"short_label": "Gemini2",
			"priority": 90,
			"fov_deg": 91.0,
			"vfov_slices_deg": [-14.0, 0.0, 24.0],
			"ray_count": 37,
			"min_range_m": 0.15,
			"max_range_m": 8.5,
			"noise_base_m": 0.005,
			"noise_quad_m": 0.0028,
			"trust_weight": 0.90,
			"glass_mode": "specular",
			"glass_cos_min": 0.96,
			"dark_capable": true,
			"rgb_vfov_deg": 55.0,
			"depth_vfov_deg": 66.0,
			"ray_style": "gemini2",
			"mount_height_m": 0.015,
			"mount_fwd_m": 0.08,
		},
		{
			"hfov_deg": 91.0,
			"vfov_deg": 66.0,
			"rgb_hfov_deg": 86.0,
			"rgb_vfov_deg": 55.0,
			"range_min_m": 0.15,
			"range_opt_m": 5.0,
			"range_max_m": 10.0,
			"active_ir_projector": true,
			"imu_6dof": true,
			"ros2_node": "orbbec_camera_node",
			"rgb_topic": "/camera/color/image_raw",
			"depth_topic": "/camera/depth/points",
			"scan_topic": "/scan"
		}
	))

	mods.append(_make_module(
		"lidar_360", "RPLIDAR C1 (360° 2D LiDAR)", "lidar_360", "uart_ubx",
		110.0, 2.5, Vector3(0.0, 0.068, 0.0), Vector3(0.056, 0.038, 0.056),
		Color(0.15, 0.78, 0.92), false, "0x50",
		PackedStringArray(["slam_range"]),
		{
			"sensor_kind": "lidar_2d",
			"short_label": "LiDAR",
			"priority": 100,
			"fov_deg": 360.0,
			"vfov_slices_deg": [0.0],
			"ray_count": 72,
			"min_range_m": 0.08,
			"max_range_m": 32.0,
			"noise_base_m": 0.015,
			"noise_quad_m": 0.0,
			"trust_weight": 1.0,
			"glass_mode": "specular",
			"glass_cos_min": 0.97,
			"dark_capable": true,
			"ray_style": "lidar",
			"mount_height_m": 0.075,
			"mount_fwd_m": 0.0,
		},
		{"baud": 460800, "ros2_node": "rplidar_composition", "topic": "/scan"}
	))

	mods.append(_make_module(
		"mmwave_radar", "60GHz mmWave Radar Array (360°)", "mmwave_radar", "spi_uart",
		38.0, 1.8, Vector3(0.0, 0.054, 0.0), Vector3(0.050, 0.016, 0.050),
		Color(1.0, 0.56, 0.14), false, "0x59",
		PackedStringArray(["slam_range", "glass_reflector", "all_weather_rf"]),
		{
			"sensor_kind": "mmwave_rf",
			"short_label": "mmWave",
			"priority": 85,
			"fov_deg": 360.0,
			"vfov_slices_deg": [0.0],
			"ray_count": 48,
			"min_range_m": 0.08,
			"max_range_m": 14.0,
			"noise_base_m": 0.045,
			"noise_quad_m": 0.0,
			"trust_weight": 0.72,
			"glass_mode": "rf_reflect",
			"glass_cos_min": 0.35,
			"dark_capable": true,
			"multipath_prob": 0.025,
			"ray_style": "mmwave",
			"mount_height_m": 0.058,
			"mount_fwd_m": 0.0,
		},
		{"freq_ghz": 60.0, "azimuth_beams": 48, "noise_std_m": 0.045, "max_range_m": 14.0, "detects_glass": true, "ros2_node": "ti_mmwave_rospkg", "topic": "/scan"}
	))

	mods.append(_make_module(
		"depth_cam", "OAK-D Lite (73° Passive Stereo RGB-D)", "depth_cam", "usb_cdc",
		61.0, 3.5, Vector3(0.0, 0.012, -0.072), Vector3(0.078, 0.024, 0.022),
		Color(0.22, 0.55, 0.95), false, "0x51",
		PackedStringArray(["slam_range", "rgb_cam", "depth_cam"]),
		{
			"sensor_kind": "rgbd_3d",
			"short_label": "OAK-D",
			"priority": 80,
			"fov_deg": 73.0,
			"vfov_slices_deg": [-12.0, 0.0, 22.0],
			"ray_count": 31,
			"min_range_m": 0.30,
			"max_range_m": 7.5,
			"noise_base_m": 0.008,
			"noise_quad_m": 0.0038,
			"trust_weight": 0.78,
			"glass_mode": "transparent",
			"glass_cos_min": 1.0,
			"dark_capable": false,
			"dark_max_range_m": 3.5,
			"dark_dropout_prob": 0.35,
			"rgb_vfov_deg": 54.0,
			"depth_vfov_deg": 58.0,
			"ray_style": "oakd",
			"mount_height_m": 0.015,
			"mount_fwd_m": 0.08,
		},
		{
			"hfov_deg": 73.0,
			"vfov_deg": 58.0,
			"range_min_m": 0.30,
			"range_max_m": 7.5,
			"active_ir_projector": false,
			"imu_6dof": false,
			"ros2_node": "depthai_ros_driver",
			"rgb_topic": "/camera/rgb",
			"depth_topic": "/camera/depth",
			"scan_topic": "/scan"
		}
	))

	mods.append(_make_module(
		"optical_flow_tof", "Matek 3901-L0X Flow + ToF", "optical_flow_tof", "uart_ubx",
		6.0, 0.4, Vector3(0.0, -0.036, 0.0), Vector3(0.028, 0.010, 0.028),
		Color(0.30, 0.88, 0.48), true, "0x52",
		PackedStringArray(["odometry_flow", "altimeter_tof"]),
		{},
		{"baud": 115200, "topic": "/flow/velocity", "range_topic": "/tof/range"}
	))

	mods.append(_make_module(
		"ultrasonic_glass", "4x CH101 Ultrasonic Glass Array", "ultrasonic_glass", "i2c_power",
		14.0, 0.4, Vector3(0.0, 0.042, -0.058), Vector3(0.058, 0.014, 0.016),
		Color(0.45, 0.92, 1.0), true, "0x58",
		PackedStringArray(["glass_barrier"]),
		{},
		{"range_m": 2.2, "freq_khz": 175, "topic": "/sonar/glass_barriers"}
	))

	mods.append(_make_module(
		"rc_elrs", "ExpressLRS 2.4GHz Safety RX", "rc_elrs", "crsf",
		4.0, 0.3, Vector3(0.0, 0.025, 0.058), Vector3(0.022, 0.008, 0.016),
		Color(0.95, 0.32, 0.28), true, "0x53",
		PackedStringArray(["safety_rc"]),
		{},
		{"tier": 0, "failsafe": "HARD_KILL_SWITCH"}
	))

	mods.append(_make_module(
		"spotlight_ir", "Auxiliary IR / LED Floodlight", "spotlight_ir", "i2c_power",
		24.0, 4.0, Vector3(0.0, -0.015, -0.068), Vector3(0.038, 0.016, 0.020),
		Color(1.0, 0.86, 0.35), true, "0x54",
		PackedStringArray(["ir_spotlight"]),
		{},
		{"auto_low_light": true, "lumen_equiv": 420}
	))

	mods.append(_make_module(
		"gps_rtk", "Matek M10Q-5883 GPS / Compass", "gps_rtk", "uart_ubx",
		12.0, 0.5, Vector3(0.0, 0.095, 0.045), Vector3(0.026, 0.012, 0.026),
		Color(0.95, 0.62, 0.18), false, "0x55",
		PackedStringArray(["gnss"]),
		{},
		{"baud": 115200, "gnss_mode": "GPS_DENIED_BY_DEFAULT"}
	))

	mods.append(_make_module(
		"wireless_charger_dock", "Inductive Charging Coil", "wireless_charger_dock", "i2c_power",
		38.0, 0.2, Vector3(0.0, -0.042, 0.0), Vector3(0.064, 0.008, 0.064),
		Color(0.68, 0.42, 0.96), true, "0x56",
		PackedStringArray(["charging_dock"]),
		{},
		{"charging_dock_capability": true, "charge_rate_w": 25.0}
	))

	mods.append(_make_module(
		"fiber_tether", "Fiber-Optic Tether Transceiver", "fiber_tether", "ethernet_udp",
		85.0, 2.8, Vector3(0.0, -0.010, 0.066), Vector3(0.045, 0.028, 0.032),
		Color(0.92, 0.28, 0.72), false, "0x57",
		PackedStringArray(["rf_tether"]),
		{},
		{"rf_silent": true, "bandwidth_gbps": 1.0}
	))

	return mods


static func create_drone_profiles() -> Array[Dictionary]:
	return [
		{
			"id": "vision_recon_gemini2",
			"name": "Vision Recon 5\" (Orbbec Gemini 2)",
			"subtitle": "Cardboard Box-Beam · 91° Active-IR RGB-D + IMU · Dark-Ready",
			"airframe_id": "cardboard_box_5in",
			"extra_payload_g": 0.0,
			"modules": [
				"orbbec_gemini2",
				"optical_flow_tof",
				"ultrasonic_glass",
				"rc_elrs",
				"spotlight_ir",
				"wireless_charger_dock",
			],
		},
		{
			"id": "light_vision_oakd",
			"name": "Light Vision 5\" (OAK-D Lite)",
			"subtitle": "Cardboard Box-Beam · 73° Passive Stereo · Ultra-Light",
			"airframe_id": "cardboard_box_5in",
			"extra_payload_g": 0.0,
			"modules": [
				"depth_cam",
				"optical_flow_tof",
				"ultrasonic_glass",
				"rc_elrs",
				"spotlight_ir",
				"wireless_charger_dock",
			],
		},
		{
			"id": "rf_allweather_mmwave",
			"name": "All-Weather RF 5\" (60GHz mmWave)",
			"subtitle": "PETG + Carbon 5\" · 360° Glass-Capable Radar · No Moving Parts",
			"airframe_id": "carbon_tube_5in",
			"extra_payload_g": 0.0,
			"modules": [
				"mmwave_radar",
				"depth_cam",
				"optical_flow_tof",
				"rc_elrs",
				"spotlight_ir",
				"gps_rtk",
				"wireless_charger_dock",
			],
		},
		{
			"id": "endurance_lifter_7in",
			"name": "Endurance Lifter 7\" (LiDAR + GPS)",
			"subtitle": "Carbon Class-C 7\" · RPLIDAR C1 + Gemini 2 + RTK · Mountain 5km",
			"airframe_id": "carbon_lifter_7in",
			"extra_payload_g": 0.0,
			"modules": [
				"lidar_360",
				"orbbec_gemini2",
				"optical_flow_tof",
				"ultrasonic_glass",
				"rc_elrs",
				"spotlight_ir",
				"gps_rtk",
				"wireless_charger_dock",
			],
		},
	]


static func _make_module(
	p_id: String,
	p_name: String,
	p_type: String,
	p_proto: String,
	p_mass: float,
	p_power: float,
	p_offset: Vector3,
	p_size: Vector3,
	p_color: Color,
	p_default: bool,
	p_addr: String,
	p_caps: PackedStringArray,
	p_slam: Dictionary,
	p_driver: Dictionary
) -> DroneModuleConfig:
	var m := DroneModuleConfig.new()
	m.id = p_id
	m.display_name = p_name
	m.module_type = p_type
	m.protocol = p_proto
	m.mass_g = p_mass
	m.power_draw_w = p_power
	m.calibration_offset = p_offset
	m.visual_size = p_size
	m.visual_color = p_color
	m.enabled_by_default = p_default
	m.eeprom_address = p_addr
	m.capabilities = p_caps
	m.slam_profile = p_slam
	m.driver_profile = p_driver
	return m
