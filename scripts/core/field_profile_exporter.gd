class_name FieldProfileExporter
extends RefCounted
## Exports deployable field-repair control profile bundles from the Blindspot Workbench & GCS:
##   1. blindspot_field_profile.json       (firmware-agnostic JSON manifest + Liftoff Balance Check)
##   2. blindspot_field_profile.toml       (human-editable TOML profile for Rust/Linux companion)
##   3. px4_ca_overlay.params              (PX4 QGC Control Allocation CA_ROTOR* + envelope derate)
##   4. ardupilot_field_overlay.param      (ArduPilot Mission Planner MOT_* / INS_POS1_* / ANGLE_MAX)
##   5. ardupilot_asymmetric_mixer.lua     (ArduPilot H743 Lua 2.5s Liftoff Balance Check & derate guard)

const EXPORT_ROOT_DIR: String = "user://exports/field_profiles"
const LIFTOFF_CHECK_DURATION_S: float = 2.5
const LIFTOFF_MAX_TRIM_DEG: float = 4.0
const LIFTOFF_MAX_SAT_PCT: float = 82.0
const LIFTOFF_MAX_YAW_RATE_DEG_S: float = 8.0
const LIFTOFF_ABORT_SAT_PCT: float = 90.0
const LIFTOFF_ABORT_ATT_DEG: float = 8.0


static func export_bundle(
	airframe: AirframeConfig,
	active_modules: Array[DroneModuleConfig],
	trade_eval: Dictionary,
	extra_payload_g: float = 0.0,
	hardpoint_assignments: Dictionary = {}
) -> Dictionary:
	if airframe == null:
		return {"ok": false, "error": "No airframe loaded"}

	var cur: Dictionary = trade_eval.get("current", trade_eval)
	if cur.is_empty():
		cur = TradeStudySolver.evaluate(airframe, active_modules, extra_payload_g, hardpoint_assignments)
	var prop_sol: Dictionary = cur.get("propulsion", {})
	if prop_sol.is_empty():
		var cg_m: Vector3 = (cur.get("cg_offset_mm", Vector3.ZERO) as Vector3) / 1000.0
		prop_sol = PropulsionSolver.solve(airframe, float(cur.get("total_mass_g", 900.0)), cg_m)

	var stamp: String = Time.get_datetime_string_from_system(true).replace(":", "").replace("-", "").replace("T", "_")
	var safe_id: String = _sanitize_id(airframe.id)
	var bundle_dir: String = "%s/%s_%s" % [EXPORT_ROOT_DIR, safe_id, stamp]
	var mk_err: Error = DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(bundle_dir))
	if mk_err != OK:
		return {"ok": false, "error": "Could not create export directory (err %d)" % mk_err}

	var manifest: Dictionary = _build_manifest(airframe, active_modules, cur, prop_sol, extra_payload_g, hardpoint_assignments)
	var files_written: PackedStringArray = PackedStringArray()

	var json_path: String = "%s/blindspot_field_profile.json" % bundle_dir
	var toml_path: String = "%s/blindspot_field_profile.toml" % bundle_dir
	var px4_path: String = "%s/px4_ca_overlay.params" % bundle_dir
	var ap_param_path: String = "%s/ardupilot_field_overlay.param" % bundle_dir
	var ap_lua_path: String = "%s/ardupilot_asymmetric_mixer.lua" % bundle_dir

	var err: Error = _write_text_file(json_path, JSON.stringify(manifest, "\t"))
	if err != OK:
		return {"ok": false, "error": "Failed writing JSON (err %d)" % err}
	files_written.append(json_path)

	err = _write_text_file(toml_path, _format_toml(manifest))
	if err != OK:
		return {"ok": false, "error": "Failed writing TOML (err %d)" % err}
	files_written.append(toml_path)

	err = _write_text_file(px4_path, _format_px4_params(airframe, manifest))
	if err != OK:
		return {"ok": false, "error": "Failed writing PX4 params (err %d)" % err}
	files_written.append(px4_path)

	err = _write_text_file(ap_param_path, _format_ardupilot_param(airframe, manifest))
	if err != OK:
		return {"ok": false, "error": "Failed writing ArduPilot param (err %d)" % err}
	files_written.append(ap_param_path)

	err = _write_text_file(ap_lua_path, _format_ardupilot_lua(manifest))
	if err != OK:
		return {"ok": false, "error": "Failed writing ArduPilot Lua (err %d)" % err}
	files_written.append(ap_lua_path)

	return {
		"ok": true,
		"bundle_dir": bundle_dir,
		"abs_dir": ProjectSettings.globalize_path(bundle_dir),
		"files": files_written,
		"status": str(prop_sol.get("status", "SYMMETRIC")),
		"manifest": manifest,
	}


