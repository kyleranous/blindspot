class_name NeighborhoodBuilder
extends Node3D
## Two-street residential neighborhood (Maple Ave + Oak Ln) showcasing all 5 reusable
## `.tres` house templates as fully enterable `ModularHouseInstance` buildings
## (Home Base 2F+Basement, Ranch 1F, Colonial 2F, Cedar Cottage 1F+Basement, Urban Townhouse 2F),
## plus 9 varied neighbor homes, interactive blinds/glass panes, driveways, street trees, lamps, and parked cars.

var blinds_state: HouseBuilder.BlindsState = HouseBuilder.BlindsState.OPEN

var _world_env: WorldEnvironment
var _sun_light: DirectionalLight3D
var _street_lamp_mats: Array[StandardMaterial3D] = []
var _street_lights: Array[OmniLight3D] = []
var _modular_houses: Array[ModularHouseInstance] = []

## MultiMesh static geometry batches (collapses streets, lot props & neighbor meshes into 3 draw calls)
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
	_build_enterable_template_houses()
	_build_neighbor_houses()
	_build_street_trees_lamps_and_cars()
	_bake_street_and_lot_geometry()
	_flush_static_batches()
	set_blinds_state(HouseBuilder.BlindsState.OPEN)
	set_dark_basement_mode(false)


func get_modular_houses() -> Array[ModularHouseInstance]:
	return _modular_houses


func set_dark_basement_mode(dark: bool) -> void:
	for mh in _modular_houses:
		mh.set_dark_mode(dark)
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
	for mh in _modular_houses:
		mh.set_blinds_state(new_state)


func get_blinds_state_name() -> String:
	match blinds_state:
		HouseBuilder.BlindsState.OPEN: return "Open"
		HouseBuilder.BlindsState.TILTED: return "Tilted"
		HouseBuilder.BlindsState.CLOSED: return "Closed"
	return "Open"


func set_cutaway_mode(cutaway_enabled: bool, focus_floor: int) -> void:
	for mh in _modular_houses:
		mh.set_cutaway_mode(cutaway_enabled, focus_floor)


func set_dock_charging_active(charging: bool) -> void:
	for mh in _modular_houses:
		mh.set_dock_charging_active(charging)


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
	var sx: float = -74.0
	while sx < 78.0:
		if sx < 15.5 or sx > 27.5:
			_emit_quad_xz(stripe_mesh, Vector2(sx, 17.5), Vector2(3.2, 0.22), 0.012, yellow)
		sx += 6.5
	var sz: float = -50.0
	while sz < 70.0:
		if sz < 11.5 or sz > 23.5:
			_emit_quad_xz(stripe_mesh, Vector2(21.5, sz), Vector2(0.22, 3.2), 0.012, yellow)
		sz += 6.5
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


