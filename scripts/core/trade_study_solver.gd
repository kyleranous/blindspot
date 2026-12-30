class_name TradeStudySolver
extends RefCounted
## Parametric airframe mass, T/W, 1 km range, cantilever deflection & 25 g payload sweep solver,
## plus 2D SVG flat-pattern generator for folded cardboard box-beam arms.

const GRAVITY: float = 9.80665
const LIPO_USABLE_FRACTION: float = 0.80
const RANGE_RESERVE_FRACTION: float = 0.25 ## 25% reserve for wind/avoidance
const MAX_DEFLECTION_MM: float = 5.0
const MIN_SAFETY_FACTOR: float = 1.5
const MIN_TW_RATIO: float = 2.0
const TARGET_ONE_WAY_RANGE_M: float = 1000.0


static func evaluate(
	airframe: AirframeConfig,
	active_modules: Array[DroneModuleConfig],
	extra_payload_g: float = 0.0
) -> Dictionary:
	var modules_mass_g: float = 0.0
	var modules_power_w: float = 0.0
	for mod in active_modules:
		if mod != null:
			modules_mass_g += mod.mass_g
			modules_power_w += mod.power_draw_w

	var propulsion_mass_g: float = 4.0 * airframe.motor_mass_each_g
	var total_mass_g: float = (
		airframe.frame_mass_g
		+ airframe.sled_base_mass_g
		+ propulsion_mass_g
		+ airframe.battery_mass_g
		+ modules_mass_g
		+ extra_payload_g
	)
	var total_max_thrust_g: float = 4.0 * airframe.max_thrust_per_motor_g
	var tw_ratio: float = total_max_thrust_g / maxf(total_mass_g, 1.0)
	var tw_pass: bool = tw_ratio >= MIN_TW_RATIO

	## Power & 1 km Range Model
	var hover_prop_power_w: float = total_mass_g / maxf(airframe.hover_efficiency_g_per_w, 1.0)
	var cruise_prop_power_w: float = hover_prop_power_w * 1.18
	var avionics_power_w: float = airframe.avionics_base_power_w + modules_power_w
	var total_hover_power_w: float = hover_prop_power_w + avionics_power_w
	var total_cruise_power_w: float = cruise_prop_power_w + avionics_power_w

	var nominal_voltage_v: float = float(airframe.battery_cells) * 3.7
	var usable_energy_wh: float = (airframe.battery_capacity_mah / 1000.0) * nominal_voltage_v * LIPO_USABLE_FRACTION
	var hover_time_min: float = (usable_energy_wh / maxf(total_hover_power_w, 1.0)) * 60.0
	var cruise_time_min: float = (usable_energy_wh / maxf(total_cruise_power_w, 1.0)) * 60.0
	var usable_cruise_s: float = cruise_time_min * 60.0 * (1.0 - RANGE_RESERVE_FRACTION)
	var total_path_range_m: float = usable_cruise_s * airframe.cruise_speed_mps
	var round_trip_radius_m: float = total_path_range_m * 0.5
	var one_way_1km_pass: bool = total_path_range_m >= TARGET_ONE_WAY_RANGE_M
	var round_trip_1km_pass: bool = round_trip_radius_m >= TARGET_ONE_WAY_RANGE_M

	## Cantilever Arm Deflection & Bending Stress (2.5G maneuver load per arm)
	var arm_total_mm: float = airframe.get_effective_arm_length_mm()
	var cantilever_len_mm: float = maxf(arm_total_mm - 42.0, 40.0) ## Outside gusseted hub
	var maneuver_load_g: float = minf((total_mass_g / 4.0) * 2.5, airframe.max_thrust_per_motor_g)
	var load_n: float = (maneuver_load_g / 1000.0) * GRAVITY
	var inertia_mm4: float = maxf(airframe.get_area_moment_of_inertia_mm4(), 0.01)
	var e_mpa: float = maxf(airframe.youngs_modulus_mpa, 1.0)
	var tip_deflection_mm: float = (load_n * pow(cantilever_len_mm, 3.0)) / (3.0 * e_mpa * inertia_mm4)

	var bending_moment_nmm: float = load_n * cantilever_len_mm
	var half_height_mm: float = (
		airframe.wall_thickness_mm * 0.5
		if airframe.frame_material == "cardboard_flat"
		else airframe.arm_height_mm * 0.5
	)
	var bending_stress_mpa: float = (bending_moment_nmm * half_height_mm) / inertia_mm4
	var rib_factor: float = 1.0
	if airframe.frame_material == "cardboard_box_beam" and airframe.rib_spacing_mm > 50.0:
		rib_factor = clampf(50.0 / airframe.rib_spacing_mm, 0.45, 1.0)
	var effective_yield_mpa: float = airframe.yield_stress_mpa * rib_factor
	var safety_factor: float = effective_yield_mpa / maxf(bending_stress_mpa, 0.001)
	var structural_pass: bool = (tip_deflection_mm <= MAX_DEFLECTION_MM) and (safety_factor >= MIN_SAFETY_FACTOR)

	var bottleneck: String = "NONE (ALL PASS)"
	if not tw_pass:
		bottleneck = "THRUST (<2:1 T/W)"
	elif not structural_pass:
		bottleneck = "STRUCTURAL (DEFLECTION/SF)"
	elif not one_way_1km_pass:
		bottleneck = "BATTERY/RANGE (<1 km)"

	return {
		"total_mass_g": total_mass_g,
		"modules_mass_g": modules_mass_g,
		"extra_payload_g": extra_payload_g,
		"total_max_thrust_g": total_max_thrust_g,
		"tw_ratio": tw_ratio,
		"tw_pass": tw_pass,
		"hover_power_w": total_hover_power_w,
		"cruise_power_w": total_cruise_power_w,
		"avionics_power_w": avionics_power_w,
		"usable_energy_wh": usable_energy_wh,
		"hover_time_min": hover_time_min,
		"cruise_time_min": cruise_time_min,
		"total_path_range_m": total_path_range_m,
		"round_trip_radius_m": round_trip_radius_m,
		"one_way_1km_pass": one_way_1km_pass,
		"round_trip_1km_pass": round_trip_1km_pass,
		"arm_length_mm": arm_total_mm,
		"diagonal_span_mm": airframe.get_diagonal_span_mm(),
		"inertia_mm4": inertia_mm4,
		"tip_deflection_mm": tip_deflection_mm,
		"safety_factor": safety_factor,
		"structural_pass": structural_pass,
		"all_pass": tw_pass and structural_pass and one_way_1km_pass,
		"bottleneck": bottleneck,
	}


