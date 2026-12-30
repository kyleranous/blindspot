class_name AirframeConfig
extends Resource
## Parametric airframe, propulsion, structural cross-section, and battery profile.
## Serializes cleanly to/from versioned JSON in `res://data/frames/` and `user://custom/frames/`.

const SCHEMA_VERSION: int = 1

@export var schema_version: int = SCHEMA_VERSION
@export var id: String = "cardboard_box_5in"
@export var display_name: String = "Phase 1: Cardboard Box-Beam (5\" Class-B)"
@export var class_profile: String = "Class-B: 5\" Recon"
@export var frame_material: String = "cardboard_box_beam" ## cardboard_box_beam, cardboard_flat, carbon_tube_16mm
@export var sort_order: int = 100
@export var is_custom: bool = false
@export var source_path: String = ""

@export_group("Mass & Avionics")
@export var frame_mass_g: float = 165.0
@export var sled_base_mass_g: float = 145.0 ## FC + Companion SoC + PDB + elastomer mounts
@export var avionics_base_power_w: float = 16.0

@export_group("Geometry & Structural")
@export var prop_diameter_mm: float = 127.0 ## 5 inch
@export var tip_clearance_mm: float = 18.0
@export var arm_length_mm: float = 125.0 ## Hub center to motor shaft
@export var arm_width_mm: float = 28.0
@export var arm_height_mm: float = 24.0
@export var wall_thickness_mm: float = 5.0 ## BC-flute double-wall ~5-6mm, carbon tube wall ~1.5mm
@export var rib_spacing_mm: float = 45.0
@export var youngs_modulus_mpa: float = 380.0
@export var yield_stress_mpa: float = 14.0
@export var prop_guards_enabled: bool = true
@export var frame_color: Color = Color(0.74, 0.57, 0.38)

@export_group("Propulsion & Battery")
@export var default_motor_id: String = "motor_2207_1950kv"
@export var default_prop_id: String = "prop_5x43_3b"
@export var motor_kv: float = 1950.0
@export var motor_mass_each_g: float = 34.0
@export var max_thrust_per_motor_g: float = 950.0
@export var hover_efficiency_g_per_w: float = 6.2
@export var battery_cells: int = 4 ## 4S LiPo
@export var battery_capacity_mah: float = 2200.0
@export var battery_mass_g: float = 245.0
@export var battery_internal_resistance_ohm: float = 0.045
@export var cruise_speed_mps: float = 5.0


func get_min_arm_length_mm() -> float:
	## Minimum arm radius so adjacent props maintain tip_clearance_mm in X-frame.
	## Diagonal motor-to-motor span F = sqrt(2) * (D + c) => arm_length = F / 2 = (D + c) / sqrt(2)
	return (prop_diameter_mm + tip_clearance_mm) / sqrt(2.0)


func get_effective_arm_length_mm() -> float:
	return maxf(arm_length_mm, get_min_arm_length_mm())


func get_diagonal_span_mm() -> float:
	return get_effective_arm_length_mm() * 2.0


func get_area_moment_of_inertia_mm4() -> float:
	match frame_material:
		"cardboard_box_beam":
			var b: float = arm_width_mm
			var h: float = arm_height_mm
			var bi: float = maxf(b - 2.0 * wall_thickness_mm, 1.0)
			var hi: float = maxf(h - 2.0 * wall_thickness_mm, 1.0)
			return (b * pow(h, 3.0) - bi * pow(hi, 3.0)) / 12.0
		"cardboard_flat":
			var b_flat: float = arm_width_mm
			var t_flat: float = maxf(wall_thickness_mm, 2.0)
			return (b_flat * pow(t_flat, 3.0)) / 12.0
		"carbon_tube_16mm":
			var d_o: float = arm_width_mm
			var d_i: float = maxf(d_o - 2.0 * wall_thickness_mm, 1.0)
			return PI * (pow(d_o, 4.0) - pow(d_i, 4.0)) / 64.0
		_:
			return (arm_width_mm * pow(arm_height_mm, 3.0)) / 12.0


