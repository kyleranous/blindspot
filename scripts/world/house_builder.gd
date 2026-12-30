class_name HouseBuilder
extends Node3D
## Procedural 2-floor Milestone 1 residential house recon environment with real window cutouts,
## physical glass panes (Layer 1+3: drone collides, LiDAR transmits), interactive Venetian blinds
## (Open / Tilted / Closed), 14-step open staircase, and exterior yard scenery.

enum BlindsState {
	OPEN,   ## Raised above scan plane -> clear glass, LiDAR shoots straight outside
	TILTED, ## Lowered with horizontal open slats -> partial cord/slat hits + rays leaking outside
	CLOSED, ## Lowered and shut flat -> opaque to LiDAR, clean solid room boundary
}

const LAYER_PHYSICAL: int = 1
const LAYER_LIDAR_OPAQUE: int = 2
const LAYER_GLASS: int = 4
const MASK_SOLID_OPAQUE: int = LAYER_PHYSICAL | LAYER_LIDAR_OPAQUE ## 3: drone + LiDAR hit
const MASK_GLASS_PANE: int = LAYER_PHYSICAL | LAYER_GLASS          ## 5: drone hits, LiDAR transmits

const FLOOR_W: float = 20.0
const FLOOR_D: float = 16.0
const WALL_H: float = 3.2
const WALL_T: float = 0.25
const SLAB_T: float = 0.25
const FLOOR1_Y: float = 0.0
const FLOOR2_Y: float = WALL_H + SLAB_T ## 3.45 m
const ROOF_Y: float = FLOOR2_Y + WALL_H ## 6.65 m

## Stairwell navigation landmarks (shared with AutonomyNavigator)
const STAIR_X: float = 8.6
const STAIR_BOTTOM_Z: float = 5.7
const STAIR_RUN_START_Z: float = 4.55
const STAIR_RUN_END_Z: float = -0.35
const STAIR_TOP_Z: float = -1.8

var blinds_state: BlindsState = BlindsState.OPEN

var _exterior_root: Node3D
var _floor1_root: Node3D
var _stairs_root: Node3D
var _floor2_root: Node3D
var _floor1_lights: Array[OmniLight3D] = []
var _floor2_lights: Array[OmniLight3D] = []
var _sun_light: DirectionalLight3D
var _roof_mesh: MeshInstance3D
var _world_env: WorldEnvironment
var _dock_ring_mat: StandardMaterial3D
var _blind_assemblies: Array[Dictionary] = []
var _dark_mode: bool = false


func _ready() -> void:
	_exterior_root = Node3D.new()
	_exterior_root.name = "ExteriorYard"
	add_child(_exterior_root)

	_floor1_root = Node3D.new()
	_floor1_root.name = "Floor1_Basement"
	add_child(_floor1_root)

	_stairs_root = Node3D.new()
	_stairs_root.name = "Stairwell"
	add_child(_stairs_root)

	_floor2_root = Node3D.new()
	_floor2_root.name = "Floor2_MainLiving"
	add_child(_floor2_root)

	_build_environment()
	_build_exterior_yard()
	_build_floor1_slab_and_grid()
	_build_charging_dock_pad()
	_build_floor1_walls_and_obstacles()
	_build_staircase()
	_build_floor2_slab_walls_and_furniture()
	_build_roof()
	_build_lights()
	_bake_opaque_geometry(_exterior_root, "ExteriorBatch")
	_bake_opaque_geometry(_floor1_root, "Floor1Batch")
	_bake_opaque_geometry(_stairs_root, "StairsBatch")
	_bake_opaque_geometry(_floor2_root, "Floor2Batch")
	set_blinds_state(BlindsState.OPEN)
	set_dark_basement_mode(false)


func set_dark_basement_mode(dark: bool) -> void:
	_dark_mode = dark
	for light in _floor1_lights:
		light.light_energy = 0.14 if dark else 2.2
	for light in _floor2_lights:
		light.light_energy = 0.25 if dark else 2.4
	if _sun_light != null:
		_sun_light.light_energy = 0.05 if dark else 0.75
	if _world_env != null and _world_env.environment != null:
		_world_env.environment.ambient_light_energy = 0.06 if dark else 0.52
		_world_env.environment.background_color = Color(0.03, 0.04, 0.07) if dark else Color(0.46, 0.64, 0.84)


func set_blinds_state(new_state: BlindsState) -> void:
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
			BlindsState.OPEN:
				## Raised bundle at top header (above drone LiDAR height)
				var rot_open := Basis(Vector3.RIGHT, deg_to_rad(82.0))
				for i in range(count):
					var sy: float = top_y - 0.04 - float(i) * 0.012
					slats_mm.set_instance_transform(i, Transform3D(rot_open, Vector3(0.0, sy, blind_z)))
				closed_body.collision_layer = 0
				tilted_body.collision_layer = 0

			BlindsState.TILTED:
				## Lowered across full window with horizontal open slats (~78 deg tilt)
				## Partial cord/slat strips on LiDAR-only layer create authentic speckled returns
				var rot_tilt := Basis(Vector3.RIGHT, deg_to_rad(78.0))
				for i in range(count):
					var frac: float = (float(i) + 0.5) / float(count)
					var sy: float = lerpf(top_y - 0.08, bot_y + 0.06, frac)
					slats_mm.set_instance_transform(i, Transform3D(rot_tilt, Vector3(0.0, sy, blind_z)))
				closed_body.collision_layer = 0
				tilted_body.collision_layer = LAYER_LIDAR_OPAQUE

			BlindsState.CLOSED:
				## Lowered & shut vertical -> fully opaque to LiDAR
				for i in range(count):
					var frac: float = (float(i) + 0.5) / float(count)
					var sy: float = lerpf(top_y - 0.08, bot_y + 0.06, frac)
					slats_mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(0.0, sy, blind_z)))
				closed_body.collision_layer = MASK_SOLID_OPAQUE
				tilted_body.collision_layer = 0


