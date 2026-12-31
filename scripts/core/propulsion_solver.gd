class_name PropulsionSolver
extends RefCounted
## Exact 4-rotor asymmetric propulsion, 4x4 control-allocation, hover trim,
## yaw-bias, saturation-margin & flight-envelope derating solver for field-repairable builds.
##
## Rotor numbering matches QuadcopterController X-frame (45, 135, 225, 315 deg):
##   M1 (idx 0): Front-Right (+x, -z), CCW (+1)
##   M2 (idx 1): Rear-Right  (+x, +z), CW  (-1)
##   M3 (idx 2): Rear-Left   (-x, +z), CCW (+1)
##   M4 (idx 3): Front-Left  (-x, -z), CW  (-1)

const GRAVITY: float = 9.80665
const ARM_ANGLES_DEG: Array = [45.0, 135.0, 225.0, 315.0]
const ROTOR_SPIN_DIRS: Array = [1.0, -1.0, 1.0, -1.0]
const ARM_LABELS: Array = ["M1 (FR)", "M2 (RR)", "M3 (RL)", "M4 (FL)"]

const SAFE_HOVER_THROTTLE: float = 0.72
const MAX_DERATED_HOVER_THROTTLE: float = 0.86


static func get_arm_positions_m(airframe: AirframeConfig) -> Array[Vector3]:
	var arm_m: float = airframe.get_effective_arm_length_mm() / 1000.0
	var topo: String = airframe.topology
	var out: Array[Vector3] = []

	for i in range(4):
		var a_rad: float = deg_to_rad(ARM_ANGLES_DEG[i])
		var dir := Vector3(sin(a_rad), 0.0, -cos(a_rad))
		var pos: Vector3 = dir * arm_m
		match topo:
			"wide_x":
				pos = Vector3(pos.x * 1.14, 0.0, pos.z * 0.88)
			"deadcat":
				## Swept-back front arms (idx 0 FR, idx 3 FL) clear wide-FOV nose cameras
				if i == 0 or i == 3:
					pos = Vector3(pos.x * 1.20, 0.0, pos.z * 0.78)
				else:
					pos = Vector3(pos.x * 0.94, 0.0, pos.z * 1.08)
			"h_frame":
				var sx: float = 1.0 if pos.x >= 0.0 else -1.0
				var sz: float = 1.0 if pos.z >= 0.0 else -1.0
				pos = Vector3(sx * arm_m * 0.72, 0.0, sz * arm_m * 0.74)
		out.append(pos)
	return out


static func resolve_arm_components(airframe: AirframeConfig) -> Dictionary:
	var motors: Array[MotorConfig] = []
	var props: Array[PropellerConfig] = []
	var fallback_m: MotorConfig = HardwareRegistry.get_motor(airframe.default_motor_id)
	if fallback_m == null:
		fallback_m = MotorConfig.new()
		fallback_m.id = airframe.default_motor_id
		fallback_m.display_name = airframe.default_motor_id
		fallback_m.kv = airframe.motor_kv
		fallback_m.mass_g = airframe.motor_mass_each_g
		fallback_m.max_thrust_g = airframe.max_thrust_per_motor_g
		fallback_m.hover_efficiency_g_per_w = airframe.hover_efficiency_g_per_w

	var fallback_p: PropellerConfig = HardwareRegistry.get_prop(airframe.default_prop_id)
	if fallback_p == null:
		fallback_p = PropellerConfig.new()
		fallback_p.id = airframe.default_prop_id
		fallback_p.display_name = airframe.default_prop_id
		fallback_p.diameter_mm = airframe.prop_diameter_mm
		fallback_p.diameter_in = airframe.prop_diameter_mm / 25.4

	var is_asymmetric: bool = false
	for i in range(4):
		var mid: String = airframe.get_arm_motor_id(i)
		var pid: String = airframe.get_arm_prop_id(i)
		var m_cfg: MotorConfig = HardwareRegistry.get_motor(mid) if not mid.is_empty() else fallback_m
		if m_cfg == null:
			m_cfg = fallback_m
		var p_cfg: PropellerConfig = HardwareRegistry.get_prop(pid) if not pid.is_empty() else fallback_p
		if p_cfg == null:
			p_cfg = fallback_p
		motors.append(m_cfg)
		props.append(p_cfg)
		if i > 0 and (m_cfg.id != motors[0].id or p_cfg.id != props[0].id):
			is_asymmetric = true

	return {
		"motors": motors,
		"props": props,
		"is_asymmetric": is_asymmetric,
	}


