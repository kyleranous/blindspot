class_name HouseTemplateLibrary
extends RefCounted
## Registry and generator for reusable Blindspot residential `.tres` house templates.
## All templates use flat PBR-ready placeholder colors today and can be edited directly
## in the Godot Inspector or swapped to real PBR materials later.

const HOME_BASE_2F_BASEMENT := "res://resources/houses/home_base_2f_basement.tres"
const RANCH_1F_NOBASEMENT := "res://resources/houses/ranch_1f_nobasement.tres"
const COLONIAL_2F_NOBASEMENT := "res://resources/houses/colonial_2f_nobasement.tres"
const COTTAGE_1F_BASEMENT := "res://resources/houses/cottage_1f_basement.tres"
const TOWNHOUSE_2F_NARROW := "res://resources/houses/townhouse_2f_narrow.tres"
const SPLIT_LEVEL := "res://resources/houses/split_level.tres"
const GARAGE_WAREHOUSE := "res://resources/houses/garage_warehouse.tres"
const L_SHAPED_RANCH := "res://resources/houses/l_shaped_ranch.tres"

const ALL_TEMPLATE_PATHS: PackedStringArray = [
	HOME_BASE_2F_BASEMENT,
	RANCH_1F_NOBASEMENT,
	COLONIAL_2F_NOBASEMENT,
	COTTAGE_1F_BASEMENT,
	TOWNHOUSE_2F_NARROW,
	SPLIT_LEVEL,
	GARAGE_WAREHOUSE,
	L_SHAPED_RANCH,
]


static func load_template(path: String) -> HouseTemplateConfig:
	return load(path) as HouseTemplateConfig


static func generate_and_save_all() -> Dictionary:
	DirAccess.make_dir_recursive_absolute("res://resources/houses")
	var builders: Dictionary = {
		HOME_BASE_2F_BASEMENT: _make_home_base_2f_basement(),
		RANCH_1F_NOBASEMENT: _make_ranch_1f_nobasement(),
		COLONIAL_2F_NOBASEMENT: _make_colonial_2f_nobasement(),
		COTTAGE_1F_BASEMENT: _make_cottage_1f_basement(),
		TOWNHOUSE_2F_NARROW: _make_townhouse_2f_narrow(),
		SPLIT_LEVEL: _make_split_level(),
		GARAGE_WAREHOUSE: _make_garage_warehouse(),
		L_SHAPED_RANCH: _make_l_shaped_ranch(),
	}

	var report: Dictionary = {"saved": [], "issues": {}}
	for path in builders:
		var cfg: HouseTemplateConfig = builders[path]
		var issues: PackedStringArray = cfg.validate_openings()
		if not issues.is_empty():
			report["issues"][cfg.id] = Array(issues)
		var err: Error = ResourceSaver.save(cfg, path)
		report["saved"].append({"path": path, "id": cfg.id, "err": err, "issues": issues.size()})
	return report


