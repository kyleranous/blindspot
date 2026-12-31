class_name DroneModuleConfig
extends Resource
## Virtual ID EEPROM descriptor for plug-and-play payload bay modules.
## Carries declarative capabilities, SLAM fusion profiles, compatible physical hardpoints,
## and companion bus/power requirements so sensors stay 100% data-driven.
## Serializes cleanly to/from versioned JSON in `res://data/modules/` and `user://custom/modules/`.

const SCHEMA_VERSION: int = 1

@export var schema_version: int = SCHEMA_VERSION
@export var id: String = ""
@export var display_name: String = ""
@export var module_type: String = "" ## rgbd_slam_cam, lidar_360, mmwave_radar, depth_cam, optical_flow_tof, etc.
@export var protocol: String = "uart_ubx" ## uart_ubx, spi_uart, crsf, ethernet_udp, usb_cdc, i2c_power
@export var mass_g: float = 0.0
@export var power_draw_w: float = 0.0
@export var power_rail: String = "5v" ## "5v" or "12v"
@export var bus_ports: Dictionary = {} ## e.g. {"usb": 1}, {"uart": 1}, {"spi": 1, "uart": 1}, {"i2c": 1}
@export var preferred_hardpoint: String = "NOSE_BAY"
@export var compatible_hardpoints: PackedStringArray = PackedStringArray()
@export var mount_offset_m: Vector3 = Vector3.ZERO ## Fine offset within assigned hardpoint bay
@export var calibration_offset: Vector3 = Vector3.ZERO ## Legacy/fallback meters relative to sled origin
@export var calibration_rotation_deg: Vector3 = Vector3.ZERO
@export var capabilities: PackedStringArray = PackedStringArray()
@export var slam_profile: Dictionary = {}
@export var driver_profile: Dictionary = {}
@export var visual_size: Vector3 = Vector3(0.04, 0.025, 0.04)
@export var visual_color: Color = Color(0.2, 0.7, 0.9)
@export var enabled_by_default: bool = true
@export var eeprom_address: String = "0x50"
@export var sort_order: int = 100
@export var is_custom: bool = false
@export var source_path: String = ""


func has_capability(cap: String) -> bool:
	return capabilities.has(cap)


func is_slam_capable() -> bool:
	return capabilities.has("slam_range") and not slam_profile.is_empty()


func get_effective_compatible_hardpoints() -> PackedStringArray:
	if not compatible_hardpoints.is_empty():
		return compatible_hardpoints
	return PackedStringArray([preferred_hardpoint, "LEFT_RAIL", "RIGHT_RAIL"])


func get_effective_bus_ports() -> Dictionary:
	if not bus_ports.is_empty():
		return bus_ports
	match protocol:
		"usb_cdc":
			return {"usb": 1}
		"uart_ubx", "crsf":
			return {"uart": 1}
		"spi_uart":
			return {"spi": 1}
		"i2c_power":
			return {"i2c": 1}
		"ethernet_udp":
			return {"ethernet": 1}
		_:
			return {"i2c": 1}


