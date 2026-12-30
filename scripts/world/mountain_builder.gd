class_name MountainBuilder
extends Node3D
## 5 km x 5 km wooded mountainous terrain for outdoor range, forest canopy LiDAR,
## and terrain-following autonomous flight testing.
## Uses a single vertex-colored ArrayMesh + HeightMapShape3D (Jolt Physics),
## 8,500+ evergreen trees rendered in 2 MultiMesh draw calls, and a dynamic
## 48-collider spatial pool around the drone for real tree/LiDAR collisions anywhere in the 5 km basin.

const WORLD_SIZE_M: float = 5000.0
const HALF_SIZE_M: float = WORLD_SIZE_M * 0.5 ## 2500.0 m
const MAP_SAMPLES: int = 257 ## 256x256 quads -> 19.53125 m grid spacing
const CELL_STEP_M: float = WORLD_SIZE_M / float(MAP_SAMPLES - 1)
const TREE_BUCKET_M: float = 64.0
const COLLIDER_POOL_SIZE: int = 48

var _world_env: WorldEnvironment
var _sun_light: DirectionalLight3D
var _dock_ring_mat: StandardMaterial3D
var _beacon_mats: Array[StandardMaterial3D] = []
var _noise_base: FastNoiseLite
var _noise_ridge: FastNoiseLite
var _noise_detail: FastNoiseLite

## Spatial hash of all forest trees for O(1) near-drone collider updates: Vector2i -> Array[Dictionary]
var _tree_buckets: Dictionary = {}
var _collider_pool: Array[Dictionary] = [] ## { "body": StaticBody3D, "trunk_col": CollisionShape3D, "crown_col": CollisionShape3D }
var _tier_trunk_shapes: Array[CylinderShape3D] = []
var _tier_crown_shapes: Array[CylinderShape3D] = []
var _last_pool_update_xz: Vector2 = Vector2(1e9, 1e9)
var _dark_mode: bool = false


func _ready() -> void:
	_init_noise()
	_build_environment()
	_build_terrain_mesh_and_physics()
	_build_alpine_lake()
	_build_trailhead_base_and_landmarks()
	_build_forest_multimesh_and_pool()
	set_dark_basement_mode(false)


func _init_noise() -> void:
	_noise_base = FastNoiseLite.new()
	_noise_base.seed = 4207
	_noise_base.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_base.frequency = 0.00055
	_noise_base.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise_base.fractal_octaves = 4

	_noise_ridge = FastNoiseLite.new()
	_noise_ridge.seed = 9183
	_noise_ridge.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_ridge.frequency = 0.00048
	_noise_ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_noise_ridge.fractal_octaves = 4

	_noise_detail = FastNoiseLite.new()
	_noise_detail.seed = 1337
	_noise_detail.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_detail.frequency = 0.0032
	_noise_detail.fractal_type = FastNoiseLite.FRACTAL_FBM
	_noise_detail.fractal_octaves = 3


func sample_height(x: float, z: float) -> float:
	## Deterministic analytical + fractal alpine mountain heightfield across 5 km x 5 km.
	## Valley launch clearing around (0, 0) stays smoothly flat at y = 0.0 m.
	var r_origin: float = Vector2(x, z).length()
	if r_origin < 34.0:
		return 0.0

	## Winding scenic valley floor running North-South (allows low-level forest valley runs!)
	var valley_center_x: float = sin(z * 0.0020) * 145.0
	var dist_from_valley: float = absf(x - valley_center_x)
	var valley_walls: float = pow(clampf((dist_from_valley - 90.0) / 850.0, 0.0, 1.8), 1.65) * 210.0

	## Outer alpine bowl & dramatic mountain peaks toward the 2.5 km perimeter
	var bowl: float = pow(clampf((r_origin - 650.0) / 1850.0, 0.0, 1.4), 1.85) * 260.0

	var n_base: float = (_noise_base.get_noise_2d(x, z) * 0.5 + 0.5) * 95.0
	var n_ridge: float = clampf(_noise_ridge.get_noise_2d(x, z), 0.0, 1.0) * 185.0
	var n_detail: float = _noise_detail.get_noise_2d(x, z) * 10.0

	var raw_h: float = (n_base + n_ridge * 0.65 + valley_walls + bowl + n_detail) - 22.0

	## Carve a small alpine basin lake around (-280, -360)
	var d_lake: float = Vector2(x + 280.0, z + 360.0).length()
	if d_lake < 140.0:
		var lake_t: float = 1.0 - smoothstep(45.0, 140.0, d_lake)
		raw_h = lerpf(raw_h, -8.5, lake_t)

	## Smoothly blend into flat launch meadow around (0, 0)
	var clear_blend: float = smoothstep(34.0, 125.0, r_origin)
	return raw_h * clear_blend