static func _make_home_base_2f_basement() -> HouseTemplateConfig:
	var cfg := HouseTemplateConfig.new()
	cfg.id = "home_base_2f_basement"
	cfg.display_name = "Home Base (2F + Walkout Basement)"
	cfg.description = "20m x 16m two-story home with walkout basement, inductive charging dock, 14-step interior staircase, open south walkout portal, and 7 windows with Venetian blinds."
	cfg.footprint_size = Vector2(20.0, 16.0)
	cfg.num_floors = 2
	cfg.has_basement = true
	cfg.enterable = true
	cfg.wall_height_m = 3.2
	cfg.wall_thickness_m = 0.25
	cfg.slab_thickness_m = 0.25
	cfg.exterior_color = Color(0.78, 0.81, 0.84)
	cfg.basement_color = Color(0.56, 0.57, 0.58)
	cfg.interior_wall_color = Color(0.72, 0.70, 0.65)
	cfg.floor_color = Color(0.64, 0.50, 0.35)
	cfg.basement_floor_color = Color(0.35, 0.37, 0.39)
	cfg.roof_color = Color(0.24, 0.25, 0.28)
	cfg.has_gable_roof = true
	cfg.roof_peak_height_m = 2.8
	cfg.ridge_along_x = true
	cfg.roof_overhang_m = 0.4

	var f2_y: float = cfg.wall_height_m + cfg.slab_thickness_m
	var slab_y: float = cfg.wall_height_m + cfg.slab_thickness_m * 0.5

	cfg.floors = [
		{
			"floor_index": 0,
			"base_y": 0.0,
			"is_basement": true,
			"has_charging_dock": true,
			"slabs": [
				{"name": "F1Slab", "pos": Vector3(0.0, -0.05, 0.0), "size": Vector3(20.0, 0.10, 16.0)},
			],
			"exterior_walls": [
				{
					"name": "F1_N",
					"p1": Vector2(-10.0, -8.0),
					"p2": Vector2(10.0, -8.0),
					"openings": [
						{"kind": "window", "offset": 11.6, "width": 1.8, "sill_y": 0.90, "head_y": 2.25, "mullions": 0},
					],
				},
				{
					"name": "F1_S",
					"p1": Vector2(-10.0, 8.0),
					"p2": Vector2(10.0, 8.0),
					"openings": [
						{"kind": "door", "offset": 12.1, "width": 2.6, "sill_y": 0.0, "head_y": 2.50, "beacon": true},
					],
				},
				{"name": "F1_W", "p1": Vector2(-10.0, -8.0), "p2": Vector2(-10.0, 8.0), "openings": []},
				{"name": "F1_E", "p1": Vector2(10.0, -8.0), "p2": Vector2(10.0, 8.0), "openings": []},
			],
			"partitions": [
				{"name": "Part_N_A", "p1": Vector2(-10.0, -3.0), "p2": Vector2(-6.8, -3.0)},
				{"name": "Part_N_B", "p1": Vector2(-4.8, -3.0), "p2": Vector2(1.2, -3.0)},
				{"name": "Part_N_C", "p1": Vector2(3.2, -3.0), "p2": Vector2(4.2, -3.0)},
				{"name": "Part_W_A", "p1": Vector2(-5.0, -3.0), "p2": Vector2(-5.0, 0.5)},
				{"name": "Part_W_B", "p1": Vector2(-5.0, 2.5), "p2": Vector2(-5.0, 8.0)},
				{"name": "Part_E_A", "p1": Vector2(4.2, -8.0), "p2": Vector2(4.2, -4.0)},
				{"name": "Part_E_B", "p1": Vector2(4.2, -1.6), "p2": Vector2(4.2, 4.4)},
				{"name": "Part_E_C", "p1": Vector2(4.2, 6.8), "p2": Vector2(4.2, 8.0)},
			],
			"furniture": [
				{"name": "WaterHeater", "shape": "cyl", "pos": Vector3(-8.6, 0.95, -6.8), "radius": 0.38, "height": 1.9, "color": Color(0.62, 0.68, 0.72)},
				{"name": "Furnace", "shape": "box", "pos": Vector3(-6.4, 0.90, -7.1), "size": Vector3(1.1, 1.8, 0.85), "color": Color(0.62, 0.68, 0.72)},
				{"name": "Workbench", "shape": "box", "pos": Vector3(-1.4, 0.48, 7.2), "size": Vector3(2.8, 0.96, 0.85), "color": Color(0.56, 0.40, 0.26)},
			],
			"lights": [Vector3(0.0, 2.85, 0.5)],
		},
		{
			"floor_index": 1,
			"base_y": f2_y,
			"is_basement": false,
			"has_charging_dock": false,
			"slabs": [
				{"name": "F2Slab_W", "pos": Vector3(-1.4, slab_y, 0.0), "size": Vector3(17.2, cfg.slab_thickness_m, 16.0)},
				{"name": "F2Slab_NE", "pos": Vector3(8.6, slab_y, -4.3), "size": Vector3(2.8, cfg.slab_thickness_m, 7.4)},
				{"name": "F2Slab_SE", "pos": Vector3(8.6, slab_y, 6.4), "size": Vector3(2.8, cfg.slab_thickness_m, 3.2)},
			],
			"exterior_walls": [
				{
					"name": "F2_N",
					"p1": Vector2(-10.0, -8.0),
					"p2": Vector2(10.0, -8.0),
					"openings": [
						{"kind": "window", "offset": 3.4, "width": 2.6, "sill_y": 0.90, "head_y": 2.40, "mullions": 1},
						{"kind": "window", "offset": 10.6, "width": 3.2, "sill_y": 0.80, "head_y": 2.40, "mullions": 1},
					],
				},
				{
					"name": "F2_S",
					"p1": Vector2(-10.0, 8.0),
					"p2": Vector2(10.0, 8.0),
					"openings": [
						{"kind": "window", "offset": 4.0, "width": 2.8, "sill_y": 0.80, "head_y": 2.40, "mullions": 1},
						{"kind": "window", "offset": 11.4, "width": 2.6, "sill_y": 0.80, "head_y": 2.40, "mullions": 1},
					],
				},
				{
					"name": "F2_W",
					"p1": Vector2(-10.0, -8.0),
					"p2": Vector2(-10.0, 8.0),
					"openings": [
						{"kind": "window", "offset": 4.0, "width": 2.2, "sill_y": 0.90, "head_y": 2.35, "mullions": 0},
					],
				},
				{
					"name": "F2_E",
					"p1": Vector2(10.0, -8.0),
					"p2": Vector2(10.0, 8.0),
					"openings": [
						{"kind": "window", "offset": 4.0, "width": 2.6, "sill_y": 0.75, "head_y": 2.45, "mullions": 1},
					],
				},
			],
			"partitions": [
				{"name": "F2_Part_E1", "p1": Vector2(4.2, -8.0), "p2": Vector2(4.2, -4.2)},
				{"name": "F2_Part_E2", "p1": Vector2(4.2, -1.6), "p2": Vector2(4.2, 8.0)},
				{"name": "F2_Part_S1", "p1": Vector2(-10.0, 1.5), "p2": Vector2(-6.5, 1.5)},
				{"name": "F2_Part_S2", "p1": Vector2(-4.0, 1.5), "p2": Vector2(4.2, 1.5)},
			],
			"furniture": [
				{"name": "F2_Sofa", "shape": "box", "pos": Vector3(0.2, f2_y + 0.46, -6.4), "size": Vector3(2.8, 0.92, 1.0), "color": Color(0.26, 0.46, 0.42)},
				{"name": "F2_Island", "shape": "box", "pos": Vector3(-6.8, f2_y + 0.46, -4.2), "size": Vector3(2.2, 0.92, 1.0), "color": Color(0.90, 0.91, 0.93)},
			],
			"lights": [Vector3(0.0, f2_y + 2.85, -2.0)],
		},
	]

	cfg.stairwells = [
		{
			"name": "MainStairs",
			"start_pos": Vector3(8.6, 0.0, 4.55),
			"run_dir": Vector3(0.0, 0.0, -1.0),
			"run_length_m": 4.9,
			"width_m": 2.4,
			"total_rise_m": f2_y,
			"bottom_landing_xz": Vector2(8.6, 6.2),
			"top_landing_xz": Vector2(8.6, -2.2),
			"guardrails": [
				{"name": "F2Rail_W", "pos": Vector3(7.2, f2_y + 0.52, 2.1), "size": Vector3(0.10, 1.04, 5.4)},
				{"name": "F2Rail_S", "pos": Vector3(8.6, f2_y + 0.52, 4.8), "size": Vector3(2.8, 1.04, 0.10)},
			],
		},
	]
	return cfg