func _build_enterable_template_houses() -> void:
	## Instantiate all 5 reusable `.tres` house templates cleanly onto neighborhood lots!
	var lots: Array[Dictionary] = [
		{
			"name": "EnterableHouse1_HomeBase_2F_Basement",
			"template_path": HouseTemplateLibrary.HOME_BASE_2F_BASEMENT,
			"pos": Vector3(0.0, 0.0, 0.0),
			"yaw": 0.0,
		},
		{
			"name": "EnterableHouse2_Ranch_1F_NoBasement",
			"template_path": HouseTemplateLibrary.RANCH_1F_NOBASEMENT,
			"pos": Vector3(-2.0, 0.0, 34.5),
			"yaw": 0.0,
		},
		{
			"name": "EnterableHouse3_Colonial_2F_NoBasement",
			"template_path": HouseTemplateLibrary.COLONIAL_2F_NOBASEMENT,
			"pos": Vector3(40.0, 0.0, 1.0),
			"yaw": 0.0,
		},
		{
			"name": "EnterableHouse4_Cottage_1F_Basement",
			"template_path": HouseTemplateLibrary.COTTAGE_1F_BASEMENT,
			"pos": Vector3(-26.0, 0.0, 0.0),
			"yaw": 0.0,
		},
		{
			"name": "EnterableHouse5_Townhouse_2F_Narrow",
			"template_path": HouseTemplateLibrary.TOWNHOUSE_2F_NARROW,
			"pos": Vector3(40.0, 0.0, 34.5),
			"yaw": PI,
		},
		{
			"name": "EnterableHouse6_SplitLevel",
			"template_path": HouseTemplateLibrary.SPLIT_LEVEL,
			"pos": Vector3(-26.0, 0.0, 34.5),
			"yaw": PI,
		},
		{
			"name": "EnterableHouse7_GarageWarehouse",
			"template_path": HouseTemplateLibrary.GARAGE_WAREHOUSE,
			"pos": Vector3(42.0, 0.0, -25.0),
			"yaw": 0.0,
		},
		{
			"name": "EnterableHouse8_LShapedRanch",
			"template_path": HouseTemplateLibrary.L_SHAPED_RANCH,
			"pos": Vector3(61.0, 0.0, 0.5),
			"yaw": 0.0,
		},
	]

	for lot in lots:
		var cfg := HouseTemplateLibrary.load_template(str(lot["template_path"]))
		if cfg == null:
			push_error("NeighborhoodBuilder: failed to load house template: %s" % str(lot["template_path"]))
			continue
		var inst := ModularHouseInstance.new()
		inst.name = str(lot["name"])
		inst.position = lot["pos"]
		inst.rotation.y = float(lot["yaw"])
		add_child(inst)
		inst.build_from_template(cfg)
		_modular_houses.append(inst)

	## Lot Driveways & Ranch Backyard Fence (batched into NeighborhoodBoxesMultiMesh)
	var lot_props := Node3D.new()
	lot_props.name = "LotProps"
	add_child(lot_props)

	var drive_mat := _mat(Color(0.66, 0.66, 0.64), 0.90, 0.0)
	var fence_mat := _mat(Color(0.54, 0.42, 0.28), 0.88, 0.0)

	## House 1 Home Base driveway -> Maple Ave
	_add_visual_box(lot_props, "H1_Driveway", Vector3(2.1, 0.004, 10.65), Vector3(4.2, 0.04, 5.5), drive_mat)
	## House 2 Ranch driveway -> Maple Ave + backyard fence
	_add_visual_box(lot_props, "H2_Driveway", Vector3(-2.0, 0.004, 25.3), Vector3(3.8, 0.04, 7.2), drive_mat)
	_add_static_box(lot_props, "H2_Fence_W", Vector3(-11.2, 0.95, 44.5), Vector3(0.16, 1.9, 9.0), fence_mat)
	_add_static_box(lot_props, "H2_Fence_E", Vector3(7.2, 0.95, 44.5), Vector3(0.16, 1.9, 9.0), fence_mat)
	_add_static_box(lot_props, "H2_Fence_S", Vector3(-2.0, 0.95, 49.0), Vector3(18.6, 1.9, 0.16), fence_mat)
	## House 3 Colonial driveway -> Oak Ln
	_add_visual_box(lot_props, "H3_Driveway", Vector3(29.2, 0.004, 1.0), Vector3(7.4, 0.04, 3.8), drive_mat)
	## House 4 Cedar Cottage walkout driveway -> Maple Ave (door at x=-28.5, z=5.0)
	_add_visual_box(lot_props, "H4_Driveway", Vector3(-28.5, 0.004, 9.15), Vector3(3.8, 0.04, 8.3), drive_mat)
	## House 5 Urban Townhouse front driveway -> Maple Ave (rotated 180 deg, door at x=42.0, z=27.5)
	_add_visual_box(lot_props, "H5_Driveway", Vector3(42.0, 0.004, 24.6), Vector3(3.6, 0.04, 5.8), drive_mat)
	## House 6 Split-Level walkout driveway -> Maple Ave (rotated 180 deg, door at x=-28.4, z=29.0)
	_add_visual_box(lot_props, "H6_Driveway", Vector3(-28.4, 0.004, 25.35), Vector3(3.8, 0.04, 7.3), drive_mat)
	## House 7 High-Bay Garage / Warehouse wide apron -> Oak Ln (bay door at x=33.0, z=-25.0)
	_add_visual_box(lot_props, "H7_WarehouseApron", Vector3(29.25, 0.004, -25.0), Vector3(7.5, 0.04, 6.2), drive_mat)
	## House 8 L-Shaped Courtyard Ranch front driveway -> Maple Ave (door at x=57.0, z=8.0)
	_add_visual_box(lot_props, "H8_Driveway", Vector3(57.0, 0.004, 10.65), Vector3(3.8, 0.04, 5.5), drive_mat)