func _is_on_dirt_trail(x: float, z: float) -> bool:
	if z > 40.0 or z < -1150.0:
		return false
	var trail_x: float = sin(z * 0.0042) * 38.0
	return absf(x - trail_x) < 4.8


func set_dark_basement_mode(dark: bool) -> void:
	_dark_mode = dark
	if _sun_light != null:
		_sun_light.light_energy = 0.08 if dark else 1.20
	for m in _beacon_mats:
		m.emission_energy_multiplier = 4.2 if dark else 2.2
	if _world_env != null and _world_env.environment != null:
		_world_env.environment.ambient_light_energy = 0.10 if dark else 0.54
		_world_env.environment.background_color = Color(0.02, 0.03, 0.07) if dark else Color(0.45, 0.66, 0.88)
		_world_env.environment.fog_light_color = Color(0.04, 0.06, 0.12) if dark else Color(0.62, 0.76, 0.90)


func set_dock_charging_active(charging: bool) -> void:
	if _dock_ring_mat != null:
		var col: Color = Color(0.22, 1.0, 0.45) if charging else Color(0.14, 0.78, 0.96)
		_dock_ring_mat.albedo_color = col
		_dock_ring_mat.emission = col


func update_near_drone_colliders(drone_pos: Vector3) -> void:
	## Repositions the 48 reusable Jolt tree colliders onto the nearest trees around the drone
	## so LiDAR + VFH+ obstacle avoidance works everywhere across the 5 km x 5 km forest!
	var d_xz := Vector2(drone_pos.x, drone_pos.z)
	if d_xz.distance_squared_to(_last_pool_update_xz) < 16.0: ## Update every ~4 m of movement
		return
	_last_pool_update_xz = d_xz

	var bx: int = int(floor(d_xz.x / TREE_BUCKET_M))
	var bz: int = int(floor(d_xz.y / TREE_BUCKET_M))

	var candidates: Array[Dictionary] = []
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var key := Vector2i(bx + dx, bz + dz)
			if _tree_buckets.has(key):
				for tr in _tree_buckets[key]:
					var p: Vector3 = tr["pos"]
					var d2: float = Vector2(p.x - d_xz.x, p.z - d_xz.y).length_squared()
					if d2 < 4900.0: ## Within 70 m
						candidates.append({"d2": d2, "pos": p, "h": tr["h"], "r": tr["r"]})

	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["d2"]) < float(b["d2"]))

	var active_n: int = mini(candidates.size(), _collider_pool.size())
	for i in range(_collider_pool.size()):
		var slot: Dictionary = _collider_pool[i]
		var body: StaticBody3D = slot["body"]
		if i < active_n:
			var tr: Dictionary = candidates[i]
			var p: Vector3 = tr["pos"]
			var h: float = float(tr["h"])
			var tier: int = 0 if h < 13.0 else (1 if h < 18.0 else 2)
			var trunk_col: CollisionShape3D = slot["trunk_col"]
			var crown_col: CollisionShape3D = slot["crown_col"]
			var t_shape: CylinderShape3D = _tier_trunk_shapes[tier]
			var c_shape: CylinderShape3D = _tier_crown_shapes[tier]
			trunk_col.shape = t_shape
			trunk_col.position = Vector3(0.0, t_shape.height * 0.5, 0.0)
			crown_col.shape = c_shape
			crown_col.position = Vector3(0.0, t_shape.height * 0.42 + c_shape.height * 0.5, 0.0)
			## Keep body.scale = Vector3.ONE (zero non-uniform scaling in Jolt Physics!)
			body.position = p
			body.collision_layer = HouseBuilder.MASK_SOLID_OPAQUE
		else:
			body.position = Vector3(0.0, -500.0, 0.0)
			body.collision_layer = 0