static func _build_manifest(
	airframe: AirframeConfig,
	active_modules: Array[DroneModuleConfig],
	cur: Dictionary,
	prop_sol: Dictionary,
	extra_payload_g: float,
	hardpoint_assignments: Dictionary
) -> Dictionary:
	var cg_mm: Vector3 = cur.get("cg_offset_mm", Vector3.ZERO) as Vector3
	var cg_godot_m: Vector3 = cg_mm / 1000.0
	## Godot (+X right, +Y up, -Z forward) -> Aerospace FRD (+X front, +Y right, +Z down)
	var cg_frd_m := Vector3(-cg_godot_m.z, cg_godot_m.x, -cg_godot_m.y)

	var arms_src: Array = prop_sol.get("arms", [])
	var arms_out: Array[Dictionary] = []
	var avg_hover_u: float = 0.0
	var max_thrust_ref_n: float = 0.0
	for a in arms_src:
		max_thrust_ref_n = maxf(max_thrust_ref_n, float(a.get("max_thrust_n", 1.0)))
	max_thrust_ref_n = maxf(max_thrust_ref_n, 0.5)

	for a in arms_src:
		var pos_g: Vector3 = a.get("pos_m", Vector3.ZERO) as Vector3
		var pos_frd := Vector3(-pos_g.z, pos_g.x, -pos_g.y)
		var rel_frd: Vector3 = pos_frd - cg_frd_m
		var spin: float = float(a.get("spin", 1.0))
		var t_max_n: float = float(a.get("max_thrust_n", 1.0))
		var k_yaw: float = float(a.get("k_yaw", 0.011))
		var hover_u: float = float(a.get("hover_throttle", 0.25))
		avg_hover_u += hover_u

		## PX4 Control Allocation: CA_ROTORx_KM > 0 for CCW (+Z down CW reaction), < 0 for CW
		var px4_km: float = spin * clampf(k_yaw * 4.5, 0.025, 0.12)
		var px4_ct: float = clampf(6.5 * (t_max_n / max_thrust_ref_n), 1.5, 12.0)

		arms_out.append({
			"arm_index": int(a.get("arm_index", 0)),
			"label": str(a.get("label", "M1")),
			"motor_id": str(a.get("motor_id", "")),
			"motor_name": str(a.get("motor_name", "")),
			"prop_id": str(a.get("prop_id", "")),
			"prop_name": str(a.get("prop_name", "")),
			"spin_dir": "CCW" if spin > 0.0 else "CW",
			"spin_sign": spin,
			"pos_frd_m": [snappedf(pos_frd.x, 0.0001), snappedf(pos_frd.y, 0.0001), snappedf(pos_frd.z, 0.0001)],
			"rel_cg_frd_m": [snappedf(rel_frd.x, 0.0001), snappedf(rel_frd.y, 0.0001), snappedf(rel_frd.z, 0.0001)],
			"max_thrust_g": snappedf(float(a.get("max_thrust_g", 0.0)), 0.1),
			"max_thrust_n": snappedf(t_max_n, 0.001),
			"hover_throttle": snappedf(hover_u, 0.0001),
			"mixer_scale": snappedf(float(a.get("mixer_scale", 1.0)), 0.0001),
			"k_yaw_nm_per_n": snappedf(k_yaw, 0.00001),
			"px4_ct": snappedf(px4_ct, 0.001),
			"px4_km": snappedf(px4_km, 0.0001),
		})
	avg_hover_u = avg_hover_u / maxf(float(arms_out.size()), 1.0)

	var mods_out: Array[Dictionary] = []
	for mod in active_modules:
		if mod == null:
			continue
		mods_out.append({
			"id": mod.id,
			"display_name": mod.display_name,
			"hardpoint": str(hardpoint_assignments.get(mod.id, mod.preferred_hardpoint)),
			"mass_g": mod.mass_g,
			"power_w": mod.power_draw_w,
		})

	var envelope_scale: float = float(prop_sol.get("envelope_scale", 1.0))
	var max_tilt_deg: float = float(prop_sol.get("max_tilt_deg", 24.0))
	var speed_scale: float = float(prop_sol.get("speed_scale", 1.0))

	return {
		"schema_version": 1,
		"generator": "Blindspot Digital Twin v%s" % AppVersion.CURRENT,
		"generated_utc": Time.get_datetime_string_from_system(true) + "Z",
		"airframe": {
			"id": airframe.id,
			"display_name": airframe.display_name,
			"topology": airframe.topology,
			"frame_material": airframe.frame_material,
			"arm_length_mm": airframe.get_effective_arm_length_mm(),
			"total_mass_g": snappedf(float(cur.get("total_mass_g", 0.0)), 0.1),
			"extra_payload_g": snappedf(extra_payload_g, 0.1),
			"battery_cells": airframe.battery_cells,
			"battery_capacity_mah": airframe.battery_capacity_mah,
			"cg_offset_mm_godot": [snappedf(cg_mm.x, 0.1), snappedf(cg_mm.y, 0.1), snappedf(cg_mm.z, 0.1)],
			"cg_offset_m_frd": [snappedf(cg_frd_m.x, 0.0001), snappedf(cg_frd_m.y, 0.0001), snappedf(cg_frd_m.z, 0.0001)],
		},
		"propulsion": {
			"status": str(prop_sol.get("status", "SYMMETRIC")),
			"is_asymmetric": bool(prop_sol.get("is_asymmetric", false)),
			"asymmetry_pass": bool(prop_sol.get("asymmetry_pass", true)),
			"tw_ratio": snappedf(float(cur.get("tw_ratio", 0.0)), 0.01),
			"avg_hover_throttle": snappedf(avg_hover_u, 0.0001),
			"max_hover_throttle": snappedf(float(prop_sol.get("max_hover_throttle", avg_hover_u)), 0.0001),
			"saturation_margin": snappedf(float(prop_sol.get("saturation_margin", 0.5)), 0.0001),
			"yaw_bias_nm": snappedf(float(prop_sol.get("yaw_bias_nm", 0.0)), 0.0001),
			"envelope_scale": snappedf(envelope_scale, 0.001),
			"max_tilt_deg": snappedf(max_tilt_deg, 0.1),
			"max_cruise_speed_mps": snappedf(airframe.cruise_speed_mps * speed_scale, 0.01),
			"speed_scale": snappedf(speed_scale, 0.001),
		},
		"arms": arms_out,
		"modules": mods_out,
		"liftoff_balance_check": {
			"enabled": true,
			"duration_s": LIFTOFF_CHECK_DURATION_S,
			"target_check_alt_m": 0.45,
			"max_attitude_trim_deg": LIFTOFF_MAX_TRIM_DEG,
			"max_motor_saturation_pct": LIFTOFF_MAX_SAT_PCT,
			"max_yaw_drift_deg_s": LIFTOFF_MAX_YAW_RATE_DEG_S,
			"abort_motor_saturation_pct": LIFTOFF_ABORT_SAT_PCT,
			"abort_attitude_err_deg": LIFTOFF_ABORT_ATT_DEG,
			"procedure": [
				"1. Verify spare motor spin direction (M1 FR=CCW, M2 RR=CW, M3 RL=CCW, M4 FL=CW) with props off.",
				"2. Flash px4_ca_overlay.params OR ardupilot_field_overlay.param + ardupilot_asymmetric_mixer.lua.",
				"3. Arm in stabilized hover and climb gently to 0.45 m for a 2.5 s Liftoff Balance Check.",
				"4. Confirm roll/pitch trim <= 4.0 deg, yaw drift < 8.0 deg/s, and peak motor output <= 82%.",
				"5. Land immediately if any motor exceeds 90% or attitude error exceeds 8.0 deg.",
			],
		},
	}


