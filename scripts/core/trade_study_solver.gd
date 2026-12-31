class_name TradeStudySolver
extends RefCounted
## Parametric airframe mass, T/W, 1 km range, cantilever deflection, hardpoint/prop-clearance,
## companion bus/power budgets, true 3D CG offset & 25 g payload sweep solver,
## plus 2D SVG flat-pattern generator for folded cardboard box-beam arms.

const GRAVITY: float = 9.80665
const LIPO_USABLE_FRACTION: float = 0.80
const RANGE_RESERVE_FRACTION: float = 0.25 ## 25% reserve for wind/avoidance
const MAX_DEFLECTION_MM: float = 5.0
const MIN_SAFETY_FACTOR: float = 1.5
const MIN_TW_RATIO: float = 2.0
const TARGET_ONE_WAY_RANGE_M: float = 1000.0
const MIN_PROP_CLEARANCE_MM: float = 6.0
const MAX_CG_ARM_FRACTION: float = 0.12 ## Horizontal CG offset warning threshold (% of arm length)
const PROP_PLANE_Y_M: float = 0.034
const PROP_DISC_HALF_H_M: float = 0.002


static func evaluate(
	airframe: AirframeConfig,
	active_modules: Array[DroneModuleConfig],
	extra_payload_g: float = 0.0,
	hardpoint_assignments: Dictionary = {}
) -> Dictionary:
	var modules_mass_g: float = 0.0
	var modules_power_w: float = 0.0
	for mod in active_modules:
		if mod != null:
			modules_mass_g += mod.mass_g
			modules_power_w += mod.power_draw_w

	## Resolve per-arm motor & propeller specs (supports field-repair asymmetric builds!)
	var arm_comp: Dictionary = PropulsionSolver.resolve_arm_components(airframe)
	var arm_motors: Array[MotorConfig] = arm_comp["motors"]
	var arm_props: Array[PropellerConfig] = arm_comp["props"]
	var propulsion_mass_g: float = 0.0
	for i in range(4):
		propulsion_mass_g += arm_motors[i].mass_g + arm_props[i].mass_g

	var total_mass_g: float = (
		airframe.frame_mass_g
		+ airframe.sled_base_mass_g
		+ propulsion_mass_g
		+ airframe.battery_mass_g
		+ modules_mass_g
		+ extra_payload_g
	)

	## Physical Hardpoints, Per-Arm Prop Clearance, Companion Bus/Power Budgets & True 3D CG
	var integration: Dictionary = evaluate_hardware_integration(airframe, active_modules, extra_payload_g, hardpoint_assignments)
	var cg_offset_m: Vector3 = (integration["cg_offset_mm"] as Vector3) / 1000.0
	var prop_sol: Dictionary = PropulsionSolver.solve(airframe, total_mass_g, cg_offset_m)
	var asymmetry_pass: bool = bool(prop_sol["asymmetry_pass"])

	var total_max_thrust_g: float = float(prop_sol["total_max_thrust_g"])
	var tw_ratio: float = total_max_thrust_g / maxf(total_mass_g, 1.0)
	var tw_pass: bool = tw_ratio >= MIN_TW_RATIO

	## Power & 1 km Range Model (using true per-arm average hover efficiency)
	var eff_g_per_w: float = maxf(float(prop_sol["avg_hover_efficiency_g_per_w"]), 1.0)
	var hover_prop_power_w: float = total_mass_g / eff_g_per_w
	var cruise_prop_power_w: float = hover_prop_power_w * 1.18
	var avionics_power_w: float = airframe.avionics_base_power_w + modules_power_w
	var total_hover_power_w: float = hover_prop_power_w + avionics_power_w
	var total_cruise_power_w: float = cruise_prop_power_w + avionics_power_w

	var nominal_voltage_v: float = float(airframe.battery_cells) * 3.7
	var usable_energy_wh: float = (airframe.battery_capacity_mah / 1000.0) * nominal_voltage_v * LIPO_USABLE_FRACTION
	var hover_time_min: float = (usable_energy_wh / maxf(total_hover_power_w, 1.0)) * 60.0
	var cruise_time_min: float = (usable_energy_wh / maxf(total_cruise_power_w, 1.0)) * 60.0
	var usable_cruise_s: float = cruise_time_min * 60.0 * (1.0 - RANGE_RESERVE_FRACTION)
	var total_path_range_m: float = usable_cruise_s * airframe.cruise_speed_mps * float(prop_sol["speed_scale"])
	var round_trip_radius_m: float = total_path_range_m * 0.5
	var one_way_1km_pass: bool = total_path_range_m >= TARGET_ONE_WAY_RANGE_M
	var round_trip_1km_pass: bool = round_trip_radius_m >= TARGET_ONE_WAY_RANGE_M

	## Cantilever Arm Deflection & Bending Stress (2.5G maneuver load per arm)
	var arm_total_mm: float = airframe.get_effective_arm_length_mm()
	var cantilever_len_mm: float = maxf(arm_total_mm - 42.0, 40.0) ## Outside gusseted hub
	var peak_arm_thrust_g: float = 0.0
	var arm_max_n: PackedFloat32Array = prop_sol["arm_max_thrust_n"]
	for i in range(4):
		peak_arm_thrust_g = maxf(peak_arm_thrust_g, (arm_max_n[i] / GRAVITY) * 1000.0)
	var maneuver_load_g: float = minf((total_mass_g / 4.0) * 2.5, maxf(peak_arm_thrust_g, airframe.max_thrust_per_motor_g))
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

	var hardpoints_pass: bool = bool(integration["hardpoints_pass"])
	var prop_clearance_pass: bool = bool(integration["prop_clearance_pass"])
	var bus_budget_pass: bool = bool(integration["bus_budget_pass"])
	var cg_pass: bool = bool(integration["cg_pass"])

	var combined_warnings := PackedStringArray()
	for w in (integration["warnings"] as PackedStringArray):
		combined_warnings.append(w)
	for w in (prop_sol["warnings"] as PackedStringArray):
		combined_warnings.append(w)

	var flight_physics_pass: bool = tw_pass and structural_pass and one_way_1km_pass and asymmetry_pass
	var all_pass: bool = flight_physics_pass and hardpoints_pass and prop_clearance_pass and bus_budget_pass and cg_pass

	var bottleneck: String = "NONE (ALL PASS)"
	if not tw_pass:
		bottleneck = "THRUST (<2:1 T/W)"
	elif not asymmetry_pass:
		bottleneck = "ASYMMETRIC PROPULSION"
	elif not structural_pass:
		bottleneck = "STRUCTURAL (DEFLECTION/SF)"
	elif not prop_clearance_pass:
		bottleneck = "PROP STRIKE (<%.0fmm)" % MIN_PROP_CLEARANCE_MM
	elif not hardpoints_pass:
		bottleneck = "HARDPOINT CONFLICT"
	elif not bus_budget_pass:
		bottleneck = "BUS / POWER BUDGET"
	elif not cg_pass:
		bottleneck = "CG OFFSET (>%.0fmm)" % float(integration["cg_max_horiz_mm"])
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
		"hardpoints_pass": hardpoints_pass,
		"prop_clearance_pass": prop_clearance_pass,
		"bus_budget_pass": bus_budget_pass,
		"cg_pass": cg_pass,
		"asymmetry_pass": asymmetry_pass,
		"propulsion": prop_sol,
		"cg_offset_mm": integration["cg_offset_mm"],
		"cg_horiz_mm": integration["cg_horiz_mm"],
		"cg_max_horiz_mm": integration["cg_max_horiz_mm"],
		"min_prop_clearance_mm": integration["min_prop_clearance_mm"],
		"bus_usage": integration["bus_usage"],
		"bus_limits": integration["bus_limits"],
		"hardpoint_usage": integration["hardpoint_usage"],
		"module_positions_m": integration["module_positions_m"],
		"module_hardpoints": integration["module_hardpoints"],
		"warnings": combined_warnings,
		"all_pass": all_pass,
		"flight_physics_pass": flight_physics_pass,
		"bottleneck": bottleneck,
	}