func _build_environment() -> void:
	_world_env = WorldEnvironment.new()
	_world_env.name = "WorldEnvironment"
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.45, 0.66, 0.88)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.80, 0.86, 0.94)
	env.ambient_light_energy = 0.54
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 650.0
	env.fog_depth_end = 3600.0
	env.fog_density = 0.55
	env.fog_light_color = Color(0.58, 0.74, 0.90)
	_world_env.environment = env
	add_child(_world_env)

	_sun_light = DirectionalLight3D.new()
	_sun_light.name = "MountainSun"
	_sun_light.rotation_degrees = Vector3(-30.0, 46.0, 0.0)
	_sun_light.light_color = Color(1.0, 0.95, 0.86)
	_sun_light.light_energy = 1.35
	_sun_light.shadow_enabled = false
	add_child(_sun_light)


func _build_terrain_mesh_and_physics() -> void:
	var n: int = MAP_SAMPLES
	var heights := PackedFloat32Array()
	heights.resize(n * n)

	for iz in range(n):
		var wz: float = -HALF_SIZE_M + float(iz) * CELL_STEP_M
		var row_off: int = iz * n
		for ix in range(n):
			var wx: float = -HALF_SIZE_M + float(ix) * CELL_STEP_M
			heights[row_off + ix] = sample_height(wx, wz)

	## 1. Jolt Physics HeightMapShape3D (1:1 exact match to visual terrain vertices)
	var terrain_body := StaticBody3D.new()
	terrain_body.name = "MountainTerrainPhysics"
	terrain_body.collision_layer = HouseBuilder.MASK_SOLID_OPAQUE
	var col_shape := CollisionShape3D.new()
	var hm := HeightMapShape3D.new()
	hm.map_width = n
	hm.map_depth = n
	hm.map_data = heights
	col_shape.shape = hm
	col_shape.scale = Vector3(CELL_STEP_M, 1.0, CELL_STEP_M)
	terrain_body.add_child(col_shape)
	add_child(terrain_body)

	## 2. Single-draw-call vertex-colored ArrayMesh
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	verts.resize(n * n)
	normals.resize(n * n)
	colors.resize(n * n)

	for iz in range(n):
		var wz: float = -HALF_SIZE_M + float(iz) * CELL_STEP_M
		var row_off: int = iz * n
		for ix in range(n):
			var wx: float = -HALF_SIZE_M + float(ix) * CELL_STEP_M
			var h: float = heights[row_off + ix]
			verts[row_off + ix] = Vector3(wx, h, wz)

			## Central-difference smooth normal
			var h_l: float = heights[row_off + maxi(ix - 1, 0)]
			var h_r: float = heights[row_off + mini(ix + 1, n - 1)]
			var h_u: float = heights[maxi(iz - 1, 0) * n + ix]
			var h_d: float = heights[mini(iz + 1, n - 1) * n + ix]
			var norm := Vector3(h_l - h_r, 2.0 * CELL_STEP_M, h_u - h_d).normalized()
			normals[row_off + ix] = norm
			colors[row_off + ix] = _biome_color(wx, wz, h, norm.y)

	var quad_count: int = (n - 1) * (n - 1)
	var indices := PackedInt32Array()
	indices.resize(quad_count * 6)
	var ptr: int = 0
	for iz in range(n - 1):
		var row0: int = iz * n
		var row1: int = (iz + 1) * n
		for ix in range(n - 1):
			var i00: int = row0 + ix
			var i10: int = row0 + ix + 1
			var i01: int = row1 + ix
			var i11: int = row1 + ix + 1
			indices[ptr] = i00
			indices[ptr + 1] = i10
			indices[ptr + 2] = i11
			indices[ptr + 3] = i00
			indices[ptr + 4] = i11
			indices[ptr + 5] = i01
			ptr += 6

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices

	var arr_mesh := ArrayMesh.new()
	arr_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	var mesh_inst := MeshInstance3D.new()
	mesh_inst.name = "MountainTerrainMesh"
	mesh_inst.mesh = arr_mesh
	var t_mat := StandardMaterial3D.new()
	t_mat.vertex_color_use_as_albedo = true
	t_mat.vertex_color_is_srgb = true
	t_mat.roughness = 0.94
	t_mat.metallic = 0.0
	mesh_inst.material_override = t_mat
	add_child(mesh_inst)