static func _format_toml(m: Dictionary) -> String:
	var af: Dictionary = m["airframe"]
	var pr: Dictionary = m["propulsion"]
	var lbc: Dictionary = m["liftoff_balance_check"]
	var lines := PackedStringArray()
	lines.append("# Blindspot Deployable Field-Repair Base Profile (TOML)")
	lines.append('schema_version = %d' % int(m["schema_version"]))
	lines.append('generator = "%s"' % str(m["generator"]))
	lines.append('generated_utc = "%s"' % str(m["generated_utc"]))
	lines.append("")
	lines.append("[airframe]")
	lines.append('id = "%s"' % str(af["id"]))
	lines.append('display_name = "%s"' % str(af["display_name"]).replace('"', '\\"'))
	lines.append('topology = "%s"' % str(af["topology"]))
	lines.append('frame_material = "%s"' % str(af["frame_material"]))
	lines.append("arm_length_mm = %.1f" % float(af["arm_length_mm"]))
	lines.append("total_mass_g = %.1f" % float(af["total_mass_g"]))
	lines.append("extra_payload_g = %.1f" % float(af["extra_payload_g"]))
	var cg_frd: Array = af["cg_offset_m_frd"]
	lines.append("cg_offset_m_frd = [%.4f, %.4f, %.4f]" % [float(cg_frd[0]), float(cg_frd[1]), float(cg_frd[2])])
	lines.append("")
	lines.append("[propulsion]")
	lines.append('status = "%s"' % str(pr["status"]))
	lines.append("is_asymmetric = %s" % ("true" if bool(pr["is_asymmetric"]) else "false"))
	lines.append("asymmetry_pass = %s" % ("true" if bool(pr["asymmetry_pass"]) else "false"))
	lines.append("tw_ratio = %.2f" % float(pr["tw_ratio"]))
	lines.append("avg_hover_throttle = %.4f" % float(pr["avg_hover_throttle"]))
	lines.append("max_hover_throttle = %.4f" % float(pr["max_hover_throttle"]))
	lines.append("saturation_margin = %.4f" % float(pr["saturation_margin"]))
	lines.append("yaw_bias_nm = %.4f" % float(pr["yaw_bias_nm"]))
	lines.append("envelope_scale = %.3f" % float(pr["envelope_scale"]))
	lines.append("max_tilt_deg = %.1f" % float(pr["max_tilt_deg"]))
	lines.append("max_cruise_speed_mps = %.2f" % float(pr["max_cruise_speed_mps"]))
	lines.append("")
	lines.append("[liftoff_balance_check]")
	lines.append("enabled = true")
	lines.append("duration_s = %.1f" % float(lbc["duration_s"]))
	lines.append("target_check_alt_m = %.2f" % float(lbc["target_check_alt_m"]))
	lines.append("max_attitude_trim_deg = %.1f" % float(lbc["max_attitude_trim_deg"]))
	lines.append("max_motor_saturation_pct = %.1f" % float(lbc["max_motor_saturation_pct"]))
	lines.append("max_yaw_drift_deg_s = %.1f" % float(lbc["max_yaw_drift_deg_s"]))
	lines.append("abort_motor_saturation_pct = %.1f" % float(lbc["abort_motor_saturation_pct"]))
	lines.append("abort_attitude_err_deg = %.1f" % float(lbc["abort_attitude_err_deg"]))

	for arm in (m["arms"] as Array):
		var rel: Array = arm["rel_cg_frd_m"]
		lines.append("")
		lines.append("[[arms]]")
		lines.append("arm_index = %d" % int(arm["arm_index"]))
		lines.append('label = "%s"' % str(arm["label"]))
		lines.append('motor_id = "%s"' % str(arm["motor_id"]))
		lines.append('prop_id = "%s"' % str(arm["prop_id"]))
		lines.append('spin_dir = "%s"' % str(arm["spin_dir"]))
		lines.append("rel_cg_frd_m = [%.4f, %.4f, %.4f]" % [float(rel[0]), float(rel[1]), float(rel[2])])
		lines.append("max_thrust_g = %.1f" % float(arm["max_thrust_g"]))
		lines.append("hover_throttle = %.4f" % float(arm["hover_throttle"]))
		lines.append("mixer_scale = %.4f" % float(arm["mixer_scale"]))
		lines.append("px4_ct = %.3f" % float(arm["px4_ct"]))
		lines.append("px4_km = %.4f" % float(arm["px4_km"]))

	lines.append("")
	return "\n".join(lines)


