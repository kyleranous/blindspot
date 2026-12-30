class_name DroneModuleConfig
extends Resource
## Virtual ID EEPROM descriptor for plug-and-play payload bay modules.
## Carries declarative capabilities and SLAM fusion profiles so sensors only emit data
## and the central SLAM engine automatically knows how to weight and fuse any module by ID.

@export var id: String = ""
@export var display_name: String = ""
@export var module_type: String = "" ## rgbd_slam_cam, lidar_360, mmwave_radar, depth_cam, optical_flow_tof, etc.
@export var protocol: String = "uart_ubx" ## uart_ubx, spi_uart, crsf, ethernet_udp, usb_cdc, i2c_power
@export var mass_g: float = 0.0
@export var power_draw_w: float = 0.0
@export var calibration_offset: Vector3 = Vector3.ZERO ## meters relative to carrier sled origin
@export var calibration_rotation_deg: Vector3 = Vector3.ZERO
@export var capabilities: PackedStringArray = PackedStringArray()
@export var slam_profile: Dictionary = {}
@export var driver_profile: Dictionary = {}
@export var visual_size: Vector3 = Vector3(0.04, 0.025, 0.04)
@export var visual_color: Color = Color(0.2, 0.7, 0.9)
@export var enabled_by_default: bool = true
@export var eeprom_address: String = "0x50"


func has_capability(cap: String) -> bool:
	return capabilities.has(cap)


func is_slam_capable() -> bool:
	return capabilities.has("slam_range") and not slam_profile.is_empty()


func to_eeprom_manifest() -> Dictionary:
	return {
		"id": id,
		"display_name": display_name,
		"module_type": module_type,
		"protocol": protocol,
		"eeprom_address": eeprom_address,
		"mass_g": mass_g,
		"power_draw_w": power_draw_w,
		"capabilities": Array(capabilities),
		"slam_profile": slam_profile.duplicate(true),
		"calibration_offsets": {
			"dx": calibration_offset.x,
			"dy": calibration_offset.y,
			"dz": calibration_offset.z,
			"rot_deg": [calibration_rotation_deg.x, calibration_rotation_deg.y, calibration_rotation_deg.z],
		},
		"driver_profile": driver_profile.duplicate(true),
	}