func get_blinds_state_name() -> String:
	match blinds_state:
		BlindsState.OPEN: return "Open"
		BlindsState.TILTED: return "Tilted"
		BlindsState.CLOSED: return "Closed"
	return "Open"


func set_cutaway_mode(cutaway_enabled: bool, focus_floor: int) -> void:
	if _roof_mesh != null:
		_roof_mesh.visible = not cutaway_enabled
	if _floor2_root != null:
		_set_visuals_visible(_floor2_root, (not cutaway_enabled) or (focus_floor >= 1))


func _set_visuals_visible(root_node: Node, vis: bool) -> void:
	for child in root_node.get_children():
		if child is MeshInstance3D or child is MultiMeshInstance3D:
			child.visible = vis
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
	env.background_color = Color(0.46, 0.64, 0.84)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.80, 0.84, 0.90)
	env.ambient_light_energy = 0.52
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.ssao_enabled = false
	_world_env.environment = env
	add_child(_world_env)

	_sun_light = DirectionalLight3D.new()
	_sun_light.name = "OutdoorSun"
	_sun_light.rotation_degrees = Vector3(-42.0, 35.0, 0.0)
	_sun_light.light_color = Color(1.0, 0.97, 0.90)
	_sun_light.light_energy = 0.75
	_sun_light.shadow_enabled = false
	add_child(_sun_light)


func _build_exterior_yard() -> void:
	## Exterior lawn, wooden backyard perimeter fence (~4.5m outside house), and tall trees
	## so LiDAR rays penetrating clear windows hit real outdoor landmarks!
	var grass_mat := _mat(Color(0.26, 0.46, 0.24), 0.95, 0.0)
	var fence_mat := _mat(Color(0.54, 0.41, 0.28), 0.88, 0.0)
	var trunk_mat := _mat(Color(0.38, 0.27, 0.18), 0.92, 0.0)
	var leaf_mat := _mat(Color(0.18, 0.42, 0.20), 0.85, 0.0)

	_add_static_box(_exterior_root, "YardGround", Vector3(0.0, -0.35, 0.0), Vector3(48.0, 0.2, 44.0), grass_mat)

	## Backyard fence ~4.5m outside house walls (within 10m LiDAR range!)
	var fx: float = 14.5
	var fz: float = 12.5
	var fh: float = 2.2
	_add_static_box(_exterior_root, "Fence_North", Vector3(0.0, fh * 0.5, -fz), Vector3(fx * 2.0, fh, 0.18), fence_mat)
	_add_static_box(_exterior_root, "Fence_South", Vector3(0.0, fh * 0.5, fz), Vector3(fx * 2.0, fh, 0.18), fence_mat)
	_add_static_box(_exterior_root, "Fence_West", Vector3(-fx, fh * 0.5, 0.0), Vector3(0.18, fh, fz * 2.0), fence_mat)
	_add_static_box(_exterior_root, "Fence_East", Vector3(fx, fh * 0.5, 0.0), Vector3(0.18, fh, fz * 2.0), fence_mat)

	## Exterior trees positioned outside Floor 1 & Floor 2 windows (tall enough to hit Floor 2 LiDAR!)
	var tree_positions: Array[Vector2] = [
		Vector2(2.6, 10.6),     # Outside F1 South Walkout Glass Door & F2 Office window
		Vector2(-6.5, 10.8),    # Outside F2 Bedroom window
		Vector2(1.2, -10.8),    # Outside F1 Egress & F2 Living Room North window
		Vector2(-7.2, -10.6),   # Outside F2 Kitchen North window
		Vector2(12.8, -4.4),    # Outside F2 East Stair Gallery window
		Vector2(-12.6, -4.0),   # Outside F2 West Kitchen window
	]
	for i in range(tree_positions.size()):
		var tp: Vector2 = tree_positions[i]
		_add_static_cylinder(_exterior_root, "TreeTrunk_%d" % i, Vector3(tp.x, 2.6, tp.y), 0.28, 5.2, trunk_mat)
		_add_static_cylinder(_exterior_root, "TreeCanopy_%d" % i, Vector3(tp.x, 5.1, tp.y), 1.35, 2.8, leaf_mat)


func _build_floor1_slab_and_grid() -> void:
	var floor_mat := _mat(Color(0.32, 0.34, 0.36), 0.92, 0.0)
	_add_static_box(_floor1_root, "Floor1Slab", Vector3(0.0, -0.15, 0.0), Vector3(FLOOR_W, 0.3, FLOOR_D), floor_mat)
	_add_floor_grid(_floor1_root, "Floor1GridLines", 0.004, Color(0.45, 0.49, 0.54, 0.65))


