class_name NeighborhoodBuilder
extends Node3D
## Two-street residential neighborhood (Maple Ave + Oak Ln) with 3 fully enterable houses
## (2-story w/ basement home base, 1-story ranch w/o basement, 2-story colonial w/o basement)
## plus 11 varied 1-to-2-story neighbor homes (mix of basements & slab-on-grade),
## interactive blinds/glass panes, driveways, street trees, lamps, and parked cars.

const WALL_H: float = HouseBuilder.WALL_H
const WALL_T: float = HouseBuilder.WALL_T
const SLAB_T: float = HouseBuilder.SLAB_T
const FLOOR1_Y: float = HouseBuilder.FLOOR1_Y
const FLOOR2_Y: float = HouseBuilder.FLOOR2_Y
const ROOF_Y: float = HouseBuilder.ROOF_Y

var blinds_state: HouseBuilder.BlindsState = HouseBuilder.BlindsState.OPEN

var _world_env: WorldEnvironment
var _sun_light: DirectionalLight3D
var _dock_ring_mat: StandardMaterial3D
var _indoor_lights: Array[OmniLight3D] = []
var _street_lamp_mats: Array[StandardMaterial3D] = []
var _street_lights: Array[OmniLight3D] = []
var _cutaway_roofs: Array[Node3D] = []
var _cutaway_f2_groups: Array[Node3D] = []
var _blind_assemblies: Array[Dictionary] = []

## MultiMesh static geometry batches (collapses hundreds of neighbor/street meshes into 3 draw calls!)
var _batch_box_xforms: Array[Transform3D] = []
var _batch_box_cols: Array[Color] = []
var _batch_cyl_xforms: Array[Transform3D] = []
var _batch_cyl_cols: Array[Color] = []
var _batch_roof_xforms: Array[Transform3D] = []
var _batch_roof_cols: Array[Color] = []
var _lamp_bulb_mat: StandardMaterial3D


func _ready() -> void:
	_build_environment()
	_build_terrain_and_streets()
	_build_enterable_house1_home_base()
	_build_enterable_house2_ranch()
	_build_enterable_house3_colonial()
	_build_neighbor_houses()
	_build_street_trees_lamps_and_cars()
	_bake_enterable_and_street_geometry()
	_flush_static_batches()
	set_blinds_state(HouseBuilder.BlindsState.OPEN)
	set_dark_basement_mode(false)


func set_dark_basement_mode(dark: bool) -> void:
	for light in _indoor_lights:
		light.light_energy = 0.35 if dark else 2.0
	for s_light in _street_lights:
		s_light.light_energy = 3.2 if dark else 0.0
	for m in _street_lamp_mats:
		m.emission_energy_multiplier = 3.0 if dark else 0.25
	if _sun_light != null:
		_sun_light.light_energy = 0.08 if dark else 1.05
	if _world_env != null and _world_env.environment != null:
		_world_env.environment.ambient_light_energy = 0.10 if dark else 0.56
		_world_env.environment.background_color = Color(0.03, 0.04, 0.08) if dark else Color(0.46, 0.66, 0.88)


func set_blinds_state(new_state: HouseBuilder.BlindsState) -> void:
	blinds_state = new_state
	for b in _blind_assemblies:
		var slats_mm: MultiMesh = b["slats_mm"]
		var closed_body: StaticBody3D = b["closed_body"]
		var tilted_body: StaticBody3D = b["tilted_body"]
		var top_y: float = float(b["top_y"])
		var bot_y: float = float(b["bot_y"])
		var blind_z: float = float(b["blind_z"])
		var count: int = slats_mm.instance_count

		match new_state:
			HouseBuilder.BlindsState.OPEN:
				var rot_open := Basis(Vector3.RIGHT, deg_to_rad(82.0))
				for i in range(count):
					var sy: float = top_y - 0.04 - float(i) * 0.012
					slats_mm.set_instance_transform(i, Transform3D(rot_open, Vector3(0.0, sy, blind_z)))
				closed_body.collision_layer = 0
				tilted_body.collision_layer = 0
			HouseBuilder.BlindsState.TILTED:
				var rot_tilt := Basis(Vector3.RIGHT, deg_to_rad(78.0))
				for i in range(count):
					var frac: float = (float(i) + 0.5) / float(count)
					var sy: float = lerpf(top_y - 0.08, bot_y + 0.06, frac)
					slats_mm.set_instance_transform(i, Transform3D(rot_tilt, Vector3(0.0, sy, blind_z)))
				closed_body.collision_layer = 0
				tilted_body.collision_layer = HouseBuilder.LAYER_LIDAR_OPAQUE
			HouseBuilder.BlindsState.CLOSED:
				for i in range(count):
					var frac: float = (float(i) + 0.5) / float(count)
					var sy: float = lerpf(top_y - 0.08, bot_y + 0.06, frac)
					slats_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(0.0, sy, blind_z)))
				closed_body.collision_layer = HouseBuilder.MASK_SOLID_OPAQUE
				tilted_body.collision_layer = 0


func get_blinds_state_name() -> String:
	match blinds_state:
		HouseBuilder.BlindsState.OPEN: return "Open"
		HouseBuilder.BlindsState.TILTED: return "Tilted"
		HouseBuilder.BlindsState.CLOSED: return "Closed"
	return "Open"


func set_cutaway_mode(cutaway_enabled: bool, focus_floor: int) -> void:
	for roof_node in _cutaway_roofs:
		_set_visuals_visible(roof_node, not cutaway_enabled)
	for f2_node in _cutaway_f2_groups:
		_set_visuals_visible(f2_node, (not cutaway_enabled) or (focus_floor >= 1))


func _set_visuals_visible(node: Node, vis: bool) -> void:
	if node is MeshInstance3D or node is MultiMeshInstance3D:
		node.visible = vis
	for child in node.get_children():
		_set_visuals_visible(child, vis)


func set_dock_charging_active(charging: bool) -> void:
	if _dock_ring_mat != null:
		var col: Color = Color(0.22, 1.0, 0.45) if charging else Color(0.14, 0.78, 0.96)
		_dock_ring_mat.albedo_color = col
		_dock_ring_mat.emission = col


func _build_environment() -> void:
	_world_env = WorldEnvironment.new()
	_world_env.name = "WorldEnvironment"
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.46, 0.66, 0.88)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.82, 0.86, 0.92)
	env.ambient_light_energy = 0.56
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.fog_enabled = true
	env.fog_light_color = Color(0.62, 0.74, 0.86)
	env.fog_density = 0.0022
	_world_env.environment = env
	add_child(_world_env)

	_sun_light = DirectionalLight3D.new()
	_sun_light.name = "NeighborhoodSun"
	_sun_light.rotation_degrees = Vector3(-48.0, 32.0, 0.0)
	_sun_light.light_color = Color(1.0, 0.97, 0.91)
	_sun_light.light_energy = 1.05
	_sun_light.shadow_enabled = false
	add_child(_sun_light)