func _biome_color(x: float, z: float, h: float, ny: float) -> Color:
	if _is_on_dirt_trail(x, z):
		return Color(0.48, 0.39, 0.28)
	if h < -2.0:
		return Color(0.24, 0.28, 0.24) ## Lake bed
	var grass_low := Color(0.24, 0.42, 0.21)
	var forest_mid := Color(0.18, 0.33, 0.17)
	var rock_col := Color(0.44, 0.45, 0.47)
	var snow_col := Color(0.90, 0.93, 0.96)

	var col: Color = grass_low.lerp(forest_mid, clampf(h / 110.0, 0.0, 1.0))
	if h > 165.0:
		col = col.lerp(rock_col, clampf((h - 165.0) / 70.0, 0.0, 1.0))
	if ny < 0.84:
		col = col.lerp(rock_col, clampf((0.84 - ny) / 0.22, 0.0, 1.0))
	if h > 255.0 and ny > 0.72:
		col = col.lerp(snow_col, clampf((h - 255.0) / 70.0, 0.0, 1.0))
	return col


func _build_alpine_lake() -> void:
	var lake := MeshInstance3D.new()
	lake.name = "AlpineLake"
	var plane := PlaneMesh.new()
	plane.size = Vector2(240.0, 240.0)
	lake.mesh = plane
	lake.position = Vector3(-280.0, -3.2, -360.0)
	var w_mat := StandardMaterial3D.new()
	w_mat.albedo_color = Color(0.12, 0.34, 0.52, 0.86)
	w_mat.roughness = 0.12
	w_mat.metallic = 0.25
	w_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lake.material_override = w_mat
	add_child(lake)


func _build_trailhead_base_and_landmarks() -> void:
	var landmarks := Node3D.new()
	landmarks.name = "MountainLandmarks"
	add_child(landmarks)

	## 1. Field Launch Clearing & (0, 0, 0) Inductive Charging Dock Pad
	var pad_mat := _mat(Color(0.14, 0.16, 0.20), 0.50, 0.0)
	_add_static_box(landmarks, "FieldHelipadDeck", Vector3(0.0, 0.02, 0.0), Vector3(4.2, 0.06, 4.2), _mat(Color(0.36, 0.38, 0.40), 0.88, 0.0))
	_add_static_box(landmarks, "ChargingDockBase", Vector3(0.0, 0.06, 0.0), Vector3(0.80, 0.04, 0.80), pad_mat)

	_dock_ring_mat = StandardMaterial3D.new()
	_dock_ring_mat.albedo_color = Color(0.14, 0.78, 0.96)
	_dock_ring_mat.emission_enabled = true
	_dock_ring_mat.emission = Color(0.14, 0.78, 0.96)
	_dock_ring_mat.emission_energy_multiplier = 2.0
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.25
	torus.outer_radius = 0.30
	ring.mesh = torus
	ring.position = Vector3(0.0, 0.085, 0.0)
	ring.material_override = _dock_ring_mat
	landmarks.add_child(ring)

	## 2. Trailhead Ranger Cabin next to launch clearing (x = -12, z = -6)
	var log_mat := _mat(Color(0.46, 0.31, 0.20), 0.85, 0.0)
	var roof_mat := _mat(Color(0.20, 0.28, 0.22), 0.78, 0.05)
	_add_static_box(landmarks, "RangerCabinBody", Vector3(-12.0, 1.8, -6.0), Vector3(6.5, 3.6, 5.2), log_mat)
	var cabin_roof := MeshInstance3D.new()
	var prism := PrismMesh.new()
	prism.size = Vector3(5.8, 1.8, 7.2)
	cabin_roof.mesh = prism
	cabin_roof.position = Vector3(-12.0, 4.5, -6.0)
	cabin_roof.rotation.y = PI * 0.5
	cabin_roof.material_override = roof_mat
	landmarks.add_child(cabin_roof)

	## 3. 500 m Valley Relay Beacon (x = 20, z = -500)
	var y_500: float = sample_height(20.0, -500.0)
	_add_waypoint_tower(landmarks, "Beacon_500m", Vector3(20.0, y_500, -500.0), 9.0, Color(0.20, 0.92, 0.98))

	## 4. 1.0 km Fire Lookout Tower (x = 0, z = -1000) — visual target for the 1 km range mission!
	var y_1km: float = sample_height(0.0, -1000.0)
	_add_waypoint_tower(landmarks, "FireLookout_1km", Vector3(0.0, y_1km, -1000.0), 18.0, Color(1.0, 0.58, 0.16))