func _add_floor_grid(parent: Node3D, g_name: String, y_height: float, color: Color) -> void:
	var grid_mesh := ImmediateMesh.new()
	grid_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	var half_w: float = FLOOR_W * 0.5 - 0.2
	var half_d: float = FLOOR_D * 0.5 - 0.2
	for x in range(-9, 10, 2):
		grid_mesh.surface_add_vertex(Vector3(float(x), y_height, -half_d))
		grid_mesh.surface_add_vertex(Vector3(float(x), y_height, half_d))
	for z in range(-7, 8, 2):
		grid_mesh.surface_add_vertex(Vector3(-half_w, y_height, float(z)))
		grid_mesh.surface_add_vertex(Vector3(half_w, y_height, float(z)))
	grid_mesh.surface_end()
	var grid_inst := MeshInstance3D.new()
	grid_inst.name = g_name
	grid_inst.mesh = grid_mesh
	var grid_mat := StandardMaterial3D.new()
	grid_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	grid_mat.albedo_color = color
	grid_inst.material_override = grid_mat
	parent.add_child(grid_inst)


func _build_charging_dock_pad() -> void:
	var pad_mat := _mat(Color(0.12, 0.14, 0.18), 0.45, 0.0)
	_add_static_box(_floor1_root, "ChargingDockBase", Vector3(0.0, 0.015, 0.0), Vector3(0.75, 0.03, 0.75), pad_mat)

	_dock_ring_mat = StandardMaterial3D.new()
	_dock_ring_mat.albedo_color = Color(0.14, 0.78, 0.96)
	_dock_ring_mat.emission_enabled = true
	_dock_ring_mat.emission = Color(0.14, 0.78, 0.96)
	_dock_ring_mat.emission_energy_multiplier = 2.0

	var ring := MeshInstance3D.new()
	ring.name = "DockFiducialRing"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.24
	torus.outer_radius = 0.28
	ring.mesh = torus
	ring.position = Vector3(0.0, 0.033, 0.0)
	ring.material_override = _dock_ring_mat
	_floor1_root.add_child(ring)

	_add_visual_box(_floor1_root, "DockCrossX", Vector3(0.0, 0.033, 0.0), Vector3(0.32, 0.004, 0.03), _dock_ring_mat)
	_add_visual_box(_floor1_root, "DockCrossZ", Vector3(0.0, 0.033, 0.0), Vector3(0.03, 0.004, 0.32), _dock_ring_mat)