func _build_terrain_and_streets() -> void:
	var streets := Node3D.new()
	streets.name = "StreetsAndTerrain"
	add_child(streets)

	var grass_mat := _mat(Color(0.27, 0.48, 0.25), 0.95, 0.0)
	var asphalt_mat := _mat(Color(0.20, 0.21, 0.23), 0.92, 0.0)
	var concrete_mat := _mat(Color(0.68, 0.68, 0.66), 0.88, 0.0)

	## Wide Neighborhood Ground Plane (top surface at y = -0.05 so house slabs sit crisp at y = 0.0)
	_add_static_box(streets, "NeighborhoodGround", Vector3(5.0, -0.25, 10.0), Vector3(185.0, 0.4, 165.0), grass_mat)

	## Street 1: Maple Ave (East-West, z = 17.5, width 8.4 m, x in [-78..+82])
	_add_static_box(streets, "MapleAve_Road", Vector3(2.0, -0.03, 17.5), Vector3(160.0, 0.06, 8.4), asphalt_mat)
	## Maple Ave Sidewalks (North z = 12.2, South z = 22.8, split around Oak Ln intersection x[17.3..25.7])
	_add_visual_box(streets, "Maple_SW_NW", Vector3(-30.3, 0.005, 12.2), Vector3(95.4, 0.05, 1.8), concrete_mat)
	_add_visual_box(streets, "Maple_SW_NE", Vector3(53.8, 0.005, 12.2), Vector3(56.2, 0.05, 1.8), concrete_mat)
	_add_visual_box(streets, "Maple_SW_SW", Vector3(-30.3, 0.005, 22.8), Vector3(95.4, 0.05, 1.8), concrete_mat)
	_add_visual_box(streets, "Maple_SW_SE", Vector3(53.8, 0.005, 22.8), Vector3(56.2, 0.05, 1.8), concrete_mat)

	## Street 2: Oak Ln (North-South, x = 21.5, width 8.0 m, z in [-52..+72])
	_add_static_box(streets, "OakLn_Road", Vector3(21.5, -0.028, 10.0), Vector3(8.0, 0.06, 128.0), asphalt_mat)
	## Oak Ln Sidewalks (West x = 16.4, East x = 26.6, split around Maple Ave z[13.1..21.9])
	_add_visual_box(streets, "Oak_SW_WN", Vector3(16.4, 0.005, -20.5), Vector3(1.8, 0.05, 67.2), concrete_mat)
	_add_visual_box(streets, "Oak_SW_WS", Vector3(16.4, 0.005, 48.0), Vector3(1.8, 0.05, 52.2), concrete_mat)
	_add_visual_box(streets, "Oak_SW_EN", Vector3(26.6, 0.005, -20.5), Vector3(1.8, 0.05, 67.2), concrete_mat)
	_add_visual_box(streets, "Oak_SW_ES", Vector3(26.6, 0.005, 48.0), Vector3(1.8, 0.05, 52.2), concrete_mat)

	## Road center dashed yellow stripes + crosswalk lines merged into one ImmediateMesh
	var stripe_mesh := ImmediateMesh.new()
	stripe_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var yellow := Color(0.95, 0.78, 0.18)
	var white := Color(0.92, 0.93, 0.95)
	## Maple Ave dashed yellow center
	var sx: float = -74.0
	while sx < 78.0:
		if sx < 15.5 or sx > 27.5:
			_emit_quad_xz(stripe_mesh, Vector2(sx, 17.5), Vector2(3.2, 0.22), 0.012, yellow)
		sx += 6.5
	## Oak Ln dashed yellow center
	var sz: float = -50.0
	while sz < 70.0:
		if sz < 11.5 or sz > 23.5:
			_emit_quad_xz(stripe_mesh, Vector2(21.5, sz), Vector2(0.22, 3.2), 0.012, yellow)
		sz += 6.5
	## Crosswalk bars around intersection (21.5, 17.5)
	for i in range(-3, 4):
		_emit_quad_xz(stripe_mesh, Vector2(16.6, 17.5 + float(i) * 1.1), Vector2(1.4, 0.45), 0.012, white)
		_emit_quad_xz(stripe_mesh, Vector2(26.4, 17.5 + float(i) * 1.1), Vector2(1.4, 0.45), 0.012, white)
		_emit_quad_xz(stripe_mesh, Vector2(21.5 + float(i) * 1.1, 12.4), Vector2(0.45, 1.4), 0.012, white)
		_emit_quad_xz(stripe_mesh, Vector2(21.5 + float(i) * 1.1, 22.6), Vector2(0.45, 1.4), 0.012, white)
	stripe_mesh.surface_end()
	var stripe_inst := MeshInstance3D.new()
	stripe_inst.name = "RoadMarkings"
	stripe_inst.mesh = stripe_mesh
	var s_mat := StandardMaterial3D.new()
	s_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	s_mat.vertex_color_use_as_albedo = true
	s_mat.vertex_color_is_srgb = true
	stripe_inst.material_override = s_mat
	streets.add_child(stripe_inst)


func _emit_quad_xz(im: ImmediateMesh, center: Vector2, sz: Vector2, y: float, col: Color) -> void:
	var hx: float = sz.x * 0.5
	var hz: float = sz.y * 0.5
	var p0 := Vector3(center.x - hx, y, center.y - hz)
	var p1 := Vector3(center.x + hx, y, center.y - hz)
	var p2 := Vector3(center.x + hx, y, center.y + hz)
	var p3 := Vector3(center.x - hx, y, center.y + hz)
	im.surface_set_color(col)
	im.surface_add_vertex(p0)
	im.surface_add_vertex(p1)
	im.surface_add_vertex(p2)
	im.surface_add_vertex(p0)
	im.surface_add_vertex(p2)
	im.surface_add_vertex(p3)


func _build_enterable_house1_home_base() -> void:
	## ENTERABLE HOUSE #1: 2-Story + Walkout Basement Home Base centered at (0,0,0)
	## Features inductive charging dock at (0,0,0), OPEN walkout exit door to Maple Ave driveway,
	## 14-step interior staircase to Floor 2, windows with blinds, and pitched roof.
	var h1 := Node3D.new()
	h1.name = "EnterableHouse1_HomeBase_2F_Basement"
	add_child(h1)

	var f1 := Node3D.new()
	f1.name = "F1_WalkoutBasement"
	h1.add_child(f1)

	var f2 := Node3D.new()
	f2.name = "F2_MainFloor"
	h1.add_child(f2)
	_cutaway_f2_groups.append(f2)

	var roof := Node3D.new()
	roof.name = "Roof"
	h1.add_child(roof)
	_cutaway_roofs.append(roof)

	var concrete_floor := _mat(Color(0.35, 0.37, 0.39), 0.90, 0.0)
	var basement_ext := _mat(Color(0.56, 0.57, 0.58), 0.88, 0.0)
	var inner_mat := _mat(Color(0.72, 0.70, 0.65), 0.82, 0.0)
	var siding_f2 := _mat(Color(0.78, 0.81, 0.84), 0.80, 0.0)
	var oak_mat := _mat(Color(0.64, 0.50, 0.35), 0.68, 0.0)
	var drive_mat := _mat(Color(0.66, 0.66, 0.64), 0.90, 0.0)

	## Driveway connecting House 1 open walkout portal (x=2.1, z=8.0) straight to Maple Ave (z=13.3)
	_add_visual_box(h1, "H1_Driveway", Vector3(2.1, 0.004, 10.65), Vector3(4.2, 0.04, 5.5), drive_mat)

	## Floor 1 Walkout Basement Slab + (0,0,0) Inductive Charging Dock
	_add_static_box(f1, "H1_F1Slab", Vector3(0.0, -0.05, 0.0), Vector3(20.0, 0.1, 16.0), concrete_floor)
	_build_charging_dock_pad(f1)

	## Floor 1 Perimeter Walls: South wall has OPEN 2.6m walkout exit doorway at x[0.8..3.4] to Maple Ave
	## (leaves a clean 0.8m concrete pier before interior partition H1_Part_E_C at x=4.2)
	_add_wall_with_windows(f1, "H1_F1_N", Vector2(-10.0, -8.0), Vector2(10.0, -8.0), FLOOR1_Y, basement_ext, [
		{"offset": 11.6, "width": 1.8, "sill_y": 0.90, "head_y": 2.25, "mullions": 0},
	])
	## South wall split around open walkout portal x[0.8..3.4]
	_add_wall(f1, "H1_F1_S_Left", Vector2(-10.0, 8.0), Vector2(0.8, 8.0), FLOOR1_Y, basement_ext)
	_add_wall(f1, "H1_F1_S_Right", Vector2(3.4, 8.0), Vector2(10.0, 8.0), FLOOR1_Y, basement_ext)
	_add_static_box(f1, "H1_F1_S_Header", Vector3(2.1, 2.85, 8.0), Vector3(2.6, 0.70, WALL_T), basement_ext)
	_add_entry_beacon(f1, Vector3(2.1, 0.015, 8.05), Vector3(2.2, 0.02, 0.16))

	_add_wall(f1, "H1_F1_W", Vector2(-10.0, -8.0), Vector2(-10.0, 8.0), FLOOR1_Y, basement_ext)
	_add_wall(f1, "H1_F1_E", Vector2(10.0, -8.0), Vector2(10.0, 8.0), FLOOR1_Y, basement_ext)

	## Floor 1 Interior Partitions & Utility Room
	_add_wall(f1, "H1_Part_N_A", Vector2(-10.0, -3.0), Vector2(-6.8, -3.0), FLOOR1_Y, inner_mat)
	_add_wall(f1, "H1_Part_N_B", Vector2(-4.8, -3.0), Vector2(1.2, -3.0), FLOOR1_Y, inner_mat)
	_add_wall(f1, "H1_Part_N_C", Vector2(3.2, -3.0), Vector2(4.2, -3.0), FLOOR1_Y, inner_mat)
	_add_wall(f1, "H1_Part_W_A", Vector2(-5.0, -3.0), Vector2(-5.0, 0.5), FLOOR1_Y, inner_mat)
	_add_wall(f1, "H1_Part_W_B", Vector2(-5.0, 2.5), Vector2(-5.0, 8.0), FLOOR1_Y, inner_mat)
	_add_wall(f1, "H1_Part_E_A", Vector2(4.2, -8.0), Vector2(4.2, -4.0), FLOOR1_Y, inner_mat)
	_add_wall(f1, "H1_Part_E_B", Vector2(4.2, -1.6), Vector2(4.2, 4.4), FLOOR1_Y, inner_mat)
	_add_wall(f1, "H1_Part_E_C", Vector2(4.2, 6.8), Vector2(4.2, 8.0), FLOOR1_Y, inner_mat)

	var metal_mat := _mat(Color(0.62, 0.68, 0.72), 0.38, 0.4)
	var wood_mat := _mat(Color(0.56, 0.40, 0.26), 0.80, 0.0)
	_add_static_cylinder(f1, "H1_WaterHeater", Vector3(-8.6, 0.95, -6.8), 0.38, 1.9, metal_mat)
	_add_static_box(f1, "H1_Furnace", Vector3(-6.4, 0.90, -7.1), Vector3(1.1, 1.8, 0.85), metal_mat)
	_add_static_box(f1, "H1_Workbench", Vector3(-1.4, 0.48, 7.2), Vector3(2.8, 0.96, 0.85), wood_mat)

	## Interior 14-step Staircase (x=8.6, z: 4.55 -> -0.35)
	_build_staircase_run(f1, Vector3(HouseBuilder.STAIR_X, 0.0, HouseBuilder.STAIR_RUN_START_Z), Vector3(0.0, 0.0, -1.0), 4.9, 2.4, FLOOR2_Y)

	## Floor 2 Main Living Level (above Basement, with stairwell shaft x[7.2..10.0], z[-0.6..4.8])
	var slab_y: float = WALL_H + SLAB_T * 0.5
	_add_static_box(f2, "H1_F2Slab_W", Vector3(-1.4, slab_y, 0.0), Vector3(17.2, SLAB_T, 16.0), oak_mat)
	_add_static_box(f2, "H1_F2Slab_NE", Vector3(8.6, slab_y, -4.3), Vector3(2.8, SLAB_T, 7.4), oak_mat)
	_add_static_box(f2, "H1_F2Slab_SE", Vector3(8.6, slab_y, 6.4), Vector3(2.8, SLAB_T, 3.2), oak_mat)

	_add_wall_with_windows(f2, "H1_F2_N", Vector2(-10.0, -8.0), Vector2(10.0, -8.0), FLOOR2_Y, siding_f2, [
		{"offset": 3.4, "width": 2.6, "sill_y": 0.90, "head_y": 2.40, "mullions": 1},
		{"offset": 10.6, "width": 3.2, "sill_y": 0.80, "head_y": 2.40, "mullions": 1},
	])
	_add_wall_with_windows(f2, "H1_F2_S", Vector2(-10.0, 8.0), Vector2(10.0, 8.0), FLOOR2_Y, siding_f2, [
		{"offset": 4.0, "width": 2.8, "sill_y": 0.80, "head_y": 2.40, "mullions": 1},
		{"offset": 11.4, "width": 2.6, "sill_y": 0.80, "head_y": 2.40, "mullions": 1},
	])
	_add_wall_with_windows(f2, "H1_F2_W", Vector2(-10.0, -8.0), Vector2(-10.0, 8.0), FLOOR2_Y, siding_f2, [
		{"offset": 4.0, "width": 2.2, "sill_y": 0.90, "head_y": 2.35, "mullions": 0},
	])
	_add_wall_with_windows(f2, "H1_F2_E", Vector2(10.0, -8.0), Vector2(10.0, 8.0), FLOOR2_Y, siding_f2, [
		{"offset": 4.0, "width": 2.6, "sill_y": 0.75, "head_y": 2.45, "mullions": 1},
	])

	var rail_mat := _mat(Color(0.22, 0.24, 0.28), 0.4, 0.55)
	_add_static_box(f2, "H1_F2Rail_W", Vector3(7.2, FLOOR2_Y + 0.52, 2.1), Vector3(0.10, 1.04, 5.4), rail_mat)
	_add_static_box(f2, "H1_F2Rail_S", Vector3(8.6, FLOOR2_Y + 0.52, 4.8), Vector3(2.8, 1.04, 0.10), rail_mat)
	_add_wall(f2, "H1_F2_Part_E1", Vector2(4.2, -8.0), Vector2(4.2, -4.2), FLOOR2_Y, inner_mat)
	_add_wall(f2, "H1_F2_Part_E2", Vector2(4.2, -1.6), Vector2(4.2, 8.0), FLOOR2_Y, inner_mat)
	_add_wall(f2, "H1_F2_Part_S1", Vector2(-10.0, 1.5), Vector2(-6.5, 1.5), FLOOR2_Y, inner_mat)
	_add_wall(f2, "H1_F2_Part_S2", Vector2(-4.0, 1.5), Vector2(4.2, 1.5), FLOOR2_Y, inner_mat)
	_add_static_box(f2, "H1_F2_Sofa", Vector3(0.2, FLOOR2_Y + 0.46, -6.4), Vector3(2.8, 0.92, 1.0), _mat(Color(0.26, 0.46, 0.42), 0.85, 0.0))
	_add_static_box(f2, "H1_F2_Island", Vector3(-6.8, FLOOR2_Y + 0.46, -4.2), Vector3(2.2, 0.92, 1.0), _mat(Color(0.90, 0.91, 0.93), 0.35, 0.0))

	## Pitched Roof over Home Base
	_add_gable_roof(roof, Vector3(0.0, ROOF_Y, 0.0), 20.8, 16.8, 2.8, Color(0.24, 0.25, 0.28), true)
	_add_indoor_light(f1, Vector3(0.0, 2.85, 0.5))
	_add_indoor_light(f2, Vector3(0.0, FLOOR2_Y + 2.85, -2.0))