func to_dict() -> Dictionary:
	return {
		"schema_version": schema_version,
		"id": id,
		"display_name": display_name,
		"class_profile": class_profile,
		"frame_material": frame_material,
		"sort_order": sort_order,
		"frame_mass_g": frame_mass_g,
		"sled_base_mass_g": sled_base_mass_g,
		"avionics_base_power_w": avionics_base_power_w,
		"prop_diameter_mm": prop_diameter_mm,
		"tip_clearance_mm": tip_clearance_mm,
		"arm_length_mm": arm_length_mm,
		"arm_width_mm": arm_width_mm,
		"arm_height_mm": arm_height_mm,
		"wall_thickness_mm": wall_thickness_mm,
		"rib_spacing_mm": rib_spacing_mm,
		"youngs_modulus_mpa": youngs_modulus_mpa,
		"yield_stress_mpa": yield_stress_mpa,
		"prop_guards_enabled": prop_guards_enabled,
		"frame_color": [frame_color.r, frame_color.g, frame_color.b],
		"default_motor_id": default_motor_id,
		"default_prop_id": default_prop_id,
		"motor_kv": motor_kv,
		"motor_mass_each_g": motor_mass_each_g,
		"max_thrust_per_motor_g": max_thrust_per_motor_g,
		"hover_efficiency_g_per_w": hover_efficiency_g_per_w,
		"battery_cells": battery_cells,
		"battery_capacity_mah": battery_capacity_mah,
		"battery_mass_g": battery_mass_g,
		"battery_internal_resistance_ohm": battery_internal_resistance_ohm,
		"cruise_speed_mps": cruise_speed_mps,
	}


static func from_dict(d: Dictionary, p_source_path: String = "", p_is_custom: bool = false) -> AirframeConfig:
	var a := AirframeConfig.new()
	a.schema_version = int(d.get("schema_version", SCHEMA_VERSION))
	a.id = str(d.get("id", "")).strip_edges()
	a.display_name = str(d.get("display_name", a.id))
	a.class_profile = str(d.get("class_profile", "Class-B: 5\" Recon"))
	a.frame_material = str(d.get("frame_material", "cardboard_box_beam"))
	a.sort_order = int(d.get("sort_order", 100))
	a.is_custom = p_is_custom
	a.source_path = p_source_path
	a.frame_mass_g = float(d.get("frame_mass_g", 165.0))
	a.sled_base_mass_g = float(d.get("sled_base_mass_g", 145.0))
	a.avionics_base_power_w = float(d.get("avionics_base_power_w", 16.0))
	a.prop_diameter_mm = float(d.get("prop_diameter_mm", 127.0))
	a.tip_clearance_mm = float(d.get("tip_clearance_mm", 18.0))
	a.arm_length_mm = float(d.get("arm_length_mm", 125.0))
	a.arm_width_mm = float(d.get("arm_width_mm", 28.0))
	a.arm_height_mm = float(d.get("arm_height_mm", 24.0))
	a.wall_thickness_mm = float(d.get("wall_thickness_mm", 5.0))
	a.rib_spacing_mm = float(d.get("rib_spacing_mm", 45.0))
	a.youngs_modulus_mpa = float(d.get("youngs_modulus_mpa", 380.0))
	a.yield_stress_mpa = float(d.get("yield_stress_mpa", 14.0))
	a.prop_guards_enabled = bool(d.get("prop_guards_enabled", true))
	var fc: Variant = d.get("frame_color", [0.74, 0.57, 0.38])
	if fc is Array and (fc as Array).size() >= 3:
		a.frame_color = Color(float(fc[0]), float(fc[1]), float(fc[2]))
	a.default_motor_id = str(d.get("default_motor_id", "motor_2207_1950kv"))
	a.default_prop_id = str(d.get("default_prop_id", "prop_5x43_3b"))
	a.motor_kv = float(d.get("motor_kv", 1950.0))
	a.motor_mass_each_g = float(d.get("motor_mass_each_g", 34.0))
	a.max_thrust_per_motor_g = float(d.get("max_thrust_per_motor_g", 950.0))
	a.hover_efficiency_g_per_w = float(d.get("hover_efficiency_g_per_w", 6.2))
	a.battery_cells = int(d.get("battery_cells", 4))
	a.battery_capacity_mah = float(d.get("battery_capacity_mah", 2200.0))
	a.battery_mass_g = float(d.get("battery_mass_g", 245.0))
	a.battery_internal_resistance_ohm = float(d.get("battery_internal_resistance_ohm", 0.045))
	a.cruise_speed_mps = float(d.get("cruise_speed_mps", 5.0))
	return a
