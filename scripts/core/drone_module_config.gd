class_name DroneModuleConfig
extends Resource
## Virtual ID EEPROM descriptor for plug-and-play payload bay modules.

@export var id: String = ""
@export var display_name: String = ""
@export var module_type: String = "" ## lidar_360, depth_cam, optical_flow_tof, gps_rtk, rc_elrs, wireless_charger_dock, spotlight_ir, fiber_tether
@export var protocol: String = "uart_ubx" ## uart_ubx, crsf, ethernet_udp, usb_cdc, i2c_power
@export var mass_g: float = 0.0
@export var power_draw_w: float = 0.0
@export var calibration_offset: Vector3 = Vector3.ZERO ## meters relative to carrier sled origin
@export var calibration_rotation_deg: Vector3 = Vector3.ZERO
@export var driver_profile: Dictionary = {}
@export var visual_size: Vector3 = Vector3(0.04, 0.025, 0.04)
@export var visual_color: Color = Color(0.2, 0.7, 0.9)
@export var enabled_by_default: bool = true
@export var eeprom_address: String = "0x50"


func to_eeprom_manifest() -> Dictionary:
	return {
		"id": id,
		"display_name": display_name,
		"module_type": module_type,
		"protocol": protocol,
		"eeprom_address": eeprom_address,
		"mass_g": mass_g,
		"power_draw_w": power_draw_w,
		"calibration_offsets": {
			"dx": calibration_offset.x,
			"dy": calibration_offset.y,
			"dz": calibration_offset.z,
			"rot_deg": [calibration_rotation_deg.x, calibration_rotation_deg.y, calibration_rotation_deg.z],
		},
		"driver_profile": driver_profile.duplicate(true),
	}