func _build_neighbor_houses() -> void:
	## 6 Varied Non-Enterable Neighbor Houses along Maple Ave & Oak Ln
	## (Remaining 8 lots are occupied by all 8 enterable `.tres` ModularHouseInstance archetypes!)
	var neighbors := Node3D.new()
	neighbors.name = "NeighborHouses"
	add_child(neighbors)

	var specs: Array[Dictionary] = [
		## Along Maple Ave North side (West of Cedar Cottage)
		{"name": "Nb_MapleNW2_2F_Base",   "pos": Vector2(-48.0, 0.0), "size": Vector2(15.0, 12.0), "floors": 2, "basement": true,  "col": Color(0.78, 0.72, 0.64), "roof": Color(0.30, 0.25, 0.22), "drive_dir": Vector2(0, 1)},
		## Along Maple Ave South side (West of Split-Level)
		{"name": "Nb_MapleSW2_1F_Base",   "pos": Vector2(-48.0, 34.5), "size": Vector2(15.0, 11.0), "floors": 1, "basement": true,  "col": Color(0.72, 0.44, 0.38), "roof": Color(0.26, 0.24, 0.24), "drive_dir": Vector2(0, -1)},
		## Along Maple Ave East of Oak Ln (East of Townhouse)
		{"name": "Nb_MapleSE2_1F_NoBase", "pos": Vector2(61.0, 34.5), "size": Vector2(14.0, 11.0), "floors": 1, "basement": false, "col": Color(0.84, 0.78, 0.66), "roof": Color(0.34, 0.28, 0.24), "drive_dir": Vector2(0, -1)},
		## Along Oak Ln North
		{"name": "Nb_OakNW_1F_NoBase",    "pos": Vector2(2.0, -25.0),  "size": Vector2(13.0, 11.0), "floors": 1, "basement": false, "col": Color(0.72, 0.78, 0.82), "roof": Color(0.28, 0.30, 0.34), "drive_dir": Vector2(1, 0)},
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

		_add_box_collider_only(neighbors, sp["name"] + "_Col", Vector3(p.x, (base_h + body_h) * 0.5, p.y), Vector3(sz.x, base_h + body_h, sz.y))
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

	_add_parked_car(props, "Car_1", Vector3(-11.0, 0.0, 14.8), 0.0, Color(0.22, 0.36, 0.56))
	_add_parked_car(props, "Car_2", Vector3(36.0, 0.0, 20.1), PI, Color(0.66, 0.20, 0.20))
	_add_parked_car(props, "Car_3", Vector3(19.0, 0.0, -8.0), PI * 0.5, Color(0.76, 0.78, 0.80))
	_add_parked_car(props, "Car_4", Vector3(-35.0, 0.0, 20.1), PI, Color(0.24, 0.28, 0.26))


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


func _bake_street_and_lot_geometry() -> void:
	## Harvest opaque static boxes & cylinders from StreetsAndTerrain & LotProps
	## into the global MultiMesh batches (ModularHouseInstance homes bake their own per-floor batches).
	var skip_set: Dictionary = {}
	for mh in _modular_houses:
		skip_set[mh] = true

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
		if mat == null or mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or mat.emission_enabled:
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


func _mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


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


func _add_visual_box(parent: Node3D, v_name: String, pos: Vector3, sz: Vector3, mat: Material) -> void:
	var mesh_inst := MeshInstance3D.new()
	mesh_inst.name = v_name
	var box := BoxMesh.new()
	box.size = sz
	mesh_inst.mesh = box
	mesh_inst.position = pos
	mesh_inst.material_override = mat
	parent.add_child(mesh_inst)
