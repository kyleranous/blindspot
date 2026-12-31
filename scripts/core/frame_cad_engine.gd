class_name FrameCadEngine
extends RefCounted
## Parametric Frame CAD, structural FEA (cantilever bending, torsional twist, natural frequency),
## 3D vertex-colored stress heatmap mesh generator, 2D SVG/DXF & 3D STL/OBJ exporters,
## and external CAD importer (.step/.stp, .dxf, .dwg, .stl, .obj).

const GRAVITY: float = 9.80665
const CAD_EXPORT_DIR: String = "user://exports/cad"
const MIN_NATURAL_FREQ_HZ: float = 45.0

const MATERIAL_PRESETS: Array = [
	{"name": "BC-Flute Cardboard", "e_mpa": 950.0, "yield_mpa": 12.0, "density": 0.45, "color": Color(0.76, 0.59, 0.38)},
	{"name": "PETG (3D Printed)", "e_mpa": 2100.0, "yield_mpa": 48.0, "density": 1.27, "color": Color(0.20, 0.60, 0.78)},
	{"name": "PA12-CF Nylon", "e_mpa": 7500.0, "yield_mpa": 95.0, "density": 1.18, "color": Color(0.22, 0.25, 0.30)},
	{"name": "3K Carbon Fiber", "e_mpa": 70000.0, "yield_mpa": 600.0, "density": 1.55, "color": Color(0.14, 0.16, 0.20)},
	{"name": "6061-T6 Aluminum", "e_mpa": 68900.0, "yield_mpa": 276.0, "density": 2.70, "color": Color(0.72, 0.76, 0.80)},
]


static func estimate_frame_mass_g(airframe: AirframeConfig, density_g_cm3: float = 0.55) -> float:
	var arm_tips: Array[Vector3] = PropulsionSolver.get_arm_positions_m(airframe)
	var total_arm_len_mm: float = 0.0
	for tip in arm_tips:
		total_arm_len_mm += tip.length() * 1000.0
	if airframe.topology == "h_frame":
		total_arm_len_mm *= 1.18

	var w: float = airframe.arm_width_mm
	var h: float = airframe.arm_height_mm
	var t: float = airframe.wall_thickness_mm
	var sec_area_mm2: float = 0.0
	match airframe.frame_material:
		"cardboard_flat":
			sec_area_mm2 = w * t
		"carbon_tube_16mm":
			var r_o: float = w * 0.5
			var r_i: float = maxf(r_o - t, 0.5)
			sec_area_mm2 = PI * (r_o * r_o - r_i * r_i)
		"printed_truss":
			sec_area_mm2 = (w * h - maxf(w - 2.0 * t, 0.0) * maxf(h - 2.0 * t, 0.0)) * 0.65
		_:
			sec_area_mm2 = w * h - maxf(w - 2.0 * t, 0.0) * maxf(h - 2.0 * t, 0.0)

	var arm_vol_cm3: float = (sec_area_mm2 * total_arm_len_mm) / 1000.0
	var hub_vol_cm3: float = (PI * 74.0 * 74.0 * maxf(t * 2.0, 4.0)) / 1000.0 * 0.65
	var rib_vol_cm3: float = 0.0
	if airframe.frame_material == "cardboard_box_beam":
		var n_ribs: float = maxf(8.0, total_arm_len_mm / maxf(airframe.rib_spacing_mm, 20.0))
		rib_vol_cm3 = (n_ribs * w * h * t) / 1000.0
	return maxf(25.0, snappedf((arm_vol_cm3 + hub_vol_cm3 + rib_vol_cm3) * density_g_cm3, 1.0))