func to_eeprom_manifest() -> Dictionary:
	return {
		"id": id,
		"display_name": display_name,
		"module_type": module_type,
		"protocol": protocol,
		"eeprom_address": eeprom_address,
		"mass_g": mass_g,
		"power_draw_w": power_draw_w,
		"power_rail": power_rail,
		"bus_ports": get_effective_bus_ports().duplicate(true),
		"preferred_hardpoint": preferred_hardpoint,
		"compatible_hardpoints": Array(get_effective_compatible_hardpoints()),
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


func to_dict() -> Dictionary:
	return {
		"schema_version": schema_version,
		"id": id,
		"display_name": display_name,
		"module_type": module_type,
		"protocol": protocol,
		"eeprom_address": eeprom_address,
		"sort_order": sort_order,
		"mass_g": mass_g,
		"power_draw_w": power_draw_w,
		"power_rail": power_rail,
		"bus_ports": get_effective_bus_ports().duplicate(true),
		"preferred_hardpoint": preferred_hardpoint,
		"compatible_hardpoints": Array(get_effective_compatible_hardpoints()),
		"mount_offset_m": [mount_offset_m.x, mount_offset_m.y, mount_offset_m.z],
		"enabled_by_default": enabled_by_default,
		"calibration_offset": [calibration_offset.x, calibration_offset.y, calibration_offset.z],
		"calibration_rotation_deg": [calibration_rotation_deg.x, calibration_rotation_deg.y, calibration_rotation_deg.z],
		"visual_size": [visual_size.x, visual_size.y, visual_size.z],
		"visual_color": [visual_color.r, visual_color.g, visual_color.b],
		"capabilities": Array(capabilities),
		"slam_profile": slam_profile.duplicate(true),
		"driver_profile": driver_profile.duplicate(true),
	}


static func from_dict(d: Dictionary, p_source_path: String = "", p_is_custom: bool = false) -> DroneModuleConfig:
	var m := DroneModuleConfig.new()
	m.schema_version = int(d.get("schema_version", SCHEMA_VERSION))
	m.id = str(d.get("id", "")).strip_edges()
	m.display_name = str(d.get("display_name", m.id))
	m.module_type = str(d.get("module_type", m.id))
	m.protocol = str(d.get("protocol", "uart_ubx"))
	m.eeprom_address = str(d.get("eeprom_address", "0x50"))
	m.sort_order = int(d.get("sort_order", 100))
	m.is_custom = p_is_custom
	m.source_path = p_source_path
	m.mass_g = float(d.get("mass_g", 0.0))
	m.power_draw_w = float(d.get("power_draw_w", 0.0))
	m.power_rail = str(d.get("power_rail", "5v")).to_lower()
	var bp: Variant = d.get("bus_ports", {})
	m.bus_ports = (bp as Dictionary).duplicate(true) if bp is Dictionary else {}
	m.preferred_hardpoint = str(d.get("preferred_hardpoint", "NOSE_BAY")).strip_edges()
	var chp: PackedStringArray = PackedStringArray()
	var raw_chp: Variant = d.get("compatible_hardpoints", [])
	if raw_chp is Array:
		for h in raw_chp:
			chp.append(str(h))
	m.compatible_hardpoints = chp
	m.mount_offset_m = _parse_vec3(d.get("mount_offset_m", [0.0, 0.0, 0.0]), Vector3.ZERO)
	m.enabled_by_default = bool(d.get("enabled_by_default", true))
	m.calibration_offset = _parse_vec3(d.get("calibration_offset", [0.0, 0.0, 0.0]), Vector3.ZERO)
	m.calibration_rotation_deg = _parse_vec3(d.get("calibration_rotation_deg", [0.0, 0.0, 0.0]), Vector3.ZERO)
	m.visual_size = _parse_vec3(d.get("visual_size", [0.04, 0.025, 0.04]), Vector3(0.04, 0.025, 0.04))
	var vc: Variant = d.get("visual_color", [0.2, 0.7, 0.9])
	if vc is Array and (vc as Array).size() >= 3:
		m.visual_color = Color(float(vc[0]), float(vc[1]), float(vc[2]))
	var caps: PackedStringArray = PackedStringArray()
	var raw_caps: Variant = d.get("capabilities", [])
	if raw_caps is Array:
		for c in raw_caps:
			caps.append(str(c))
	m.capabilities = caps
	var sp: Variant = d.get("slam_profile", {})
	m.slam_profile = (sp as Dictionary).duplicate(true) if sp is Dictionary else {}
	var dp: Variant = d.get("driver_profile", {})
	m.driver_profile = (dp as Dictionary).duplicate(true) if dp is Dictionary else {}
	return m


static func _parse_vec3(v: Variant, fallback: Vector3) -> Vector3:
	if v is Array and (v as Array).size() >= 3:
		return Vector3(float(v[0]), float(v[1]), float(v[2]))
	return fallback