static func estimate_arm_max_thrust_g(motor: MotorConfig, prop: PropellerConfig, ref_prop: PropellerConfig) -> float:
	## Scales motor reference thrust cleanly when a mismatched spare propeller is mounted on an arm.
	## Accounts for diameter (D^2.1), thrust coeff Ct, blade factor, and ducted thrust boost (+8%).
	var ref_d: float = maxf(ref_prop.diameter_in, 2.5)
	var ref_ct: float = maxf(ref_prop.ct, 0.04)
	var d_ratio: float = clampf(prop.diameter_in / ref_d, 0.55, 1.55)
	var ct_ratio: float = clampf(prop.ct / ref_ct, 0.60, 1.45)
	var pitch_ratio: float = clampf(prop.pitch_in / maxf(ref_prop.pitch_in, 1.5), 0.72, 1.28)
	var duct_mult: float = 1.08 if prop.ducted else 1.0
	## Motor torque/current limit prevents huge oversized props from producing unbounded thrust
	var prop_scale: float = clampf(pow(d_ratio, 1.65) * sqrt(ct_ratio * pitch_ratio) * duct_mult, 0.42, 1.32)
	return motor.max_thrust_g * prop_scale


static func estimate_arm_yaw_coeff_nm_per_n(prop: PropellerConfig) -> float:
	## Reaction torque per Newton of thrust: k_q = (Cq / Ct) * D (meters)
	var d_m: float = maxf(prop.diameter_mm, 50.0) / 1000.0
	var ratio: float = clampf(prop.cq / maxf(prop.ct, 0.02), 0.04, 0.20)
	return ratio * d_m