static func analyze_frame(airframe: AirframeConfig, total_mass_g: float, load_g_factor: float = 2.5) -> Dictionary:
	var arm_tips: Array[Vector3] = PropulsionSolver.get_arm_positions_m(airframe)
	var max_arm_mm: float = airframe.get_effective_arm_length_mm()
	for tip in arm_tips:
		max_arm_mm = maxf(max_arm_mm, tip.length() * 1000.0)

	var cantilever_mm: float = maxf(max_arm_mm - 42.0, 40.0)
	var inertia_mm4: float = maxf(airframe.get_area_moment_of_inertia_mm4(), 0.01)
	var polar_j_mm4: float = _compute_torsional_j_mm4(airframe)
	var e_mpa: float = maxf(airframe.youngs_modulus_mpa, 1.0)
	var g_shear_mpa: float = e_mpa / 2.6

	var per_arm_load_g: float = (total_mass_g * 0.25) * maxf(load_g_factor, 0.5)
	var load_n: float = (per_arm_load_g / 1000.0) * GRAVITY
	var tip_deflection_mm: float = (load_n * pow(cantilever_mm, 3.0)) / (3.0 * e_mpa * inertia_mm4)

	var half_h_mm: float = (
		airframe.wall_thickness_mm * 0.5
		if airframe.frame_material == "cardboard_flat"
		else airframe.arm_height_mm * 0.5
	)
	var root_moment_nmm: float = load_n * cantilever_mm
	var root_stress_mpa: float = (root_moment_nmm * half_h_mm) / inertia_mm4

	var rib_factor: float = 1.0
	if airframe.frame_material == "cardboard_box_beam" and airframe.rib_spacing_mm > 50.0:
		rib_factor = clampf(50.0 / airframe.rib_spacing_mm, 0.45, 1.0)
	var eff_yield_mpa: float = maxf(airframe.yield_stress_mpa * rib_factor, 0.5)
	var safety_factor: float = eff_yield_mpa / maxf(root_stress_mpa, 0.001)

	## Torsional twist under peak yaw/motor reaction torque (N*mm)
	var max_motor_n: float = (airframe.max_thrust_per_motor_g / 1000.0) * GRAVITY
	var yaw_torque_nmm: float = max_motor_n * (airframe.prop_diameter_mm * 0.06) * maxf(load_g_factor / 2.5, 1.0)
	var twist_rad: float = (yaw_torque_nmm * cantilever_mm) / maxf(g_shear_mpa * polar_j_mm4, 0.01)
	var twist_deg: float = rad_to_deg(twist_rad)

	## Fundamental cantilever arm natural frequency f_n = (1/(2*pi)) * sqrt(k / m_eff)
	## Convert units carefully to SI (N/m and kg): E (N/mm^2)*1e6 -> N/m^2; I (mm^4)*1e-12 -> m^4; L (mm)*1e-3 -> m
	var ei_si: float = (e_mpa * 1e6) * (inertia_mm4 * 1e-12)
	var l_m: float = cantilever_mm / 1000.0
	var k_stiff_n_per_m: float = (3.0 * ei_si) / maxf(pow(l_m, 3.0), 1e-6)
	var arm_beam_mass_kg: float = maxf((airframe.frame_mass_g * 0.14) / 1000.0, 0.008)
	var tip_mass_kg: float = maxf((airframe.motor_mass_each_g + 6.0) / 1000.0, 0.012)
	var m_eff_kg: float = tip_mass_kg + 0.236 * arm_beam_mass_kg
	var nat_freq_hz: float = (1.0 / TAU) * sqrt(k_stiff_n_per_m / maxf(m_eff_kg, 0.005))
	var resonance_ok: bool = nat_freq_hz >= MIN_NATURAL_FREQ_HZ

	## Spanwise stress utilization ratios (8 stations from hub root s=0 to motor tip s=1)
	var station_ratios := PackedFloat32Array()
	for s_i in range(9):
		var s: float = float(s_i) / 8.0
		## Bending decays linearly to 0 at tip; slight tip stress riser at motor mount bolts
		var local_stress: float = root_stress_mpa * (1.0 - s) + (root_stress_mpa * 0.14 if s > 0.85 else 0.0)
		## Add torsional shear contribution via von Mises
		var shear_mpa: float = (yaw_torque_nmm * half_h_mm) / maxf(polar_j_mm4, 0.01)
		var vm_mpa: float = sqrt(local_stress * local_stress + 3.0 * shear_mpa * shear_mpa)
		station_ratios.append(vm_mpa / eff_yield_mpa)

	return {
		"load_g": load_g_factor,
		"cantilever_mm": cantilever_mm,
		"inertia_mm4": inertia_mm4,
		"polar_j_mm4": polar_j_mm4,
		"tip_deflection_mm": tip_deflection_mm,
		"root_stress_mpa": root_stress_mpa,
		"effective_yield_mpa": eff_yield_mpa,
		"safety_factor": safety_factor,
		"twist_deg": twist_deg,
		"natural_freq_hz": nat_freq_hz,
		"resonance_ok": resonance_ok,
		"station_ratios": station_ratios,
		"peak_utilization": station_ratios[0],
		"structural_pass": (tip_deflection_mm <= 5.0) and (safety_factor >= 1.5),
	}


static func _compute_torsional_j_mm4(airframe: AirframeConfig) -> float:
	var w: float = maxf(airframe.arm_width_mm, 4.0)
	var h: float = maxf(airframe.arm_height_mm, 2.0)
	var t: float = maxf(airframe.wall_thickness_mm, 0.8)
	match airframe.frame_material:
		"cardboard_flat":
			return (w * pow(t, 3.0)) / 3.0
		"carbon_tube_16mm":
			return airframe.get_area_moment_of_inertia_mm4() * 2.0
		"printed_truss":
			var a_m: float = maxf(w - t, 1.0) * maxf(h - t, 1.0)
			return (2.0 * t * a_m * a_m) / maxf(w + h - 2.0 * t, 2.0) * 0.55
		_:
			var a_m: float = maxf(w - t, 1.0) * maxf(h - t, 1.0)
			return (2.0 * t * a_m * a_m) / maxf(w + h - 2.0 * t, 2.0)


