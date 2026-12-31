class_name ModularHouseInstance
extends Node3D
## Reusable 3D procedural residential building instantiated from any `HouseTemplateConfig` (.tres).
## Builds slabs, exterior walls with real window cutouts (physical clear glass + MultiMesh Venetian blinds),
## open doorways, interior partitions, stairs, furniture, gable roof, and indoor lighting,
## automatically batching opaque static geometry per cutaway floor into MultiMeshInstance3D!

var template: HouseTemplateConfig
var blinds_state: HouseBuilder.BlindsState = HouseBuilder.BlindsState.OPEN

var _floor_roots: Array[Node3D] = []
var _roof_root: Node3D
var _indoor_lights: Array[OmniLight3D] = []
var _blind_assemblies: Array[Dictionary] = []
var _dock_ring_mat: StandardMaterial3D


func build_from_template(cfg: HouseTemplateConfig) -> void:
	template = cfg
	for child in get_children():
		child.queue_free()
	_floor_roots.clear()
	_indoor_lights.clear()
	_blind_assemblies.clear()
	_dock_ring_mat = null
	_roof_root = null

	if template == null:
		return

	var wall_h: float = template.wall_height_m
	var wall_t: float = template.wall_thickness_m

	for fl in template.floors:
		var f_idx: int = int(fl.get("floor_index", 0))
		var base_y: float = float(fl.get("base_y", 0.0))
		var fl_wall_h: float = float(fl.get("wall_height_m", wall_h))
		var is_basement: bool = bool(fl.get("is_basement", false))

		var f_root := Node3D.new()
		f_root.name = "Floor_%d" % (f_idx + 1)
		add_child(f_root)
		_floor_roots.append(f_root)

		var slab_col: Color = template.basement_floor_color if is_basement else template.floor_color
		var ext_col: Color = template.basement_color if is_basement else template.exterior_color
		var slab_mat := _mat(slab_col, 0.85 if is_basement else 0.72, 0.0)
		var ext_mat := _mat(ext_col, 0.84, 0.0)
		var int_mat := _mat(template.interior_wall_color, 0.82, 0.0)

		for s_def in (fl.get("slabs", []) as Array):
			_add_static_box(f_root, str(s_def.get("name", "Slab")), s_def["pos"], s_def["size"], slab_mat)

		if bool(fl.get("has_charging_dock", false)):
			_build_charging_dock_pad(f_root, Vector3(0.0, base_y, 0.0))

		for ew in (fl.get("exterior_walls", []) as Array):
			var openings: Array = ew.get("openings", [])
			var ew_h: float = float(ew.get("wall_height_m", fl_wall_h))
			if openings.is_empty():
				_add_wall(f_root, str(ew.get("name", "ExtWall")), ew["p1"], ew["p2"], base_y, ew_h, wall_t, ext_mat)
			else:
				_add_wall_with_openings(f_root, str(ew.get("name", "ExtWall")), ew["p1"], ew["p2"], base_y, ew_h, wall_t, ext_mat, openings)

		for part in (fl.get("partitions", []) as Array):
			var p_h: float = float(part.get("wall_height_m", fl_wall_h))
			_add_wall(f_root, str(part.get("name", "Partition")), part["p1"], part["p2"], base_y, p_h, wall_t, int_mat)

		for furn in (fl.get("furniture", []) as Array):
			var f_col: Color = furn.get("color", Color(0.55, 0.45, 0.35))
			var f_mat := _mat(f_col, 0.78, 0.05)
			if str(furn.get("shape", "box")) == "cyl":
				_add_static_cylinder(f_root, str(furn.get("name", "Cyl")), furn["pos"], float(furn.get("radius", 0.35)), float(furn.get("height", 1.5)), f_mat)
			else:
				_add_static_box(f_root, str(furn.get("name", "Box")), furn["pos"], furn["size"], f_mat)

		for lpos in (fl.get("lights", []) as Array):
			_add_indoor_light(f_root, lpos as Vector3)

	## Stairwells (steps attached to Floor 1 root; top guardrails attached to Floor 2 root if present)
	var base_stair_parent: Node3D = _floor_roots[0] if not _floor_roots.is_empty() else self
	var top_rail_parent: Node3D = _floor_roots[1] if _floor_roots.size() > 1 else base_stair_parent
	var rail_mat := _mat(Color(0.22, 0.24, 0.28), 0.40, 0.55)
	for st in template.stairwells:
		var stair_floor_idx: int = clampi(int(st.get("floor_index", 0)), 0, maxi(0, _floor_roots.size() - 1))
		var stair_parent: Node3D = _floor_roots[stair_floor_idx] if not _floor_roots.is_empty() else self
		_build_staircase_run(
			stair_parent,
			st["start_pos"],
			st["run_dir"],
			float(st.get("run_length_m", 4.9)),
			float(st.get("width_m", 2.4)),
			float(st.get("total_rise_m", template.wall_height_m + template.slab_thickness_m)),
			int(st.get("step_count", 14))
		)
		var rail_floor_idx: int = clampi(int(st.get("guardrail_floor_index", 1)), 0, maxi(0, _floor_roots.size() - 1))
		var rail_parent: Node3D = _floor_roots[rail_floor_idx] if _floor_roots.size() > 1 else top_rail_parent
		for gr in (st.get("guardrails", []) as Array):
			_add_static_box(rail_parent, str(gr.get("name", "StairRail")), gr["pos"], gr["size"], rail_mat)

	## Roof Assembly (supports multi-wing/stepped roof_sections for Split-Level & L-Shaped footprints!)
	_roof_root = Node3D.new()
	_roof_root.name = "Roof"
	add_child(_roof_root)
	if not template.roof_sections.is_empty():
		for rs in template.roof_sections:
			var r_center: Vector3 = rs["center"]
			var r_wx: float = float(rs["width_x"])
			var r_dz: float = float(rs["depth_z"])
			var r_col: Color = rs.get("color", template.roof_color)
			if bool(rs.get("flat", false)):
				_add_static_box(_roof_root, str(rs.get("name", "FlatRoofSec")), r_center + Vector3(0.0, 0.1, 0.0), Vector3(r_wx, 0.2, r_dz), _mat(r_col, 0.90, 0.0))
			else:
				_add_gable_roof(
					_roof_root,
					r_center,
					r_wx,
					r_dz,
					float(rs.get("peak_h", template.roof_peak_height_m)),
					r_col,
					bool(rs.get("ridge_along_x", true))
				)
	else:
		var top_y: float = float(template.num_floors) * template.wall_height_m + float(maxi(0, template.num_floors - 1)) * template.slab_thickness_m
		if template.has_gable_roof:
			_add_gable_roof(
				_roof_root,
				Vector3(0.0, top_y, 0.0),
				template.footprint_size.x + template.roof_overhang_m * 2.0,
				template.footprint_size.y + template.roof_overhang_m * 2.0,
				template.roof_peak_height_m,
				template.roof_color,
				template.ridge_along_x
			)
		else:
			_add_static_box(_roof_root, "FlatRoof", Vector3(0.0, top_y + 0.1, 0.0), Vector3(template.footprint_size.x, 0.2, template.footprint_size.y), _mat(template.roof_color, 0.90, 0.0))

	## Bake static opaque boxes & cylinders inside each floor root into MultiMeshInstance3D (preserves floor cutaways!)
	for i in range(_floor_roots.size()):
		_bake_opaque_geometry(_floor_roots[i], "Floor%dBatch" % (i + 1))

	set_blinds_state(HouseBuilder.BlindsState.OPEN)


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