static func evaluate_hardware_integration(
	airframe: AirframeConfig,
	active_modules: Array[DroneModuleConfig],
	extra_payload_g: float = 0.0,
	hardpoint_assignments: Dictionary = {}
) -> Dictionary:
	var hps: Array[Dictionary] = airframe.get_effective_hardpoints()
	var hp_by_id: Dictionary = {}
	var hp_usage: Dictionary = {}
	for hp in hps:
		var hid: String = str(hp.get("id", ""))
		hp_by_id[hid] = hp
		hp_usage[hid] = {
			"count": 0,
			"capacity": int(hp.get("capacity", 1)),
			"mass_g": 0.0,
			"max_mass_g": float(hp.get("max_mass_g", 150.0)),
			"modules": [] as Array[String],
			"has_conflict": false,
		}

	var bus_limits: Dictionary = airframe.get_effective_bus_budget()
	var bus_usage: Dictionary = {
		"usb": 0,
		"uart": 0,
		"spi": 0,
		"i2c": 0,
		"ethernet": 0,
		"rail_5v_w": 0.0,
		"rail_12v_w": 0.0,
	}

	var hardpoint_issues: PackedStringArray = PackedStringArray()
	var prop_issues: PackedStringArray = PackedStringArray()
	var bus_issues: PackedStringArray = PackedStringArray()
	var module_positions_m: Dictionary = {}
	var resolved_hps: Dictionary = {}
	var seen_eeprom: Dictionary = {}

	var arm_tips_3d: Array[Vector3] = PropulsionSolver.get_arm_positions_m(airframe)
	var arm_comp: Dictionary = PropulsionSolver.resolve_arm_components(airframe)
	var arm_motors: Array[MotorConfig] = arm_comp["motors"]
	var arm_props: Array[PropellerConfig] = arm_comp["props"]

	## Mass moments for true 3D CG (meters * grams) — uses exact per-arm motor+prop masses at arm tips!
	var weighted_pos_gm: Vector3 = Vector3.ZERO
	var total_cg_mass_g: float = 0.0
	weighted_pos_gm += Vector3(0.0, 0.0, 0.0) * airframe.frame_mass_g
	total_cg_mass_g += airframe.frame_mass_g
	weighted_pos_gm += Vector3(0.0, 0.028, 0.0) * airframe.sled_base_mass_g
	total_cg_mass_g += airframe.sled_base_mass_g
	weighted_pos_gm += Vector3(0.0, -0.028, 0.0) * airframe.battery_mass_g
	total_cg_mass_g += airframe.battery_mass_g
	for i in range(4):
		var m_tip_g: float = arm_motors[i].mass_g + arm_props[i].mass_g
		var m_pos: Vector3 = arm_tips_3d[i] + Vector3(0.0, 0.018, 0.0)
		weighted_pos_gm += m_pos * m_tip_g
		total_cg_mass_g += m_tip_g
	if extra_payload_g > 0.0:
		weighted_pos_gm += Vector3(0.0, -0.045, 0.0) * extra_payload_g
		total_cg_mass_g += extra_payload_g

	var min_prop_clr_mm: float = 999.0

	for mod in active_modules:
		if mod == null:
			continue

		## 1. Resolve hardpoint assignment
		var assigned_hp: String = str(hardpoint_assignments.get(mod.id, mod.preferred_hardpoint))
		if assigned_hp.is_empty() or not hp_by_id.has(assigned_hp):
			assigned_hp = mod.preferred_hardpoint
		resolved_hps[mod.id] = assigned_hp

		var compat: PackedStringArray = mod.get_effective_compatible_hardpoints()
		if not compat.is_empty() and not compat.has(assigned_hp):
			hardpoint_issues.append("INCOMPATIBLE BAY: %s not rated for %s" % [mod.id, assigned_hp])

		var mod_pos_m: Vector3 = mod.calibration_offset
		if hp_by_id.has(assigned_hp):
			var hp: Dictionary = hp_by_id[assigned_hp]
			var hp_pos: Vector3 = _arr_to_vec3(hp.get("pos_m", [0.0, 0.0, 0.0]))
			var hp_max_sz: Vector3 = _arr_to_vec3(hp.get("max_size_m", [0.1, 0.1, 0.1]))
			## Apply module fine offset when mounted in its preferred bay, else center cleanly on the rail
			var local_off: Vector3 = mod.mount_offset_m if assigned_hp == mod.preferred_hardpoint else Vector3.ZERO
			mod_pos_m = hp_pos + local_off

			var usage: Dictionary = hp_usage[assigned_hp]
			usage["count"] = int(usage["count"]) + 1
			usage["mass_g"] = float(usage["mass_g"]) + mod.mass_g
			(usage["modules"] as Array[String]).append(mod.id)

			if mod.visual_size.x > hp_max_sz.x + 0.002 or mod.visual_size.y > hp_max_sz.y + 0.002 or mod.visual_size.z > hp_max_sz.z + 0.002:
				usage["has_conflict"] = true
				hardpoint_issues.append("ENVELOPE EXCEEDED: %s too large for %s" % [mod.id, assigned_hp])
		else:
			hardpoint_issues.append("MISSING BAY: %s assigned to unknown '%s'" % [mod.id, assigned_hp])

		module_positions_m[mod.id] = mod_pos_m
		weighted_pos_gm += mod_pos_m * mod.mass_g
		total_cg_mass_g += mod.mass_g

		## 2. True 3D AABB-to-rotor-disc clearance check (per-arm topology & spare prop radius!)
		var half_sz: Vector3 = mod.visual_size * 0.5
		var box_min: Vector3 = mod_pos_m - half_sz
		var box_max: Vector3 = mod_pos_m + half_sz
		var mod_min_clr_mm: float = 999.0
		for i in range(4):
			var tip_xz := Vector2(arm_tips_3d[i].x, arm_tips_3d[i].z)
			var arm_prop_r_m: float = (arm_props[i].diameter_mm / 1000.0) * 0.5
			var px: float = clampf(tip_xz.x, box_min.x, box_max.x)
			var py: float = clampf(PROP_PLANE_Y_M, box_min.y, box_max.y)
			var pz: float = clampf(tip_xz.y, box_min.z, box_max.z)
			var horiz_d: float = maxf(0.0, Vector2(px - tip_xz.x, pz - tip_xz.y).length() - arm_prop_r_m)
			var vert_d: float = maxf(0.0, absf(py - PROP_PLANE_Y_M) - PROP_DISC_HALF_H_M)
			var clr_mm: float = sqrt(horiz_d * horiz_d + vert_d * vert_d) * 1000.0
			mod_min_clr_mm = minf(mod_min_clr_mm, clr_mm)
		min_prop_clr_mm = minf(min_prop_clr_mm, mod_min_clr_mm)
		if mod_min_clr_mm < MIN_PROP_CLEARANCE_MM:
			prop_issues.append("PROP STRIKE: %s on %s (%.1fmm clr < %.0fmm)" % [mod.id, assigned_hp, mod_min_clr_mm, MIN_PROP_CLEARANCE_MM])
			if hp_usage.has(assigned_hp):
				hp_usage[assigned_hp]["has_conflict"] = true

		## 3. Bus & power rail accounting + duplicate ID EEPROM check
		var ports: Dictionary = mod.get_effective_bus_ports()
		for bus_key in ports.keys():
			if bus_usage.has(bus_key):
				bus_usage[bus_key] = int(bus_usage[bus_key]) + int(ports[bus_key])
		if mod.power_rail == "12v":
			bus_usage["rail_12v_w"] = float(bus_usage["rail_12v_w"]) + mod.power_draw_w
		else:
			bus_usage["rail_5v_w"] = float(bus_usage["rail_5v_w"]) + mod.power_draw_w

		if not mod.eeprom_address.is_empty():
			if seen_eeprom.has(mod.eeprom_address):
				bus_issues.append("EEPROM CONFLICT: %s shares %s with %s" % [mod.id, mod.eeprom_address, str(seen_eeprom[mod.eeprom_address])])
			else:
				seen_eeprom[mod.eeprom_address] = mod.id

	## Check per-hardpoint capacity & mass limits
	for hid in hp_usage.keys():
		var u: Dictionary = hp_usage[hid]
		if int(u["count"]) > int(u["capacity"]):
			u["has_conflict"] = true
			hardpoint_issues.append("BAY FULL: %s (%d/%d slots)" % [hid, int(u["count"]), int(u["capacity"])])
		if float(u["mass_g"]) > float(u["max_mass_g"]) + 0.1:
			u["has_conflict"] = true
			hardpoint_issues.append("BAY OVERWEIGHT: %s (%.0f/%.0fg)" % [hid, float(u["mass_g"]), float(u["max_mass_g"])])

	## Check bus & power rail limits
	for bus_key in ["usb", "uart", "spi", "i2c", "ethernet"]:
		var used: int = int(bus_usage.get(bus_key, 0))
		var cap: int = int(bus_limits.get(bus_key, 0))
		if used > cap:
			bus_issues.append("BUS OVERLOAD: %s %d/%d ports" % [bus_key.to_upper(), used, cap])
	var used_5v: float = float(bus_usage["rail_5v_w"])
	var cap_5v: float = float(bus_limits.get("rail_5v_w", 15.0))
	if used_5v > cap_5v + 0.05:
		bus_issues.append("5V RAIL OVERLOAD: %.1f/%.1fW" % [used_5v, cap_5v])
	var used_12v: float = float(bus_usage["rail_12v_w"])
	var cap_12v: float = float(bus_limits.get("rail_12v_w", 24.0))
	if used_12v > cap_12v + 0.05:
		bus_issues.append("12V RAIL OVERLOAD: %.1f/%.1fW" % [used_12v, cap_12v])

	## True 3D CG offset
	var cg_m: Vector3 = weighted_pos_gm / maxf(total_cg_mass_g, 1.0)
	var cg_mm: Vector3 = cg_m * 1000.0
	var cg_horiz_mm: float = Vector2(cg_mm.x, cg_mm.z).length()
	var cg_max_horiz_mm: float = airframe.get_effective_arm_length_mm() * MAX_CG_ARM_FRACTION
	var cg_pass: bool = cg_horiz_mm <= cg_max_horiz_mm

	var warnings: PackedStringArray = PackedStringArray()
	for s in hardpoint_issues:
		warnings.append(s)
	for s in prop_issues:
		warnings.append(s)
	for s in bus_issues:
		warnings.append(s)
	if not cg_pass:
		warnings.append("CG OFFSET: %.1fmm horiz (limit %.1fmm)" % [cg_horiz_mm, cg_max_horiz_mm])

	return {
		"hardpoints_pass": hardpoint_issues.is_empty(),
		"prop_clearance_pass": prop_issues.is_empty(),
		"bus_budget_pass": bus_issues.is_empty(),
		"cg_pass": cg_pass,
		"cg_offset_mm": cg_mm,
		"cg_horiz_mm": cg_horiz_mm,
		"cg_max_horiz_mm": cg_max_horiz_mm,
		"min_prop_clearance_mm": min_prop_clr_mm if min_prop_clr_mm < 900.0 else 99.0,
		"bus_usage": bus_usage,
		"bus_limits": bus_limits,
		"hardpoint_usage": hp_usage,
		"module_positions_m": module_positions_m,
		"module_hardpoints": resolved_hps,
		"warnings": warnings,
	}