static func solve(
	airframe: AirframeConfig,
	total_mass_g: float,
	cg_offset_m: Vector3
) -> Dictionary:
	var arm_tips: Array[Vector3] = get_arm_positions_m(airframe)
	var resolved: Dictionary = resolve_arm_components(airframe)
	var motors: Array[MotorConfig] = resolved["motors"]
	var props: Array[PropellerConfig] = resolved["props"]
	var is_asymmetric: bool = bool(resolved["is_asymmetric"])

	var ref_prop: PropellerConfig = HardwareRegistry.get_prop(airframe.default_prop_id)
	if ref_prop == null:
		ref_prop = props[0]

	var arm_max_thrust_g := PackedFloat32Array()
	var arm_max_thrust_n := PackedFloat32Array()
	var arm_k_yaw := PackedFloat32Array()
	var arm_mass_g := PackedFloat32Array()
	var arm_eff_g_per_w := PackedFloat32Array()
	arm_max_thrust_g.resize(4)
	arm_max_thrust_n.resize(4)
	arm_k_yaw.resize(4)
	arm_mass_g.resize(4)
	arm_eff_g_per_w.resize(4)

	var total_max_thrust_g: float = 0.0
	var total_propulsion_mass_g: float = 0.0
	var eff_sum: float = 0.0
	for i in range(4):
		var tmax_g: float = estimate_arm_max_thrust_g(motors[i], props[i], ref_prop)
		arm_max_thrust_g[i] = tmax_g
		arm_max_thrust_n[i] = (tmax_g / 1000.0) * GRAVITY
		arm_k_yaw[i] = estimate_arm_yaw_coeff_nm_per_n(props[i])
		arm_mass_g[i] = motors[i].mass_g + props[i].mass_g
		arm_eff_g_per_w[i] = motors[i].hover_efficiency_g_per_w * (1.06 if props[i].blade_count == 2 else 1.0)
		total_max_thrust_g += tmax_g
		total_propulsion_mass_g += arm_mass_g[i]
		eff_sum += arm_eff_g_per_w[i]

	## Build 4x4 Control Effectiveness Matrix B mapping motor thrusts [T0..T3] (Newtons) to:
	##   row 0: Total vertical thrust F_y (N) = sum(T_i)
	##   row 1: Pitch torque tau_x (N*m)      = sum(-(z_i - cg_z) * T_i)   (r x F: -rz * Ty -> front pitches nose UP +X)
	##   row 2: Roll torque tau_z (N*m)       = sum(+(x_i - cg_x) * T_i)   (r x F: +rx * Ty -> right rolls left +Z)
	##   row 3: Yaw torque tau_y (N*m)        = sum(-spin_i * k_yaw_i * T_i) (reaction torque opposes rotor spin)
	var b_mat: Array = [
		[0.0, 0.0, 0.0, 0.0],
		[0.0, 0.0, 0.0, 0.0],
		[0.0, 0.0, 0.0, 0.0],
		[0.0, 0.0, 0.0, 0.0],
	]
	for i in range(4):
		var rx: float = arm_tips[i].x - cg_offset_m.x
		var rz: float = arm_tips[i].z - cg_offset_m.z
		b_mat[0][i] = 1.0
		b_mat[1][i] = -rz
		b_mat[2][i] = rx
		b_mat[3][i] = -ROTOR_SPIN_DIRS[i] * arm_k_yaw[i]

	var weight_n: float = (total_mass_g / 1000.0) * GRAVITY
	var hover_t_n: PackedFloat32Array = solve_4x4(b_mat, PackedFloat32Array([weight_n, 0.0, 0.0, 0.0]))
	var valid_solution: bool = (hover_t_n.size() == 4)

	var hover_throttles := PackedFloat32Array([0.25, 0.25, 0.25, 0.25])
	var mixer_scales := PackedFloat32Array([1.0, 1.0, 1.0, 1.0])
	var max_hover_u: float = 0.0
	var min_hover_u: float = 1.0
	var avg_hover_u: float = 0.0

	if valid_solution:
		for i in range(4):
			var u: float = hover_t_n[i] / maxf(arm_max_thrust_n[i], 0.01)
			hover_throttles[i] = u
			max_hover_u = maxf(max_hover_u, u)
			min_hover_u = minf(min_hover_u, u)
			avg_hover_u += u
		avg_hover_u *= 0.25
		for i in range(4):
			mixer_scales[i] = clampf(hover_throttles[i] / maxf(avg_hover_u, 0.05), 0.55, 1.55)
	else:
		max_hover_u = 1.5
		min_hover_u = -0.1

	## Net yaw bias if all 4 motors were driven at equal 50% throttle (shows why asymmetric mixer is needed!)
	var yaw_bias_nm: float = 0.0
	for i in range(4):
		yaw_bias_nm += -ROTOR_SPIN_DIRS[i] * arm_k_yaw[i] * (arm_max_thrust_n[i] * 0.5)

	var saturation_margin: float = clampf(1.0 - max_hover_u, -1.0, 1.0)
	var status: String = "SYMMETRIC"
	var envelope_scale: float = 1.0
	var max_tilt_deg: float = 24.0
	var speed_scale: float = 1.0
	var asymmetry_pass: bool = true
	var warnings := PackedStringArray()

	if not valid_solution or min_hover_u <= 0.02 or max_hover_u > MAX_DERATED_HOVER_THROTTLE:
		status = "UNSAFE_MISMATCH"
		asymmetry_pass = false
		envelope_scale = 0.45
		max_tilt_deg = 10.0
		speed_scale = 0.45
		warnings.append(
			"UNSAFE ASYMMETRY: Peak hover throttle %.0f%% (margin %.0f%%)" % [max_hover_u * 100.0, saturation_margin * 100.0]
		)
	elif max_hover_u > SAFE_HOVER_THROTTLE:
		status = "DERATED_FIELD_REPAIR"
		asymmetry_pass = true
		envelope_scale = clampf((MAX_DERATED_HOVER_THROTTLE - max_hover_u) / 0.14 * 0.35 + 0.55, 0.55, 0.90)
		max_tilt_deg = lerpf(12.0, 20.0, (envelope_scale - 0.55) / 0.35)
		speed_scale = envelope_scale
		warnings.append(
			"FIELD-REPAIR DERATE: Peak hover %.0f%% -> tilt capped %.0f deg" % [max_hover_u * 100.0, max_tilt_deg]
		)
	elif is_asymmetric:
		status = "ASYMMETRIC_SAFE"
		var spread: float = max_hover_u - min_hover_u
		envelope_scale = clampf(1.0 - spread * 0.8, 0.72, 1.0)
		max_tilt_deg = lerpf(16.0, 24.0, (envelope_scale - 0.72) / 0.28)
		speed_scale = envelope_scale

	if absf(yaw_bias_nm) > 0.06:
		warnings.append("YAW BIAS: %+.3f N*m (auto-trimmed by mixer)" % yaw_bias_nm)

	## Build compact per-arm table for UI & exporter
	var arms_summary: Array[Dictionary] = []
	for i in range(4):
		arms_summary.append({
			"arm_index": i,
			"label": ARM_LABELS[i],
			"pos_m": arm_tips[i],
			"spin": ROTOR_SPIN_DIRS[i],
			"motor_id": motors[i].id,
			"motor_name": motors[i].display_name,
			"prop_id": props[i].id,
			"prop_name": props[i].display_name,
			"prop_diam_mm": props[i].diameter_mm,
			"prop_blades": props[i].blade_count,
			"prop_ducted": props[i].ducted,
			"arm_mass_g": arm_mass_g[i],
			"max_thrust_g": arm_max_thrust_g[i],
			"max_thrust_n": arm_max_thrust_n[i],
			"k_yaw": arm_k_yaw[i],
			"hover_throttle": hover_throttles[i],
			"mixer_scale": mixer_scales[i],
		})

	return {
		"is_asymmetric": is_asymmetric,
		"status": status,
		"asymmetry_pass": asymmetry_pass,
		"total_max_thrust_g": total_max_thrust_g,
		"total_propulsion_mass_g": total_propulsion_mass_g,
		"avg_hover_efficiency_g_per_w": eff_sum * 0.25,
		"arm_max_thrust_n": arm_max_thrust_n,
		"arm_k_yaw": arm_k_yaw,
		"hover_throttles": hover_throttles,
		"mixer_scales": mixer_scales,
		"max_hover_throttle": max_hover_u,
		"min_hover_throttle": min_hover_u,
		"saturation_margin": saturation_margin,
		"yaw_bias_nm": yaw_bias_nm,
		"envelope_scale": envelope_scale,
		"max_tilt_deg": max_tilt_deg,
		"speed_scale": speed_scale,
		"effectiveness_matrix": b_mat,
		"arms": arms_summary,
		"warnings": warnings,
	}