func set_cutaway_mode(cutaway_enabled: bool, focus_floor: int) -> void:
	if _roof_root != null:
		_set_visuals_visible(_roof_root, not cutaway_enabled)
	for i in range(1, _floor_roots.size()):
		_set_visuals_visible(_floor_roots[i], (not cutaway_enabled) or (focus_floor >= i))


func set_dark_mode(dark: bool) -> void:
	for light in _indoor_lights:
		light.light_energy = 0.35 if dark else 2.0


func set_dock_charging_active(charging: bool) -> void:
	if _dock_ring_mat != null:
		var col: Color = Color(0.22, 1.0, 0.45) if charging else Color(0.14, 0.78, 0.96)
		_dock_ring_mat.albedo_color = col
		_dock_ring_mat.emission = col


func get_world_stairwell_landmarks() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if template == null:
		return out
	for st in template.stairwells:
		var b_local: Vector2 = st.get("bottom_landing_xz", Vector2.ZERO)
		var t_local: Vector2 = st.get("top_landing_xz", Vector2.ZERO)
		var b_w: Vector3 = to_global(Vector3(b_local.x, 0.0, b_local.y))
		var t_w: Vector3 = to_global(Vector3(t_local.x, 0.0, t_local.y))
		out.append({
			"house_id": template.id,
			"name": str(st.get("name", "Stairs")),
			"bottom_xz": Vector2(b_w.x, b_w.z),
			"top_xz": Vector2(t_w.x, t_w.z),
		})
	return out