static func sweep_max_payload(
	airframe: AirframeConfig,
	active_modules: Array[DroneModuleConfig],
	hardpoint_assignments: Dictionary = {}
) -> Dictionary:
	var baseline: Dictionary = evaluate(airframe, active_modules, 0.0, hardpoint_assignments)
	if not bool(baseline["flight_physics_pass"]):
		return {
			"max_payload_g": 0.0,
			"bottleneck": baseline["bottleneck"],
			"baseline": baseline,
		}

	var best_payload_g: float = 0.0
	var first_bottleneck: String = "MAX SWEEP (5000g)"
	for step_g in range(25, 5025, 25):
		var res: Dictionary = evaluate(airframe, active_modules, float(step_g), hardpoint_assignments)
		if not bool(res["flight_physics_pass"]):
			first_bottleneck = res["bottleneck"]
			break
		best_payload_g = float(step_g)

	return {
		"max_payload_g": best_payload_g,
		"bottleneck": baseline["bottleneck"] if not bool(baseline["all_pass"]) else first_bottleneck,
		"baseline": baseline,
	}


static func format_integration_bbcode(cur: Dictionary) -> String:
	var cg: Vector3 = cur.get("cg_offset_mm", Vector3.ZERO) as Vector3
	var cg_h: float = float(cur.get("cg_horiz_mm", 0.0))
	var cg_col: String = "#4ade80" if bool(cur.get("cg_pass", true)) else "#f87171"
	var clr_mm: float = float(cur.get("min_prop_clearance_mm", 99.0))
	var clr_col: String = "#4ade80" if bool(cur.get("prop_clearance_pass", true)) else "#f87171"
	var bus_col: String = "#4ade80" if bool(cur.get("bus_budget_pass", true)) else "#f87171"

	var bu: Dictionary = cur.get("bus_usage", {})
	var bl: Dictionary = cur.get("bus_limits", {})
	var lines: PackedStringArray = PackedStringArray()
	lines.append(
		"[color=%s]CG: [b](%+.1f, %+.1f, %+.1f) mm[/b] (%.1fmm)[/color]  |  [color=%s]Prop Clr: [b]%.0f mm[/b][/color]" % [
			cg_col, cg.x, cg.y, cg.z, cg_h, clr_col, clr_mm
		]
	)
	lines.append(
		"[color=%s]Bus: USB %d/%d · UART %d/%d · SPI %d/%d · I2C %d/%d · ETH %d/%d[/color]" % [
			bus_col,
			int(bu.get("usb", 0)), int(bl.get("usb", 2)),
			int(bu.get("uart", 0)), int(bl.get("uart", 4)),
			int(bu.get("spi", 0)), int(bl.get("spi", 2)),
			int(bu.get("i2c", 0)), int(bl.get("i2c", 4)),
			int(bu.get("ethernet", 0)), int(bl.get("ethernet", 1)),
		]
	)
	lines.append(
		"[color=%s]Rails: 5V %.1f/%.0fW · 12V %.1f/%.0fW[/color]" % [
			bus_col,
			float(bu.get("rail_5v_w", 0.0)), float(bl.get("rail_5v_w", 15.0)),
			float(bu.get("rail_12v_w", 0.0)), float(bl.get("rail_12v_w", 24.0)),
		]
	)
	var prop_sol: Variant = cur.get("propulsion", {})
	if prop_sol is Dictionary and not (prop_sol as Dictionary).is_empty():
		var ps: Dictionary = prop_sol as Dictionary
		var is_asym: bool = bool(ps.get("is_asymmetric", false))
		var asym_ok: bool = bool(ps.get("asymmetry_pass", true))
		var st: String = str(ps.get("status", "SYMMETRIC"))
		if is_asym or not asym_ok or st != "SYMMETRIC":
			var ht: PackedFloat32Array = ps.get("hover_throttles", PackedFloat32Array([0.25, 0.25, 0.25, 0.25]))
			var margin_pct: float = float(ps.get("saturation_margin", 0.5)) * 100.0
			var tilt_cap: float = float(ps.get("max_tilt_deg", 24.0))
			var p_col: String = "#4ade80" if st == "ASYMMETRIC_SAFE" else ("#fbbf24" if st == "DERATED_FIELD_REPAIR" else "#f87171")
			lines.append(
				"[color=%s]Mixer (%s): M1-4 [b]%.0f/%.0f/%.0f/%.0f%%[/b] · Mgn %.0f%% · MaxTilt %.0f°[/color]" % [
					p_col, st, ht[0] * 100.0, ht[1] * 100.0, ht[2] * 100.0, ht[3] * 100.0, margin_pct, tilt_cap
				]
			)
	var warns: Variant = cur.get("warnings", PackedStringArray())
	if warns is PackedStringArray and not (warns as PackedStringArray).is_empty():
		var w_list: PackedStringArray = warns as PackedStringArray
		var shown: int = mini(w_list.size(), 3)
		for i in range(shown):
			lines.append("[color=#f87171][b]FAIL:[/b] %s[/color]" % w_list[i])
		if w_list.size() > shown:
			lines.append("[color=#f87171]+ %d more integration warnings[/color]" % (w_list.size() - shown))
	return "\n".join(lines)