func _build_floor1_walls_and_obstacles() -> void:
	var outer_mat := _mat(Color(0.52, 0.54, 0.56), 0.88, 0.0)
	var inner_mat := _mat(Color(0.68, 0.65, 0.59), 0.82, 0.0)

	var half_w: float = FLOOR_W * 0.5
	var half_d: float = FLOOR_D * 0.5

	## Perimeter Concrete Walls (Floor 1) with Walkout Glass Patio Door (South) + Egress Window (North)
	## North wall goes (-10,-8) -> (+10,-8), length 20m: x = +1.6 => offset = 11.6m
	_add_wall_with_windows(_floor1_root, "F1_Wall_North", Vector2(-half_w, -half_d), Vector2(half_w, -half_d), FLOOR1_Y, outer_mat, [
		{"offset": 11.6, "width": 1.8, "sill_y": 0.90, "head_y": 2.25, "mullions": 0},
	])
	## South wall goes (-10,+8) -> (+10,+8), length 20m: x = +2.7 => offset = 12.7m (Walkout glass patio window!)
	_add_wall_with_windows(_floor1_root, "F1_Wall_South", Vector2(-half_w, half_d), Vector2(half_w, half_d), FLOOR1_Y, outer_mat, [
		{"offset": 12.7, "width": 2.2, "sill_y": 0.10, "head_y": 2.35, "mullions": 1},
	])
	_add_wall(_floor1_root, "F1_Wall_West", Vector2(-half_w, -half_d), Vector2(-half_w, half_d), FLOOR1_Y, outer_mat)
	_add_wall(_floor1_root, "F1_Wall_East", Vector2(half_w, -half_d), Vector2(half_w, half_d), FLOOR1_Y, outer_mat)

	## Interior Partitions (Floor 1)
	_add_wall(_floor1_root, "F1_Part_North_A", Vector2(-10.0, -3.0), Vector2(-6.8, -3.0), FLOOR1_Y, inner_mat)
	_add_wall(_floor1_root, "F1_Part_North_B", Vector2(-4.8, -3.0), Vector2(1.2, -3.0), FLOOR1_Y, inner_mat)
	_add_wall(_floor1_root, "F1_Part_North_C", Vector2(3.2, -3.0), Vector2(4.2, -3.0), FLOOR1_Y, inner_mat)

	_add_wall(_floor1_root, "F1_Part_NW_NE_A", Vector2(-1.8, -8.0), Vector2(-1.8, -6.6), FLOOR1_Y, inner_mat)
	_add_wall(_floor1_root, "F1_Part_NW_NE_B", Vector2(-1.8, -4.8), Vector2(-1.8, -3.0), FLOOR1_Y, inner_mat)

	_add_wall(_floor1_root, "F1_Part_West_A", Vector2(-5.0, -3.0), Vector2(-5.0, 0.5), FLOOR1_Y, inner_mat)
	_add_wall(_floor1_root, "F1_Part_West_B", Vector2(-5.0, 2.5), Vector2(-5.0, 8.0), FLOOR1_Y, inner_mat)

	_add_wall(_floor1_root, "F1_Part_East_A", Vector2(4.2, -8.0), Vector2(4.2, -6.2), FLOOR1_Y, inner_mat)
	_add_wall(_floor1_root, "F1_Part_East_B", Vector2(4.2, -4.2), Vector2(4.2, -1.2), FLOOR1_Y, inner_mat)
	_add_wall(_floor1_root, "F1_Part_East_C", Vector2(4.2, 1.0), Vector2(4.2, 4.6), FLOOR1_Y, inner_mat)
	_add_wall(_floor1_root, "F1_Part_East_D", Vector2(4.2, 6.8), Vector2(4.2, 8.0), FLOOR1_Y, inner_mat)

	## Basement Obstacles & Equipment
	var pillar_mat := _mat(Color(0.28, 0.30, 0.34), 0.5, 0.5)
	var wood_mat := _mat(Color(0.56, 0.40, 0.26), 0.8, 0.0)
	var metal_mat := _mat(Color(0.62, 0.68, 0.72), 0.38, 0.4)
	var crate_mat := _mat(Color(0.66, 0.53, 0.35), 0.88, 0.0)
	var accent_mat := _mat(Color(0.24, 0.42, 0.58), 0.75, 0.0)

	_add_static_box(_floor1_root, "SupportPillar_1", Vector3(-2.4, WALL_H * 0.5, 3.2), Vector3(0.35, WALL_H, 0.35), pillar_mat)
	_add_static_box(_floor1_root, "SupportPillar_2", Vector3(2.1, WALL_H * 0.5, 3.2), Vector3(0.35, WALL_H, 0.35), pillar_mat)
	_add_static_box(_floor1_root, "SouthWorkbench", Vector3(-1.2, 0.48, 7.2), Vector3(3.0, 0.96, 0.85), wood_mat)

	_add_static_cylinder(_floor1_root, "WaterHeater", Vector3(-8.6, 0.95, -6.8), 0.38, 1.9, metal_mat)
	_add_static_box(_floor1_root, "FurnaceUnit", Vector3(-6.4, 0.90, -7.1), Vector3(1.1, 1.8, 0.85), metal_mat)

	_add_static_box(_floor1_root, "WorkshopTable", Vector3(1.4, 0.46, -7.1), Vector3(2.4, 0.92, 0.85), wood_mat)
	_add_static_box(_floor1_root, "WorkshopCrate", Vector3(-0.4, 0.42, -4.4), Vector3(0.85, 0.84, 0.85), crate_mat)

	_add_static_box(_floor1_root, "WestShelf_1", Vector3(-9.2, 1.1, -0.2), Vector3(0.75, 2.2, 2.8), metal_mat)
	_add_static_box(_floor1_root, "WestShelf_2", Vector3(-9.2, 1.1, 4.6), Vector3(0.75, 2.2, 2.8), metal_mat)
	_add_static_box(_floor1_root, "WestBoxStack", Vector3(-7.0, 0.55, 5.8), Vector3(1.1, 1.1, 1.1), crate_mat)

	_add_static_box(_floor1_root, "EastTable", Vector3(5.6, 0.42, -3.2), Vector3(1.4, 0.84, 1.0), wood_mat)
	_add_static_box(_floor1_root, "EastSofa", Vector3(8.8, 0.48, -6.2), Vector3(1.0, 0.96, 2.4), accent_mat)
	_add_static_box(_floor1_root, "SouthEastCrate", Vector3(5.2, 0.45, 7.1), Vector3(0.9, 0.9, 0.9), crate_mat)


func _build_staircase() -> void:
	var step_count: int = 14
	var stair_w: float = 2.4
	var run_len: float = STAIR_RUN_START_Z - STAIR_RUN_END_Z
	var step_depth: float = run_len / float(step_count)
	var step_rise: float = FLOOR2_Y / float(step_count)

	var tread_mat := _mat(Color(0.62, 0.46, 0.30), 0.72, 0.0)
	var riser_mat := _mat(Color(0.46, 0.44, 0.42), 0.85, 0.0)
	var accent_strip := StandardMaterial3D.new()
	accent_strip.albedo_color = Color(0.18, 0.82, 0.95)
	accent_strip.emission_enabled = true
	accent_strip.emission = Color(0.18, 0.82, 0.95)
	accent_strip.emission_energy_multiplier = 1.1

	for i in range(step_count):
		var top_y: float = float(i + 1) * step_rise
		var z_center: float = STAIR_RUN_START_Z - (float(i) + 0.5) * step_depth
		_add_static_box(
			_stairs_root,
			"StairStep_%d" % i,
			Vector3(STAIR_X, top_y * 0.5, z_center),
			Vector3(stair_w, top_y, step_depth + 0.01),
			riser_mat
		)
		_add_visual_box(
			_stairs_root,
			"StairTread_%d" % i,
			Vector3(STAIR_X, top_y + 0.01, z_center),
			Vector3(stair_w + 0.02, 0.025, step_depth + 0.02),
			tread_mat
		)

	_add_visual_box(_stairs_root, "StairEntryMarker", Vector3(STAIR_X, 0.01, STAIR_BOTTOM_Z), Vector3(0.9, 0.01, 0.14), accent_strip)
	_add_visual_box(_stairs_root, "StairTopMarker", Vector3(STAIR_X, FLOOR2_Y + 0.01, STAIR_TOP_Z), Vector3(0.9, 0.01, 0.14), accent_strip)

	var rail_mat := _mat(Color(0.24, 0.26, 0.30), 0.4, 0.6)
	for p in range(0, step_count + 1, 3):
		var frac: float = float(p) / float(step_count)
		var py: float = frac * FLOOR2_Y
		var pz: float = lerpf(STAIR_RUN_START_Z, STAIR_RUN_END_Z, frac)
		_add_visual_box(_stairs_root, "StairPost_%d" % p, Vector3(7.35, py + 0.48, pz), Vector3(0.05, 0.96, 0.05), rail_mat)