static func stress_ratio_to_color(ratio: float) -> Color:
	## Smooth FEA colormap: green (safe <25%) -> yellow (50%) -> orange (75%) -> red (>=100% yield)
	var r: float = clampf(ratio, 0.0, 1.2)
	if r < 0.35:
		return Color(0.14, 0.84, 0.42).lerp(Color(0.95, 0.84, 0.16), r / 0.35)
	elif r < 0.72:
		return Color(0.95, 0.84, 0.16).lerp(Color(0.98, 0.48, 0.12), (r - 0.35) / 0.37)
	else:
		return Color(0.98, 0.48, 0.12).lerp(Color(0.96, 0.14, 0.18), clampf((r - 0.72) / 0.32, 0.0, 1.0))


static func build_stress_heatmap_mesh(airframe: AirframeConfig, fea: Dictionary) -> ArrayMesh:
	## Builds a vertex-colored 8-segment 3D stress heatmap shell overlaid cleanly onto all 4 frame arms.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var ratios: PackedFloat32Array = fea.get("station_ratios", PackedFloat32Array([0.5, 0.4, 0.3, 0.25, 0.2, 0.15, 0.1, 0.08, 0.06]))
	var arm_tips: Array[Vector3] = PropulsionSolver.get_arm_positions_m(airframe)
	var hw: float = (airframe.arm_width_mm / 1000.0) * 0.5 + 0.0018
	var hh: float = (airframe.arm_height_mm / 1000.0) * 0.5 + 0.0018

	for i in range(4):
		var tip: Vector3 = arm_tips[i]
		var arm_len: float = maxf(tip.length(), 0.05)
		var fwd: Vector3 = tip / arm_len
		var right: Vector3 = Vector3.UP.cross(fwd).normalized()
		var up: Vector3 = Vector3.UP
		var root_start: Vector3 = fwd * 0.042

		for seg in range(8):
			var t0: float = float(seg) / 8.0
			var t1: float = float(seg + 1) / 8.0
			var p0: Vector3 = root_start.lerp(tip, t0)
			var p1: Vector3 = root_start.lerp(tip, t1)
			var c0: Color = stress_ratio_to_color(ratios[mini(seg, ratios.size() - 1)])
			var c1: Color = stress_ratio_to_color(ratios[mini(seg + 1, ratios.size() - 1)])
			_append_beam_segment(st, p0, p1, right, up, hw, hh, c0, c1)

	st.generate_normals()
	return st.commit()


static func create_heatmap_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 0.40
	mat.metallic = 0.05
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return mat


static func _append_beam_segment(
	st: SurfaceTool,
	p0: Vector3,
	p1: Vector3,
	right: Vector3,
	up: Vector3,
	hw: float,
	hh: float,
	c0: Color,
	c1: Color
) -> void:
	var r0 := [
		p0 - right * hw + up * hh,
		p0 + right * hw + up * hh,
		p0 + right * hw - up * hh,
		p0 - right * hw - up * hh,
	]
	var r1 := [
		p1 - right * hw + up * hh,
		p1 + right * hw + up * hh,
		p1 + right * hw - up * hh,
		p1 - right * hw - up * hh,
	]
	for face in range(4):
		var nf: int = (face + 1) % 4
		_add_quad_colored(st, r0[face], r0[nf], r1[nf], r1[face], c0, c0, c1, c1)


static func _add_quad_colored(
	st: SurfaceTool,
	v0: Vector3, v1: Vector3, v2: Vector3, v3: Vector3,
	c0: Color, c1: Color, c2: Color, c3: Color
) -> void:
	st.set_color(c0)
	st.add_vertex(v0)
	st.set_color(c1)
	st.add_vertex(v1)
	st.set_color(c2)
	st.add_vertex(v2)

	st.set_color(c0)
	st.add_vertex(v0)
	st.set_color(c2)
	st.add_vertex(v2)
	st.set_color(c3)
	st.add_vertex(v3)


## ============================================================================
## 2D & 3D CAD EXPORTERS (SVG, DXF, STL, OBJ)
## ============================================================================

static func ensure_cad_export_dir() -> Error:
	return DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CAD_EXPORT_DIR))