func _set_visuals_visible(node: Node, vis: bool) -> void:
	if node is MeshInstance3D or node is MultiMeshInstance3D:
		node.visible = vis
	for child in node.get_children():
		_set_visuals_visible(child, vis)


func _add_wall_with_openings(
	parent: Node3D,
	w_name: String,
	p1: Vector2,
	p2: Vector2,
	base_y: float,
	wall_h: float,
	wall_t: float,
	wall_mat: Material,
	openings: Array
) -> void:
	var diff: Vector2 = p2 - p1
	var total_len: float = diff.length()
	if total_len < 0.05:
		return
	var dir: Vector2 = diff / total_len
	var wall_rot_y: float = -atan2(diff.y, diff.x)

	var frame_mat := _mat(template.trim_color, 0.55, 0.0)
	var blind_mat := _mat(Color(0.92, 0.90, 0.86), 0.65, 0.0)
	var glass_mat := StandardMaterial3D.new()
	glass_mat.albedo_color = Color(0.58, 0.84, 0.98, 0.22)
	glass_mat.roughness = 0.08
	glass_mat.metallic = 0.15
	glass_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var sorted_ops: Array = openings.duplicate()
	sorted_ops.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["offset"]) < float(b["offset"]))

	var cursor: float = 0.0
	var seg_idx: int = 0

	for oi in range(sorted_ops.size()):
		var op: Dictionary = sorted_ops[oi]
		var kind: String = str(op.get("kind", "window"))
		var center_off: float = float(op["offset"])
		var op_w: float = float(op["width"])
		var sill_y: float = float(op.get("sill_y", 0.0 if kind == "door" else 0.85))
		var head_y: float = float(op.get("head_y", 2.45 if kind == "door" else 2.35))
		var mullions: int = int(op.get("mullions", 0))

		var start_off: float = clampf(center_off - op_w * 0.5, 0.1, total_len - 0.1)
		var end_off: float = clampf(center_off + op_w * 0.5, start_off + 0.2, total_len - 0.1)

		if start_off - cursor > 0.05:
			_add_wall(parent, "%s_Pier_%d" % [w_name, seg_idx], p1 + dir * cursor, p1 + dir * start_off, base_y, wall_h, wall_t, wall_mat)
			seg_idx += 1

		var op_mid: Vector2 = p1 + dir * ((start_off + end_off) * 0.5)
		var actual_w: float = end_off - start_off
		var op_h: float = head_y - sill_y
		var op_root := Node3D.new()
		op_root.name = "%s_%s_%d" % [w_name, kind.capitalize(), oi]
		op_root.position = Vector3(op_mid.x, base_y, op_mid.y)
		op_root.rotation.y = wall_rot_y
		parent.add_child(op_root)

		var head_h: float = wall_h - head_y
		if head_h > 0.04:
			_add_static_box(op_root, "HeaderWall", Vector3(0.0, head_y + head_h * 0.5, 0.0), Vector3(actual_w, head_h, wall_t), wall_mat)

		if kind == "door":
			if bool(op.get("beacon", false)):
				_add_entry_beacon(op_root, Vector3(0.0, 0.015, 0.0), Vector3(maxf(actual_w - 0.2, 0.5), 0.02, 0.16))
			cursor = end_off
			continue

		## Window opening: sill + casing + clear glass pane (Layer 1+3) + MultiMesh Venetian blinds
		if sill_y > 0.04:
			_add_static_box(op_root, "SillWall", Vector3(0.0, sill_y * 0.5, 0.0), Vector3(actual_w, sill_y, wall_t), wall_mat)

		var frame_t: float = 0.07
		_add_static_box(op_root, "FrameLeft", Vector3(-actual_w * 0.5 + frame_t * 0.5, sill_y + op_h * 0.5, 0.0), Vector3(frame_t, op_h, wall_t + 0.03), frame_mat)
		_add_static_box(op_root, "FrameRight", Vector3(actual_w * 0.5 - frame_t * 0.5, sill_y + op_h * 0.5, 0.0), Vector3(frame_t, op_h, wall_t + 0.03), frame_mat)
		_add_static_box(op_root, "FrameSill", Vector3(0.0, sill_y + 0.03, 0.0), Vector3(actual_w, 0.06, wall_t + 0.06), frame_mat)
		_add_static_box(op_root, "FrameHead", Vector3(0.0, head_y - 0.03, 0.0), Vector3(actual_w, 0.06, wall_t + 0.03), frame_mat)
		if mullions >= 1:
			_add_static_box(op_root, "CenterMullion", Vector3(0.0, sill_y + op_h * 0.5, 0.0), Vector3(0.055, op_h, 0.07), frame_mat)

		var glass_body := StaticBody3D.new()
		glass_body.name = "GlassPane"
		glass_body.collision_layer = HouseBuilder.MASK_GLASS_PANE
		glass_body.collision_mask = 0
		glass_body.position = Vector3(0.0, sill_y + op_h * 0.5, 0.0)
		var g_col := CollisionShape3D.new()
		var g_shape := BoxShape3D.new()
		g_shape.size = Vector3(maxf(actual_w - frame_t * 2.0, 0.1), maxf(op_h - 0.08, 0.1), 0.025)
		g_col.shape = g_shape
		glass_body.add_child(g_col)
		var g_mesh_inst := MeshInstance3D.new()
		var g_box := BoxMesh.new()
		g_box.size = g_shape.size
		g_mesh_inst.mesh = g_box
		g_mesh_inst.material_override = glass_mat
		glass_body.add_child(g_mesh_inst)
		op_root.add_child(glass_body)

		var local_z_dir := Vector2(sin(wall_rot_y), cos(wall_rot_y))
		var blind_z: float = 0.06 if local_z_dir.dot(-op_mid) >= 0.0 else -0.06
		var blind_w: float = maxf(actual_w - frame_t * 2.0 - 0.02, 0.1)
		_add_visual_box(op_root, "BlindsHeadrail", Vector3(0.0, head_y - 0.055, blind_z), Vector3(blind_w, 0.045, 0.05), frame_mat)

		var slat_count: int = 8
		var slats_mm := MultiMesh.new()
		slats_mm.transform_format = MultiMesh.TRANSFORM_3D
		var s_box := BoxMesh.new()
		s_box.size = Vector3(blind_w, (op_h / float(slat_count)) * 0.92, 0.008)
		slats_mm.mesh = s_box
		slats_mm.instance_count = slat_count
		var slats_mmi := MultiMeshInstance3D.new()
		slats_mmi.name = "BlindsSlatsMultiMesh"
		slats_mmi.multimesh = slats_mm
		slats_mmi.material_override = blind_mat
		op_root.add_child(slats_mmi)

		var closed_body := StaticBody3D.new()
		closed_body.collision_layer = 0
		closed_body.collision_mask = 0
		closed_body.position = Vector3(0.0, sill_y + op_h * 0.5, blind_z)
		var cb_col := CollisionShape3D.new()
		var cb_shape := BoxShape3D.new()
		cb_shape.size = Vector3(blind_w, op_h - 0.06, 0.025)
		cb_col.shape = cb_shape
		closed_body.add_child(cb_col)
		op_root.add_child(closed_body)

		var tilted_body := StaticBody3D.new()
		tilted_body.collision_layer = 0
		tilted_body.collision_mask = 0
		tilted_body.position = Vector3(0.0, sill_y + op_h * 0.5, blind_z)
		for k in range(4):
			var frac_x: float = (float(k) + 0.5) / 4.0 - 0.5
			var sc := CollisionShape3D.new()
			var s_shape := BoxShape3D.new()
			s_shape.size = Vector3(0.07, op_h - 0.08, 0.03)
			sc.shape = s_shape
			sc.position = Vector3(frac_x * blind_w, 0.0, 0.0)
			tilted_body.add_child(sc)
		op_root.add_child(tilted_body)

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
		_add_wall(parent, "%s_Pier_%d" % [w_name, seg_idx], p1 + dir * cursor, p2, base_y, wall_h, wall_t, wall_mat)