static func sweep_max_payload(
	airframe: AirframeConfig,
	active_modules: Array[DroneModuleConfig]
) -> Dictionary:
	var baseline: Dictionary = evaluate(airframe, active_modules, 0.0)
	if not baseline["all_pass"]:
		return {
			"max_payload_g": 0.0,
			"bottleneck": baseline["bottleneck"],
			"baseline": baseline,
		}

	var best_payload_g: float = 0.0
	var first_bottleneck: String = "MAX SWEEP (5000g)"
	for step_g in range(25, 5025, 25):
		var res: Dictionary = evaluate(airframe, active_modules, float(step_g))
		if not res["all_pass"]:
			first_bottleneck = res["bottleneck"]
			break
		best_payload_g = float(step_g)

	return {
		"max_payload_g": best_payload_g,
		"bottleneck": first_bottleneck,
		"baseline": baseline,
	}


static func export_cardboard_flat_pattern_svg(
	airframe: AirframeConfig,
	output_path: String
) -> Error:
	## Exports a 1:1 mm SVG flat pattern for a folded closed box-beam arm + internal bulkhead ribs.
	## Solid black = through-cut, Dashed red = inner-liner V-groove score, Blue = rib alignment marks.
	var l_mm: float = airframe.get_effective_arm_length_mm()
	var w_mm: float = airframe.arm_width_mm
	var h_mm: float = airframe.arm_height_mm
	var tab_mm: float = 12.0
	var total_unfolded_h: float = w_mm + h_mm + w_mm + h_mm + tab_mm
	var pad: float = 15.0
	var rib_count: int = maxi(2, int(floor(l_mm / maxf(airframe.rib_spacing_mm, 20.0))))
	var svg_w: float = pad * 2.0 + l_mm + 20.0 + float(rib_count) * (w_mm + 8.0)
	var svg_h: float = pad * 2.0 + total_unfolded_h + 30.0

	var lines: PackedStringArray = PackedStringArray()
	lines.append('<?xml version="1.0" encoding="UTF-8"?>')
	lines.append('<svg xmlns="http://www.w3.org/2000/svg" width="%.1fmm" height="%.1fmm" viewBox="0 0 %.1f %.1f">' % [svg_w, svg_h, svg_w, svg_h])
	lines.append('  <title>%s - Box-Beam Arm Flat Pattern</title>' % airframe.display_name)
	lines.append('  <style>')
	lines.append('    .cut { fill: none; stroke: #111111; stroke-width: 0.4; }')
	lines.append('    .score { fill: none; stroke: #d62828; stroke-width: 0.35; stroke-dasharray: 3,2; }')
	lines.append('    .rib { fill: none; stroke: #1d4ed8; stroke-width: 0.3; stroke-dasharray: 1.5,1.5; }')
	lines.append('    .label { font-family: monospace; font-size: 4px; fill: #222222; }')
	lines.append('  </style>')
	lines.append('  <text class="label" x="%.1f" y="10">%s | Arm: %.1fmm | Box: %.1fx%.1fmm | Ribs every %.1fmm (Flutes: HORIZONTAL)</text>' % [
		pad, airframe.display_name, l_mm, w_mm, h_mm, airframe.rib_spacing_mm
	])

	## Outer through-cut rectangle for unfolded closed box-beam arm
	lines.append('  <rect class="cut" x="%.1f" y="%.1f" width="%.1f" height="%.1f" />' % [pad, pad + 6.0, l_mm, total_unfolded_h])

	## Horizontal inner-liner V-groove score lines
	var y_cursor: float = pad + 6.0
	var panel_heights: Array[float] = [w_mm, h_mm, w_mm, h_mm]
	for ph in panel_heights:
		y_cursor += ph
		lines.append('  <line class="score" x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" />' % [pad, y_cursor, pad + l_mm, y_cursor])

	## Internal bulkhead rib alignment marks along arm span
	var x_rib: float = airframe.rib_spacing_mm
	while x_rib < l_mm - 10.0:
		lines.append('  <line class="rib" x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" />' % [pad + x_rib, pad + 6.0, pad + x_rib, pad + 6.0 + total_unfolded_h])
		x_rib += airframe.rib_spacing_mm

	## Bulkhead rib cutouts beside the arm
	var rib_w: float = maxf(w_mm - 2.0 * airframe.wall_thickness_mm, 8.0)
	var rib_h: float = maxf(h_mm - 2.0 * airframe.wall_thickness_mm, 8.0)
	var rx: float = pad + l_mm + 16.0
	for i in range(rib_count):
		lines.append('  <rect class="cut" x="%.1f" y="%.1f" width="%.1f" height="%.1f" />' % [rx, pad + 6.0, rib_w, rib_h])
		lines.append('  <text class="label" x="%.1f" y="%.1f">R%d</text>' % [rx + 1.5, pad + 11.0, i + 1])
		rx += rib_w + 6.0

	lines.append('</svg>')

	var dir_path: String = output_path.get_base_dir()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))
	var f: FileAccess = FileAccess.open(output_path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string("\n".join(lines))
	f.close()
	return OK