static func allocate_wrench(b_mat: Array, arm_max_thrust_n: PackedFloat32Array, desired_wrench: PackedFloat32Array) -> Dictionary:
	## Prioritized 4x4 Control Allocation (PX4 / Betaflight Airmode-style desaturation):
	##   Priority 1: Collective vertical thrust (balanced around true CG)
	##   Priority 2: Pitch & Roll attitude torque (scaled proportionally if motors saturate)
	##   Priority 3: Yaw torque (strictly desaturated to remaining motor headroom so yaw
	##               turns NEVER blow up vertical thrust or inject pitch/roll kickback!)
	var t_min := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
	var t_max := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
	for i in range(4):
		var tm: float = maxf(arm_max_thrust_n[i], 0.05)
		t_max[i] = tm
		## Realistic brushless ESC idle thrust (~12g max, or 4% of small motor thrust)
		t_min[i] = minf(0.04 * tm, 0.12)

	var t_thrust: PackedFloat32Array = solve_4x4(b_mat, PackedFloat32Array([desired_wrench[0], 0.0, 0.0, 0.0]))
	var t_rp: PackedFloat32Array = solve_4x4(b_mat, PackedFloat32Array([0.0, desired_wrench[1], desired_wrench[2], 0.0]))
	var t_yaw: PackedFloat32Array = solve_4x4(b_mat, PackedFloat32Array([0.0, 0.0, 0.0, desired_wrench[3]]))

	var clamped_t := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
	var outputs := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
	var saturated_count: int = 0

	if t_thrust.size() == 4 and t_rp.size() == 4 and t_yaw.size() == 4:
		## 1. Clamp collective thrust vector inside physical motor limits
		var t_base := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
		for i in range(4):
			t_base[i] = clampf(t_thrust[i], t_min[i], t_max[i])

		## 2. Scale Roll+Pitch cleanly to fit available headroom without distorting collective thrust
		var rp_scale: float = 1.0
		for i in range(4):
			var d_rp: float = t_rp[i]
			if d_rp > 1e-6:
				rp_scale = minf(rp_scale, maxf(0.0, t_max[i] - t_base[i]) / d_rp)
			elif d_rp < -1e-6:
				rp_scale = minf(rp_scale, maxf(0.0, t_base[i] - t_min[i]) / (-d_rp))
		rp_scale = clampf(rp_scale, 0.0, 1.0)
		if rp_scale < 0.999:
			saturated_count += 1
		for i in range(4):
			t_base[i] += t_rp[i] * rp_scale

		## 3. Desaturate Yaw strictly into remaining headroom (zero vertical climb or pitch/roll cross-coupling!)
		var yaw_scale: float = 1.0
		for i in range(4):
			var d_y: float = t_yaw[i]
			if d_y > 1e-6:
				yaw_scale = minf(yaw_scale, maxf(0.0, t_max[i] - t_base[i]) / d_y)
			elif d_y < -1e-6:
				yaw_scale = minf(yaw_scale, maxf(0.0, t_base[i] - t_min[i]) / (-d_y))
		yaw_scale = clampf(yaw_scale, 0.0, 1.0)
		if yaw_scale < 0.999:
			saturated_count += 1

		for i in range(4):
			var t_val: float = clampf(t_base[i] + t_yaw[i] * yaw_scale, t_min[i], t_max[i])
			clamped_t[i] = t_val
			outputs[i] = clampf(t_val / t_max[i], 0.02, 1.0)
	else:
		for i in range(4):
			clamped_t[i] = clampf(desired_wrench[0] * 0.25, t_min[i], t_max[i])
			outputs[i] = clampf(clamped_t[i] / t_max[i], 0.02, 1.0)

	## Recompute exact achieved wrench = B * clamped_t so physics reflects true motor authority!
	var achieved := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
	for r in range(4):
		var s: float = 0.0
		var row: Array = b_mat[r]
		for c in range(4):
			s += float(row[c]) * clamped_t[c]
		achieved[r] = s

	return {
		"motor_thrusts_n": clamped_t,
		"motor_outputs": outputs,
		"achieved_wrench": achieved,
		"saturated_count": saturated_count,
	}