static func _make_ranch_1f_nobasement() -> HouseTemplateConfig:
	var cfg := HouseTemplateConfig.new()
	cfg.id = "ranch_1f_nobasement"
	cfg.display_name = "Suburban Ranch (1F Slab-on-Grade)"
	cfg.description = "16m x 11m single-story slab-on-grade ranch with open front and rear patio doorways, 3 interior zones, and 4 room-centered windows with Venetian blinds."
	cfg.footprint_size = Vector2(16.0, 11.0)
	cfg.num_floors = 1
	cfg.has_basement = false
	cfg.enterable = true
	cfg.exterior_color = Color(0.76, 0.82, 0.72)
	cfg.interior_wall_color = Color(0.90, 0.88, 0.83)
	cfg.floor_color = Color(0.68, 0.55, 0.40)
	cfg.roof_color = Color(0.32, 0.28, 0.26)
	cfg.has_gable_roof = true
	cfg.roof_peak_height_m = 2.2
	cfg.ridge_along_x = true
	cfg.roof_overhang_m = 0.4

	cfg.floors = [
		{
			"floor_index": 0,
			"base_y": 0.0,
			"is_basement": false,
			"has_charging_dock": false,
			"slabs": [
				{"name": "FloorSlab", "pos": Vector3(0.0, -0.05, 0.0), "size": Vector3(16.0, 0.10, 11.0)},
			],
			"exterior_walls": [
				{
					"name": "Wall_N",
					"p1": Vector2(-8.0, -5.5),
					"p2": Vector2(8.0, -5.5),
					"openings": [
						{"kind": "window", "offset": 2.4, "width": 2.2, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
						{"kind": "door", "offset": 8.0, "width": 2.2, "sill_y": 0.0, "head_y": 2.44, "beacon": true},
						{"kind": "window", "offset": 13.7, "width": 2.2, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
					],
				},
				{
					"name": "Wall_S",
					"p1": Vector2(-8.0, 5.5),
					"p2": Vector2(8.0, 5.5),
					"openings": [
						{"kind": "window", "offset": 2.4, "width": 2.2, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
						{"kind": "window", "offset": 8.0, "width": 2.6, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
						{"kind": "door", "offset": 12.3, "width": 2.2, "sill_y": 0.0, "head_y": 2.44, "beacon": true},
					],
				},
				{"name": "Wall_W", "p1": Vector2(-8.0, -5.5), "p2": Vector2(-8.0, 5.5), "openings": []},
				{"name": "Wall_E", "p1": Vector2(8.0, -5.5), "p2": Vector2(8.0, 5.5), "openings": []},
			],
			"partitions": [
				{"name": "Part_W1", "p1": Vector2(-3.2, -5.5), "p2": Vector2(-3.2, -1.1)},
				{"name": "Part_W2", "p1": Vector2(-3.2, 1.1), "p2": Vector2(-3.2, 5.5)},
				{"name": "Part_E1", "p1": Vector2(3.4, -5.5), "p2": Vector2(3.4, -1.3)},
				{"name": "Part_E2", "p1": Vector2(3.4, 1.1), "p2": Vector2(3.4, 3.0)},
			],
			"furniture": [
				{"name": "Sofa", "shape": "box", "pos": Vector3(0.0, 0.45, 2.3), "size": Vector3(2.6, 0.90, 0.95), "color": Color(0.32, 0.44, 0.56)},
				{"name": "KitchenIsland", "shape": "box", "pos": Vector3(5.8, 0.46, -1.0), "size": Vector3(2.0, 0.92, 0.95), "color": Color(0.92, 0.92, 0.93)},
				{"name": "Bed", "shape": "box", "pos": Vector3(-6.1, 0.35, 3.1), "size": Vector3(2.0, 0.70, 2.3), "color": Color(0.58, 0.38, 0.36)},
				{"name": "Desk", "shape": "box", "pos": Vector3(-6.8, 0.40, -3.3), "size": Vector3(1.6, 0.80, 0.85), "color": Color(0.46, 0.32, 0.20)},
			],
			"lights": [Vector3(0.0, 2.85, 0.0)],
		},
	]
	cfg.stairwells = []
	return cfg


static func _make_colonial_2f_nobasement() -> HouseTemplateConfig:
	var cfg := HouseTemplateConfig.new()
	cfg.id = "colonial_2f_nobasement"
	cfg.display_name = "Classic Colonial (2F Slab-on-Grade)"
	cfg.description = "14m x 12m two-story colonial with open west front door, interior staircase to second floor, and 9 room-centered windows with Venetian blinds."
	cfg.footprint_size = Vector2(14.0, 12.0)
	cfg.num_floors = 2
	cfg.has_basement = false
	cfg.enterable = true
	cfg.exterior_color = Color(0.86, 0.83, 0.76)
	cfg.interior_wall_color = Color(0.90, 0.88, 0.84)
	cfg.floor_color = Color(0.62, 0.48, 0.34)
	cfg.roof_color = Color(0.26, 0.28, 0.32)
	cfg.has_gable_roof = true
	cfg.roof_peak_height_m = 2.6
	cfg.ridge_along_x = false
	cfg.roof_overhang_m = 0.4

	var f2_y: float = cfg.wall_height_m + cfg.slab_thickness_m
	var slab_y: float = cfg.wall_height_m + cfg.slab_thickness_m * 0.5

	cfg.floors = [
		{
			"floor_index": 0,
			"base_y": 0.0,
			"is_basement": false,
			"has_charging_dock": false,
			"slabs": [
				{"name": "F1Slab", "pos": Vector3(0.0, -0.05, 0.0), "size": Vector3(14.0, 0.10, 12.0)},
			],
			"exterior_walls": [
				{
					"name": "F1_W",
					"p1": Vector2(-7.0, -6.0),
					"p2": Vector2(-7.0, 6.0),
					"openings": [
						{"kind": "window", "offset": 2.4, "width": 2.0, "sill_y": 0.85, "head_y": 2.35, "mullions": 0},
						{"kind": "door", "offset": 6.0, "width": 2.2, "sill_y": 0.0, "head_y": 2.44, "beacon": true},
						{"kind": "window", "offset": 9.6, "width": 2.0, "sill_y": 0.85, "head_y": 2.35, "mullions": 0},
					],
				},
				{
					"name": "F1_N",
					"p1": Vector2(-7.0, -6.0),
					"p2": Vector2(7.0, -6.0),
					"openings": [
						{"kind": "window", "offset": 3.4, "width": 2.4, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
						{"kind": "window", "offset": 10.4, "width": 2.4, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
					],
				},
				{"name": "F1_S", "p1": Vector2(-7.0, 6.0), "p2": Vector2(7.0, 6.0), "openings": []},
				{
					"name": "F1_E",
					"p1": Vector2(7.0, -6.0),
					"p2": Vector2(7.0, 6.0),
					"openings": [
						{"kind": "window", "offset": 5.2, "width": 2.6, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
					],
				},
			],
			"partitions": [
				{"name": "F1_DivA", "p1": Vector2(-0.2, -6.0), "p2": Vector2(-0.2, -2.6)},
				{"name": "F1_DivB", "p1": Vector2(-0.2, 0.2), "p2": Vector2(-0.2, 2.6)},
			],
			"furniture": [
				{"name": "DiningTable", "shape": "box", "pos": Vector3(3.4, 0.40, -2.5), "size": Vector3(2.2, 0.80, 1.1), "color": Color(0.42, 0.28, 0.18)},
			],
			"lights": [Vector3(0.0, 2.85, 0.0)],
		},
		{
			"floor_index": 1,
			"base_y": f2_y,
			"is_basement": false,
			"has_charging_dock": false,
			"slabs": [
				{"name": "F2Slab_N", "pos": Vector3(0.0, slab_y, -1.4), "size": Vector3(14.0, cfg.slab_thickness_m, 9.2)},
				{"name": "F2Slab_SW", "pos": Vector3(-5.1, slab_y, 4.6), "size": Vector3(3.8, cfg.slab_thickness_m, 2.8)},
				{"name": "F2Slab_SE", "pos": Vector3(4.55, slab_y, 4.6), "size": Vector3(4.9, cfg.slab_thickness_m, 2.8)},
			],
			"exterior_walls": [
				{
					"name": "F2_W",
					"p1": Vector2(-7.0, -6.0),
					"p2": Vector2(-7.0, 6.0),
					"openings": [
						{"kind": "window", "offset": 3.4, "width": 2.4, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
						{"kind": "window", "offset": 8.6, "width": 2.4, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
					],
				},
				{
					"name": "F2_N",
					"p1": Vector2(-7.0, -6.0),
					"p2": Vector2(7.0, -6.0),
					"openings": [
						{"kind": "window", "offset": 7.0, "width": 2.8, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
					],
				},
				{"name": "F2_S", "p1": Vector2(-7.0, 6.0), "p2": Vector2(7.0, 6.0), "openings": []},
				{
					"name": "F2_E",
					"p1": Vector2(7.0, -6.0),
					"p2": Vector2(7.0, 6.0),
					"openings": [
						{"kind": "window", "offset": 5.5, "width": 2.6, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
					],
				},
			],
			"partitions": [],
			"furniture": [
				{"name": "F2_Bed", "shape": "box", "pos": Vector3(-3.8, f2_y + 0.35, -3.6), "size": Vector3(2.2, 0.70, 2.2), "color": Color(0.32, 0.42, 0.62)},
			],
			"lights": [Vector3(0.0, f2_y + 2.85, 0.0)],
		},
	]

	cfg.stairwells = [
		{
			"name": "ColonialStairs",
			"start_pos": Vector3(-3.0, 0.0, 4.4),
			"run_dir": Vector3(1.0, 0.0, 0.0),
			"run_length_m": 4.9,
			"width_m": 2.2,
			"total_rise_m": f2_y,
			"bottom_landing_xz": Vector2(-4.5, 4.4),
			"top_landing_xz": Vector2(3.5, 4.4),
			"guardrails": [
				{"name": "F2_StairRail", "pos": Vector3(-0.55, f2_y + 0.52, 3.2), "size": Vector3(5.3, 1.04, 0.10)},
			],
		},
	]
	return cfg


static func _make_cottage_1f_basement() -> HouseTemplateConfig:
	var cfg := HouseTemplateConfig.new()
	cfg.id = "cottage_1f_basement"
	cfg.display_name = "Cedar Cottage (1F + Walkout Basement)"
	cfg.description = "13m x 10m walkout-basement cottage with ground-level workshop/utility entry, interior east staircase to main living level, and 6 windows with Venetian blinds."
	cfg.footprint_size = Vector2(13.0, 10.0)
	cfg.num_floors = 2
	cfg.has_basement = true
	cfg.enterable = true
	cfg.exterior_color = Color(0.76, 0.56, 0.44)
	cfg.basement_color = Color(0.54, 0.55, 0.57)
	cfg.interior_wall_color = Color(0.90, 0.87, 0.82)
	cfg.floor_color = Color(0.66, 0.52, 0.36)
	cfg.basement_floor_color = Color(0.36, 0.38, 0.40)
	cfg.roof_color = Color(0.24, 0.22, 0.22)
	cfg.has_gable_roof = true
	cfg.roof_peak_height_m = 2.3
	cfg.ridge_along_x = true
	cfg.roof_overhang_m = 0.4

	var f2_y: float = cfg.wall_height_m + cfg.slab_thickness_m
	var slab_y: float = cfg.wall_height_m + cfg.slab_thickness_m * 0.5

	cfg.floors = [
		{
			"floor_index": 0,
			"base_y": 0.0,
			"is_basement": true,
			"has_charging_dock": false,
			"slabs": [
				{"name": "BaseSlab", "pos": Vector3(0.0, -0.05, 0.0), "size": Vector3(13.0, 0.10, 10.0)},
			],
			"exterior_walls": [
				{
					"name": "Base_S",
					"p1": Vector2(-6.5, 5.0),
					"p2": Vector2(6.5, 5.0),
					"openings": [
						{"kind": "door", "offset": 4.0, "width": 2.2, "sill_y": 0.0, "head_y": 2.44, "beacon": true},
						{"kind": "window", "offset": 9.8, "width": 2.0, "sill_y": 1.0, "head_y": 2.25, "mullions": 0},
					],
				},
				{
					"name": "Base_N",
					"p1": Vector2(-6.5, -5.0),
					"p2": Vector2(6.5, -5.0),
					"openings": [
						{"kind": "window", "offset": 3.4, "width": 1.8, "sill_y": 1.0, "head_y": 2.25, "mullions": 0},
					],
				},
				{"name": "Base_W", "p1": Vector2(-6.5, -5.0), "p2": Vector2(-6.5, 5.0), "openings": []},
				{"name": "Base_E", "p1": Vector2(6.5, -5.0), "p2": Vector2(6.5, 5.0), "openings": []},
			],
			"partitions": [
				{"name": "Base_Div_A", "p1": Vector2(0.4, -5.0), "p2": Vector2(0.4, -1.6)},
				{"name": "Base_Div_B", "p1": Vector2(0.4, 1.4), "p2": Vector2(0.4, 5.0)},
			],
			"furniture": [
				{"name": "WaterHeater", "shape": "cyl", "pos": Vector3(-5.4, 0.90, -3.9), "radius": 0.36, "height": 1.8, "color": Color(0.60, 0.66, 0.70)},
				{"name": "StorageRack", "shape": "box", "pos": Vector3(-5.5, 0.85, 0.5), "size": Vector3(0.8, 1.7, 2.4), "color": Color(0.42, 0.44, 0.48)},
			],
			"lights": [Vector3(-1.5, 2.85, 0.0)],
		},
		{
			"floor_index": 1,
			"base_y": f2_y,
			"is_basement": false,
			"has_charging_dock": false,
			"slabs": [
				{"name": "MainSlab_W", "pos": Vector3(-1.35, slab_y, 0.0), "size": Vector3(10.3, cfg.slab_thickness_m, 10.0)},
				{"name": "MainSlab_NE", "pos": Vector3(5.15, slab_y, -3.7), "size": Vector3(2.7, cfg.slab_thickness_m, 2.6)},
				{"name": "MainSlab_SE", "pos": Vector3(5.15, slab_y, 3.9), "size": Vector3(2.7, cfg.slab_thickness_m, 2.2)},
			],
			"exterior_walls": [
				{
					"name": "Main_S",
					"p1": Vector2(-6.5, 5.0),
					"p2": Vector2(6.5, 5.0),
					"openings": [
						{"kind": "window", "offset": 3.0, "width": 2.2, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
						{"kind": "window", "offset": 9.2, "width": 2.4, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
					],
				},
				{
					"name": "Main_N",
					"p1": Vector2(-6.5, -5.0),
					"p2": Vector2(6.5, -5.0),
					"openings": [
						{"kind": "window", "offset": 3.2, "width": 2.2, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
						{"kind": "window", "offset": 8.8, "width": 2.2, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
					],
				},
				{"name": "Main_W", "p1": Vector2(-6.5, -5.0), "p2": Vector2(-6.5, 5.0), "openings": []},
				{"name": "Main_E", "p1": Vector2(6.5, -5.0), "p2": Vector2(6.5, 5.0), "openings": []},
			],
			"partitions": [
				{"name": "Main_Div_A", "p1": Vector2(-0.5, -5.0), "p2": Vector2(-0.5, -1.5)},
				{"name": "Main_Div_B", "p1": Vector2(-0.5, 1.3), "p2": Vector2(-0.5, 5.0)},
			],
			"furniture": [
				{"name": "CottageBed", "shape": "box", "pos": Vector3(-4.4, f2_y + 0.35, -2.8), "size": Vector3(2.1, 0.70, 2.2), "color": Color(0.38, 0.50, 0.44)},
				{"name": "CottageSofa", "shape": "box", "pos": Vector3(1.6, f2_y + 0.45, 2.6), "size": Vector3(2.4, 0.90, 0.95), "color": Color(0.30, 0.40, 0.54)},
				{"name": "KitchenCounter", "shape": "box", "pos": Vector3(1.8, f2_y + 0.45, -4.1), "size": Vector3(2.6, 0.90, 0.80), "color": Color(0.90, 0.90, 0.92)},
			],
			"lights": [Vector3(-1.0, f2_y + 2.85, 0.0)],
		},
	]

	cfg.stairwells = [
		{
			"name": "CottageStairs",
			"start_pos": Vector3(5.1, 0.0, 2.6),
			"run_dir": Vector3(0.0, 0.0, -1.0),
			"run_length_m": 4.8,
			"width_m": 2.2,
			"total_rise_m": f2_y,
			"bottom_landing_xz": Vector2(5.1, 3.8),
			"top_landing_xz": Vector2(5.1, -3.5),
			"guardrails": [
				{"name": "CottageRail_W", "pos": Vector3(3.8, f2_y + 0.52, 0.2), "size": Vector3(0.10, 1.04, 5.2)},
				{"name": "CottageRail_S", "pos": Vector3(5.15, f2_y + 0.52, 2.8), "size": Vector3(2.7, 1.04, 0.10)},
			],
		},
	]
	return cfg


static func _make_townhouse_2f_narrow() -> HouseTemplateConfig:
	var cfg := HouseTemplateConfig.new()
	cfg.id = "townhouse_2f_narrow"
	cfg.display_name = "Urban Townhouse (2F Narrow)"
	cfg.description = "9m x 14m narrow urban rowhouse with front/rear open doorways, side-wall staircase, tight CQB sightlines, and 6 windows with Venetian blinds."
	cfg.footprint_size = Vector2(9.0, 14.0)
	cfg.num_floors = 2
	cfg.has_basement = false
	cfg.enterable = true
	cfg.exterior_color = Color(0.62, 0.42, 0.38)
	cfg.interior_wall_color = Color(0.88, 0.86, 0.83)
	cfg.floor_color = Color(0.60, 0.46, 0.32)
	cfg.roof_color = Color(0.20, 0.21, 0.24)
	cfg.has_gable_roof = true
	cfg.roof_peak_height_m = 2.1
	cfg.ridge_along_x = false
	cfg.roof_overhang_m = 0.3

	var f2_y: float = cfg.wall_height_m + cfg.slab_thickness_m
	var slab_y: float = cfg.wall_height_m + cfg.slab_thickness_m * 0.5

	cfg.floors = [
		{
			"floor_index": 0,
			"base_y": 0.0,
			"is_basement": false,
			"has_charging_dock": false,
			"slabs": [
				{"name": "F1Slab", "pos": Vector3(0.0, -0.05, 0.0), "size": Vector3(9.0, 0.10, 14.0)},
			],
			"exterior_walls": [
				{
					"name": "F1_S",
					"p1": Vector2(-4.5, 7.0),
					"p2": Vector2(4.5, 7.0),
					"openings": [
						{"kind": "door", "offset": 2.5, "width": 2.0, "sill_y": 0.0, "head_y": 2.44, "beacon": true},
						{"kind": "window", "offset": 6.4, "width": 2.2, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
					],
				},
				{
					"name": "F1_N",
					"p1": Vector2(-4.5, -7.0),
					"p2": Vector2(4.5, -7.0),
					"openings": [
						{"kind": "window", "offset": 2.6, "width": 2.2, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
						{"kind": "door", "offset": 6.5, "width": 2.0, "sill_y": 0.0, "head_y": 2.44, "beacon": true},
					],
				},
				{"name": "F1_W", "p1": Vector2(-4.5, -7.0), "p2": Vector2(-4.5, 7.0), "openings": []},
				{"name": "F1_E", "p1": Vector2(4.5, -7.0), "p2": Vector2(4.5, 7.0), "openings": []},
			],
			"partitions": [
				{"name": "F1_Mid_A", "p1": Vector2(-4.5, 0.0), "p2": Vector2(-1.6, 0.0)},
				{"name": "F1_Mid_B", "p1": Vector2(1.2, 0.0), "p2": Vector2(2.1, 0.0)},
			],
			"furniture": [
				{"name": "ParlorSofa", "shape": "box", "pos": Vector3(-2.0, 0.45, 3.6), "size": Vector3(2.4, 0.90, 0.95), "color": Color(0.28, 0.36, 0.48)},
				{"name": "DiningTable", "shape": "box", "pos": Vector3(-1.6, 0.40, -3.5), "size": Vector3(1.8, 0.80, 1.1), "color": Color(0.46, 0.32, 0.20)},
			],
			"lights": [Vector3(-0.5, 2.85, 0.0)],
		},
		{
			"floor_index": 1,
			"base_y": f2_y,
			"is_basement": false,
			"has_charging_dock": false,
			"slabs": [
				{"name": "F2Slab_W", "pos": Vector3(-1.15, slab_y, 0.0), "size": Vector3(6.7, cfg.slab_thickness_m, 14.0)},
				{"name": "F2Slab_NE", "pos": Vector3(3.35, slab_y, -4.8), "size": Vector3(2.3, cfg.slab_thickness_m, 4.4)},
				{"name": "F2Slab_SE", "pos": Vector3(3.35, slab_y, 4.8), "size": Vector3(2.3, cfg.slab_thickness_m, 4.4)},
			],
			"exterior_walls": [
				{
					"name": "F2_S",
					"p1": Vector2(-4.5, 7.0),
					"p2": Vector2(4.5, 7.0),
					"openings": [
						{"kind": "window", "offset": 2.5, "width": 2.0, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
						{"kind": "window", "offset": 6.5, "width": 2.0, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
					],
				},
				{
					"name": "F2_N",
					"p1": Vector2(-4.5, -7.0),
					"p2": Vector2(4.5, -7.0),
					"openings": [
						{"kind": "window", "offset": 2.5, "width": 2.0, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
						{"kind": "window", "offset": 6.5, "width": 2.0, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
					],
				},
				{"name": "F2_W", "p1": Vector2(-4.5, -7.0), "p2": Vector2(-4.5, 7.0), "openings": []},
				{"name": "F2_E", "p1": Vector2(4.5, -7.0), "p2": Vector2(4.5, 7.0), "openings": []},
			],
			"partitions": [
				{"name": "F2_Mid", "p1": Vector2(-4.5, 0.5), "p2": Vector2(-0.8, 0.5)},
			],
			"furniture": [
				{"name": "FrontBed", "shape": "box", "pos": Vector3(-2.2, f2_y + 0.35, 4.4), "size": Vector3(2.0, 0.70, 2.1), "color": Color(0.40, 0.44, 0.58)},
				{"name": "RearBed", "shape": "box", "pos": Vector3(-2.2, f2_y + 0.35, -4.4), "size": Vector3(2.0, 0.70, 2.1), "color": Color(0.52, 0.40, 0.38)},
			],
			"lights": [Vector3(-0.5, f2_y + 2.85, 0.0)],
		},
	]

	cfg.stairwells = [
		{
			"name": "TownhouseStairs",
			"start_pos": Vector3(3.3, 0.0, 2.4),
			"run_dir": Vector3(0.0, 0.0, -1.0),
			"run_length_m": 4.8,
			"width_m": 2.0,
			"total_rise_m": f2_y,
			"bottom_landing_xz": Vector2(3.3, 4.2),
			"top_landing_xz": Vector2(3.3, -4.2),
			"guardrails": [
				{"name": "TH_Rail_W", "pos": Vector3(2.2, f2_y + 0.52, 0.0), "size": Vector3(0.10, 1.04, 5.2)},
				{"name": "TH_Rail_S", "pos": Vector3(3.35, f2_y + 0.52, 2.6), "size": Vector3(2.3, 1.04, 0.10)},
			],
		},
	]
	return cfg


static func _make_split_level() -> HouseTemplateConfig:
	var cfg := HouseTemplateConfig.new()
	cfg.id = "split_level"
	cfg.display_name = "Suburban Split-Level (3 Staggered Levels)"
	cfg.description = "16m x 11m split-level home with ground walkout rec level, 7-step half-flight up to staggered main living wing, and second 7-step half-flight to upper bedroom level."
	cfg.footprint_size = Vector2(16.0, 11.0)
	cfg.num_floors = 3
	cfg.has_basement = true
	cfg.enterable = true
	cfg.exterior_color = Color(0.62, 0.72, 0.80)
	cfg.basement_color = Color(0.54, 0.56, 0.58)
	cfg.interior_wall_color = Color(0.90, 0.88, 0.84)
	cfg.floor_color = Color(0.64, 0.50, 0.36)
	cfg.basement_floor_color = Color(0.36, 0.38, 0.40)
	cfg.roof_color = Color(0.22, 0.24, 0.28)
	cfg.has_gable_roof = true
	cfg.roof_peak_height_m = 2.1

	cfg.floors = [
		{
			"floor_index": 0,
			"base_y": 0.0,
			"wall_height_m": 2.95,
			"is_basement": true,
			"has_charging_dock": false,
			"slabs": [
				{"name": "EastLowerSlab", "pos": Vector3(4.0, -0.05, 0.0), "size": Vector3(8.0, 0.10, 11.0)},
				{"name": "WestCrawlFoundation", "pos": Vector3(-4.0, 0.75, 0.0), "size": Vector3(8.0, 1.50, 11.0)},
			],
			"exterior_walls": [
				{
					"name": "Lower_S",
					"p1": Vector2(0.0, 5.5),
					"p2": Vector2(8.0, 5.5),
					"openings": [
						{"kind": "door", "offset": 2.4, "width": 2.2, "sill_y": 0.0, "head_y": 2.40, "beacon": true},
						{"kind": "window", "offset": 6.0, "width": 2.0, "sill_y": 1.0, "head_y": 2.25, "mullions": 0},
					],
				},
				{
					"name": "Lower_N",
					"p1": Vector2(0.0, -5.5),
					"p2": Vector2(8.0, -5.5),
					"openings": [
						{"kind": "window", "offset": 2.2, "width": 2.0, "sill_y": 1.0, "head_y": 2.25, "mullions": 0},
					],
				},
				{"name": "Lower_E", "p1": Vector2(8.0, -5.5), "p2": Vector2(8.0, 5.5), "openings": []},
			],
			"partitions": [
				{"name": "Lower_Div", "p1": Vector2(4.6, -5.5), "p2": Vector2(4.6, -1.8)},
			],
			"furniture": [
				{"name": "RecSofa", "shape": "box", "pos": Vector3(6.2, 0.45, 2.2), "size": Vector3(2.4, 0.90, 0.95), "color": Color(0.28, 0.40, 0.52)},
				{"name": "UtilityRack", "shape": "box", "pos": Vector3(6.8, 0.85, -3.5), "size": Vector3(0.9, 1.7, 2.2), "color": Color(0.45, 0.47, 0.50)},
			],
			"lights": [Vector3(3.8, 2.60, 0.0)],
		},
		{
			"floor_index": 1,
			"base_y": 1.50,
			"wall_height_m": 3.30,
			"is_basement": false,
			"has_charging_dock": false,
			"slabs": [
				{"name": "WestMainSlab", "pos": Vector3(-4.0, 1.45, 0.0), "size": Vector3(8.0, 0.10, 11.0)},
			],
			"exterior_walls": [
				{
					"name": "Mid_S",
					"p1": Vector2(-8.0, 5.5),
					"p2": Vector2(0.0, 5.5),
					"openings": [
						{"kind": "window", "offset": 4.0, "width": 3.0, "sill_y": 0.75, "head_y": 2.35, "mullions": 1},
					],
				},
				{
					"name": "Mid_N",
					"p1": Vector2(-8.0, -5.5),
					"p2": Vector2(0.0, -5.5),
					"openings": [
						{"kind": "window", "offset": 4.0, "width": 2.6, "sill_y": 0.90, "head_y": 2.35, "mullions": 1},
					],
				},
				{
					"name": "Mid_W",
					"p1": Vector2(-8.0, -5.5),
					"p2": Vector2(-8.0, 5.5),
					"openings": [
						{"kind": "window", "offset": 8.2, "width": 2.4, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
					],
				},
			],
			"partitions": [
				{"name": "Mid_KitchenHalfWall", "p1": Vector2(-8.0, -0.8), "p2": Vector2(-4.5, -0.8), "wall_height_m": 1.4},
			],
			"furniture": [
				{"name": "LivingSofa", "shape": "box", "pos": Vector3(-5.2, 1.95, 2.8), "size": Vector3(2.6, 0.90, 0.95), "color": Color(0.32, 0.48, 0.44)},
				{"name": "KitchenIsland", "shape": "box", "pos": Vector3(-5.2, 1.96, -3.2), "size": Vector3(2.2, 0.92, 0.95), "color": Color(0.92, 0.92, 0.94)},
			],
			"lights": [Vector3(-4.0, 4.35, 0.0)],
		},
		{
			"floor_index": 2,
			"base_y": 3.15,
			"wall_height_m": 3.10,
			"is_basement": false,
			"has_charging_dock": false,
			"slabs": [
				{"name": "UpperSlab_E", "pos": Vector3(5.1, 3.05, 0.0), "size": Vector3(5.8, 0.20, 11.0)},
				{"name": "UpperSlab_SW", "pos": Vector3(1.1, 3.05, 1.95), "size": Vector3(2.2, 0.20, 7.1)},
				{"name": "UpperSlab_NW", "pos": Vector3(1.1, 3.05, -4.95), "size": Vector3(2.2, 0.20, 1.1)},
			],
			"exterior_walls": [
				{
					"name": "Upper_S",
					"p1": Vector2(0.0, 5.5),
					"p2": Vector2(8.0, 5.5),
					"openings": [
						{"kind": "window", "offset": 4.5, "width": 2.4, "sill_y": 0.85, "head_y": 2.30, "mullions": 1},
					],
				},
				{
					"name": "Upper_N",
					"p1": Vector2(0.0, -5.5),
					"p2": Vector2(8.0, -5.5),
					"openings": [
						{"kind": "window", "offset": 4.8, "width": 2.4, "sill_y": 0.85, "head_y": 2.30, "mullions": 1},
					],
				},
				{
					"name": "Upper_E",
					"p1": Vector2(8.0, -5.5),
					"p2": Vector2(8.0, 5.5),
					"openings": [
						{"kind": "window", "offset": 5.5, "width": 2.4, "sill_y": 0.85, "head_y": 2.30, "mullions": 1},
					],
				},
			],
			"partitions": [
				{"name": "Upper_CheekN", "p1": Vector2(0.0, -5.5), "p2": Vector2(0.0, -4.4)},
				{"name": "Upper_CheekS", "p1": Vector2(0.0, -1.6), "p2": Vector2(0.0, 5.5)},
			],
			"furniture": [
				{"name": "MasterBed", "shape": "box", "pos": Vector3(5.8, 3.50, 3.2), "size": Vector3(2.2, 0.70, 2.2), "color": Color(0.34, 0.44, 0.62)},
				{"name": "GuestBed", "shape": "box", "pos": Vector3(5.8, 3.50, -3.2), "size": Vector3(2.0, 0.70, 2.1), "color": Color(0.56, 0.40, 0.38)},
			],
			"lights": [Vector3(4.5, 5.85, 0.0)],
		},
	]

	cfg.stairwells = [
		{
			"name": "HalfFlight_LowerToMid",
			"floor_index": 0,
			"guardrail_floor_index": 1,
			"step_count": 7,
			"start_pos": Vector3(2.4, 0.0, 2.0),
			"run_dir": Vector3(-1.0, 0.0, 0.0),
			"run_length_m": 2.4,
			"width_m": 2.0,
			"total_rise_m": 1.50,
			"bottom_landing_xz": Vector2(3.4, 2.0),
			"top_landing_xz": Vector2(-1.2, 2.0),
			"guardrails": [],
		},
		{
			"name": "HalfFlight_MidToUpper",
			"floor_index": 1,
			"guardrail_floor_index": 2,
			"step_count": 7,
			"start_pos": Vector3(-0.2, 1.50, -3.0),
			"run_dir": Vector3(1.0, 0.0, 0.0),
			"run_length_m": 2.4,
			"width_m": 2.2,
			"total_rise_m": 1.65,
			"bottom_landing_xz": Vector2(-1.4, -3.0),
			"top_landing_xz": Vector2(3.4, -3.0),
			"guardrails": [
				{"name": "UpperRail_S", "pos": Vector3(1.1, 3.67, -1.6), "size": Vector3(2.2, 1.04, 0.10)},
			],
		},
	]

	cfg.roof_sections = [
		{"name": "WestWingGable", "center": Vector3(-4.2, 4.80, 0.0), "width_x": 8.8, "depth_z": 11.8, "peak_h": 2.0, "ridge_along_x": false},
		{"name": "EastUpperGable", "center": Vector3(4.2, 6.25, 0.0), "width_x": 8.8, "depth_z": 11.8, "peak_h": 2.2, "ridge_along_x": false},
	]
	return cfg


static func _make_garage_warehouse() -> HouseTemplateConfig:
	var cfg := HouseTemplateConfig.new()
	cfg.id = "garage_warehouse"
	cfg.display_name = "High-Bay Garage / Warehouse (Mezzanine)"
	cfg.description = "18m x 13m clear-span high-bay warehouse (5.4m eaves) with 4.4m roll-up bay door, rear loading dock, pallet racking rows, corner shop office, and east mezzanine deck."
	cfg.footprint_size = Vector2(18.0, 13.0)
	cfg.num_floors = 2
	cfg.has_basement = false
	cfg.enterable = true
	cfg.wall_height_m = 5.4
	cfg.exterior_color = Color(0.58, 0.63, 0.69)
	cfg.interior_wall_color = Color(0.76, 0.78, 0.80)
	cfg.floor_color = Color(0.40, 0.42, 0.44)
	cfg.roof_color = Color(0.22, 0.25, 0.29)
	cfg.has_gable_roof = true
	cfg.roof_peak_height_m = 1.6

	cfg.floors = [
		{
			"floor_index": 0,
			"base_y": 0.0,
			"wall_height_m": 5.4,
			"is_basement": false,
			"has_charging_dock": false,
			"slabs": [
				{"name": "WarehouseSlab", "pos": Vector3(0.0, -0.05, 0.0), "size": Vector3(18.0, 0.10, 13.0)},
			],
			"exterior_walls": [
				{
					"name": "Wall_W",
					"p1": Vector2(-9.0, -6.5),
					"p2": Vector2(-9.0, 6.5),
					"openings": [
						{"kind": "door", "offset": 6.5, "width": 4.4, "sill_y": 0.0, "head_y": 3.80, "beacon": true},
						{"kind": "door", "offset": 10.8, "width": 1.6, "sill_y": 0.0, "head_y": 2.40, "beacon": false},
					],
				},
				{
					"name": "Wall_N",
					"p1": Vector2(-9.0, -6.5),
					"p2": Vector2(9.0, -6.5),
					"openings": [
						{"kind": "window", "offset": 4.5, "width": 3.0, "sill_y": 3.4, "head_y": 4.7, "mullions": 1},
						{"kind": "window", "offset": 13.5, "width": 3.0, "sill_y": 3.4, "head_y": 4.7, "mullions": 1},
					],
				},
				{
					"name": "Wall_S",
					"p1": Vector2(-9.0, 6.5),
					"p2": Vector2(9.0, 6.5),
					"openings": [
						{"kind": "window", "offset": 4.5, "width": 3.0, "sill_y": 3.4, "head_y": 4.7, "mullions": 1},
						{"kind": "window", "offset": 13.5, "width": 3.0, "sill_y": 3.4, "head_y": 4.7, "mullions": 1},
					],
				},
				{
					"name": "Wall_E",
					"p1": Vector2(9.0, -6.5),
					"p2": Vector2(9.0, 6.5),
					"openings": [
						{"kind": "door", "offset": 6.5, "width": 2.8, "sill_y": 0.0, "head_y": 3.20, "beacon": true},
					],
				},
			],
			"partitions": [
				{"name": "Office_W", "p1": Vector2(4.2, 2.0), "p2": Vector2(4.2, 4.2), "wall_height_m": 2.75},
				{"name": "Office_N", "p1": Vector2(4.2, 2.0), "p2": Vector2(9.0, 2.0), "wall_height_m": 2.75},
			],
			"furniture": [
				{"name": "Rack_NorthA", "shape": "box", "pos": Vector3(-2.5, 1.45, -5.2), "size": Vector3(5.2, 2.9, 1.1), "color": Color(0.84, 0.44, 0.14)},
				{"name": "Rack_NorthB", "shape": "box", "pos": Vector3(4.2, 1.45, -5.2), "size": Vector3(4.4, 2.9, 1.1), "color": Color(0.84, 0.44, 0.14)},
				{"name": "Rack_SouthA", "shape": "box", "pos": Vector3(-2.2, 1.45, 5.2), "size": Vector3(4.8, 2.9, 1.1), "color": Color(0.24, 0.42, 0.62)},
				{"name": "HeavyWorkbench", "shape": "box", "pos": Vector3(6.6, 0.48, 5.4), "size": Vector3(3.2, 0.96, 1.0), "color": Color(0.56, 0.40, 0.26)},
				{"name": "PalletStack", "shape": "box", "pos": Vector3(0.5, 0.60, -1.8), "size": Vector3(1.6, 1.2, 1.4), "color": Color(0.68, 0.56, 0.36)},
				{"name": "AirCompressor", "shape": "cyl", "pos": Vector3(8.1, 0.85, -3.5), "radius": 0.42, "height": 1.7, "color": Color(0.76, 0.22, 0.20)},
			],
			"lights": [Vector3(-3.0, 4.9, 0.0), Vector3(4.0, 4.9, 0.0)],
		},
		{
			"floor_index": 1,
			"base_y": 2.95,
			"wall_height_m": 2.45,
			"is_basement": false,
			"has_charging_dock": false,
			"slabs": [
				{"name": "MezzanineDeck", "pos": Vector3(6.6, 2.85, 2.25), "size": Vector3(4.8, 0.20, 8.5)},
			],
			"exterior_walls": [],
			"partitions": [],
			"furniture": [
				{"name": "MezzDesk", "shape": "box", "pos": Vector3(7.5, 3.35, 4.2), "size": Vector3(1.8, 0.80, 0.9), "color": Color(0.46, 0.34, 0.22)},
				{"name": "PartsCrate", "shape": "box", "pos": Vector3(7.4, 3.40, 0.4), "size": Vector3(1.4, 0.90, 1.4), "color": Color(0.52, 0.48, 0.40)},
			],
			"lights": [Vector3(6.6, 5.0, 3.0)],
		},
	]

	cfg.stairwells = [
		{
			"name": "MezzStairs",
			"floor_index": 0,
			"guardrail_floor_index": 1,
			"step_count": 12,
			"start_pos": Vector3(5.4, 0.0, -5.4),
			"run_dir": Vector3(0.0, 0.0, 1.0),
			"run_length_m": 3.4,
			"width_m": 1.6,
			"total_rise_m": 2.95,
			"bottom_landing_xz": Vector2(5.4, -5.9),
			"top_landing_xz": Vector2(5.4, -1.2),
			"guardrails": [
				{"name": "MezzRail_W", "pos": Vector3(4.2, 3.47, 2.25), "size": Vector3(0.10, 1.04, 8.5)},
			],
		},
	]

	cfg.roof_sections = [
		{"name": "WarehouseRoof", "center": Vector3(0.0, 5.40, 0.0), "width_x": 18.8, "depth_z": 13.8, "peak_h": 1.6, "ridge_along_x": true},
	]
	return cfg


static func _make_l_shaped_ranch() -> HouseTemplateConfig:
	var cfg := HouseTemplateConfig.new()
	cfg.id = "l_shaped_ranch"
	cfg.display_name = "L-Shaped Courtyard Ranch (1F)"
	cfg.description = "16m x 15m non-rectangular L-footprint ranch wrapping an open 8m x 7m inner patio courtyard with cross-courtyard window sightlines and dual open doorways."
	cfg.footprint_size = Vector2(16.0, 15.0)
	cfg.num_floors = 1
	cfg.has_basement = false
	cfg.enterable = true
	cfg.exterior_color = Color(0.86, 0.78, 0.66)
	cfg.interior_wall_color = Color(0.92, 0.90, 0.85)
	cfg.floor_color = Color(0.68, 0.54, 0.38)
	cfg.roof_color = Color(0.42, 0.24, 0.20)
	cfg.has_gable_roof = true
	cfg.roof_peak_height_m = 2.2

	cfg.floors = [
		{
			"floor_index": 0,
			"base_y": 0.0,
			"wall_height_m": 3.2,
			"is_basement": false,
			"has_charging_dock": false,
			"slabs": [
				{"name": "MainWingSlab", "pos": Vector3(0.0, -0.05, -3.5), "size": Vector3(16.0, 0.10, 8.0)},
				{"name": "SouthWingSlab", "pos": Vector3(-4.0, -0.05, 4.0), "size": Vector3(8.0, 0.10, 7.0)},
				{"name": "CourtyardPatio", "pos": Vector3(4.0, -0.06, 4.0), "size": Vector3(7.6, 0.06, 6.6)},
			],
			"exterior_walls": [
				{
					"name": "Wall_N",
					"p1": Vector2(-8.0, -7.5),
					"p2": Vector2(8.0, -7.5),
					"openings": [
						{"kind": "window", "offset": 3.6, "width": 2.4, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
						{"kind": "window", "offset": 12.2, "width": 2.6, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
					],
				},
				{
					"name": "Wall_E_Main",
					"p1": Vector2(8.0, -7.5),
					"p2": Vector2(8.0, 0.5),
					"openings": [
						{"kind": "window", "offset": 4.0, "width": 2.4, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
					],
				},
				{
					"name": "Wall_Courtyard_N",
					"p1": Vector2(0.0, 0.5),
					"p2": Vector2(8.0, 0.5),
					"openings": [
						{"kind": "door", "offset": 2.4, "width": 2.4, "sill_y": 0.0, "head_y": 2.44, "beacon": true},
						{"kind": "window", "offset": 6.0, "width": 2.2, "sill_y": 0.80, "head_y": 2.35, "mullions": 1},
					],
				},
				{
					"name": "Wall_Courtyard_W",
					"p1": Vector2(0.0, 0.5),
					"p2": Vector2(0.0, 7.5),
					"openings": [
						{"kind": "window", "offset": 3.6, "width": 2.4, "sill_y": 0.80, "head_y": 2.35, "mullions": 1},
					],
				},
				{
					"name": "Wall_S_Wing",
					"p1": Vector2(-8.0, 7.5),
					"p2": Vector2(0.0, 7.5),
					"openings": [
						{"kind": "door", "offset": 4.0, "width": 2.2, "sill_y": 0.0, "head_y": 2.44, "beacon": true},
					],
				},
				{
					"name": "Wall_W_Full",
					"p1": Vector2(-8.0, -7.5),
					"p2": Vector2(-8.0, 7.5),
					"openings": [
						{"kind": "window", "offset": 3.5, "width": 2.2, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
						{"kind": "window", "offset": 11.2, "width": 2.2, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
					],
				},
			],
			"partitions": [
				{"name": "Part_EastSuite_A", "p1": Vector2(0.0, -7.5), "p2": Vector2(0.0, -4.4)},
				{"name": "Part_EastSuite_B", "p1": Vector2(0.0, -1.8), "p2": Vector2(0.0, 0.5)},
				{"name": "Part_SouthWing", "p1": Vector2(-8.0, 0.5), "p2": Vector2(-5.0, 0.5)},
			],
			"furniture": [
				{"name": "CourtyardTable", "shape": "box", "pos": Vector3(4.0, 0.38, 4.0), "size": Vector3(1.8, 0.76, 1.2), "color": Color(0.46, 0.34, 0.24)},
				{"name": "MainSofa", "shape": "box", "pos": Vector3(-4.2, 0.45, -4.8), "size": Vector3(2.8, 0.90, 0.95), "color": Color(0.28, 0.44, 0.52)},
				{"name": "KitchenIsland", "shape": "box", "pos": Vector3(4.4, 0.46, -3.5), "size": Vector3(2.4, 0.92, 1.0), "color": Color(0.92, 0.92, 0.94)},
				{"name": "DenBed", "shape": "box", "pos": Vector3(-5.6, 0.35, 4.4), "size": Vector3(2.1, 0.70, 2.2), "color": Color(0.56, 0.38, 0.36)},
			],
			"lights": [Vector3(-3.0, 2.85, -3.0), Vector3(4.0, 2.85, -3.5), Vector3(-4.0, 2.85, 3.8)],
		},
	]
	cfg.stairwells = []

	cfg.roof_sections = [
		{"name": "MainWingRoof", "center": Vector3(0.0, 3.20, -3.5), "width_x": 16.8, "depth_z": 8.8, "peak_h": 2.2, "ridge_along_x": true},
		{"name": "SouthWingRoof", "center": Vector3(-4.0, 3.20, 4.0), "width_x": 8.8, "depth_z": 7.8, "peak_h": 2.2, "ridge_along_x": false},
	]
	return cfg