static func export_svg_2d(airframe: AirframeConfig, out_path: String = "") -> Dictionary:
	ensure_cad_export_dir()
	var path: String = out_path if not out_path.is_empty() else ("%s/%s_pattern.svg" % [CAD_EXPORT_DIR, _safe_name(airframe.id)])
	var err: Error = TradeStudySolver.export_cardboard_flat_pattern_svg(airframe, path)
	return {"ok": err == OK, "path": path, "abs_path": ProjectSettings.globalize_path(path), "error": "" if err == OK else "err %d" % err}


static func export_dxf_2d(airframe: AirframeConfig, out_path: String = "") -> Dictionary:
	## Exports a valid ASCII R12 DXF top-down frame plan (units = millimeters) for laser / CNC cutting.
	ensure_cad_export_dir()
	var path: String = out_path if not out_path.is_empty() else ("%s/%s_frame.dxf" % [CAD_EXPORT_DIR, _safe_name(airframe.id)])
	var arm_tips: Array[Vector3] = PropulsionSolver.get_arm_positions_m(airframe)
	var hw: float = airframe.arm_width_mm * 0.5

	var lines := PackedStringArray([
		"0", "SECTION",
		"2", "HEADER",
		"9", "$ACADVER",
		"1", "AC1009",
		"9", "$INSUNITS",
		"70", "4",
		"0", "ENDSEC",
		"0", "SECTION",
		"2", "ENTITIES",
	])

	## Center octagonal hub (radius 75 mm)
	var hub_r: float = 75.0
	for s in range(8):
		var a0: float = (TAU / 8.0) * float(s)
		var a1: float = (TAU / 8.0) * float(s + 1)
		_dxf_line(lines, "FRAME", cos(a0) * hub_r, sin(a0) * hub_r, cos(a1) * hub_r, sin(a1) * hub_r)

	## 4 Arm outlines + 16mm motor mount & M3 bolt circle holes
	for tip in arm_tips:
		var tx: float = tip.x * 1000.0
		var ty: float = -tip.z * 1000.0
		var v := Vector2(tx, ty)
		var ln: float = maxf(v.length(), 1.0)
		var d: Vector2 = v / ln
		var n := Vector2(-d.y, d.x) * hw
		var p_a: Vector2 = d * 42.0 + n
		var p_b: Vector2 = v + n
		var p_c: Vector2 = v - n
		var p_d: Vector2 = d * 42.0 - n
		_dxf_line(lines, "FRAME", p_a.x, p_a.y, p_b.x, p_b.y)
		_dxf_line(lines, "FRAME", p_b.x, p_b.y, p_c.x, p_c.y)
		_dxf_line(lines, "FRAME", p_c.x, p_c.y, p_d.x, p_d.y)
		_dxf_line(lines, "FRAME", p_d.x, p_d.y, p_a.x, p_a.y)
		_dxf_circle(lines, "HOLES", tx, ty, 4.0)
		for b in range(4):
			var ba: float = deg_to_rad(45.0 + 90.0 * float(b))
			_dxf_circle(lines, "HOLES", tx + cos(ba) * 8.0, ty + sin(ba) * 8.0, 1.6)

	lines.append_array(["0", "ENDSEC", "0", "EOF", ""])
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "Cannot open %s" % path}
	f.store_string("\n".join(lines))
	f.close()
	return {"ok": true, "path": path, "abs_path": ProjectSettings.globalize_path(path), "entities": 44}


static func _dxf_line(out: PackedStringArray, layer_name: String, x0: float, y0: float, x1: float, y1: float) -> void:
	out.append_array([
		"0", "LINE",
		"8", layer_name,
		"10", "%.3f" % x0,
		"20", "%.3f" % y0,
		"11", "%.3f" % x1,
		"21", "%.3f" % y1,
	])


static func _dxf_circle(out: PackedStringArray, layer_name: String, cx: float, cy: float, r: float) -> void:
	out.append_array([
		"0", "CIRCLE",
		"8", layer_name,
		"10", "%.3f" % cx,
		"20", "%.3f" % cy,
		"40", "%.3f" % r,
	])


static func _collect_frame_triangles_mm(airframe: AirframeConfig) -> PackedVector3Array:
	## Builds a watertight triangulated list of vertices (3 per triangle, in millimeters) for STL/OBJ export.
	var tris := PackedVector3Array()
	var arm_tips: Array[Vector3] = PropulsionSolver.get_arm_positions_m(airframe)
	var hw: float = airframe.arm_width_mm * 0.5
	var hh: float = airframe.arm_height_mm * 0.5

	## Center hub prism (140 x 32 x 140 mm)
	_append_box_tris(tris, Vector3.ZERO, Vector3.RIGHT, Vector3.UP, Vector3.BACK, 70.0, 16.0, 70.0)

	## 4 Arms + motor mount pads
	for tip in arm_tips:
		var tip_mm := Vector3(tip.x * 1000.0, 0.0, tip.z * 1000.0)
		var l_mm: float = maxf(tip_mm.length(), 10.0)
		var fwd: Vector3 = tip_mm / l_mm
		var right: Vector3 = Vector3.UP.cross(fwd).normalized()
		_append_box_tris(tris, tip_mm * 0.5, right, Vector3.UP, fwd, hw, hh, l_mm * 0.5)
		_append_box_tris(tris, tip_mm + Vector3(0.0, hh + 3.0, 0.0), right, Vector3.UP, fwd, 16.0, 3.0, 16.0)
	return tris


