class_name HouseTemplateConfig
extends Resource
## Reusable residential building template resource (.tres).
## Stores parametric floor slabs, exterior walls with real window/door openings,
## interior partitions, staircases, furniture, lighting, and color/material slots
## (flat colors today, easily upgradable to PBR materials later).

@export var id: String = ""
@export var display_name: String = ""
@export var description: String = ""
@export var footprint_size: Vector2 = Vector2(16.0, 12.0)
@export var num_floors: int = 1
@export var has_basement: bool = false
@export var enterable: bool = true
@export var wall_height_m: float = 3.2
@export var wall_thickness_m: float = 0.25
@export var slab_thickness_m: float = 0.25

@export_group("Palette (PBR-Ready Placeholders)")
@export var exterior_color: Color = Color(0.80, 0.82, 0.84)
@export var basement_color: Color = Color(0.56, 0.57, 0.58)
@export var interior_wall_color: Color = Color(0.88, 0.86, 0.82)
@export var floor_color: Color = Color(0.64, 0.50, 0.35)
@export var basement_floor_color: Color = Color(0.35, 0.37, 0.39)
@export var roof_color: Color = Color(0.24, 0.26, 0.30)
@export var trim_color: Color = Color(0.95, 0.94, 0.92)

@export_group("Roof")
@export var has_gable_roof: bool = true
@export var roof_peak_height_m: float = 2.4
@export var ridge_along_x: bool = true
@export var roof_overhang_m: float = 0.4
## Optional multi-wing/stepped roof sections (for Split-Level & L-Shaped footprints).
## Each dict: {"center": Vector3(x, base_y, z), "width_x": 10.0, "depth_z": 10.0,
##             "peak_h": 2.2, "ridge_along_x": true, "flat": false, "color": Color(...)}
@export var roof_sections: Array[Dictionary] = []

@export_group("Floor & Architectural Definitions")
## Each floor Dictionary:
## {
##   "floor_index": 0, "base_y": 0.0, "is_basement": false, "has_charging_dock": false,
##   "slabs": [{"name": "Slab", "pos": Vector3(...), "size": Vector3(...)}],
##   "exterior_walls": [{"name": "Wall_N", "p1": Vector2(...), "p2": Vector2(...), "openings": [
##       {"kind": "window"|"door", "offset": 3.0, "width": 2.2, "sill_y": 0.85, "head_y": 2.35, "mullions": 1, "beacon": false}
##   ]}],
##   "partitions": [{"name": "Part_1", "p1": Vector2(...), "p2": Vector2(...)}],
##   "furniture": [{"name": "Sofa", "shape": "box"|"cyl", "pos": Vector3(...), "size": Vector3(...), "radius": 0.38, "height": 1.9, "color": Color(...)}],
##   "lights": [Vector3(...)]
## }
@export var floors: Array[Dictionary] = []

## Each stairwell Dictionary:
## {
##   "name": "MainStairs", "start_pos": Vector3(...), "run_dir": Vector3(0,0,-1),
##   "run_length_m": 4.9, "width_m": 2.4, "total_rise_m": 3.45,
##   "bottom_landing_xz": Vector2(...), "top_landing_xz": Vector2(...),
##   "guardrails": [{"pos": Vector3(...), "size": Vector3(...)}]
## }
@export var stairwells: Array[Dictionary] = []


func validate_openings(clearance_margin_m: float = 0.22) -> PackedStringArray:
	## Audits every interior partition endpoint against every exterior wall window/door span
	## so no wall can ever accidentally bisect a window cutout!
	var issues := PackedStringArray()
	for fl in floors:
		var f_idx: int = int(fl.get("floor_index", 0))
		var ext_walls: Array = fl.get("exterior_walls", [])
		var partitions: Array = fl.get("partitions", [])

		for ew in ext_walls:
			var p1: Vector2 = ew["p1"]
			var p2: Vector2 = ew["p2"]
			var diff: Vector2 = p2 - p1
			var w_len: float = diff.length()
			if w_len < 0.05:
				continue
			var dir: Vector2 = diff / w_len
			var openings: Array = ew.get("openings", [])
			if openings.is_empty():
				continue

			for part in partitions:
				var part_name: String = str(part.get("name", "Partition"))
				for pt in [part["p1"] as Vector2, part["p2"] as Vector2]:
					var rel: Vector2 = pt - p1
					var along: float = rel.dot(dir)
					var perp: float = absf(rel.x * (-dir.y) + rel.y * dir.x)
					if perp > 0.35 or along < -0.1 or along > w_len + 0.1:
						continue
					for op in openings:
						var op_center: float = float(op["offset"])
						var op_half: float = float(op["width"]) * 0.5 + clearance_margin_m
						if along > (op_center - op_half) and along < (op_center + op_half):
							issues.append(
								"%s F%d: partition '%s' endpoint %s intersects %s on '%s' (offset %.2f, w %.2f)"
								% [id, f_idx + 1, part_name, str(pt), str(op.get("kind", "opening")), str(ew.get("name", "")), op_center, float(op["width"])]
							)
	return issues