func _build_floor2_slab_walls_and_furniture() -> void:
	var oak_floor_mat := _mat(Color(0.64, 0.50, 0.35), 0.68, 0.0)
	var ceiling_underside_y: float = WALL_H + SLAB_T * 0.5

	_add_static_box(_floor2_root, "Floor2Slab_Main", Vector3(-1.4, ceiling_underside_y, 0.0), Vector3(17.2, SLAB_T, 16.0), oak_floor_mat)
	_add_static_box(_floor2_root, "Floor2Slab_NorthEast", Vector3(8.6, ceiling_underside_y, -4.3), Vector3(2.8, SLAB_T, 7.4), oak_floor_mat)
	_add_static_box(_floor2_root, "Floor2Slab_SouthEast", Vector3(8.6, ceiling_underside_y, 6.4), Vector3(2.8, SLAB_T, 3.2), oak_floor_mat)
	_add_floor_grid(_floor2_root, "Floor2GridLines", FLOOR2_Y + 0.005, Color(0.50, 0.40, 0.28, 0.40))

	var ext_mat := _mat(Color(0.84, 0.82, 0.77), 0.82, 0.0)
	var int_mat := _mat(Color(0.88, 0.86, 0.82), 0.80, 0.0)
	var rail_mat := _mat(Color(0.22, 0.24, 0.28), 0.4, 0.55)
	var half_w: float = FLOOR_W * 0.5
	var half_d: float = FLOOR_D * 0.5

	## Floor 2 Exterior Walls with 6 Real Architectural Windows + Blinds!
	## North wall (-10,-8) -> (+10,-8): Kitchen x=-6.8 (offset 3.2), Living x=+0.4 (offset 10.4)
	_add_wall_with_windows(_floor2_root, "F2_Wall_North", Vector2(-half_w, -half_d), Vector2(half_w, -half_d), FLOOR2_Y, ext_mat, [
		{"offset": 3.2, "width": 2.6, "sill_y": 0.95, "head_y": 2.40, "mullions": 1},
		{"offset": 10.4, "width": 3.4, "sill_y": 0.80, "head_y": 2.40, "mullions": 1},
	])
	## South wall (-10,+8) -> (+10,+8): Bedroom x=-6.2 (offset 3.8), Office x=+1.0 (offset 11.0)
	_add_wall_with_windows(_floor2_root, "F2_Wall_South", Vector2(-half_w, half_d), Vector2(half_w, half_d), FLOOR2_Y, ext_mat, [
		{"offset": 3.8, "width": 2.8, "sill_y": 0.80, "head_y": 2.40, "mullions": 1},
		{"offset": 11.0, "width": 2.4, "sill_y": 0.80, "head_y": 2.40, "mullions": 1},
	])
	## West wall (-10,-8) -> (-10,+8), len 16m: Kitchen side z=-4.2 (offset 3.8)
	_add_wall_with_windows(_floor2_root, "F2_Wall_West", Vector2(-half_w, -half_d), Vector2(-half_w, half_d), FLOOR2_Y, ext_mat, [
		{"offset": 3.8, "width": 2.2, "sill_y": 0.90, "head_y": 2.35, "mullions": 0},
	])
	## East wall (+10,-8) -> (+10,+8), len 16m: Stair Gallery z=-4.2 (offset 3.8)
	_add_wall_with_windows(_floor2_root, "F2_Wall_East", Vector2(half_w, -half_d), Vector2(half_w, half_d), FLOOR2_Y, ext_mat, [
		{"offset": 3.8, "width": 2.8, "sill_y": 0.75, "head_y": 2.45, "mullions": 1},
	])

	## Stairwell Guardrails & Interior Partitions (Floor 2)
	_add_static_box(_floor2_root, "F2_StairRail_West", Vector3(7.2, FLOOR2_Y + 0.52, 2.1), Vector3(0.10, 1.04, 5.4), rail_mat)
	_add_static_box(_floor2_root, "F2_StairRail_South", Vector3(8.6, FLOOR2_Y + 0.52, 4.8), Vector3(2.8, 1.04, 0.10), rail_mat)

	_add_wall(_floor2_root, "F2_Part_East_A", Vector2(4.2, -8.0), Vector2(4.2, -4.2), FLOOR2_Y, int_mat)
	_add_wall(_floor2_root, "F2_Part_East_B", Vector2(4.2, -1.8), Vector2(4.2, 4.2), FLOOR2_Y, int_mat)
	_add_wall(_floor2_root, "F2_Part_East_C", Vector2(4.2, 6.4), Vector2(4.2, 8.0), FLOOR2_Y, int_mat)

	_add_wall(_floor2_root, "F2_Part_Kitchen_A", Vector2(-3.5, -8.0), Vector2(-3.5, -5.6), FLOOR2_Y, int_mat)
	_add_wall(_floor2_root, "F2_Part_Kitchen_B", Vector2(-3.5, -2.6), Vector2(-3.5, 1.5), FLOOR2_Y, int_mat)

	_add_wall(_floor2_root, "F2_Part_South_A", Vector2(-10.0, 1.5), Vector2(-7.2, 1.5), FLOOR2_Y, int_mat)
	_add_wall(_floor2_root, "F2_Part_South_B", Vector2(-5.0, 1.5), Vector2(0.0, 1.5), FLOOR2_Y, int_mat)
	_add_wall(_floor2_root, "F2_Part_South_C", Vector2(2.2, 1.5), Vector2(4.2, 1.5), FLOOR2_Y, int_mat)

	_add_wall(_floor2_root, "F2_Part_BedOff_A", Vector2(-2.5, 1.5), Vector2(-2.5, 3.4), FLOOR2_Y, int_mat)
	_add_wall(_floor2_root, "F2_Part_BedOff_B", Vector2(-2.5, 5.4), Vector2(-2.5, 8.0), FLOOR2_Y, int_mat)

	## Floor 2 Residential Furniture
	var counter_mat := _mat(Color(0.90, 0.91, 0.93), 0.35, 0.05)
	var cabinet_mat := _mat(Color(0.28, 0.34, 0.42), 0.55, 0.05)
	var sofa_mat := _mat(Color(0.26, 0.46, 0.42), 0.85, 0.0)
	var wood_dark := _mat(Color(0.42, 0.28, 0.18), 0.65, 0.0)
	var bed_mat := _mat(Color(0.32, 0.42, 0.64), 0.88, 0.0)
	var steel_mat := _mat(Color(0.72, 0.75, 0.78), 0.28, 0.7)
	var rug_mat := _mat(Color(0.68, 0.42, 0.32), 0.95, 0.0)

	_add_static_box(_floor2_root, "F2_KitchenIsland", Vector3(-6.8, FLOOR2_Y + 0.46, -4.4), Vector3(2.2, 0.92, 1.05), counter_mat)
	_add_static_box(_floor2_root, "F2_KitchenCounterN", Vector3(-7.2, FLOOR2_Y + 0.45, -7.45), Vector3(4.6, 0.90, 0.75), cabinet_mat)
	_add_static_box(_floor2_root, "F2_KitchenFridge", Vector3(-4.2, FLOOR2_Y + 1.0, -7.35), Vector3(0.95, 2.0, 0.90), steel_mat)

	_add_visual_box(_floor2_root, "F2_LivingRug", Vector3(0.4, FLOOR2_Y + 0.01, -3.5), Vector3(4.2, 0.02, 3.4), rug_mat)
	_add_static_box(_floor2_root, "F2_LivingSofa", Vector3(0.4, FLOOR2_Y + 0.46, -6.6), Vector3(3.0, 0.92, 1.0), sofa_mat)
	_add_static_box(_floor2_root, "F2_CoffeeTable", Vector3(0.4, FLOOR2_Y + 0.24, -4.8), Vector3(1.6, 0.48, 0.85), wood_dark)
	_add_static_box(_floor2_root, "F2_DiningTable", Vector3(0.2, FLOOR2_Y + 0.40, -1.0), Vector3(2.2, 0.80, 1.1), wood_dark)

	_add_static_box(_floor2_root, "F2_MasterBed", Vector3(-7.6, FLOOR2_Y + 0.34, 5.8), Vector3(2.1, 0.68, 2.4), bed_mat)
	_add_static_box(_floor2_root, "F2_BedDresser", Vector3(-9.35, FLOOR2_Y + 0.55, 2.9), Vector3(0.75, 1.1, 1.8), wood_dark)

	_add_static_box(_floor2_root, "F2_OfficeDesk", Vector3(1.1, FLOOR2_Y + 0.40, 6.9), Vector3(2.2, 0.80, 0.9), wood_dark)
	_add_static_box(_floor2_root, "F2_Bookshelf", Vector3(-1.95, FLOOR2_Y + 1.05, 6.8), Vector3(0.55, 2.1, 1.8), cabinet_mat)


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

	## Sort window descriptors by offset along the wall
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

		## Solid full-height pier before this window
		if start_off - cursor > 0.05:
			_add_wall(parent, "%s_Pier_%d" % [w_name, seg_idx], p1 + dir * cursor, p1 + dir * start_off, base_y, wall_mat)
			seg_idx += 1

		## Build window assembly container aligned to the wall
		var win_mid: Vector2 = p1 + dir * ((start_off + end_off) * 0.5)
		var actual_w: float = end_off - start_off
		var win_h: float = head_y - sill_y
		var win_root := Node3D.new()
		win_root.name = "%s_Win_%d" % [w_name, wi]
		win_root.position = Vector3(win_mid.x, base_y, win_mid.y)
		win_root.rotation.y = wall_rot_y
		parent.add_child(win_root)

		## Sill wall below window (opaque)
		if sill_y > 0.04:
			_add_static_box(win_root, "SillWall", Vector3(0.0, sill_y * 0.5, 0.0), Vector3(actual_w, sill_y, WALL_T), wall_mat)

		## Header wall above window (opaque)
		var head_h: float = WALL_H - head_y
		if head_h > 0.04:
			_add_static_box(win_root, "HeaderWall", Vector3(0.0, head_y + head_h * 0.5, 0.0), Vector3(actual_w, head_h, WALL_T), wall_mat)

		## Window frame casing (left/right jambs + sill + head, opaque)
		var frame_t: float = 0.07
		_add_static_box(win_root, "FrameLeft", Vector3(-actual_w * 0.5 + frame_t * 0.5, sill_y + win_h * 0.5, 0.0), Vector3(frame_t, win_h, WALL_T + 0.03), frame_mat)
		_add_static_box(win_root, "FrameRight", Vector3(actual_w * 0.5 - frame_t * 0.5, sill_y + win_h * 0.5, 0.0), Vector3(frame_t, win_h, WALL_T + 0.03), frame_mat)
		_add_static_box(win_root, "FrameSill", Vector3(0.0, sill_y + 0.03, 0.0), Vector3(actual_w, 0.06, WALL_T + 0.06), frame_mat)
		_add_static_box(win_root, "FrameHead", Vector3(0.0, head_y - 0.03, 0.0), Vector3(actual_w, 0.06, WALL_T + 0.03), frame_mat)

		## Optional thin vertical center mullion (creates realistic narrow LiDAR return in double windows)
		if mullions >= 1:
			_add_static_box(win_root, "CenterMullion", Vector3(0.0, sill_y + win_h * 0.5, 0.0), Vector3(0.055, win_h, 0.07), frame_mat)

		## PHYSICAL CLEAR GLASS PANE (Layer 1 + Layer 3 ONLY: drone collides, LiDAR passes through!)
		var glass_body := StaticBody3D.new()
		glass_body.name = "GlassPane"
		glass_body.collision_layer = MASK_GLASS_PANE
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

		## INTERACTIVE VENETIAN BLINDS ASSEMBLY (always mounted on the INTERIOR side of the glass)
		var local_z_world := Vector2(sin(wall_rot_y), cos(wall_rot_y))
		var blind_z: float = 0.07 if local_z_world.dot(-win_mid) >= 0.0 else -0.07
		var blind_w: float = maxf(actual_w - frame_t * 2.0 - 0.02, 0.1)
		_add_visual_box(win_root, "BlindsHeadrail", Vector3(0.0, head_y - 0.055, blind_z), Vector3(blind_w, 0.045, 0.05), frame_mat)

		var slat_count: int = 10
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

		## Closed blinds solid barrier (enabled only in BlindsState.CLOSED)
		var closed_body := StaticBody3D.new()
		closed_body.name = "BlindsClosedBarrier"
		closed_body.collision_layer = 0
		closed_body.collision_mask = 0
		closed_body.position = Vector3(0.0, sill_y + win_h * 0.5, blind_z)
		var cb_col := CollisionShape3D.new()
		var cb_shape := BoxShape3D.new()
		cb_shape.size = Vector3(blind_w, win_h - 0.06, 0.025)
		cb_col.shape = cb_shape
		closed_body.add_child(cb_col)
		win_root.add_child(closed_body)

		## Tilted open blinds partial LiDAR occlusion (vertical lift cords / slat clip strips)
		var tilted_body := StaticBody3D.new()
		tilted_body.name = "BlindsTiltedPartial"
		tilted_body.collision_layer = 0
		tilted_body.collision_mask = 0
		tilted_body.position = Vector3(0.0, sill_y + win_h * 0.5, blind_z)
		var strip_count: int = 4
		for k in range(strip_count):
			var frac_x: float = (float(k) + 0.5) / float(strip_count) - 0.5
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

	## Final solid pier after last window
	if total_len - cursor > 0.05:
		_add_wall(parent, "%s_Pier_%d" % [w_name, seg_idx], p1 + dir * cursor, p2, base_y, wall_mat)