static func _append_box_tris(
	tris: PackedVector3Array,
	center: Vector3,
	ax_x: Vector3,
	ax_y: Vector3,
	ax_z: Vector3,
	hx: float,
	hy: float,
	hz: float
) -> void:
	var c := [
		center - ax_x * hx - ax_y * hy - ax_z * hz,
		center + ax_x * hx - ax_y * hy - ax_z * hz,
		center + ax_x * hx + ax_y * hy - ax_z * hz,
		center - ax_x * hx + ax_y * hy - ax_z * hz,
		center - ax_x * hx - ax_y * hy + ax_z * hz,
		center + ax_x * hx - ax_y * hy + ax_z * hz,
		center + ax_x * hx + ax_y * hy + ax_z * hz,
		center - ax_x * hx + ax_y * hy + ax_z * hz,
	]
	var quads := [
		[0, 3, 2, 1], [4, 5, 6, 7],
		[0, 1, 5, 4], [2, 3, 7, 6],
		[1, 2, 6, 5], [3, 0, 4, 7],
	]
	for q in quads:
		tris.append(c[q[0]])
		tris.append(c[q[1]])
		tris.append(c[q[2]])
		tris.append(c[q[0]])
		tris.append(c[q[2]])
		tris.append(c[q[3]])


static func export_stl_3d(airframe: AirframeConfig, out_path: String = "") -> Dictionary:
	ensure_cad_export_dir()
	var path: String = out_path if not out_path.is_empty() else ("%s/%s_frame.stl" % [CAD_EXPORT_DIR, _safe_name(airframe.id)])
	var tris: PackedVector3Array = _collect_frame_triangles_mm(airframe)
	var lines := PackedStringArray(["solid %s" % _safe_name(airframe.id)])
	for i in range(0, tris.size(), 3):
		var a: Vector3 = tris[i]
		var b: Vector3 = tris[i + 1]
		var c: Vector3 = tris[i + 2]
		var n: Vector3 = (b - a).cross(c - a).normalized()
		lines.append("  facet normal %.5f %.5f %.5f" % [n.x, n.y, n.z])
		lines.append("    outer loop")
		lines.append("      vertex %.3f %.3f %.3f" % [a.x, a.y, a.z])
		lines.append("      vertex %.3f %.3f %.3f" % [b.x, b.y, b.z])
		lines.append("      vertex %.3f %.3f %.3f" % [c.x, c.y, c.z])
		lines.append("    endloop")
		lines.append("  endfacet")
	lines.append("endsolid %s" % _safe_name(airframe.id))
	lines.append("")

	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "Cannot open %s" % path}
	f.store_string("\n".join(lines))
	f.close()
	return {"ok": true, "path": path, "abs_path": ProjectSettings.globalize_path(path), "triangles": tris.size() / 3}


static func export_obj_3d(airframe: AirframeConfig, out_path: String = "") -> Dictionary:
	ensure_cad_export_dir()
	var path: String = out_path if not out_path.is_empty() else ("%s/%s_frame.obj" % [CAD_EXPORT_DIR, _safe_name(airframe.id)])
	var tris: PackedVector3Array = _collect_frame_triangles_mm(airframe)
	var lines := PackedStringArray([
		"# Blindspot Parametric Frame CAD Export (units: millimeters)",
		"o %s" % _safe_name(airframe.id),
	])
	for v in tris:
		lines.append("v %.3f %.3f %.3f" % [v.x, v.y, v.z])
	for i in range(0, tris.size(), 3):
		lines.append("f %d %d %d" % [i + 1, i + 2, i + 3])
	lines.append("")

	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "Cannot open %s" % path}
	f.store_string("\n".join(lines))
	f.close()
	return {"ok": true, "path": path, "abs_path": ProjectSettings.globalize_path(path), "triangles": tris.size() / 3}


## ============================================================================
## EXTERNAL CAD IMPORTER (.step / .stp / .dxf / .dwg / .stl / .obj)
## ============================================================================