static func _arr_to_vec3(v: Variant) -> Vector3:
	if v is Array and (v as Array).size() >= 3:
		return Vector3(float(v[0]), float(v[1]), float(v[2]))
	return Vector3.ZERO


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

	var y0: float = pad + 6.0
	lines.append('  <rect class="cut" x="%.1f" y="%.1f" width="%.1f" height="%.1f" />' % [pad, y0, l_mm, total_unfolded_h])

	var y_folds: Array[float] = [y0 + w_mm, y0 + w_mm + h_mm, y0 + 2.0 * w_mm + h_mm, y0 + 2.0 * w_mm + 2.0 * h_mm]
	for yf in y_folds:
		lines.append('  <line class="score" x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" />' % [pad, yf, pad + l_mm, yf])

	var rib_step: float = l_mm / float(rib_count + 1)
	for i in range(1, rib_count + 1):
		var xr: float = pad + rib_step * float(i)
		lines.append('  <line class="rib" x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" />' % [xr, y0, xr, y0 + total_unfolded_h - tab_mm])

	var rib_x0: float = pad + l_mm + 16.0
	var inner_w: float = maxf(w_mm - 2.0 * airframe.wall_thickness_mm, 4.0)
	var inner_h: float = maxf(h_mm - 2.0 * airframe.wall_thickness_mm, 4.0)
	for i in range(rib_count):
		var rx: float = rib_x0 + float(i) * (w_mm + 8.0)
		lines.append('  <rect class="cut" x="%.1f" y="%.1f" width="%.1f" height="%.1f" />' % [rx, y0, inner_w, inner_h])
		lines.append('  <text class="label" x="%.1f" y="%.1f">RIB %d</text>' % [rx, y0 + inner_h + 5.0, i + 1])

	lines.append('</svg>')
	var f: FileAccess = FileAccess.open(output_path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string("\n".join(lines))
	f.close()
	return OK
