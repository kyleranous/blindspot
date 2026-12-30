class_name AirframeConfig
extends Resource
## Parametric airframe, propulsion, structural cross-section, and battery profile.

@export var id: String = "cardboard_box_5in"
@export var display_name: String = "Phase 1: Cardboard Box-Beam (5\" Class-B)"
@export var class_profile: String = "Class-B: 5\" Recon"
@export var frame_material: String = "cardboard_box_beam" ## cardboard_box_beam, cardboard_flat, carbon_tube_16mm

@export_group("Mass & Avionics")
@export var frame_mass_g: float = 165.0
@export var sled_base_mass_g: float = 145.0 ## FC + Companion SoC + PDB + elastomer mounts
@export var avionics_base_power_w: float = 16.0

@export_group("Geometry & Structural")
@export var prop_diameter_mm: float = 127.0 ## 5 inch
@export var tip_clearance_mm: float = 18.0
@export var arm_length_mm: float = 125.0 ## Hub center to motor shaft
@export var arm_width_mm: float = 28.0
@export var arm_height_mm: float = 24.0
@export var wall_thickness_mm: float = 5.0 ## BC-flute double-wall ~5-6mm, carbon tube wall ~1.5mm
@export var rib_spacing_mm: float = 45.0
@export var youngs_modulus_mpa: float = 380.0
@export var yield_stress_mpa: float = 14.0
@export var prop_guards_enabled: bool = true
@export var frame_color: Color = Color(0.74, 0.57, 0.38)

@export_group("Propulsion & Battery")
@export var motor_kv: float = 1950.0
@export var motor_mass_each_g: float = 34.0
@export var max_thrust_per_motor_g: float = 950.0
@export var hover_efficiency_g_per_w: float = 6.2
@export var battery_cells: int = 4 ## 4S LiPo
@export var battery_capacity_mah: float = 2200.0
@export var battery_mass_g: float = 245.0
@export var battery_internal_resistance_ohm: float = 0.045
@export var cruise_speed_mps: float = 5.0


func get_min_arm_length_mm() -> float:
	## Minimum arm radius so adjacent props maintain tip_clearance_mm in X-frame.
	## Diagonal motor-to-motor span F = sqrt(2) * (D + c) => arm_length = F / 2 = (D + c) / sqrt(2)
	return (prop_diameter_mm + tip_clearance_mm) / sqrt(2.0)


func get_effective_arm_length_mm() -> float:
	return maxf(arm_length_mm, get_min_arm_length_mm())


func get_diagonal_span_mm() -> float:
	return get_effective_arm_length_mm() * 2.0


func get_area_moment_of_inertia_mm4() -> float:
	match frame_material:
		"cardboard_box_beam":
			var b: float = arm_width_mm
			var h: float = arm_height_mm
			var bi: float = maxf(b - 2.0 * wall_thickness_mm, 1.0)
			var hi: float = maxf(h - 2.0 * wall_thickness_mm, 1.0)
			return (b * pow(h, 3.0) - bi * pow(hi, 3.0)) / 12.0
		"cardboard_flat":
			var b_flat: float = arm_width_mm
			var t_flat: float = maxf(wall_thickness_mm, 2.0)
			return (b_flat * pow(t_flat, 3.0)) / 12.0
		"carbon_tube_16mm":
			var d_o: float = arm_width_mm
			var d_i: float = maxf(d_o - 2.0 * wall_thickness_mm, 1.0)
			return PI * (pow(d_o, 4.0) - pow(d_i, 4.0)) / 64.0
		_:
			return (arm_width_mm * pow(arm_height_mm, 3.0)) / 12.0