static func import_cad_file(file_path: String) -> Dictionary:
	if not FileAccess.file_exists(file_path):
		return {"ok": false, "error": "File not found: %s" % file_path}
	var ext: String = file_path.get_extension().to_lower()
	match ext:
		"step", "stp":
			return _import_step(file_path)
		"dxf":
			return _import_dxf(file_path)
		"dwg":
			return _import_dwg(file_path)
		"stl":
			return _import_stl(file_path)
		"obj":
			return _import_obj(file_path)
		_:
			return {"ok": false, "error": "Unsupported CAD format '.%s' (use .step, .stp, .dxf, .dwg, .stl, or .obj)" % ext}


static func _import_step(file_path: String) -> Dictionary:
	## Parses ISO 10303-21 STEP files: extracts PRODUCT name & CARTESIAN_POINT cloud to compute true 3D extents & preview shell.
	var text: String = FileAccess.get_file_as_string(file_path)
	if text.is_empty():
		return {"ok": false, "error": "Empty or unreadable STEP file"}

	var product_name: String = file_path.get_file().get_basename()
	var prod_rx := RegEx.new()
	prod_rx.compile("PRODUCT\\s*\\(\\s*'([^']*)'")
	var pm: RegExMatch = prod_rx.search(text)
	if pm != null and not pm.get_string(1).is_empty():
		product_name = pm.get_string(1)

	var pt_rx := RegEx.new()
	pt_rx.compile("CARTESIAN_POINT\\s*\\([^,]*,\\s*\\(\\s*([+-]?[0-9.eE+-]+)\\s*,\\s*([+-]?[0-9.eE+-]+)\\s*,\\s*([+-]?[0-9.eE+-]+)\\s*\\)")
	var matches: Array[RegExMatch] = pt_rx.search_all(text)
	if matches.is_empty():
		return {"ok": false, "error": "No CARTESIAN_POINT geometry found in STEP file"}

	var pts: Array[Vector3] = []
	var bmin := Vector3(INF, INF, INF)
	var bmax := Vector3(-INF, -INF, -INF)
	for m in matches:
		var p := Vector3(float(m.get_string(1)), float(m.get_string(2)), float(m.get_string(3)))
		pts.append(p)
		bmin = Vector3(minf(bmin.x, p.x), minf(bmin.y, p.y), minf(bmin.z, p.z))
		bmax = Vector3(maxf(bmax.x, p.x), maxf(bmax.y, p.y), maxf(bmax.z, p.z))

	var span: Vector3 = bmax - bmin
	var max_dim: float = maxf(span.x, maxf(span.y, span.z))
	## Auto-detect meters vs millimeters (drone frames are typically 100–1200 mm)
	var to_mm: float = 1000.0 if (max_dim > 0.01 and max_dim < 5.0) else 1.0
	var size_mm: Vector3 = span * to_mm
	var center: Vector3 = (bmin + bmax) * 0.5
	var arm_est_mm: float = clampf(Vector2(size_mm.x, size_mm.z).length() * 0.5, 70.0, 450.0)

	## Build 3D preview mesh from STEP point hull boxes (scaled to meters, centered at origin)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var scale_m: float = (to_mm / 1000.0)
	var tris := PackedVector3Array()
	_append_box_tris(
		tris,
		Vector3.ZERO,
		Vector3.RIGHT,
		Vector3.UP,
		Vector3.BACK,
		maxf(size_mm.x * 0.0005, 0.02),
		maxf(size_mm.y * 0.0005, 0.008),
		maxf(size_mm.z * 0.0005, 0.02)
	)
	var stride: int = maxi(1, pts.size() / 64)
	for i in range(0, pts.size(), stride):
		var pm_m: Vector3 = (pts[i] - center) * scale_m
		_append_box_tris(tris, pm_m, Vector3.RIGHT, Vector3.UP, Vector3.BACK, 0.005, 0.005, 0.005)
	for v in tris:
		st.add_vertex(v)
	st.generate_normals()

	return {
		"ok": true,
		"format": "STEP (ISO 10303-21)",
		"name": product_name,
		"entity_count": pts.size(),
		"size_mm": size_mm,
		"suggested_arm_mm": snappedf(arm_est_mm, 1.0),
		"mesh": st.commit(),
		"summary": "Imported STEP '%s': %d points | %.1f × %.1f × %.1f mm" % [
			product_name, pts.size(), size_mm.x, size_mm.y, size_mm.z
		],
	}