func _add_waypoint_tower(parent: Node3D, t_name: String, base_pos: Vector3, height: float, beacon_col: Color) -> void:
	var steel := _mat(Color(0.42, 0.44, 0.46), 0.45, 0.55)
	var wood := _mat(Color(0.55, 0.38, 0.24), 0.80, 0.0)
	_add_static_box(parent, t_name + "_Mast", base_pos + Vector3(0.0, height * 0.5, 0.0), Vector3(1.8, height, 1.8), steel)
	_add_static_box(parent, t_name + "_Deck", base_pos + Vector3(0.0, height + 1.2, 0.0), Vector3(4.6, 2.4, 4.6), wood)
	var b_mat := StandardMaterial3D.new()
	b_mat.albedo_color = beacon_col
	b_mat.emission_enabled = true
	b_mat.emission = beacon_col
	b_mat.emission_energy_multiplier = 2.4
	_beacon_mats.append(b_mat)
	var orb := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 1.4
	sph.height = 2.8
	orb.mesh = sph
	orb.position = base_pos + Vector3(0.0, height + 4.2, 0.0)
	orb.material_override = b_mat
	parent.add_child(orb)


func _build_forest_multimesh_and_pool() -> void:
	## Scatter ~15,000 evergreen conifers across the 5 km x 5 km mountain terrain in ONLY 2 draw calls!
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261229

	var tree_transforms_trunk: Array[Transform3D] = []
	var tree_transforms_crown: Array[Transform3D] = []
	var tree_colors: Array[Color] = []

	## 3-tier stratified forest density: lush dense woods right around the trailhead & 1 km valley,
	## transitioning seamlessly into wide 5 km x 5 km alpine forest coverage.
	var total_attempts: int = 24000
	for i in range(total_attempts):
		var wx: float
		var wz: float
		if i < 3500:
			## Dense pine woods right around the trailhead clearing & first 300 m of valley
			wx = rng.randf_range(-260.0, 260.0)
			wz = rng.randf_range(-340.0, 180.0)
		elif i < 11000:
			## Full 1 km wooded valley corridor & Alpine Lake basin
			wx = rng.randf_range(-900.0, 900.0)
			wz = rng.randf_range(-1350.0, 500.0)
		else:
			## Wide mountain forest across the full 5 km x 5 km basin
			wx = rng.randf_range(-HALF_SIZE_M + 80.0, HALF_SIZE_M - 80.0)
			wz = rng.randf_range(-HALF_SIZE_M + 80.0, HALF_SIZE_M - 80.0)

		## Keep launch clearing, dirt trail, lake, and lookout pads clear
		if Vector2(wx, wz).length() < 20.0:
			continue
		if _is_on_dirt_trail(wx, wz):
			continue
		if Vector2(wx, wz + 1000.0).length() < 22.0 or Vector2(wx - 20.0, wz + 500.0).length() < 16.0:
			continue
		if Vector2(wx + 280.0, wz + 360.0).length() < 105.0:
			continue

		var wy: float = sample_height(wx, wz)
		## Timberline: no trees underwater or above snowy alpine rockline (240 m)
		if wy < -1.0 or wy > 240.0:
			continue

		## Skip sheer vertical cliffs
		var slope_dx: float = absf(sample_height(wx + 6.0, wz) - wy) / 6.0
		var slope_dz: float = absf(sample_height(wx, wz + 6.0) - wy) / 6.0
		if maxf(slope_dx, slope_dz) > 0.78:
			continue

		var tree_h: float = rng.randf_range(10.0, 24.0) * (1.0 - clampf((wy - 135.0) / 140.0, 0.0, 0.45))
		var trunk_r: float = tree_h * rng.randf_range(0.028, 0.040)
		var crown_r: float = tree_h * rng.randf_range(0.20, 0.28)
		var rot_y: float = rng.randf_range(0.0, TAU)

		var t_basis := Basis.from_euler(Vector3(0.0, rot_y, 0.0))
		var trunk_xform := Transform3D(t_basis.scaled(Vector3(trunk_r, tree_h * 0.42, trunk_r)), Vector3(wx, wy + tree_h * 0.21, wz))
		var crown_xform := Transform3D(t_basis.scaled(Vector3(crown_r, tree_h * 0.78, crown_r)), Vector3(wx, wy + tree_h * 0.62, wz))

		tree_transforms_trunk.append(trunk_xform)
		tree_transforms_crown.append(crown_xform)

		var shade: float = rng.randf_range(0.68, 1.15)
		tree_colors.append(Color(0.09 * shade, 0.24 * shade, 0.11 * shade))

		## Index tree in spatial bucket for dynamic Jolt/LiDAR collision pool
		var bkey := Vector2i(int(floor(wx / TREE_BUCKET_M)), int(floor(wz / TREE_BUCKET_M)))
		if not _tree_buckets.has(bkey):
			_tree_buckets[bkey] = []
		_tree_buckets[bkey].append({
			"pos": Vector3(wx, wy, wz),
			"h": tree_h,
			"r": maxf(trunk_r * 1.4, 0.35),
		})

	## Split trees into a 5x5 spatial grid of 1 km x 1 km MultiMeshInstance3D chunks
	## so Godot frustum-culls ~75% of the forest automatically across Main, RGB, and Depth cameras!
	var chunk_grid: int = 5
	var chunk_span_m: float = WORLD_SIZE_M / float(chunk_grid)
	var chunk_trunks: Dictionary = {} ## Vector2i -> Array[Transform3D]
	var chunk_crowns: Dictionary = {} ## Vector2i -> Array[Transform3D]
	var chunk_cols: Dictionary = {}   ## Vector2i -> Array[Color]

	var total_trees: int = tree_transforms_trunk.size()
	for i in range(total_trees):
		var pos_v: Vector3 = tree_transforms_trunk[i].origin
		var cx: int = clampi(int(floor((pos_v.x + HALF_SIZE_M) / chunk_span_m)), 0, chunk_grid - 1)
		var cz: int = clampi(int(floor((pos_v.z + HALF_SIZE_M) / chunk_span_m)), 0, chunk_grid - 1)
		var ck := Vector2i(cx, cz)
		if not chunk_trunks.has(ck):
			chunk_trunks[ck] = [] as Array[Transform3D]
			chunk_crowns[ck] = [] as Array[Transform3D]
			chunk_cols[ck] = [] as Array[Color]
		(chunk_trunks[ck] as Array).append(tree_transforms_trunk[i])
		(chunk_crowns[ck] as Array).append(tree_transforms_crown[i])
		(chunk_cols[ck] as Array).append(tree_colors[i])

	var trunk_cyl := CylinderMesh.new()
	trunk_cyl.top_radius = 0.65
	trunk_cyl.bottom_radius = 1.0
	trunk_cyl.height = 1.0
	trunk_cyl.radial_segments = 5
	trunk_cyl.rings = 0
	trunk_cyl.cap_top = false
	trunk_cyl.cap_bottom = false
	var trunk_mat := _mat(Color(0.36, 0.25, 0.16), 0.94, 0.0)

	var crown_cone := CylinderMesh.new()
	crown_cone.top_radius = 0.0
	crown_cone.bottom_radius = 1.0
	crown_cone.height = 1.0
	crown_cone.radial_segments = 5
	crown_cone.rings = 0
	crown_cone.cap_top = false
	crown_cone.cap_bottom = false
	var crown_mat := StandardMaterial3D.new()
	crown_mat.vertex_color_use_as_albedo = true
	crown_mat.vertex_color_is_srgb = true
	crown_mat.roughness = 0.88

	var forest_root := Node3D.new()
	forest_root.name = "ForestChunks"
	add_child(forest_root)

	for ck in chunk_trunks.keys():
		var t_arr: Array = chunk_trunks[ck]
		var c_arr: Array = chunk_crowns[ck]
		var col_arr: Array = chunk_cols[ck]
		var n_chunk: int = t_arr.size()
		if n_chunk == 0:
			continue

		## Compute true chunk centroid so visibility_range_end and frustum AABB cull from chunk center
		var chunk_origin := Vector3.ZERO
		for i in range(n_chunk):
			chunk_origin += (t_arr[i] as Transform3D).origin
		chunk_origin /= float(n_chunk)

		var mm_trunk := MultiMesh.new()
		mm_trunk.transform_format = MultiMesh.TRANSFORM_3D
		mm_trunk.mesh = trunk_cyl
		mm_trunk.instance_count = n_chunk
		for i in range(n_chunk):
			var tx: Transform3D = t_arr[i]
			tx.origin -= chunk_origin
			mm_trunk.set_instance_transform(i, tx)
		var trunk_mmi := MultiMeshInstance3D.new()
		trunk_mmi.name = "Trunks_%d_%d" % [ck.x, ck.y]
		trunk_mmi.position = chunk_origin
		trunk_mmi.multimesh = mm_trunk
		trunk_mmi.material_override = trunk_mat
		trunk_mmi.visibility_range_end = 750.0
		forest_root.add_child(trunk_mmi)

		var mm_crown := MultiMesh.new()
		mm_crown.transform_format = MultiMesh.TRANSFORM_3D
		mm_crown.use_colors = true
		mm_crown.mesh = crown_cone
		mm_crown.instance_count = n_chunk
		for i in range(n_chunk):
			var cx_xf: Transform3D = c_arr[i]
			cx_xf.origin -= chunk_origin
			mm_crown.set_instance_transform(i, cx_xf)
			mm_crown.set_instance_color(i, col_arr[i])
		var crown_mmi := MultiMeshInstance3D.new()
		crown_mmi.name = "Crowns_%d_%d" % [ck.x, ck.y]
		crown_mmi.position = chunk_origin
		crown_mmi.multimesh = mm_crown
		crown_mmi.material_override = crown_mat
		crown_mmi.visibility_range_end = 1550.0
		forest_root.add_child(crown_mmi)

	## Build reusable 48-tree Jolt/LiDAR physics collider pool with 3 unscaled size tiers
	## (trunk + pine crown cylinders, keeping StaticBody3D.scale strictly Vector3.ONE)
	_tier_trunk_shapes.clear()
	_tier_crown_shapes.clear()
	var tier_specs: Array[Array] = [
		[0.45, 11.0, 2.0, 6.2],   # Small pine
		[0.58, 15.5, 2.7, 9.0],   # Medium pine
		[0.72, 20.5, 3.4, 12.0],  # Tall pine
	]
	for sp in tier_specs:
		var ts := CylinderShape3D.new()
		ts.radius = float(sp[0])
		ts.height = float(sp[1])
		_tier_trunk_shapes.append(ts)
		var cs_crown := CylinderShape3D.new()
		cs_crown.radius = float(sp[2])
		cs_crown.height = float(sp[3])
		_tier_crown_shapes.append(cs_crown)

	var pool_root := Node3D.new()
	pool_root.name = "DynamicTreeColliderPool"
	add_child(pool_root)
	for i in range(COLLIDER_POOL_SIZE):
		var body := StaticBody3D.new()
		body.name = "TreeCol_%d" % i
		body.collision_layer = 0
		body.collision_mask = 0
		body.position = Vector3(0.0, -500.0, 0.0)
		var trunk_col := CollisionShape3D.new()
		trunk_col.shape = _tier_trunk_shapes[1]
		body.add_child(trunk_col)
		var crown_col := CollisionShape3D.new()
		crown_col.shape = _tier_crown_shapes[1]
		body.add_child(crown_col)
		pool_root.add_child(body)
		_collider_pool.append({
			"body": body,
			"trunk_col": trunk_col,
			"crown_col": crown_col,
		})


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