static func _format_px4_params(airframe: AirframeConfig, m: Dictionary) -> String:
	var pr: Dictionary = m["propulsion"]
	var af: Dictionary = m["airframe"]
	var env_s: float = float(pr["envelope_scale"])
	var max_tilt: float = float(pr["max_tilt_deg"])
	var max_xy_vel: float = float(pr["max_cruise_speed_mps"])
	var avg_hover: float = clampf(float(pr["avg_hover_throttle"]), 0.15, 0.80)
	var rate_rp: float = clampf(220.0 * env_s, 90.0, 220.0)
	var z_vel_up: float = clampf(2.5 * env_s, 1.0, 2.5)

	var lines := PackedStringArray()
	lines.append("# Onboard parameters for PX4 Control Allocation (QGroundControl format)")
	lines.append("# Generated by %s | %s" % [str(m["generator"]), str(m["generated_utc"])])
	lines.append("# Airframe: %s (%s) | Status: %s | Mass: %.0fg" % [
		airframe.display_name, airframe.topology, str(pr["status"]), float(af["total_mass_g"])
	])
	lines.append("# Liftoff Balance Check: hover 2.5s @ 0.45m; abort if tilt > %.0f deg or motor > %.0f%%" % [
		LIFTOFF_ABORT_ATT_DEG, LIFTOFF_ABORT_SAT_PCT
	])
	lines.append("# Vehicle-Id\tComponent-Id\tName\tValue\tType")
	lines.append("1\t1\tCA_AIRFRAME\t0\t6")
	lines.append("1\t1\tCA_ROTOR_COUNT\t4\t6")

	for arm in (m["arms"] as Array):
		var idx: int = int(arm["arm_index"])
		var rel: Array = arm["rel_cg_frd_m"]
		lines.append("# %s: %s + %s (%s, hover %.1f%%)" % [
			str(arm["label"]), str(arm["motor_id"]), str(arm["prop_id"]), str(arm["spin_dir"]), float(arm["hover_throttle"]) * 100.0
		])
		lines.append("1\t1\tCA_ROTOR%d_PX\t%.4f\t9" % [idx, float(rel[0])])
		lines.append("1\t1\tCA_ROTOR%d_PY\t%.4f\t9" % [idx, float(rel[1])])
		lines.append("1\t1\tCA_ROTOR%d_PZ\t%.4f\t9" % [idx, float(rel[2])])
		lines.append("1\t1\tCA_ROTOR%d_CT\t%.3f\t9" % [idx, float(arm["px4_ct"])])
		lines.append("1\t1\tCA_ROTOR%d_KM\t%.4f\t9" % [idx, float(arm["px4_km"])])

	lines.append("1\t1\tMPC_THR_HOVER\t%.3f\t9" % avg_hover)
	lines.append("1\t1\tMPC_TILTMAX_AIR\t%.1f\t9" % max_tilt)
	lines.append("1\t1\tMPC_XY_VEL_MAX\t%.2f\t9" % max_xy_vel)
	lines.append("1\t1\tMPC_Z_VEL_MAX_UP\t%.2f\t9" % z_vel_up)
	lines.append("1\t1\tMC_ROLLRATE_MAX\t%.1f\t9" % rate_rp)
	lines.append("1\t1\tMC_PITCHRATE_MAX\t%.1f\t9" % rate_rp)
	lines.append("")
	return "\n".join(lines)