static func _import_dxf(file_path: String) -> Dictionary:
	var text: String = FileAccess.get_file_as_string(file_path)
	if text.is_empty():
		return {"ok": false, "error": "Empty or unreadable DXF file"}

	var raw_lines: PackedStringArray = text.replace("\r\n", "\n").split("\n")
	var segs: Array = []
	var circles: Array = []
	var cur_type: String = ""
	var x0: float = 0.0
	var y0: float = 0.0
	var x1: float = 0.0
	var y1: float = 0.0
	var rad: float = 0.0

	var i: int = 0
	while i + 1 < raw_lines.size():
		var code: String = raw_lines[i].strip_edges()
		var val: String = raw_lines[i + 1].strip_edges()
		i += 2
		if code == "0":
			if cur_type == "LINE":
				segs.append([Vector2(x0, y0), Vector2(x1, y1)])
			elif cur_type == "CIRCLE":
				circles.append([Vector2(x0, y0), rad])
			cur_type = val.to_upper()
			x0 = 0.0
			y0 = 0.0
			x1 = 0.0
			y1 = 0.0
			rad = 0.0
		elif cur_type == "LINE":
			match code:
				"10": x0 = float(val)
				"20": y0 = float(val)
				"11": x1 = float(val)
				"21": y1 = float(val)
		elif cur_type == "CIRCLE":
			match code:
				"10": x0 = float(val)
				"20": y0 = float(val)
				"40": rad = float(val)
	if cur_type == "LINE":
		segs.append([Vector2(x0, y0), Vector2(x1, y1)])
	elif cur_type == "CIRCLE":
		circles.append([Vector2(x0, y0), rad])

	if segs.is_empty() and circles.is_empty():
		return {"ok": false, "error": "No LINE or CIRCLE entities parsed from DXF"}

	var bmin := Vector2(INF, INF)
	var bmax := Vector2(-INF, -INF)
	for s in segs:
		var a: Vector2 = s[0]
		var b: Vector2 = s[1]
		bmin = Vector2(minf(bmin.x, minf(a.x, b.x)), minf(bmin.y, minf(a.y, b.y)))
		bmax = Vector2(maxf(bmax.x, maxf(a.x, b.x)), maxf(bmax.y, maxf(a.y, b.y)))
	for c in circles:
		var p: Vector2 = c[0]
		var r: float = float(c[1])
		bmin = Vector2(minf(bmin.x, p.x - r), minf(bmin.y, p.y - r))
		bmax = Vector2(maxf(bmax.x, p.x + r), maxf(bmax.y, p.y + r))

	var span_mm: Vector2 = bmax - bmin
	var center2: Vector2 = (bmin + bmax) * 0.5
	var tris := PackedVector3Array()
	for s in segs:
		var a: Vector2 = (s[0] - center2) / 1000.0
		var b: Vector2 = (s[1] - center2) / 1000.0
		var d2: Vector2 = b - a
		var ln: float = d2.length()
		if ln < 0.001:
			continue
		var fwd := Vector3(d2.x / ln, 0.0, -d2.y / ln)
		var right: Vector3 = Vector3.UP.cross(fwd).normalized()
		var mid := Vector3((a.x + b.x) * 0.5, 0.012, -(a.y + b.y) * 0.5)
		_append_box_tris(tris, mid, right, Vector3.UP, fwd, 0.0025, 0.006, ln * 0.5)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for v in tris:
		st.add_vertex(v)
	st.generate_normals()

	var arm_est_mm: float = clampf(span_mm.length() * 0.45, 70.0, 450.0)
	return {
		"ok": true,
		"format": "DXF (2D Extruded)",
		"name": file_path.get_file().get_basename(),
		"entity_count": segs.size() + circles.size(),
		"size_mm": Vector3(span_mm.x, 12.0, span_mm.y),
		"suggested_arm_mm": snappedf(arm_est_mm, 1.0),
		"mesh": st.commit(),
		"summary": "Imported DXF: %d lines, %d circles | %.1f × %.1f mm" % [segs.size(), circles.size(), span_mm.x, span_mm.y],
	}


static func _import_dwg(file_path: String) -> Dictionary:
	var f: FileAccess = FileAccess.open(file_path, FileAccess.READ)
	if f == null:
		return {"ok": false, "error": "Cannot read DWG file"}
	var header: String = f.get_buffer(6).get_string_from_ascii()
	f.close()

	## Try LibreDWG `dwg2dxf` converter if installed on system PATH
	var tmp_dxf: String = ProjectSettings.globalize_path("user://exports/cad/_tmp_dwg_convert.dxf")
	ensure_cad_export_dir()
	var output: Array = []
	var exit_code: int = OS.execute("dwg2dxf", PackedStringArray(["-o", tmp_dxf, file_path]), output, true)
	if exit_code == 0 and FileAccess.file_exists(tmp_dxf):
		var res: Dictionary = _import_dxf(tmp_dxf)
		res["format"] = "DWG (%s via dwg2dxf)" % header
		return res

	return {
		"ok": false,
		"dwg_version": header,
		"error": "Detected binary DWG (%s). Install LibreDWG (`dwg2dxf`) for direct import, or export as ASCII R12 `.dxf` / `.step`." % header,
	}


