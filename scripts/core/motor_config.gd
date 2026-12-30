class_name MotorConfig
extends Resource
## Versioned JSON-backed brushless motor specification for Workbench & propulsion physics.

const SCHEMA_VERSION: int = 1

@export var schema_version: int = SCHEMA_VERSION
@export var id: String = ""
@export var display_name: String = ""
@export var stator_size: String = "2207" ## e.g. 2004, 2207, 2306, 2806.5
@export var kv: float = 1950.0
@export var mass_g: float = 34.0
@export var internal_resistance_ohm: float = 0.068
@export var max_current_a: float = 38.0
@export var voltage_min_s: int = 3
@export var voltage_max_s: int = 6
@export var max_thrust_g: float = 950.0 ## Reference max thrust on matched prop
@export var hover_efficiency_g_per_w: float = 6.2
## Optional thrust curve points: [{"throttle": 0.25, "thrust_g": 210.0, "power_w": 28.0}, ...]
@export var thrust_curve: Array[Dictionary] = []
@export var notes: String = ""
@export var sort_order: int = 100
@export var is_custom: bool = false
@export var source_path: String = ""


func sample_thrust_g(throttle: float) -> float:
	var t: float = clampf(throttle, 0.0, 1.0)
	if thrust_curve.is_empty():
		return max_thrust_g * pow(t, 1.85)
	var prev_t: float = 0.0
	var prev_g: float = 0.0
	for pt in thrust_curve:
		var pt_t: float = float(pt.get("throttle", 0.0))
		var pt_g: float = float(pt.get("thrust_g", 0.0))
		if t <= pt_t:
			var span: float = maxf(pt_t - prev_t, 0.0001)
			return lerpf(prev_g, pt_g, (t - prev_t) / span)
		prev_t = pt_t
		prev_g = pt_g
	return prev_g


func to_dict() -> Dictionary:
	return {
		"schema_version": schema_version,
		"id": id,
		"display_name": display_name,
		"stator_size": stator_size,
		"kv": kv,
		"mass_g": mass_g,
		"internal_resistance_ohm": internal_resistance_ohm,
		"max_current_a": max_current_a,
		"voltage_min_s": voltage_min_s,
		"voltage_max_s": voltage_max_s,
		"max_thrust_g": max_thrust_g,
		"hover_efficiency_g_per_w": hover_efficiency_g_per_w,
		"thrust_curve": thrust_curve.duplicate(true),
		"notes": notes,
		"sort_order": sort_order,
	}


static func from_dict(d: Dictionary, p_source_path: String = "", p_is_custom: bool = false) -> MotorConfig:
	var m := MotorConfig.new()
	m.schema_version = int(d.get("schema_version", SCHEMA_VERSION))
	m.id = str(d.get("id", "")).strip_edges()
	m.display_name = str(d.get("display_name", m.id))
	m.stator_size = str(d.get("stator_size", "2207"))
	m.kv = float(d.get("kv", 1950.0))
	m.mass_g = float(d.get("mass_g", 34.0))
	m.internal_resistance_ohm = float(d.get("internal_resistance_ohm", 0.068))
	m.max_current_a = float(d.get("max_current_a", 38.0))
	m.voltage_min_s = int(d.get("voltage_min_s", 3))
	m.voltage_max_s = int(d.get("voltage_max_s", 6))
	m.max_thrust_g = float(d.get("max_thrust_g", 950.0))
	m.hover_efficiency_g_per_w = float(d.get("hover_efficiency_g_per_w", 6.2))
	m.notes = str(d.get("notes", ""))
	m.sort_order = int(d.get("sort_order", 100))
	m.is_custom = p_is_custom
	m.source_path = p_source_path
	var raw_curve: Variant = d.get("thrust_curve", [])
	if raw_curve is Array:
		var typed_curve: Array[Dictionary] = []
		for pt in raw_curve:
			if pt is Dictionary:
				typed_curve.append((pt as Dictionary).duplicate(true))
		m.thrust_curve = typed_curve
	return m