static func _format_ardupilot_param(airframe: AirframeConfig, m: Dictionary) -> String:
	var pr: Dictionary = m["propulsion"]
	var af: Dictionary = m["airframe"]
	var cg_frd: Array = af["cg_offset_m_frd"]
	var env_s: float = float(pr["envelope_scale"])
	var avg_hover: float = clampf(float(pr["avg_hover_throttle"]), 0.15, 0.80)
	var angle_max_cdeg: int = int(round(float(pr["max_tilt_deg"]) * 100.0))
	var wpnav_speed_cms: int = int(round(float(pr["max_cruise_speed_mps"]) * 100.0))
	var ang_p: float = clampf(4.5 * sqrt(env_s), 2.8, 4.5)

	var lines := PackedStringArray()
	lines.append("# ArduPilot Copter Field-Repair Overlay (.param - Mission Planner / MAVProxy)")
	lines.append("# Generated by %s | %s" % [str(m["generator"]), str(m["generated_utc"])])
	lines.append("# Airframe: %s (%s) | Status: %s | Mass: %.0fg" % [
		airframe.display_name, airframe.topology, str(pr["status"]), float(af["total_mass_g"])
	])
	lines.append("# Companion script: copy ardupilot_asymmetric_mixer.lua to APM/scripts/ on SD card.")
	lines.append("FRAME_CLASS,1")
	lines.append("FRAME_TYPE,1")
	lines.append("MOT_THST_HOVER,%.3f" % avg_hover)
	lines.append("MOT_HOVER_LEARN,2")
	lines.append("ANGLE_MAX,%d" % angle_max_cdeg)
	lines.append("WPNAV_SPEED,%d" % wpnav_speed_cms)
	lines.append("ATC_ANG_RLL_P,%.3f" % ang_p)
	lines.append("ATC_ANG_PIT_P,%.3f" % ang_p)
	## IMU position relative to true CG in FRD meters (FC sits near geometric origin 0,0,0 -> offset = -CG)
	lines.append("INS_POS1_X,%.4f" % (-float(cg_frd[0])))
	lines.append("INS_POS1_Y,%.4f" % (-float(cg_frd[1])))
	lines.append("INS_POS1_Z,%.4f" % (-float(cg_frd[2])))
	lines.append("SCR_ENABLE,1")
	lines.append("")
	return "\n".join(lines)