static func solve_4x4(mat: Array, rhs: PackedFloat32Array) -> PackedFloat32Array:
	## Exact 4x4 Gaussian elimination with partial pivoting (zero allocations outside small 4x5 work copy).
	var a: Array = []
	for r in range(4):
		var row: Array = mat[r]
		a.append([float(row[0]), float(row[1]), float(row[2]), float(row[3]), float(rhs[r])])

	for col in range(4):
		var pivot_row: int = col
		var best_abs: float = absf(float(a[col][col]))
		for r in range(col + 1, 4):
			var v: float = absf(float(a[r][col]))
			if v > best_abs:
				best_abs = v
				pivot_row = r
		if best_abs < 1e-8:
			return PackedFloat32Array()
		if pivot_row != col:
			var tmp: Variant = a[col]
			a[col] = a[pivot_row]
			a[pivot_row] = tmp

		var pivot: float = float(a[col][col])
		for c in range(col, 5):
			a[col][c] = float(a[col][c]) / pivot
		for r in range(4):
			if r == col:
				continue
			var factor: float = float(a[r][col])
			if absf(factor) < 1e-12:
				continue
			for c in range(col, 5):
				a[r][c] = float(a[r][c]) - factor * float(a[col][c])

	return PackedFloat32Array([float(a[0][4]), float(a[1][4]), float(a[2][4]), float(a[3][4])])