func _build_roof() -> void:
	var roof_body := StaticBody3D.new()
	roof_body.name = "RoofCeiling"
	roof_body.collision_layer = MASK_SOLID_OPAQUE
	roof_body.position = Vector3(0.0, ROOF_Y + 0.1, 0.0)
	var col := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = Vector3(FLOOR_W, 0.2, FLOOR_D)
	col.shape = box_shape
	roof_body.add_child(col)

	_roof_mesh = MeshInstance3D.new()
	var c_mesh := BoxMesh.new()
	c_mesh.size = Vector3(FLOOR_W, 0.2, FLOOR_D)
	_roof_mesh.mesh = c_mesh
	_roof_mesh.material_override = _mat(Color(0.24, 0.23, 0.22), 0.95, 0.0)
	roof_body.add_child(_roof_mesh)
	add_child(roof_body)


func _build_lights() -> void:
	var f1_positions: Array[Vector3] = [
		Vector3(0.0, 2.9, 1.2),
		Vector3(-6.0, 2.9, -5.5),
		Vector3(1.2, 2.9, -5.5),
		Vector3(-7.4, 2.9, 2.5),
		Vector3(6.4, 2.9, -2.5),
		Vector3(7.4, 2.9, 5.8),
	]
	for i in range(f1_positions.size()):
		var light := OmniLight3D.new()
		light.name = "F1_Light_%d" % i
		light.position = f1_positions[i]
		light.light_color = Color(1.0, 0.94, 0.86)
		light.light_energy = 2.2
		light.omni_range = 10.5
		light.shadow_enabled = false
		_floor1_root.add_child(light)
		_floor1_lights.append(light)

	var f2_positions: Array[Vector3] = [
		Vector3(0.4, FLOOR2_Y + 2.9, -3.5),
		Vector3(-6.8, FLOOR2_Y + 2.9, -3.8),
		Vector3(-6.5, FLOOR2_Y + 2.9, 4.8),
		Vector3(1.0, FLOOR2_Y + 2.9, 4.8),
		Vector3(7.8, FLOOR2_Y + 2.9, -2.8),
		Vector3(7.2, FLOOR2_Y + 2.9, 5.8),
	]
	for i in range(f2_positions.size()):
		var light := OmniLight3D.new()
		light.name = "F2_Light_%d" % i
		light.position = f2_positions[i]
		light.light_color = Color(1.0, 0.97, 0.92)
		light.light_energy = 2.4
		light.omni_range = 11.0
		light.shadow_enabled = false
		_floor2_root.add_child(light)
		_floor2_lights.append(light)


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
	body.collision_layer = MASK_SOLID_OPAQUE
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
	body.collision_layer = MASK_SOLID_OPAQUE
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
	body.collision_layer = MASK_SOLID_OPAQUE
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