static func _format_ardupilot_lua(m: Dictionary) -> String:
	var af: Dictionary = m["airframe"]
	var pr: Dictionary = m["propulsion"]
	var arms: Array = m["arms"]
	var scales: PackedStringArray = PackedStringArray()
	var hovers: PackedStringArray = PackedStringArray()
	for a in arms:
		scales.append("%.3f" % float(a["mixer_scale"]))
		hovers.append("%.1f" % (float(a["hover_throttle"]) * 100.0))

	var lines := PackedStringArray()
	lines.append("-- Blindspot Field-Repair Asymmetric Propulsion Guard & 2.5s Liftoff Balance Check")
	lines.append("-- Generated by %s (%s)" % [str(m["generator"]), str(m["generated_utc"])])
	lines.append("-- Install to APM/scripts/ardupilot_asymmetric_mixer.lua with SCR_ENABLE=1")
	lines.append("")
	lines.append('local PROFILE_NAME = "%s"' % str(af["display_name"]).replace('"', '\\"'))
	lines.append('local PROPULSION_STATUS = "%s"' % str(pr["status"]))
	lines.append("local MIXER_SCALES = { %s }" % ", ".join(scales))
	lines.append("local EXPECTED_HOVER_PCT = { %s }" % ", ".join(hovers))
	lines.append("local CHECK_DURATION_MS = %d" % int(LIFTOFF_CHECK_DURATION_S * 1000.0))
	lines.append("local MAX_TRIM_DEG = %.1f" % LIFTOFF_MAX_TRIM_DEG)
	lines.append("local MAX_SAT_PCT = %.1f" % LIFTOFF_MAX_SAT_PCT)
	lines.append("local MAX_YAW_DEG_S = %.1f" % LIFTOFF_MAX_YAW_RATE_DEG_S)
	lines.append("local ABORT_SAT_PCT = %.1f" % LIFTOFF_ABORT_SAT_PCT)
	lines.append("local ABORT_ATT_DEG = %.1f" % LIFTOFF_ABORT_ATT_DEG)
	lines.append("")
	lines.append("local check_start_ms = nil")
	lines.append("local check_complete = false")
	lines.append("local announced = false")
	lines.append("")
	lines.append("local function update()")
	lines.append("  if not announced then")
	lines.append('    gcs:send_text(6, string.format("Blindspot Field Profile: %s [%s] Scales=%.2f/%.2f/%.2f/%.2f", PROFILE_NAME, PROPULSION_STATUS, MIXER_SCALES[1], MIXER_SCALES[2], MIXER_SCALES[3], MIXER_SCALES[4]))')
	lines.append("    announced = true")
	lines.append("  end")
	lines.append("")
	lines.append("  if not arming:is_armed() then")
	lines.append("    check_start_ms = nil")
	lines.append("    check_complete = false")
	lines.append("    return update, 200")
	lines.append("  end")
	lines.append("")
	lines.append("  local thr_pct = (motors:get_throttle() or 0.0) * 100.0")
	lines.append("  local roll_deg = math.abs(math.deg(ahrs:get_roll() or 0.0))")
	lines.append("  local pitch_deg = math.abs(math.deg(ahrs:get_pitch() or 0.0))")
	lines.append("  local gyro = ahrs:get_gyro()")
	lines.append("  local yaw_deg_s = gyro and math.abs(math.deg(gyro:z())) or 0.0")
	lines.append("  local peak_att = math.max(roll_deg, pitch_deg)")
	lines.append("  local est_peak_motor_pct = thr_pct * math.max(MIXER_SCALES[1], MIXER_SCALES[2], MIXER_SCALES[3], MIXER_SCALES[4])")
	lines.append("")
	lines.append("  if not check_complete and thr_pct > 18.0 then")
	lines.append("    local now_ms = millis():toint()")
	lines.append("    if check_start_ms == nil then")
	lines.append("      check_start_ms = now_ms")
	lines.append('      gcs:send_text(6, "Blindspot: 2.5s Liftoff Balance Check STARTED (hold 0.45m hover)")')
	lines.append("    end")
	lines.append("    if est_peak_motor_pct > ABORT_SAT_PCT or peak_att > ABORT_ATT_DEG then")
	lines.append('      gcs:send_text(2, string.format("Blindspot ABORT: Motor=%.0f%% Att=%.1f deg -> LAND NOW", est_peak_motor_pct, peak_att))')
	lines.append("      check_complete = true")
	lines.append("    elseif (now_ms - check_start_ms) >= CHECK_DURATION_MS then")
	lines.append("      check_complete = true")
	lines.append("      if peak_att <= MAX_TRIM_DEG and est_peak_motor_pct <= MAX_SAT_PCT and yaw_deg_s <= MAX_YAW_DEG_S then")
	lines.append('        gcs:send_text(6, string.format("Blindspot Balance Check PASS: Att=%.1f deg Yaw=%.1f deg/s PeakM=%.0f%%", peak_att, yaw_deg_s, est_peak_motor_pct))')
	lines.append("      else")
	lines.append('        gcs:send_text(4, string.format("Blindspot Balance WARN: Att=%.1f deg Yaw=%.1f deg/s PeakM=%.0f%% (Exp %.0f/%.0f/%.0f/%.0f%%)", peak_att, yaw_deg_s, est_peak_motor_pct, EXPECTED_HOVER_PCT[1], EXPECTED_HOVER_PCT[2], EXPECTED_HOVER_PCT[3], EXPECTED_HOVER_PCT[4]))')
	lines.append("      end")
	lines.append("    end")
	lines.append("  end")
	lines.append("  return update, 100")
	lines.append("end")
	lines.append("")
	lines.append("return update, 1000")
	lines.append("")
	return "\n".join(lines)


static func _write_text_file(path: String, text: String) -> Error:
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(text)
	f.close()
	return OK


static func _sanitize_id(raw: String) -> String:
	var out: String = ""
	for i in range(raw.length()):
		var ch: String = raw.substr(i, 1)
		if (ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch == "_" or ch == "-":
			out += ch
		else:
			out += "_"
	return out if not out.is_empty() else "airframe"