func _build_charging_dock_pad(parent: Node3D, base_pos: Vector3) -> void:
	var pad_mat := _mat(Color(0.12, 0.14, 0.18), 0.45, 0.0)
	_add_static_box(parent, "ChargingDockBase", base_pos + Vector3(0.0, 0.015, 0.0), Vector3(0.75, 0.03, 0.75), pad_mat)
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
	ring.position = base_pos + Vector3(0.0, 0.033, 0.0)
	ring.material_override = _dock_ring_mat
	parent.add_child(ring)


func _build_staircase_run(parent: Node3D, start_pos: Vector3, run_dir: Vector3, run_len: float, stair_w: float, total_rise: float, step_count: int = 14) -> void:
	var steps: int = maxi(step_count, 3)
	var step_depth: float = run_len / float(steps)
	var step_rise: float = total_rise / float(steps)
	var tread_mat := _mat(Color(0.62, 0.46, 0.30), 0.72, 0.0)
	var riser_mat := _mat(Color(0.46, 0.44, 0.42), 0.85, 0.0)
	var is_along_z: bool = absf(run_dir.z) > 0.5
	for i in range(steps):
		var top_y: float = float(i + 1) * step_rise
		var p: Vector3 = start_pos + run_dir * ((float(i) + 0.5) * step_depth)
		var sz: Vector3 = Vector3(stair_w, top_y, step_depth + 0.01) if is_along_z else Vector3(step_depth + 0.01, top_y, stair_w)
		var t_sz: Vector3 = Vector3(stair_w + 0.02, 0.025, step_depth + 0.02) if is_along_z else Vector3(step_depth + 0.02, 0.025, stair_w + 0.02)
		_add_static_box(parent, "Step_%d" % i, Vector3(p.x, start_pos.y + top_y * 0.5, p.z), sz, riser_mat)
		_add_visual_box(parent, "Tread_%d" % i, Vector3(p.x, start_pos.y + top_y + 0.01, p.z), t_sz, tread_mat)