func _bake_opaque_geometry(root: Node3D, batch_name: String) -> void:
	## Collapses static opaque BoxMesh & CylinderMesh visuals in a cutaway group into MultiMeshInstance3D
	## while preserving all StaticBody3D colliders, glass panes, emissive markers, and blinds intact.
	var box_xforms: Array[Transform3D] = []
	var box_cols: Array[Color] = []
	var cyl_xforms: Array[Transform3D] = []
	var cyl_cols: Array[Color] = []
	var to_remove: Array[MeshInstance3D] = []

	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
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
		while p != null and p != root:
			if p is Node3D:
				rel_xform = (p as Node3D).transform * rel_xform
			p = p.get_parent()

		if mi.mesh is BoxMesh:
			var bm := mi.mesh as BoxMesh
			box_xforms.append(rel_xform * Transform3D(Basis.from_scale(bm.size), Vector3.ZERO))
			box_cols.append(mat.albedo_color)
			to_remove.append(mi)
		elif mi.mesh is CylinderMesh:
			var cm := mi.mesh as CylinderMesh
			if is_equal_approx(cm.top_radius, cm.bottom_radius):
				cyl_xforms.append(rel_xform * Transform3D(Basis.from_scale(Vector3(cm.top_radius, cm.height, cm.top_radius)), Vector3.ZERO))
				cyl_cols.append(mat.albedo_color)
				to_remove.append(mi)

	for mi in to_remove:
		if mi.get_parent() != null:
			mi.get_parent().remove_child(mi)
		mi.free()

	if not box_xforms.is_empty():
		var b_mm := MultiMesh.new()
		b_mm.transform_format = MultiMesh.TRANSFORM_3D
		b_mm.use_colors = true
		var unit_box := BoxMesh.new()
		unit_box.size = Vector3.ONE
		b_mm.mesh = unit_box
		b_mm.instance_count = box_xforms.size()
		for i in range(box_xforms.size()):
			b_mm.set_instance_transform(i, box_xforms[i])
			b_mm.set_instance_color(i, box_cols[i])
		var b_mmi := MultiMeshInstance3D.new()
		b_mmi.name = "%s_Boxes" % batch_name
		b_mmi.multimesh = b_mm
		var b_mat := StandardMaterial3D.new()
		b_mat.vertex_color_use_as_albedo = true
		b_mat.vertex_color_is_srgb = true
		b_mat.roughness = 0.80
		b_mmi.material_override = b_mat
		root.add_child(b_mmi)

	if not cyl_xforms.is_empty():
		var c_mm := MultiMesh.new()
		c_mm.transform_format = MultiMesh.TRANSFORM_3D
		c_mm.use_colors = true
		var unit_cyl := CylinderMesh.new()
		unit_cyl.top_radius = 1.0
		unit_cyl.bottom_radius = 1.0
		unit_cyl.height = 1.0
		unit_cyl.radial_segments = 14
		c_mm.mesh = unit_cyl
		c_mm.instance_count = cyl_xforms.size()
		for i in range(cyl_xforms.size()):
			c_mm.set_instance_transform(i, cyl_xforms[i])
			c_mm.set_instance_color(i, cyl_cols[i])
		var c_mmi := MultiMeshInstance3D.new()
		c_mmi.name = "%s_Cyls" % batch_name
		c_mmi.multimesh = c_mm
		var c_mat := StandardMaterial3D.new()
		c_mat.vertex_color_use_as_albedo = true
		c_mat.vertex_color_is_srgb = true
		c_mat.roughness = 0.82
		c_mmi.material_override = c_mat
		root.add_child(c_mmi)