static func _import_stl(file_path: String) -> Dictionary:
	var bytes: PackedByteArray = FileAccess.get_file_as_bytes(file_path)
	if bytes.size() < 84:
		return {"ok": false, "error": "STL file too small"}

	var tris := PackedVector3Array()
	var head: String = bytes.slice(0, 80).get_string_from_ascii().strip_edges()
	var is_ascii: bool = head.begins_with("solid") and bytes.get_string_from_ascii().find("facet normal") != -1

	if is_ascii:
		var text: String = bytes.get_string_from_ascii()
		for raw_line in text.split("\n"):
			var l: String = raw_line.strip_edges()
			if l.begins_with("vertex "):
				var parts: PackedStringArray = l.split(" ", false)
				if parts.size() >= 4:
					tris.append(Vector3(float(parts[1]), float(parts[2]), float(parts[3])))
	else:
		var tri_count: int = bytes.decode_u32(80)
		var expected: int = 84 + tri_count * 50
		if expected > bytes.size():
			tri_count = (bytes.size() - 84) / 50
		for t_i in range(tri_count):
			var off: int = 84 + t_i * 50 + 12
			for v_i in range(3):
				var vo: int = off + v_i * 12
				tris.append(Vector3(bytes.decode_float(vo), bytes.decode_float(vo + 4), bytes.decode_float(vo + 8)))

	return _finalize_triangle_import(file_path, "STL", tris)


static func _import_obj(file_path: String) -> Dictionary:
	var text: String = FileAccess.get_file_as_string(file_path)
	if text.is_empty():
		return {"ok": false, "error": "Empty OBJ file"}
	var verts: Array[Vector3] = []
	var tris := PackedVector3Array()
	for raw_line in text.split("\n"):
		var l: String = raw_line.strip_edges()
		if l.begins_with("v "):
			var p: PackedStringArray = l.split(" ", false)
			if p.size() >= 4:
				verts.append(Vector3(float(p[1]), float(p[2]), float(p[3])))
		elif l.begins_with("f "):
			var p: PackedStringArray = l.split(" ", false)
			if p.size() >= 4:
				var f_idx: Array[int] = []
				for k in range(1, p.size()):
					var tok: String = p[k].split("/")[0]
					var idx: int = int(tok) - 1
					if idx >= 0 and idx < verts.size():
						f_idx.append(idx)
				for k in range(1, f_idx.size() - 1):
					tris.append(verts[f_idx[0]])
					tris.append(verts[f_idx[k]])
					tris.append(verts[f_idx[k + 1]])
	return _finalize_triangle_import(file_path, "OBJ", tris)


static func _finalize_triangle_import(file_path: String, fmt: String, tris: PackedVector3Array) -> Dictionary:
	if tris.size() < 3:
		return {"ok": false, "error": "No triangles parsed from %s" % fmt}
	var bmin := Vector3(INF, INF, INF)
	var bmax := Vector3(-INF, -INF, -INF)
	for v in tris:
		bmin = Vector3(minf(bmin.x, v.x), minf(bmin.y, v.y), minf(bmin.z, v.z))
		bmax = Vector3(maxf(bmax.x, v.x), maxf(bmax.y, v.y), maxf(bmax.z, v.z))
	var span: Vector3 = bmax - bmin
	var max_dim: float = maxf(span.x, maxf(span.y, span.z))
	var to_mm: float = 1000.0 if (max_dim > 0.01 and max_dim < 5.0) else 1.0
	var size_mm: Vector3 = span * to_mm
	var center: Vector3 = (bmin + bmax) * 0.5
	var scale_m: float = to_mm / 1000.0

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for v in tris:
		st.add_vertex((v - center) * scale_m)
	st.generate_normals()

	var arm_est_mm: float = clampf(Vector2(size_mm.x, size_mm.z).length() * 0.45, 70.0, 450.0)
	return {
		"ok": true,
		"format": fmt,
		"name": file_path.get_file().get_basename(),
		"entity_count": tris.size() / 3,
		"size_mm": size_mm,
		"suggested_arm_mm": snappedf(arm_est_mm, 1.0),
		"mesh": st.commit(),
		"summary": "Imported %s: %d tris | %.1f × %.1f × %.1f mm" % [fmt, tris.size() / 3, size_mm.x, size_mm.y, size_mm.z],
	}


static func _safe_name(raw: String) -> String:
	var out: String = ""
	for i in range(raw.length()):
		var ch: String = raw.substr(i, 1)
		if (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch == "_" or ch == "-":
			out += ch
		else:
			out += "_"
	return out if not out.is_empty() else "frame"