func _add_gable_roof(parent: Node3D, base_center: Vector3, width_x: float, depth_z: float, peak_h: float, color: Color, ridge_along_x: bool) -> void:
	var roof_mat := _mat(color, 0.88, 0.05)
	_add_static_box(parent, "CeilingCollider", base_center + Vector3(0.0, 0.1, 0.0), Vector3(width_x - 0.6, 0.2, depth_z - 0.6), roof_mat)
	var prism := PrismMesh.new()
	prism.size = Vector3(depth_z, peak_h, width_x) if ridge_along_x else Vector3(width_x, peak_h, depth_z)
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


func _mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


func _add_wall(parent: Node3D, w_name: String, p1: Vector2, p2: Vector2, base_y: float, wall_h: float, wall_t: float, mat: Material) -> void:
	var mid: Vector2 = (p1 + p2) * 0.5
	var diff: Vector2 = p2 - p1
	var length: float = diff.length()
	if length < 0.05:
		return
	var angle: float = atan2(diff.y, diff.x)
	var body := StaticBody3D.new()
	body.name = w_name
	body.collision_layer = HouseBuilder.MASK_SOLID_OPAQUE
	body.position = Vector3(mid.x, base_y + wall_h * 0.5, mid.y)
	body.rotation.y = -angle

	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(length, wall_h, wall_t)
	col.shape = shape
	body.add_child(col)

	var mesh_inst := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(length, wall_h, wall_t)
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


func _bake_opaque_geometry(root: Node3D, batch_name: String) -> void:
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
		if mat == null or mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or mat.emission_enabled:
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