func _build_enterable_house2_ranch() -> void:
	## ENTERABLE HOUSE #2: Single-Story Ranch, NO BASEMENT (across Maple Ave at x[-10..+6], z[29..40])
	## Open front entry door facing Maple Ave (z = 29.0) + open rear patio doorway (z = 40.0)!
	var h2 := Node3D.new()
	h2.name = "EnterableHouse2_Ranch_1F_NoBasement"
	add_child(h2)

	var roof := Node3D.new()
	roof.name = "H2_Roof"
	h2.add_child(roof)
	_cutaway_roofs.append(roof)

	var center_x: float = -2.0
	var x0: float = -10.0
	var x1: float = 6.0
	var z0: float = 29.0
	var z1: float = 40.0

	var ext_mat := _mat(Color(0.76, 0.82, 0.72), 0.82, 0.0) ## Warm sage ranch siding
	var int_mat := _mat(Color(0.90, 0.88, 0.83), 0.82, 0.0)
	var floor_mat := _mat(Color(0.68, 0.55, 0.40), 0.72, 0.0)
	var drive_mat := _mat(Color(0.66, 0.66, 0.64), 0.90, 0.0)

	## Driveway & front porch from Maple Ave (z=21.7) -> front door (z=29.0)
	_add_visual_box(h2, "H2_Driveway", Vector3(-2.0, 0.004, 25.3), Vector3(3.8, 0.04, 7.2), drive_mat)
	_add_static_box(h2, "H2_FloorSlab", Vector3(center_x, -0.05, 34.5), Vector3(16.0, 0.10, 11.0), floor_mat)

	## Front Wall (North, z = 29.0): Open front door at x[-3.1..-0.9] + room-centered windows clear of partitions x=-5.2 & x=+1.4!
	_add_wall_with_windows(h2, "H2_Wall_N_Left", Vector2(x0, z0), Vector2(-3.1, z0), 0.0, ext_mat, [
		{"offset": 2.4, "width": 2.2, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
	])
	_add_wall_with_windows(h2, "H2_Wall_N_Right", Vector2(-0.9, z0), Vector2(x1, z0), 0.0, ext_mat, [
		{"offset": 4.6, "width": 2.2, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
	])
	_add_static_box(h2, "H2_FrontDoorHeader", Vector3(-2.0, 2.82, z0), Vector3(2.2, 0.76, WALL_T), ext_mat)
	_add_entry_beacon(h2, Vector3(-2.0, 0.015, z0 - 0.12), Vector3(2.0, 0.02, 0.16))

	## Rear Wall (South, z = 40.0): Open rear patio door at x[1.2..3.4] + two room-centered windows clear of partition x=-5.2!
	_add_wall_with_windows(h2, "H2_Wall_S_Left", Vector2(x0, z1), Vector2(1.2, z1), 0.0, ext_mat, [
		{"offset": 2.4, "width": 2.2, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
		{"offset": 8.0, "width": 2.6, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
	])
	_add_wall(h2, "H2_Wall_S_Right", Vector2(3.4, z1), Vector2(x1, z1), 0.0, ext_mat)
	_add_static_box(h2, "H2_RearDoorHeader", Vector3(2.3, 2.82, z1), Vector3(2.2, 0.76, WALL_T), ext_mat)
	_add_entry_beacon(h2, Vector3(2.3, 0.015, z1 + 0.12), Vector3(2.0, 0.02, 0.16))

	_add_wall(h2, "H2_Wall_W", Vector2(x0, z0), Vector2(x0, z1), 0.0, ext_mat)
	_add_wall(h2, "H2_Wall_E", Vector2(x1, z0), Vector2(x1, z1), 0.0, ext_mat)

	## Interior Ranch Layout: Open Living/Kitchen center + West Bedroom + East Study
	_add_wall(h2, "H2_Part_W1", Vector2(-5.2, z0), Vector2(-5.2, 33.4), 0.0, int_mat)
	_add_wall(h2, "H2_Part_W2", Vector2(-5.2, 35.6), Vector2(-5.2, z1), 0.0, int_mat)
	_add_wall(h2, "H2_Part_E1", Vector2(1.4, z0), Vector2(1.4, 33.2), 0.0, int_mat)
	_add_wall(h2, "H2_Part_E2", Vector2(1.4, 35.6), Vector2(1.4, 37.5), 0.0, int_mat)

	## Ranch Interior Furniture
	_add_static_box(h2, "H2_Sofa", Vector3(-2.0, 0.45, 36.8), Vector3(2.6, 0.90, 0.95), _mat(Color(0.32, 0.44, 0.56), 0.85, 0.0))
	_add_static_box(h2, "H2_KitchenIsland", Vector3(3.8, 0.46, 33.5), Vector3(2.0, 0.92, 0.95), _mat(Color(0.92, 0.92, 0.93), 0.35, 0.0))
	_add_static_box(h2, "H2_Bed", Vector3(-8.1, 0.35, 37.6), Vector3(2.0, 0.70, 2.3), _mat(Color(0.58, 0.38, 0.36), 0.88, 0.0))
	_add_static_box(h2, "H2_Desk", Vector3(-8.8, 0.40, 31.2), Vector3(1.6, 0.80, 0.85), _mat(Color(0.46, 0.32, 0.20), 0.70, 0.0))

	## Backyard fence behind Ranch
	var fence_mat := _mat(Color(0.54, 0.42, 0.28), 0.88, 0.0)
	_add_static_box(h2, "H2_Fence_W", Vector3(-11.2, 0.95, 44.5), Vector3(0.16, 1.9, 9.0), fence_mat)
	_add_static_box(h2, "H2_Fence_E", Vector3(7.2, 0.95, 44.5), Vector3(0.16, 1.9, 9.0), fence_mat)
	_add_static_box(h2, "H2_Fence_S", Vector3(-2.0, 0.95, 49.0), Vector3(18.6, 1.9, 0.16), fence_mat)

	## Pitched Roof over Ranch (1 story)
	_add_gable_roof(roof, Vector3(center_x, WALL_H, 34.5), 16.8, 11.8, 2.2, Color(0.32, 0.28, 0.26), true)
	_add_indoor_light(h2, Vector3(-2.0, 2.85, 34.5))


func _build_enterable_house3_colonial() -> void:
	## ENTERABLE HOUSE #3: 2-Story Colonial, NO BASEMENT (East of Oak Ln at x[33..47], z[-5..+7])
	## Open front entry door facing Oak Ln (x = 33.0), interior stairs up to Floor 2, windows w/ blinds!
	var h3 := Node3D.new()
	h3.name = "EnterableHouse3_Colonial_2F_NoBasement"
	add_child(h3)

	var f1 := Node3D.new()
	f1.name = "H3_Floor1"
	h3.add_child(f1)

	var f2 := Node3D.new()
	f2.name = "H3_Floor2"
	h3.add_child(f2)
	_cutaway_f2_groups.append(f2)

	var roof := Node3D.new()
	roof.name = "H3_Roof"
	h3.add_child(roof)
	_cutaway_roofs.append(roof)

	var cx: float = 40.0
	var cz: float = 1.0
	var x0: float = 33.0
	var x1: float = 47.0
	var z0: float = -5.0
	var z1: float = 7.0

	var ext_mat := _mat(Color(0.86, 0.83, 0.76), 0.82, 0.0) ## Classic colonial cream siding
	var int_mat := _mat(Color(0.90, 0.88, 0.84), 0.82, 0.0)
	var floor_mat := _mat(Color(0.62, 0.48, 0.34), 0.72, 0.0)
	var drive_mat := _mat(Color(0.66, 0.66, 0.64), 0.90, 0.0)

	## Driveway connecting Oak Ln (x=25.5) -> front door (x=33.0)
	_add_visual_box(h3, "H3_Driveway", Vector3(29.2, 0.004, 1.0), Vector3(7.4, 0.04, 3.8), drive_mat)
	_add_static_box(f1, "H3_F1Slab", Vector3(cx, -0.05, cz), Vector3(14.0, 0.10, 12.0), floor_mat)

	## Floor 1 Perimeter Walls: Open front door on West wall (x=33.0, z[-0.1..+2.1])
	_add_wall_with_windows(f1, "H3_F1_W_N", Vector2(x0, z0), Vector2(x0, -0.1), 0.0, ext_mat, [
		{"offset": 2.4, "width": 2.0, "sill_y": 0.85, "head_y": 2.35, "mullions": 0},
	])
	_add_wall_with_windows(f1, "H3_F1_W_S", Vector2(x0, 2.1), Vector2(x0, z1), 0.0, ext_mat, [
		{"offset": 2.4, "width": 2.0, "sill_y": 0.85, "head_y": 2.35, "mullions": 0},
	])
	_add_static_box(f1, "H3_FrontDoorHeader", Vector3(x0, 2.82, 1.0), Vector3(WALL_T, 0.76, 2.2), ext_mat)
	_add_entry_beacon(f1, Vector3(x0 - 0.12, 0.015, 1.0), Vector3(0.16, 0.02, 2.0))

	## Room-centered North windows cleanly clear of interior partition H3_F1_DivA at x=39.8
	_add_wall_with_windows(f1, "H3_F1_N", Vector2(x0, z0), Vector2(x1, z0), 0.0, ext_mat, [
		{"offset": 3.4, "width": 2.4, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
		{"offset": 10.4, "width": 2.4, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
	])
	_add_wall(f1, "H3_F1_S", Vector2(x0, z1), Vector2(x1, z1), 0.0, ext_mat)
	_add_wall_with_windows(f1, "H3_F1_E", Vector2(x1, z0), Vector2(x1, z1), 0.0, ext_mat, [
		{"offset": 5.2, "width": 2.6, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
	])

	## Floor 1 Interior Partition & Furniture + Interior Staircase along South side (z=5.4, x: 37.0 -> 41.9)
	_add_wall(f1, "H3_F1_DivA", Vector2(39.8, z0), Vector2(39.8, -1.6), 0.0, int_mat)
	_add_wall(f1, "H3_F1_DivB", Vector2(39.8, 1.2), Vector2(39.8, 3.6), 0.0, int_mat)
	_add_static_box(f1, "H3_DiningTable", Vector3(43.4, 0.40, -1.5), Vector3(2.2, 0.80, 1.1), _mat(Color(0.42, 0.28, 0.18), 0.65, 0.0))
	_build_staircase_run(f1, Vector3(37.0, 0.0, 5.4), Vector3(1.0, 0.0, 0.0), 4.9, 2.2, FLOOR2_Y)

	## Floor 2 Slab with stairwell opening x[36.8..42.1], z[4.2..6.8]
	var slab_y: float = WALL_H + SLAB_T * 0.5
	_add_static_box(f2, "H3_F2Slab_N", Vector3(cx, slab_y, -0.4), Vector3(14.0, SLAB_T, 9.2), floor_mat)
	_add_static_box(f2, "H3_F2Slab_SW", Vector3(34.9, slab_y, 5.6), Vector3(3.8, SLAB_T, 2.8), floor_mat)
	_add_static_box(f2, "H3_F2Slab_SE", Vector3(44.55, slab_y, 5.6), Vector3(4.9, SLAB_T, 2.8), floor_mat)

	## Floor 2 Exterior Walls with Windows & Blinds
	_add_wall_with_windows(f2, "H3_F2_W", Vector2(x0, z0), Vector2(x0, z1), FLOOR2_Y, ext_mat, [
		{"offset": 3.4, "width": 2.4, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
		{"offset": 8.6, "width": 2.4, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
	])
	_add_wall_with_windows(f2, "H3_F2_N", Vector2(x0, z0), Vector2(x1, z0), FLOOR2_Y, ext_mat, [
		{"offset": 7.0, "width": 2.8, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
	])
	_add_wall(f2, "H3_F2_S", Vector2(x0, z1), Vector2(x1, z1), FLOOR2_Y, ext_mat)
	_add_wall_with_windows(f2, "H3_F2_E", Vector2(x1, z0), Vector2(x1, z1), FLOOR2_Y, ext_mat, [
		{"offset": 5.5, "width": 2.6, "sill_y": 0.85, "head_y": 2.35, "mullions": 1},
	])
	_add_static_box(f2, "H3_F2_StairRail", Vector3(39.45, FLOOR2_Y + 0.52, 4.2), Vector3(5.3, 1.04, 0.10), _mat(Color(0.22, 0.24, 0.28), 0.4, 0.55))
	_add_static_box(f2, "H3_F2_Bed", Vector3(36.2, FLOOR2_Y + 0.35, -2.6), Vector3(2.2, 0.70, 2.2), _mat(Color(0.32, 0.42, 0.62), 0.88, 0.0))

	## Pitched Roof over House 3
	_add_gable_roof(roof, Vector3(cx, ROOF_Y, cz), 14.8, 12.8, 2.6, Color(0.26, 0.28, 0.32), false)
	_add_indoor_light(f1, Vector3(cx, 2.85, cz))
	_add_indoor_light(f2, Vector3(cx, FLOOR2_Y + 2.85, cz))


func _build_neighbor_houses() -> void:
	## 11 Varied Non-Enterable Neighbor Houses along Maple Ave & Oak Ln
	## Mix of 1-floor vs 2-floor, and raised/walkout basement vs slab-on-grade (no basement)!
	var neighbors := Node3D.new()
	neighbors.name = "NeighborHouses"
	add_child(neighbors)

	var specs: Array[Dictionary] = [
		## Along Maple Ave North side (West of Home Base)
		{"name": "Nb_MapleNW1_1F_NoBase", "pos": Vector2(-26.0, 0.0), "size": Vector2(14.0, 11.0), "floors": 1, "basement": false, "col": Color(0.68, 0.76, 0.68), "roof": Color(0.26, 0.27, 0.29), "drive_dir": Vector2(0, 1)},
		{"name": "Nb_MapleNW2_2F_Base",   "pos": Vector2(-48.0, 0.0), "size": Vector2(15.0, 12.0), "floors": 2, "basement": true,  "col": Color(0.78, 0.72, 0.64), "roof": Color(0.30, 0.25, 0.22), "drive_dir": Vector2(0, 1)},
		## Along Maple Ave South side (West of Enterable Ranch)
		{"name": "Nb_MapleSW1_2F_NoBase", "pos": Vector2(-26.0, 34.5), "size": Vector2(14.0, 12.0), "floors": 2, "basement": false, "col": Color(0.58, 0.68, 0.78), "roof": Color(0.22, 0.24, 0.28), "drive_dir": Vector2(0, -1)},
		{"name": "Nb_MapleSW2_1F_Base",   "pos": Vector2(-48.0, 34.5), "size": Vector2(15.0, 11.0), "floors": 1, "basement": true,  "col": Color(0.72, 0.44, 0.38), "roof": Color(0.26, 0.24, 0.24), "drive_dir": Vector2(0, -1)},
		## Along Maple Ave East of Oak Ln
		{"name": "Nb_MapleSE1_2F_Base",   "pos": Vector2(40.0, 34.5), "size": Vector2(15.0, 12.0), "floors": 2, "basement": true,  "col": Color(0.90, 0.88, 0.82), "roof": Color(0.18, 0.19, 0.22), "drive_dir": Vector2(0, -1)},
		{"name": "Nb_MapleSE2_1F_NoBase", "pos": Vector2(61.0, 34.5), "size": Vector2(14.0, 11.0), "floors": 1, "basement": false, "col": Color(0.84, 0.78, 0.66), "roof": Color(0.34, 0.28, 0.24), "drive_dir": Vector2(0, -1)},
		{"name": "Nb_MapleNE2_2F_Base",   "pos": Vector2(61.0, 1.0),  "size": Vector2(14.0, 12.0), "floors": 2, "basement": true,  "col": Color(0.68, 0.72, 0.60), "roof": Color(0.24, 0.25, 0.26), "drive_dir": Vector2(0, 1)},
		## Along Oak Ln North
		{"name": "Nb_OakNW_1F_NoBase",    "pos": Vector2(2.0, -25.0),  "size": Vector2(13.0, 11.0), "floors": 1, "basement": false, "col": Color(0.72, 0.78, 0.82), "roof": Color(0.28, 0.30, 0.34), "drive_dir": Vector2(1, 0)},
		{"name": "Nb_OakNE_2F_Base",      "pos": Vector2(40.0, -25.0), "size": Vector2(14.0, 12.0), "floors": 2, "basement": true,  "col": Color(0.76, 0.56, 0.44), "roof": Color(0.25, 0.22, 0.20), "drive_dir": Vector2(-1, 0)},
		## Along Oak Ln South
		{"name": "Nb_OakSW_2F_NoBase",    "pos": Vector2(2.0, 54.0),   "size": Vector2(14.0, 11.0), "floors": 2, "basement": false, "col": Color(0.88, 0.84, 0.70), "roof": Color(0.28, 0.26, 0.24), "drive_dir": Vector2(1, 0)},
		{"name": "Nb_OakSE_1F_Base",      "pos": Vector2(40.0, 54.0),  "size": Vector2(14.0, 11.0), "floors": 1, "basement": true,  "col": Color(0.74, 0.74, 0.72), "roof": Color(0.22, 0.24, 0.26), "drive_dir": Vector2(-1, 0)},
	]

	var conc_col := Color(0.52, 0.54, 0.56)
	var win_col := Color(0.22, 0.32, 0.42)
	var door_col := Color(0.38, 0.24, 0.16)
	var drive_col := Color(0.66, 0.66, 0.64)

	for sp in specs:
		var p: Vector2 = sp["pos"]
		var sz: Vector2 = sp["size"]
		var floors: int = int(sp["floors"])
		var has_base: bool = bool(sp["basement"])
		var base_h: float = 1.05 if has_base else 0.15
		var body_h: float = float(floors) * 3.1
		var siding_col: Color = sp["col"]

		## Single solid collider for the entire neighbor house footprint (keeps Jolt fast!)
		_add_box_collider_only(neighbors, sp["name"] + "_Col", Vector3(p.x, (base_h + body_h) * 0.5, p.y), Vector3(sz.x, base_h + body_h, sz.y))

		## Batched visuals: exposed foundation, egress windows, body, front door, windows, driveway, gable roof
		_queue_batch_box(Vector3(p.x, base_h * 0.5, p.y), Vector3(sz.x, base_h, sz.y), 0.0, conc_col)
		if has_base:
			for wx in [-sz.x * 0.28, sz.x * 0.28]:
				_queue_batch_box(Vector3(p.x + wx, base_h * 0.65, p.y + sz.y * 0.5 + 0.04), Vector3(1.1, 0.48, 0.06), 0.0, win_col)
				_queue_batch_box(Vector3(p.x + wx, base_h * 0.65, p.y - sz.y * 0.5 - 0.04), Vector3(1.1, 0.48, 0.06), 0.0, win_col)

		_queue_batch_box(Vector3(p.x, base_h + body_h * 0.5, p.y), Vector3(sz.x, body_h, sz.y), 0.0, siding_col)

		var d_dir: Vector2 = sp["drive_dir"]
		var front_face_offset := Vector3(d_dir.x * (sz.x * 0.5 + 0.04), 0.0, d_dir.y * (sz.y * 0.5 + 0.04))
		var is_z_front: bool = absf(d_dir.y) > 0.5
		var door_sz: Vector3 = Vector3(1.1, 2.1, 0.08) if is_z_front else Vector3(0.08, 2.1, 1.1)
		_queue_batch_box(Vector3(p.x, base_h + 1.05, p.y) + front_face_offset, door_sz, 0.0, door_col)

		for fl in range(floors):
			var wy: float = base_h + float(fl) * 3.1 + 1.65
			for sgn in [-1.0, 1.0]:
				var w_off: Vector3 = Vector3(sgn * sz.x * 0.30, 0.0, 0.0) if is_z_front else Vector3(0.0, 0.0, sgn * sz.y * 0.30)
				var w_sz: Vector3 = Vector3(1.6, 1.3, 0.06) if is_z_front else Vector3(0.06, 1.3, 1.6)
				_queue_batch_box(Vector3(p.x, wy, p.y) + front_face_offset + w_off, w_sz, 0.0, win_col)

		var drive_len: float = 7.5
		var drive_pos := Vector3(
			p.x + d_dir.x * (sz.x * 0.5 + drive_len * 0.5),
			0.004,
			p.y + d_dir.y * (sz.y * 0.5 + drive_len * 0.5)
		)
		var drive_sz: Vector3 = Vector3(3.6, 0.04, drive_len) if is_z_front else Vector3(drive_len, 0.04, 3.6)
		_queue_batch_box(drive_pos, drive_sz, 0.0, drive_col)

		var peak_h: float = 2.1 + float(floors - 1) * 0.4
		_queue_batch_roof(Vector3(p.x, base_h + body_h + peak_h * 0.5 + 0.05, p.y), sz.x + 0.8, sz.y + 0.8, peak_h, sp["roof"], is_z_front)


func _build_street_trees_lamps_and_cars() -> void:
	var props := Node3D.new()
	props.name = "StreetscapeProps"
	add_child(props)

	var trunk_col := Color(0.38, 0.27, 0.18)
	var leaf_col := Color(0.18, 0.44, 0.20)
	var leaf_alt := Color(0.24, 0.50, 0.22)
	var pole_col := Color(0.22, 0.24, 0.27)

	## Street trees along Maple Ave & Oak Ln parkways (MultiMesh visuals + lightweight colliders)
	var tree_coords: Array[Vector2] = [
		Vector2(-15.0, 10.2), Vector2(-36.0, 10.2), Vector2(-58.0, 10.2),
		Vector2(-15.0, 24.8), Vector2(-37.0, 24.8), Vector2(-58.0, 24.8),
		Vector2(31.0, 10.2), Vector2(51.0, 10.2), Vector2(31.0, 24.8), Vector2(51.0, 24.8),
		Vector2(14.0, -14.0), Vector2(14.0, -36.0), Vector2(29.0, -14.0), Vector2(29.0, -36.0),
		Vector2(14.0, 44.0), Vector2(29.0, 44.0),
	]
	for i in range(tree_coords.size()):
		var tp: Vector2 = tree_coords[i]
		var h: float = 5.4 if (i % 2 == 0) else 6.6
		_queue_batch_cyl(Vector3(tp.x, h * 0.35, tp.y), 0.26, h * 0.7, trunk_col)
		_queue_batch_cyl(Vector3(tp.x, h * 0.76, tp.y), 1.55, 2.7, leaf_col if (i % 2 == 0) else leaf_alt)
		_add_cyl_collider_only(props, "TreeCol_%d" % i, Vector3(tp.x, h * 0.45, tp.y), 0.32, h * 0.9)

	## Street lamps along both streets (shared bulb material + batched poles)
	_lamp_bulb_mat = StandardMaterial3D.new()
	_lamp_bulb_mat.albedo_color = Color(1.0, 0.92, 0.72)
	_lamp_bulb_mat.emission_enabled = true
	_lamp_bulb_mat.emission = Color(1.0, 0.88, 0.62)
	_lamp_bulb_mat.emission_energy_multiplier = 0.25
	_street_lamp_mats.append(_lamp_bulb_mat)

	var lamp_coords: Array[Vector2] = [
		Vector2(15.2, 11.4), Vector2(27.8, 23.6),
		Vector2(-16.0, 11.4), Vector2(-42.0, 23.6),
		Vector2(48.0, 11.4), Vector2(15.2, -20.0), Vector2(27.8, 46.0),
	]
	for i in range(lamp_coords.size()):
		var lp: Vector2 = lamp_coords[i]
		_queue_batch_cyl(Vector3(lp.x, 2.4, lp.y), 0.08, 4.8, pole_col)
		_add_cyl_collider_only(props, "LampCol_%d" % i, Vector3(lp.x, 2.4, lp.y), 0.12, 4.8)
		_add_visual_box(props, "LampHead_%d" % i, Vector3(lp.x, 4.85, lp.y), Vector3(0.45, 0.16, 0.45), _lamp_bulb_mat)
		if i < 4:
			var sl := OmniLight3D.new()
			sl.position = Vector3(lp.x, 4.5, lp.y)
			sl.light_color = Color(1.0, 0.88, 0.68)
			sl.light_energy = 0.0
			sl.omni_range = 14.0
			sl.shadow_enabled = false
			props.add_child(sl)
			_street_lights.append(sl)

	## Parked neighborhood cars (batched visuals + box colliders)
	_add_parked_car(props, "Car_1", Vector3(-11.0, 0.0, 14.8), 0.0, Color(0.22, 0.36, 0.56))
	_add_parked_car(props, "Car_2", Vector3(36.0, 0.0, 20.1), PI, Color(0.66, 0.20, 0.20))
	_add_parked_car(props, "Car_3", Vector3(19.0, 0.0, -8.0), PI * 0.5, Color(0.76, 0.78, 0.80))
	_add_parked_car(props, "Car_4", Vector3(-26.0, 0.0, 26.8), PI * 0.5, Color(0.24, 0.28, 0.26))


func _add_parked_car(parent: Node3D, c_name: String, pos: Vector3, rot_y: float, col: Color) -> void:
	_queue_batch_box(pos + Vector3(0.0, 0.55, 0.0), Vector3(4.3, 0.78, 1.85), rot_y, col)
	var cab_off: Vector3 = Vector3(-0.2, 1.15, 0.0).rotated(Vector3.UP, rot_y)
	_queue_batch_box(pos + cab_off, Vector3(2.2, 0.58, 1.62), rot_y, Color(0.14, 0.18, 0.22))
	var body := StaticBody3D.new()
	body.name = c_name
	body.collision_layer = HouseBuilder.MASK_SOLID_OPAQUE
	body.position = pos + Vector3(0.0, 0.65, 0.0)
	body.rotation.y = rot_y
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(4.3, 1.3, 1.85)
	cs.shape = bs
	body.add_child(cs)
	parent.add_child(body)


func _queue_batch_box(pos: Vector3, sz: Vector3, rot_y: float, col: Color) -> void:
	var b := Basis.from_euler(Vector3(0.0, rot_y, 0.0)).scaled(sz)
	_batch_box_xforms.append(Transform3D(b, pos))
	_batch_box_cols.append(col)


func _queue_batch_cyl(pos: Vector3, radius: float, height: float, col: Color) -> void:
	var b := Basis.IDENTITY.scaled(Vector3(radius, height, radius))
	_batch_cyl_xforms.append(Transform3D(b, pos))
	_batch_cyl_cols.append(col)


func _queue_batch_roof(pos: Vector3, width_x: float, depth_z: float, peak_h: float, col: Color, ridge_along_x: bool) -> void:
	var sz: Vector3 = Vector3(depth_z, peak_h, width_x) if ridge_along_x else Vector3(width_x, peak_h, depth_z)
	var rot_y: float = PI * 0.5 if ridge_along_x else 0.0
	var b := Basis.from_euler(Vector3(0.0, rot_y, 0.0)).scaled(sz)
	_batch_roof_xforms.append(Transform3D(b, pos))
	_batch_roof_cols.append(col)


func _flush_static_batches() -> void:
	var batch_mat := StandardMaterial3D.new()
	batch_mat.vertex_color_use_as_albedo = true
	batch_mat.vertex_color_is_srgb = true
	batch_mat.roughness = 0.84

	if not _batch_box_xforms.is_empty():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		var bm := BoxMesh.new()
		bm.size = Vector3.ONE
		mm.mesh = bm
		mm.instance_count = _batch_box_xforms.size()
		for i in range(_batch_box_xforms.size()):
			mm.set_instance_transform(i, _batch_box_xforms[i])
			mm.set_instance_color(i, _batch_box_cols[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "NeighborhoodBoxesMultiMesh"
		mmi.multimesh = mm
		mmi.material_override = batch_mat
		add_child(mmi)

	if not _batch_cyl_xforms.is_empty():
		var mm_c := MultiMesh.new()
		mm_c.transform_format = MultiMesh.TRANSFORM_3D
		mm_c.use_colors = true
		var cm := CylinderMesh.new()
		cm.top_radius = 1.0
		cm.bottom_radius = 1.0
		cm.height = 1.0
		cm.radial_segments = 10
		cm.rings = 1
		mm_c.mesh = cm
		mm_c.instance_count = _batch_cyl_xforms.size()
		for i in range(_batch_cyl_xforms.size()):
			mm_c.set_instance_transform(i, _batch_cyl_xforms[i])
			mm_c.set_instance_color(i, _batch_cyl_cols[i])
		var mmi_c := MultiMeshInstance3D.new()
		mmi_c.name = "NeighborhoodCylsMultiMesh"
		mmi_c.multimesh = mm_c
		mmi_c.material_override = batch_mat
		add_child(mmi_c)

	if not _batch_roof_xforms.is_empty():
		var mm_r := MultiMesh.new()
		mm_r.transform_format = MultiMesh.TRANSFORM_3D
		mm_r.use_colors = true
		var pm := PrismMesh.new()
		pm.size = Vector3.ONE
		mm_r.mesh = pm
		mm_r.instance_count = _batch_roof_xforms.size()
		for i in range(_batch_roof_xforms.size()):
			mm_r.set_instance_transform(i, _batch_roof_xforms[i])
			mm_r.set_instance_color(i, _batch_roof_cols[i])
		var mmi_r := MultiMeshInstance3D.new()
		mmi_r.name = "NeighborhoodRoofsMultiMesh"
		mmi_r.multimesh = mm_r
		mmi_r.material_override = batch_mat
		add_child(mmi_r)


func _add_box_collider_only(parent: Node3D, b_name: String, pos: Vector3, sz: Vector3) -> void:
	var body := StaticBody3D.new()
	body.name = b_name
	body.collision_layer = HouseBuilder.MASK_SOLID_OPAQUE
	body.position = pos
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = sz
	col.shape = shape
	body.add_child(col)
	parent.add_child(body)


func _add_cyl_collider_only(parent: Node3D, c_name: String, pos: Vector3, radius: float, height: float) -> void:
	var body := StaticBody3D.new()
	body.name = c_name
	body.collision_layer = HouseBuilder.MASK_SOLID_OPAQUE
	body.position = pos
	var col := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	col.shape = shape
	body.add_child(col)
	parent.add_child(body)


func _build_charging_dock_pad(parent: Node3D) -> void:
	var pad_mat := _mat(Color(0.12, 0.14, 0.18), 0.45, 0.0)
	_add_static_box(parent, "ChargingDockBase", Vector3(0.0, 0.015, 0.0), Vector3(0.75, 0.03, 0.75), pad_mat)
	_dock_ring_mat = StandardMaterial3D.new()
	_dock_ring_mat.albedo_color = Color(0.14, 0.78, 0.96)
	_dock_ring_mat.emission_enabled = true
	_dock_ring_mat.emission = Color(0.14, 0.78, 0.96)
	_dock_ring_mat.emission_energy_multiplier = 2.0
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.24
	torus.outer_radius = 0.28
	ring.mesh = torus
	ring.position = Vector3(0.0, 0.033, 0.0)
	ring.material_override = _dock_ring_mat
	parent.add_child(ring)


func _build_staircase_run(
	parent: Node3D,
	start_pos: Vector3,
	run_dir: Vector3,
	run_len: float,
	stair_w: float,
	total_rise: float
) -> void:
	var step_count: int = 14
	var step_depth: float = run_len / float(step_count)
	var step_rise: float = total_rise / float(step_count)
	var tread_mat := _mat(Color(0.62, 0.46, 0.30), 0.72, 0.0)
	var riser_mat := _mat(Color(0.46, 0.44, 0.42), 0.85, 0.0)
	var is_along_z: bool = absf(run_dir.z) > 0.5
	for i in range(step_count):
		var top_y: float = float(i + 1) * step_rise
		var p: Vector3 = start_pos + run_dir * ((float(i) + 0.5) * step_depth)
		var sz: Vector3 = Vector3(stair_w, top_y, step_depth + 0.01) if is_along_z else Vector3(step_depth + 0.01, top_y, stair_w)
		var t_sz: Vector3 = Vector3(stair_w + 0.02, 0.025, step_depth + 0.02) if is_along_z else Vector3(step_depth + 0.02, 0.025, stair_w + 0.02)
		_add_static_box(parent, "Step_%d" % i, Vector3(p.x, start_pos.y + top_y * 0.5, p.z), sz, riser_mat)
		_add_visual_box(parent, "Tread_%d" % i, Vector3(p.x, start_pos.y + top_y + 0.01, p.z), t_sz, tread_mat)


func _add_gable_roof(
	parent: Node3D,
	base_center: Vector3,
	width_x: float,
	depth_z: float,
	peak_h: float,
	color: Color,
	ridge_along_x: bool
) -> void:
	## Flat ceiling collider + clean pitched triangular prism roof mesh (1 draw call!)
	var roof_mat := _mat(color, 0.88, 0.05)
	_add_static_box(parent, "CeilingCollider", base_center + Vector3(0.0, 0.1, 0.0), Vector3(width_x - 0.6, 0.2, depth_z - 0.6), roof_mat)

	var prism := PrismMesh.new()
	if ridge_along_x:
		prism.size = Vector3(depth_z, peak_h, width_x)
	else:
		prism.size = Vector3(width_x, peak_h, depth_z)
	var mesh_inst := MeshInstance3D.new()
	mesh_inst.name = "GableRoofMesh"
	mesh_inst.mesh = prism
	mesh_inst.position = base_center + Vector3(0.0, peak_h * 0.5 + 0.12, 0.0)
	if ridge_along_x:
		mesh_inst.rotation.y = PI * 0.5
	mesh_inst.material_override = roof_mat
	parent.add_child(mesh_inst)


func _add_entry_beacon(parent: Node3D, pos: Vector3, sz: Vector3) -> void:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.18, 0.90, 0.98)
	m.emission_enabled = true
	m.emission = Color(0.18, 0.90, 0.98)
	m.emission_energy_multiplier = 1.4
	_add_visual_box(parent, "EntryBeacon", pos, sz, m)


func _add_indoor_light(parent: Node3D, pos: Vector3) -> void:
	var light := OmniLight3D.new()
	light.position = pos
	light.light_color = Color(1.0, 0.95, 0.88)
	light.light_energy = 2.0
	light.omni_range = 14.0
	light.shadow_enabled = false
	parent.add_child(light)
	_indoor_lights.append(light)


func _add_wall_with_windows(
	parent: Node3D,
	w_name: String,
	p1: Vector2,
	p2: Vector2,
	base_y: float,
	wall_mat: Material,
	windows: Array
) -> void:
	var diff: Vector2 = p2 - p1
	var total_len: float = diff.length()
	if total_len < 0.05:
		return
	var dir: Vector2 = diff / total_len
	var wall_rot_y: float = -atan2(diff.y, diff.x)

	var frame_mat := _mat(Color(0.95, 0.94, 0.92), 0.55, 0.0)
	var blind_mat := _mat(Color(0.92, 0.90, 0.86), 0.65, 0.0)
	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.58, 0.84, 0.98, 0.22)
	glass_mat.roughness = 0.08
	glass_mat.metallic = 0.15
	glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var sorted_wins: Array = windows.duplicate()
	sorted_wins.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["offset"]) < float(b["offset"]))

	var cursor: float = 0.0
	var seg_idx: int = 0

	for wi in range(sorted_wins.size()):
		var win: Dictionary = sorted_wins[wi]
		var center_off: float = float(win["offset"])
		var win_w: float = float(win["width"])
		var sill_y: float = float(win["sill_y"])
		var head_y: float = float(win["head_y"])
		var mullions: int = int(win.get("mullions", 0))
		var start_off: float = clampf(center_off - win_w * 0.5, 0.1, total_len - 0.1)
		var end_off: float = clampf(center_off + win_w * 0.5, start_off + 0.2, total_len - 0.1)

		if start_off - cursor > 0.05:
			_add_wall(parent, "%s_Pier_%d" % [w_name, seg_idx], p1 + dir * cursor, p1 + dir * start_off, base_y, wall_mat)
			seg_idx += 1

		var win_mid: Vector2 = p1 + dir * ((start_off + end_off) * 0.5)
		var actual_w: float = end_off - start_off
		var win_h: float = head_y - sill_y
		var win_root := Node3D.new()
		win_root.name = "%s_Win_%d" % [w_name, wi]
		win_root.position = Vector3(win_mid.x, base_y, win_mid.y)
		win_root.rotation.y = wall_rot_y
		parent.add_child(win_root)

		if sill_y > 0.04:
			_add_static_box(win_root, "SillWall", Vector3(0.0, sill_y * 0.5, 0.0), Vector3(actual_w, sill_y, WALL_T), wall_mat)
		var head_h: float = WALL_H - head_y
		if head_h > 0.04:
			_add_static_box(win_root, "HeaderWall", Vector3(0.0, head_y + head_h * 0.5, 0.0), Vector3(actual_w, head_h, WALL_T), wall_mat)

		var frame_t: float = 0.07
		_add_static_box(win_root, "FrameLeft", Vector3(-actual_w * 0.5 + frame_t * 0.5, sill_y + win_h * 0.5, 0.0), Vector3(frame_t, win_h, WALL_T + 0.03), frame_mat)
		_add_static_box(win_root, "FrameRight", Vector3(actual_w * 0.5 - frame_t * 0.5, sill_y + win_h * 0.5, 0.0), Vector3(frame_t, win_h, WALL_T + 0.03), frame_mat)
		_add_static_box(win_root, "FrameSill", Vector3(0.0, sill_y + 0.03, 0.0), Vector3(actual_w, 0.06, WALL_T + 0.06), frame_mat)
		_add_static_box(win_root, "FrameHead", Vector3(0.0, head_y - 0.03, 0.0), Vector3(actual_w, 0.06, WALL_T + 0.03), frame_mat)
		if mullions >= 1:
			_add_static_box(win_root, "CenterMullion", Vector3(0.0, sill_y + win_h * 0.5, 0.0), Vector3(0.055, win_h, 0.07), frame_mat)

		## Clear glass pane (Layer 1 + Layer 3)
		var glass_body := StaticBody3D.new()
		glass_body.name = "GlassPane"
		glass_body.collision_layer = HouseBuilder.MASK_GLASS_PANE
		glass_body.collision_mask = 0
		glass_body.position = Vector3(0.0, sill_y + win_h * 0.5, 0.0)
		var g_col := CollisionShape3D.new()
		var g_shape := BoxShape3D.new()
		g_shape.size = Vector3(maxf(actual_w - frame_t * 2.0, 0.1), maxf(win_h - 0.08, 0.1), 0.025)
		g_col.shape = g_shape
		glass_body.add_child(g_col)
		var g_mesh_inst := MeshInstance3D.new()
		var g_box := BoxMesh.new()
		g_box.size = g_shape.size
		g_mesh_inst.mesh = g_box
		g_mesh_inst.material_override = glass_mat
		glass_body.add_child(g_mesh_inst)
		win_root.add_child(glass_body)

		## Venetian Blinds Assembly
		var blind_w: float = maxf(actual_w - frame_t * 2.0 - 0.02, 0.1)
		var blind_z: float = 0.06
		_add_visual_box(win_root, "BlindsHeadrail", Vector3(0.0, head_y - 0.055, blind_z), Vector3(blind_w, 0.045, 0.05), frame_mat)
		var slat_count: int = 8
		var slats_mm := MultiMesh.new()
		slats_mm.transform_format = MultiMesh.TRANSFORM_3D
		var s_box := BoxMesh.new()
		s_box.size = Vector3(blind_w, (win_h / float(slat_count)) * 0.92, 0.008)
		slats_mm.mesh = s_box
		slats_mm.instance_count = slat_count
		var slats_mmi := MultiMeshInstance3D.new()
		slats_mmi.name = "BlindsSlatsMultiMesh"
		slats_mmi.multimesh = slats_mm
		slats_mmi.material_override = blind_mat
		win_root.add_child(slats_mmi)

		var closed_body := StaticBody3D.new()
		closed_body.collision_layer = 0
		closed_body.collision_mask = 0
		closed_body.position = Vector3(0.0, sill_y + win_h * 0.5, blind_z)
		var cb_col := CollisionShape3D.new()
		var cb_shape := BoxShape3D.new()
		cb_shape.size = Vector3(blind_w, win_h - 0.06, 0.025)
		cb_col.shape = cb_shape
		closed_body.add_child(cb_col)
		win_root.add_child(closed_body)

		var tilted_body := StaticBody3D.new()
		tilted_body.collision_layer = 0
		tilted_body.collision_mask = 0
		tilted_body.position = Vector3(0.0, sill_y + win_h * 0.5, blind_z)
		for k in range(4):
			var frac_x: float = (float(k) + 0.5) / 4.0 - 0.5
			var sc := CollisionShape3D.new()
			var s_shape := BoxShape3D.new()
			s_shape.size = Vector3(0.07, win_h - 0.08, 0.03)
			sc.shape = s_shape
			sc.position = Vector3(frac_x * blind_w, 0.0, 0.0)
			tilted_body.add_child(sc)
		win_root.add_child(tilted_body)

		_blind_assemblies.append({
			"slats_mm": slats_mm,
			"blind_z": blind_z,
			"closed_body": closed_body,
			"tilted_body": tilted_body,
			"top_y": head_y - 0.04,
			"bot_y": sill_y + 0.04,
		})
		cursor = end_off

	if total_len - cursor > 0.05:
		_add_wall(parent, "%s_Pier_%d" % [w_name, seg_idx], p1 + dir * cursor, p2, base_y, wall_mat)


func _mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


func _add_wall(parent: Node3D, w_name: String, p1: Vector2, p2: Vector2, base_y: float, mat: Material) -> void:
	var mid: Vector2 = (p1 + p2) * 0.5
	var diff: Vector2 = p2 - p1
	var length: float = diff.length()
	if length < 0.05:
		return
	var angle: float = atan2(diff.y, diff.x)
	var body := StaticBody3D.new()
	body.name = w_name
	body.collision_layer = HouseBuilder.MASK_SOLID_OPAQUE
	body.position = Vector3(mid.x, base_y + WALL_H * 0.5, mid.y)
	body.rotation.y = -angle

	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(length, WALL_H, WALL_T)
	col.shape = shape
	body.add_child(col)

	var mesh_inst := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(length, WALL_H, WALL_T)
	mesh_inst.mesh = box
	mesh_inst.material_override = mat
	body.add_child(mesh_inst)
	parent.add_child(body)


func _add_static_box(parent: Node3D, b_name: String, pos: Vector3, sz: Vector3, mat: Material) -> void:
	var body := StaticBody3D.new()
	body.name = b_name
	body.collision_layer = HouseBuilder.MASK_SOLID_OPAQUE
	body.position = pos

	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = sz
	col.shape = shape
	body.add_child(col)

	var mesh_inst := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = sz
	mesh_inst.mesh = box
	mesh_inst.material_override = mat
	body.add_child(mesh_inst)
	parent.add_child(body)


func _add_static_cylinder(parent: Node3D, c_name: String, pos: Vector3, radius: float, height: float, mat: Material) -> void:
	var body := StaticBody3D.new()
	body.name = c_name
	body.collision_layer = HouseBuilder.MASK_SOLID_OPAQUE
	body.position = pos

	var col := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	col.shape = shape
	body.add_child(col)

	var mesh_inst := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = height
	mesh_inst.mesh = cyl
	mesh_inst.material_override = mat
	body.add_child(mesh_inst)
	parent.add_child(body)


func _add_visual_box(parent: Node3D, v_name: String, pos: Vector3, sz: Vector3, mat: Material) -> void:
	var mesh_inst := MeshInstance3D.new()
	mesh_inst.name = v_name
	var box := BoxMesh.new()
	box.size = sz
	mesh_inst.mesh = box
	mesh_inst.position = pos
	mesh_inst.material_override = mat
	parent.add_child(mesh_inst)


func _bake_enterable_and_street_geometry() -> void:
	## 1. Bake each Floor-2 cutaway subtree into its own local MultiMesh so cutaway toggling hides Floor 2 cleanly
	for f2_node in _cutaway_f2_groups:
		_bake_local_opaque_boxes(f2_node, "%s_BoxesMultiMesh" % f2_node.name)

	## 2. Harvest all other opaque static boxes & cylinders (streets, F1 walls, furniture, stairs)
	##    into the global NeighborhoodBoxesMultiMesh / NeighborhoodCylsMultiMesh batches!
	var skip_set: Dictionary = {}
	for n in _cutaway_f2_groups:
		skip_set[n] = true
	for r in _cutaway_roofs:
		skip_set[r] = true

	var to_remove: Array[MeshInstance3D] = []
	var stack: Array[Node] = [self]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if skip_set.has(cur):
			continue
		for child in cur.get_children():
			stack.append(child)
		if not (cur is MeshInstance3D):
			continue
		var mi := cur as MeshInstance3D
		var mat := mi.material_override as StandardMaterial3D
		if mat == null:
			continue
		if mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or mat.emission_enabled:
			continue
		if not (mi.mesh is BoxMesh or mi.mesh is CylinderMesh):
			continue

		var rel_xform := Transform3D.IDENTITY
		var p: Node = mi
		while p != null and p != self:
			if p is Node3D:
				rel_xform = (p as Node3D).transform * rel_xform
			p = p.get_parent()

		if mi.mesh is BoxMesh:
			var bm := mi.mesh as BoxMesh
			_batch_box_xforms.append(rel_xform * Transform3D(Basis.from_scale(bm.size), Vector3.ZERO))
			_batch_box_cols.append(mat.albedo_color)
			to_remove.append(mi)
		elif mi.mesh is CylinderMesh:
			var cm := mi.mesh as CylinderMesh
			if is_equal_approx(cm.top_radius, cm.bottom_radius):
				_batch_cyl_xforms.append(rel_xform * Transform3D(Basis.from_scale(Vector3(cm.top_radius, cm.height, cm.top_radius)), Vector3.ZERO))
				_batch_cyl_cols.append(mat.albedo_color)
				to_remove.append(mi)

	for mi in to_remove:
		if mi.get_parent() != null:
			mi.get_parent().remove_child(mi)
		mi.free()


func _bake_local_opaque_boxes(root: Node3D, batch_name: String) -> void:
	var box_xforms: Array[Transform3D] = []
	var box_cols: Array[Color] = []
	var to_remove: Array[MeshInstance3D] = []
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for child in cur.get_children():
			stack.append(child)
		if not (cur is MeshInstance3D):
			continue
		var mi := cur as MeshInstance3D
		if not (mi.mesh is BoxMesh):
			continue
		var mat := mi.material_override as StandardMaterial3D
		if mat == null or mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or mat.emission_enabled:
			continue

		var rel_xform := Transform3D.IDENTITY
		var p: Node = mi
		while p != null and p != root:
			if p is Node3D:
				rel_xform = (p as Node3D).transform * rel_xform
			p = p.get_parent()
		var bm := mi.mesh as BoxMesh
		box_xforms.append(rel_xform * Transform3D(Basis.from_scale(bm.size), Vector3.ZERO))
		box_cols.append(mat.albedo_color)
		to_remove.append(mi)

	for mi in to_remove:
		if mi.get_parent() != null:
			mi.get_parent().remove_child(mi)
		mi.free()

	if not box_xforms.is_empty():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		var unit_box := BoxMesh.new()
		unit_box.size = Vector3.ONE
		mm.mesh = unit_box
		mm.instance_count = box_xforms.size()
		for i in range(box_xforms.size()):
			mm.set_instance_transform(i, box_xforms[i])
			mm.set_instance_color(i, box_cols[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = batch_name
		mmi.multimesh = mm
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
		mat.roughness = 0.80
		mmi.material_override = mat
		root.add_child(mmi)
