class_name PropellerConfig
extends Resource
## Versioned JSON-backed propeller specification for Workbench & propulsion/asymmetry physics.

const SCHEMA_VERSION: int = 1

@export var schema_version: int = SCHEMA_VERSION
@export var id: String = ""
@export var display_name: String = ""
@export var diameter_in: float = 5.0 ## 3.0 to 10.0 inches
@export var diameter_mm: float = 127.0
@export var pitch_in: float = 4.3
@export var blade_count: int = 3 ## 2, 3, or 4 blades
@export var chord_mm: float = 14.5
@export var mass_g: float = 4.2
@export var ct: float = 0.095 ## Non-dimensional thrust coefficient
@export var cq: float = 0.0085 ## Non-dimensional torque coefficient
@export var ducted: bool = false
@export var max_rpm: float = 28000.0
@export var notes: String = ""
@export var sort_order: int = 100
@export var is_custom: bool = false
@export var source_path: String = ""


func to_dict() -> Dictionary:
	return {
		"schema_version": schema_version,
		"id": id,
		"display_name": display_name,
		"diameter_in": diameter_in,
		"diameter_mm": diameter_mm,
		"pitch_in": pitch_in,
		"blade_count": blade_count,
		"chord_mm": chord_mm,
		"mass_g": mass_g,
		"ct": ct,
		"cq": cq,
		"ducted": ducted,
		"max_rpm": max_rpm,
		"notes": notes,
		"sort_order": sort_order,
	}


static func from_dict(d: Dictionary, p_source_path: String = "", p_is_custom: bool = false) -> PropellerConfig:
	var p := PropellerConfig.new()
	p.schema_version = int(d.get("schema_version", SCHEMA_VERSION))
	p.id = str(d.get("id", "")).strip_edges()
	p.display_name = str(d.get("display_name", p.id))
	p.diameter_in = float(d.get("diameter_in", 5.0))
	p.diameter_mm = float(d.get("diameter_mm", p.diameter_in * 25.4))
	p.pitch_in = float(d.get("pitch_in", 4.3))
	p.blade_count = int(d.get("blade_count", 3))
	p.chord_mm = float(d.get("chord_mm", 14.5))
	p.mass_g = float(d.get("mass_g", 4.2))
	p.ct = float(d.get("ct", 0.095))
	p.cq = float(d.get("cq", 0.0085))
	p.ducted = bool(d.get("ducted", false))
	p.max_rpm = float(d.get("max_rpm", 28000.0))
	p.notes = str(d.get("notes", ""))
	p.sort_order = int(d.get("sort_order", 100))
	p.is_custom = p_is_custom
	p.source_path = p_source_path
	return p
