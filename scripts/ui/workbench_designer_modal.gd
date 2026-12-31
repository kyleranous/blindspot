class_name WorkbenchDesignerModal
extends CanvasLayer
## In-app Workbench Designer for creating, cloning, editing, and deleting custom
## Sensors/Modules, Motors, and Propellers backed directly by `HardwareRegistry` JSON (`user://custom/`).

signal hardware_saved(category: String, item_id: String)
signal hardware_deleted(category: String, item_id: String)
signal closed

const PROTOCOLS: PackedStringArray = ["usb_cdc", "uart_ubx", "spi_uart", "i2c_power", "crsf", "ethernet_udp"]
const RAILS: PackedStringArray = ["5v", "12v"]
const HARDPOINT_IDS: PackedStringArray = ["NOSE_BAY", "TOP_MAST", "BELLY_BAY", "LEFT_RAIL", "RIGHT_RAIL", "REAR_BAY"]
const CAPABILITY_LIST: PackedStringArray = [
	"slam_range", "rgb_cam", "depth_cam", "active_ir",
	"glass_reflector", "glass_barrier", "odometry_flow", "gnss", "ir_spotlight",
]
const SENSOR_KINDS: PackedStringArray = ["rgbd_3d", "lidar_2d", "mmwave_rf"]
const GLASS_MODES: PackedStringArray = ["specular", "rf_reflect", "transparent"]
const TOPOLOGIES: PackedStringArray = ["true_x", "wide_x", "deadcat", "h_frame"]
const CROSS_SECTIONS: PackedStringArray = ["cardboard_box_beam", "cardboard_flat", "carbon_tube_16mm", "printed_truss"]
const HEATMAP_MODES: PackedStringArray = ["Off", "2.5G Maneuver", "5.0G Crash"]

@onready var _close_btn: Button = %CloseBtn
@onready var _cancel_btn: Button = %CancelBtn
@onready var _save_btn: Button = %SaveBtn
@onready var _open_folder_btn: Button = %OpenFolderBtn
@onready var _tabs: TabContainer = %DesignerTabs
@onready var _mod_root: VBoxContainer = %ModuleFormRoot
@onready var _motor_root: VBoxContainer = %MotorFormRoot
@onready var _prop_root: VBoxContainer = %PropFormRoot
@onready var _frame_root: VBoxContainer = %FrameFormRoot
@onready var _status_lbl: Label = %StatusLbl
@onready var _preview_column: PanelContainer = %PreviewColumn
@onready var _preview_title_lbl: Label = %PreviewTitleLbl
@onready var _preview_viewport: SubViewport = %PreviewViewport
@onready var _preview_spec_lbl: RichTextLabel = %PreviewSpecLbl

var _drone: QuadcopterController
var _cad_file_dialog: FileDialog
var _preview_root: Node3D
var _preview_turntable: Node3D
var _preview_camera: Camera3D

## Module form controls
var _m_existing: OptionButton
var _m_del_btn: Button
var _m_id: LineEdit
var _m_name: LineEdit
var _m_proto: OptionButton
var _m_rail: OptionButton
var _m_mass: SpinBox
var _m_power: SpinBox
var _m_pref_hp: OptionButton
var _m_eeprom: LineEdit
var _m_sx: SpinBox
var _m_sy: SpinBox
var _m_sz: SpinBox
var _m_color: ColorPickerButton
var _m_hp_checks: Dictionary = {}
var _m_cap_checks: Dictionary = {}
var _m_slam_box: VBoxContainer
var _m_slam_kind: OptionButton
var _m_slam_label: LineEdit
var _m_slam_fov: SpinBox
var _m_slam_rays: SpinBox
var _m_slam_min_r: SpinBox
var _m_slam_max_r: SpinBox
var _m_slam_noise: SpinBox
var _m_slam_trust: SpinBox
var _m_slam_glass: OptionButton
var _m_slam_dark: CheckBox

## Motor form controls
var _mt_existing: OptionButton
var _mt_del_btn: Button
var _mt_id: LineEdit
var _mt_name: LineEdit
var _mt_stator: LineEdit
var _mt_kv: SpinBox
var _mt_mass: SpinBox
var _mt_rm: SpinBox
var _mt_max_a: SpinBox
var _mt_min_s: SpinBox
var _mt_max_s: SpinBox
var _mt_thrust: SpinBox
var _mt_eff: SpinBox
var _mt_notes: LineEdit

## Propeller form controls
var _pr_existing: OptionButton
var _pr_del_btn: Button
var _pr_id: LineEdit
var _pr_name: LineEdit
var _pr_diam: SpinBox
var _pr_pitch: SpinBox
var _pr_blades: SpinBox
var _pr_chord: SpinBox
var _pr_mass: SpinBox
var _pr_ct: SpinBox
var _pr_cq: SpinBox
var _pr_rpm: SpinBox
var _pr_ducted: CheckBox
var _pr_notes: LineEdit

## Frame CAD form controls
var _fr_existing: OptionButton
var _fr_del_btn: Button
var _fr_id: LineEdit
var _fr_name: LineEdit
var _fr_topo: OptionButton
var _fr_xsec: OptionButton
var _fr_mat_preset: OptionButton
var _fr_arm_len: SpinBox
var _fr_arm_w: SpinBox
var _fr_arm_h: SpinBox
var _fr_wall_t: SpinBox
var _fr_rib_sp: SpinBox
var _fr_e_mpa: SpinBox
var _fr_yield_mpa: SpinBox
var _fr_mass_g: SpinBox
var _fr_color: ColorPickerButton
var _fr_guards: CheckBox
var _fr_heatmap: OptionButton
var _fr_fea_lbl: RichTextLabel
var _fr_density: float = 0.45


func _ready() -> void:
	_tabs.set_tab_title(0, "Sensor / Module")
	_tabs.set_tab_title(1, "Motor")
	_tabs.set_tab_title(2, "Propeller")
	_tabs.set_tab_title(3, "Frame CAD")
	_close_btn.pressed.connect(close_modal)
	_cancel_btn.pressed.connect(close_modal)
	_save_btn.pressed.connect(_on_save_pressed)
	_open_folder_btn.pressed.connect(func() -> void:
		OS.shell_open(HardwareRegistry.get_custom_root_global_path())
	)
	_cad_file_dialog = FileDialog.new()
	_cad_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_cad_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_cad_file_dialog.title = "Import External CAD (.step / .stp / .dxf / .dwg / .stl / .obj)"
	_cad_file_dialog.filters = PackedStringArray([
		"*.step,*.stp,*.dxf,*.dwg,*.stl,*.obj ; CAD Files (STEP/DXF/DWG/STL/OBJ)",
	])
	_cad_file_dialog.file_selected.connect(_on_cad_file_selected)
	add_child(_cad_file_dialog)
	_build_module_form()
	_build_motor_form()
	_build_prop_form()
	_build_frame_form()
	_setup_3d_preview_stage()
	_tabs.tab_changed.connect(func(_idx: int) -> void: _refresh_3d_preview())


func _process(delta: float) -> void:
	if not visible or _preview_turntable == null or not _preview_column.visible:
		return
	_preview_turntable.rotate_y(delta * 0.85)


func bind_drone(drone: QuadcopterController) -> void:
	_drone = drone


func open_modal(initial_tab: int = 0) -> void:
	_refresh_existing_dropdowns()
	_tabs.current_tab = clampi(initial_tab, 0, 3)
	if initial_tab == 3 and _drone != null and _drone.airframe != null:
		_load_airframe_into_form(_drone.airframe)
	_set_status("", Color(0.70, 0.80, 0.90))
	visible = true
	_preview_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_refresh_3d_preview()


func close_modal() -> void:
	visible = false
	if _preview_viewport != null:
		_preview_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	closed.emit()


func is_open() -> bool:
	return visible


func _refresh_existing_dropdowns() -> void:
	_m_existing.clear()
	_m_existing.add_item("-- Clone / Edit Existing Module --", 0)
	_m_existing.set_item_metadata(0, "")
	var idx: int = 1
	for mod in HardwareRegistry.get_modules():
		var tag: String = " [Custom]" if mod.is_custom else ""
		_m_existing.add_item("%s%s" % [mod.display_name, tag], idx)
		_m_existing.set_item_metadata(idx, mod.id)
		idx += 1
	_m_del_btn.disabled = true

	_mt_existing.clear()
	_mt_existing.add_item("-- Clone / Edit Existing Motor --", 0)
	_mt_existing.set_item_metadata(0, "")
	idx = 1
	for mt in HardwareRegistry.get_motors():
		var tag: String = " [Custom]" if mt.is_custom else ""
		_mt_existing.add_item("%s%s" % [mt.display_name, tag], idx)
		_mt_existing.set_item_metadata(idx, mt.id)
		idx += 1
	_mt_del_btn.disabled = true

	_pr_existing.clear()
	_pr_existing.add_item("-- Clone / Edit Existing Propeller --", 0)
	_pr_existing.set_item_metadata(0, "")
	idx = 1
	for pr in HardwareRegistry.get_props():
		var tag: String = " [Custom]" if pr.is_custom else ""
		_pr_existing.add_item("%s%s" % [pr.display_name, tag], idx)
		_pr_existing.set_item_metadata(idx, pr.id)
		idx += 1
	_pr_del_btn.disabled = true

	if _fr_existing != null:
		_fr_existing.clear()
		_fr_existing.add_item("-- Clone / Edit Existing Frame --", 0)
		_fr_existing.set_item_metadata(0, "")
		idx = 1
		for fr in HardwareRegistry.get_frames():
			var tag: String = " [Custom]" if fr.is_custom else ""
			_fr_existing.add_item("%s%s" % [fr.display_name, tag], idx)
			_fr_existing.set_item_metadata(idx, fr.id)
			idx += 1
		_fr_del_btn.disabled = true


func _build_module_form() -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	_m_existing = OptionButton.new()
	_m_existing.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_m_existing.clip_text = true
	_m_existing.item_selected.connect(_on_load_module_selected)
	var new_btn := Button.new()
	new_btn.text = "New Blank"
	new_btn.pressed.connect(_reset_module_form)
	_m_del_btn = Button.new()
	_m_del_btn.text = "Delete Custom"
	_m_del_btn.disabled = true
	_m_del_btn.pressed.connect(func() -> void: _delete_custom("modules", _m_id.text.strip_edges()))
	bar.add_child(_m_existing)
	bar.add_child(new_btn)
	bar.add_child(_m_del_btn)
	_mod_root.add_child(bar)

	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 5)
	_mod_root.add_child(grid)

	_m_id = _add_line(grid, "ID (slug) *", "custom_sensor_1")
	_m_name = _add_line(grid, "Display Name *", "Custom Sensor")
	_m_proto = _add_opt(grid, "Bus Protocol", PROTOCOLS)
	_m_rail = _add_opt(grid, "Power Rail", RAILS)
	_m_mass = _add_spin(grid, "Mass (g)", 0.0, 2000.0, 1.0, 45.0)
	_m_power = _add_spin(grid, "Power (W)", 0.0, 50.0, 0.1, 2.0)
	_m_pref_hp = _add_opt(grid, "Preferred Bay", HARDPOINT_IDS)
	_m_eeprom = _add_line(grid, "EEPROM Addr", "0x60")
	_m_sx = _add_spin(grid, "Width X (mm)", 5.0, 250.0, 1.0, 50.0)
	_m_sy = _add_spin(grid, "Height Y (mm)", 4.0, 150.0, 1.0, 24.0)
	_m_sz = _add_spin(grid, "Depth Z (mm)", 5.0, 250.0, 1.0, 35.0)

	var col_lbl := Label.new()
	col_lbl.text = "Visual Color"
	col_lbl.add_theme_font_size_override("font_size", 10)
	grid.add_child(col_lbl)
	_m_color = ColorPickerButton.new()
	_m_color.color = Color(0.22, 0.82, 0.92)
	_m_color.edit_alpha = false
	grid.add_child(_m_color)
	for sb in [_m_mass, _m_power, _m_sx, _m_sy, _m_sz]:
		sb.value_changed.connect(func(_v: float) -> void: _refresh_3d_preview())
	_m_color.color_changed.connect(func(_c: Color) -> void: _refresh_3d_preview())

	_mod_root.add_child(_section_lbl("COMPATIBLE HARDPOINTS"))
	var hp_flow := HFlowContainer.new()
	hp_flow.add_theme_constant_override("h_separation", 6)
	for hid in HARDPOINT_IDS:
		var cb := CheckBox.new()
		cb.text = hid
		cb.button_pressed = (hid in ["NOSE_BAY", "LEFT_RAIL", "RIGHT_RAIL"])
		hp_flow.add_child(cb)
		_m_hp_checks[hid] = cb
	_mod_root.add_child(hp_flow)

	_mod_root.add_child(_section_lbl("CAPABILITIES"))
	var cap_flow := HFlowContainer.new()
	cap_flow.add_theme_constant_override("h_separation", 6)
	for cap in CAPABILITY_LIST:
		var cb := CheckBox.new()
		cb.text = cap
		cb.button_pressed = (cap == "slam_range")
		if cap == "slam_range":
			cb.toggled.connect(func(on: bool) -> void:
				if _m_slam_box != null:
					_m_slam_box.visible = on
			)
		cap_flow.add_child(cb)
		_m_cap_checks[cap] = cb
	_mod_root.add_child(cap_flow)

	_m_slam_box = VBoxContainer.new()
	_m_slam_box.add_theme_constant_override("separation", 4)
	_m_slam_box.add_child(_section_lbl("SLAM SENSOR PROFILE (ACTIVE WHEN 'slam_range' ENABLED)"))
	var sgrid := GridContainer.new()
	sgrid.columns = 4
	sgrid.add_theme_constant_override("h_separation", 8)
	sgrid.add_theme_constant_override("v_separation", 4)
	_m_slam_kind = _add_opt(sgrid, "Sensor Kind", SENSOR_KINDS)
	_m_slam_kind.item_selected.connect(func(_i: int) -> void: _refresh_3d_preview())
	_m_slam_label = _add_line(sgrid, "Short HUD Tag", "Custom")
	_m_slam_fov = _add_spin(sgrid, "HFOV (deg)", 15.0, 360.0, 1.0, 120.0)
	_m_slam_rays = _add_spin(sgrid, "Ray / Beam Cnt", 8.0, 120.0, 1.0, 36.0)
	_m_slam_min_r = _add_spin(sgrid, "Min Range (m)", 0.05, 5.0, 0.05, 0.15)
	_m_slam_max_r = _add_spin(sgrid, "Max Range (m)", 1.0, 60.0, 0.5, 12.0)
	_m_slam_noise = _add_spin(sgrid, "Base Noise (m)", 0.001, 0.5, 0.005, 0.025)
	_m_slam_trust = _add_spin(sgrid, "Trust Weight", 0.1, 1.0, 0.05, 0.80)
	_m_slam_glass = _add_opt(sgrid, "Glass Physics", GLASS_MODES)
	var dk_lbl := Label.new()
	dk_lbl.text = "Works in Dark"
	dk_lbl.add_theme_font_size_override("font_size", 10)
	sgrid.add_child(dk_lbl)
	_m_slam_dark = CheckBox.new()
	_m_slam_dark.button_pressed = true
	_m_slam_dark.text = "Dark-Ready"
	sgrid.add_child(_m_slam_dark)
	_m_slam_box.add_child(sgrid)
	_mod_root.add_child(_m_slam_box)


func _build_motor_form() -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	_mt_existing = OptionButton.new()
	_mt_existing.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mt_existing.clip_text = true
	_mt_existing.item_selected.connect(_on_load_motor_selected)
	var new_btn := Button.new()
	new_btn.text = "New Blank"
	new_btn.pressed.connect(_reset_motor_form)
	_mt_del_btn = Button.new()
	_mt_del_btn.text = "Delete Custom"
	_mt_del_btn.disabled = true
	_mt_del_btn.pressed.connect(func() -> void: _delete_custom("motors", _mt_id.text.strip_edges()))
	bar.add_child(_mt_existing)
	bar.add_child(new_btn)
	bar.add_child(_mt_del_btn)
	_motor_root.add_child(bar)

	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 6)
	_motor_root.add_child(grid)

	_mt_id = _add_line(grid, "ID (slug) *", "motor_custom_2207")
	_mt_name = _add_line(grid, "Display Name *", "Custom 2207 2050KV")
	_mt_stator = _add_line(grid, "Stator Size", "2207")
	_mt_kv = _add_spin(grid, "KV Rating", 100.0, 12000.0, 50.0, 2050.0)
	_mt_mass = _add_spin(grid, "Mass Each (g)", 5.0, 400.0, 0.5, 33.0)
	_mt_rm = _add_spin(grid, "Resistance (Ohm)", 0.01, 2.0, 0.005, 0.065)
	_mt_max_a = _add_spin(grid, "Peak Current (A)", 5.0, 120.0, 1.0, 40.0)
	_mt_thrust = _add_spin(grid, "Max Thrust (g)", 100.0, 6000.0, 25.0, 1080.0)
	_mt_eff = _add_spin(grid, "Hover Eff (g/W)", 2.0, 20.0, 0.1, 6.6)
	_mt_min_s = _add_spin(grid, "Min Cells (S)", 1.0, 12.0, 1.0, 4.0)
	_mt_max_s = _add_spin(grid, "Max Cells (S)", 1.0, 12.0, 1.0, 6.0)
	_mt_notes = _add_line(grid, "Notes", "Custom bench-measured brushless motor")
	_mt_stator.text_changed.connect(func(_t: String) -> void: _refresh_3d_preview())
	for sb in [_mt_kv, _mt_mass, _mt_thrust, _mt_eff]:
		sb.value_changed.connect(func(_v: float) -> void: _refresh_3d_preview())


func _build_prop_form() -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	_pr_existing = OptionButton.new()
	_pr_existing.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pr_existing.clip_text = true
	_pr_existing.item_selected.connect(_on_load_prop_selected)
	var new_btn := Button.new()
	new_btn.text = "New Blank"
	new_btn.pressed.connect(_reset_prop_form)
	_pr_del_btn = Button.new()
	_pr_del_btn.text = "Delete Custom"
	_pr_del_btn.disabled = true
	_pr_del_btn.pressed.connect(func() -> void: _delete_custom("props", _pr_id.text.strip_edges()))
	bar.add_child(_pr_existing)
	bar.add_child(new_btn)
	bar.add_child(_pr_del_btn)
	_prop_root.add_child(bar)

	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 6)
	_prop_root.add_child(grid)

	_pr_id = _add_line(grid, "ID (slug) *", "prop_custom_5x4")
	_pr_name = _add_line(grid, "Display Name *", "5.0x4.0 3-Blade Custom")
	_pr_diam = _add_spin(grid, "Diameter (in)", 2.0, 14.0, 0.1, 5.0)
	_pr_pitch = _add_spin(grid, "Pitch (in)", 1.0, 10.0, 0.1, 4.0)
	_pr_blades = _add_spin(grid, "Blade Count", 2.0, 6.0, 1.0, 3.0)
	_pr_chord = _add_spin(grid, "Chord (mm)", 5.0, 60.0, 0.5, 14.5)
	_pr_mass = _add_spin(grid, "Mass Each (g)", 0.5, 80.0, 0.1, 4.0)
	_pr_ct = _add_spin(grid, "Thrust Coeff Ct", 0.02, 0.25, 0.002, 0.095)
	_pr_cq = _add_spin(grid, "Torque Coeff Cq", 0.001, 0.05, 0.0005, 0.0085)
	_pr_rpm = _add_spin(grid, "Max RPM", 5000.0, 60000.0, 500.0, 28000.0)
	var d_lbl := Label.new()
	d_lbl.text = "Ducted Guard"
	d_lbl.add_theme_font_size_override("font_size", 10)
	grid.add_child(d_lbl)
	_pr_ducted = CheckBox.new()
	_pr_ducted.text = "Ducted / Cinewhoop"
	grid.add_child(_pr_ducted)
	_pr_notes = _add_line(grid, "Notes", "Custom propeller profile")
	for sb in [_pr_diam, _pr_pitch, _pr_blades, _pr_chord, _pr_mass]:
		sb.value_changed.connect(func(_v: float) -> void: _refresh_3d_preview())
	_pr_ducted.toggled.connect(func(_on: bool) -> void: _refresh_3d_preview())


func _build_frame_form() -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 6)
	_fr_existing = OptionButton.new()
	_fr_existing.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fr_existing.fit_to_longest_item = false
	_fr_existing.clip_text = true
	_fr_existing.item_selected.connect(_on_load_frame_selected)
	var new_btn := Button.new()
	new_btn.text = "New Blank"
	new_btn.pressed.connect(_reset_frame_form)
	_fr_del_btn = Button.new()
	_fr_del_btn.text = "Delete Custom"
	_fr_del_btn.disabled = true
	_fr_del_btn.pressed.connect(func() -> void: _delete_custom("frames", _fr_id.text.strip_edges()))
	bar.add_child(_fr_existing)
	bar.add_child(new_btn)
	bar.add_child(_fr_del_btn)
	_frame_root.add_child(bar)

	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 5)
	_frame_root.add_child(grid)

	_fr_id = _add_line(grid, "ID (slug) *", "frame_custom_deadcat")
	_fr_name = _add_line(grid, "Display Name *", "Custom Deadcat 5\" CAD")
	_fr_topo = _add_opt(grid, "Topology", TOPOLOGIES)
	_fr_xsec = _add_opt(grid, "Cross-Section", CROSS_SECTIONS)

	var mat_names := PackedStringArray()
	for mp in FrameCadEngine.MATERIAL_PRESETS:
		mat_names.append(str(mp["name"]))
	_fr_mat_preset = _add_opt(grid, "Material Preset", mat_names)
	_fr_mat_preset.item_selected.connect(_on_material_preset_selected)

	_fr_heatmap = _add_opt(grid, "3D Stress Map", HEATMAP_MODES)
	_fr_heatmap.item_selected.connect(func(idx: int) -> void:
		if _drone != null:
			_drone.set_stress_heatmap_mode(idx)
		_refresh_frame_fea_live()
	)

	_fr_arm_len = _add_spin(grid, "Arm Length (mm)", 70.0, 420.0, 1.0, 140.0)
	_fr_arm_w = _add_spin(grid, "Arm Width (mm)", 6.0, 60.0, 0.5, 25.0)
	_fr_arm_h = _add_spin(grid, "Arm Height (mm)", 3.0, 50.0, 0.5, 22.0)
	_fr_wall_t = _add_spin(grid, "Wall Thick (mm)", 0.8, 12.0, 0.2, 3.0)
	_fr_rib_sp = _add_spin(grid, "Rib Spacing (mm)", 15.0, 120.0, 5.0, 40.0)
	_fr_e_mpa = _add_spin(grid, "Modulus E (MPa)", 50.0, 200000.0, 50.0, 950.0)
	_fr_yield_mpa = _add_spin(grid, "Yield (MPa)", 2.0, 1000.0, 1.0, 12.0)
	_fr_mass_g = _add_spin(grid, "Frame Mass (g)", 20.0, 1500.0, 5.0, 115.0)

	var col_lbl := Label.new()
	col_lbl.text = "Frame Color"
	col_lbl.add_theme_font_size_override("font_size", 10)
	grid.add_child(col_lbl)
	_fr_color = ColorPickerButton.new()
	_fr_color.color = Color(0.76, 0.59, 0.38)
	_fr_color.edit_alpha = false
	grid.add_child(_fr_color)

	var g_lbl := Label.new()
	g_lbl.text = "Prop Guards"
	g_lbl.add_theme_font_size_override("font_size", 10)
	grid.add_child(g_lbl)
	_fr_guards = CheckBox.new()
	_fr_guards.text = "Include Guards"
	_fr_guards.button_pressed = true
	grid.add_child(_fr_guards)

	for sb in [_fr_arm_len, _fr_arm_w, _fr_arm_h, _fr_wall_t, _fr_rib_sp, _fr_e_mpa, _fr_yield_mpa, _fr_mass_g]:
		sb.value_changed.connect(func(_v: float) -> void: _refresh_frame_fea_live())
	_fr_topo.item_selected.connect(func(_i: int) -> void: _refresh_frame_fea_live())
	_fr_xsec.item_selected.connect(func(_i: int) -> void: _refresh_frame_fea_live())

	_frame_root.add_child(_section_lbl("LIVE STRUCTURAL FEA & 3D PREVIEW"))
	_fr_fea_lbl = RichTextLabel.new()
	_fr_fea_lbl.bbcode_enabled = true
	_fr_fea_lbl.fit_content = true
	_fr_fea_lbl.custom_minimum_size = Vector2(0, 56)
	_fr_fea_lbl.add_theme_font_size_override("normal_font_size", 11)
	_frame_root.add_child(_fr_fea_lbl)

	var preview_row := HBoxContainer.new()
	preview_row.add_theme_constant_override("separation", 6)
	var auto_mass_btn := Button.new()
	auto_mass_btn.text = "Auto-Calc Mass"
	auto_mass_btn.pressed.connect(func() -> void:
		var af: AirframeConfig = _build_preview_airframe()
		_fr_mass_g.value = FrameCadEngine.estimate_frame_mass_g(af, _fr_density)
		_refresh_frame_fea_live()
	)
	var apply_live_btn := Button.new()
	apply_live_btn.text = "Preview on 3D Drone"
	apply_live_btn.pressed.connect(_apply_frame_preview_to_drone)
	preview_row.add_child(auto_mass_btn)
	preview_row.add_child(apply_live_btn)
	_frame_root.add_child(preview_row)

	_frame_root.add_child(_section_lbl("CAD EXPORT (2D LASER / 3D PRINT -> user://exports/cad/)"))
	var exp_row := HBoxContainer.new()
	exp_row.add_theme_constant_override("separation", 6)
	for fmt in ["SVG", "DXF", "STL", "OBJ"]:
		var b := Button.new()
		b.text = "Export %s" % fmt
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var fmt_code: String = fmt
		b.pressed.connect(func() -> void: _on_export_cad_pressed(fmt_code))
		exp_row.add_child(b)
	_frame_root.add_child(exp_row)

	_frame_root.add_child(_section_lbl("EXTERNAL CAD IMPORT (.step / .stp / .dxf / .dwg / .stl / .obj)"))
	var imp_row := HBoxContainer.new()
	imp_row.add_theme_constant_override("separation", 6)
	var imp_btn := Button.new()
	imp_btn.text = "Import External CAD File..."
	imp_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	imp_btn.pressed.connect(func() -> void: _cad_file_dialog.popup_centered(Vector2i(760, 480)))
	var clr_btn := Button.new()
	clr_btn.text = "Clear CAD Overlay"
	clr_btn.pressed.connect(func() -> void:
		if _drone != null:
			_drone.set_imported_cad_preview(null)
		_set_status("Cleared imported 3D CAD overlay.", Color(0.70, 0.80, 0.90))
	)
	imp_row.add_child(imp_btn)
	imp_row.add_child(clr_btn)
	_frame_root.add_child(imp_row)
	_refresh_frame_fea_live()


func _on_load_module_selected(idx: int) -> void:
	var mid: String = str(_m_existing.get_item_metadata(idx))
	if mid.is_empty():
		return
	var mod: DroneModuleConfig = HardwareRegistry.get_module(mid)
	if mod == null:
		return
	_m_id.text = mod.id if mod.is_custom else (mod.id + "_custom")
	_m_name.text = mod.display_name if mod.is_custom else (mod.display_name + " (Custom)")
	_select_opt_text(_m_proto, mod.protocol)
	_select_opt_text(_m_rail, mod.power_rail)
	_m_mass.value = mod.mass_g
	_m_power.value = mod.power_draw_w
	_select_opt_text(_m_pref_hp, mod.preferred_hardpoint)
	_m_eeprom.text = mod.eeprom_address if mod.is_custom else "0x61"
	_m_sx.value = mod.visual_size.x * 1000.0
	_m_sy.value = mod.visual_size.y * 1000.0
	_m_sz.value = mod.visual_size.z * 1000.0
	_m_color.color = mod.visual_color

	var compat: PackedStringArray = mod.get_effective_compatible_hardpoints()
	for hid in _m_hp_checks.keys():
		(_m_hp_checks[hid] as CheckBox).button_pressed = compat.has(hid)
	for cap in _m_cap_checks.keys():
		(_m_cap_checks[cap] as CheckBox).button_pressed = mod.capabilities.has(cap)

	_m_slam_box.visible = mod.capabilities.has("slam_range")
	if not mod.slam_profile.is_empty():
		var sp: Dictionary = mod.slam_profile
		_select_opt_text(_m_slam_kind, str(sp.get("sensor_kind", "rgbd_3d")))
		_m_slam_label.text = str(sp.get("short_label", "Custom"))
		_m_slam_fov.value = float(sp.get("fov_deg", 120.0))
		_m_slam_rays.value = float(sp.get("ray_count", 36))
		_m_slam_min_r.value = float(sp.get("min_range_m", 0.15))
		_m_slam_max_r.value = float(sp.get("max_range_m", 12.0))
		_m_slam_noise.value = float(sp.get("noise_base_m", 0.02))
		_m_slam_trust.value = float(sp.get("trust_weight", 0.80))
		_select_opt_text(_m_slam_glass, str(sp.get("glass_mode", "specular")))
		_m_slam_dark.button_pressed = bool(sp.get("dark_capable", true))
	_m_del_btn.disabled = not mod.is_custom


func _on_load_motor_selected(idx: int) -> void:
	var mid: String = str(_mt_existing.get_item_metadata(idx))
	if mid.is_empty():
		return
	var mt: MotorConfig = HardwareRegistry.get_motor(mid)
	if mt == null:
		return
	_mt_id.text = mt.id if mt.is_custom else (mt.id + "_custom")
	_mt_name.text = mt.display_name if mt.is_custom else (mt.display_name + " (Custom)")
	_mt_stator.text = mt.stator_size
	_mt_kv.value = mt.kv
	_mt_mass.value = mt.mass_g
	_mt_rm.value = mt.internal_resistance_ohm
	_mt_max_a.value = mt.max_current_a
	_mt_thrust.value = mt.max_thrust_g
	_mt_eff.value = mt.hover_efficiency_g_per_w
	_mt_min_s.value = mt.voltage_min_s
	_mt_max_s.value = mt.voltage_max_s
	_mt_notes.text = mt.notes
	_mt_del_btn.disabled = not mt.is_custom


func _on_load_prop_selected(idx: int) -> void:
	var pid: String = str(_pr_existing.get_item_metadata(idx))
	if pid.is_empty():
		return
	var pr: PropellerConfig = HardwareRegistry.get_prop(pid)
	if pr == null:
		return
	_pr_id.text = pr.id if pr.is_custom else (pr.id + "_custom")
	_pr_name.text = pr.display_name if pr.is_custom else (pr.display_name + " (Custom)")
	_pr_diam.value = pr.diameter_in
	_pr_pitch.value = pr.pitch_in
	_pr_blades.value = pr.blade_count
	_pr_chord.value = pr.chord_mm
	_pr_mass.value = pr.mass_g
	_pr_ct.value = pr.ct
	_pr_cq.value = pr.cq
	_pr_rpm.value = pr.max_rpm
	_pr_ducted.button_pressed = pr.ducted
	_pr_notes.text = pr.notes
	_pr_del_btn.disabled = not pr.is_custom


func _reset_module_form() -> void:
	_m_existing.select(0)
	_m_id.text = "custom_sensor_1"
	_m_name.text = "Custom Sensor"
	_m_mass.value = 45.0
	_m_power.value = 2.0
	_m_eeprom.text = "0x60"
	_m_del_btn.disabled = true


func _reset_motor_form() -> void:
	_mt_existing.select(0)
	_mt_id.text = "motor_custom_2207"
	_mt_name.text = "Custom 2207 2050KV"
	_mt_stator.text = "2207"
	_mt_kv.value = 2050.0
	_mt_mass.value = 33.0
	_mt_thrust.value = 1080.0
	_mt_eff.value = 6.6
	_mt_del_btn.disabled = true


func _reset_prop_form() -> void:
	_pr_existing.select(0)
	_pr_id.text = "prop_custom_5x4"
	_pr_name.text = "5.0x4.0 3-Blade Custom"
	_pr_diam.value = 5.0
	_pr_pitch.value = 4.0
	_pr_blades.value = 3.0
	_pr_del_btn.disabled = true


func _on_save_pressed() -> void:
	var tab: int = _tabs.current_tab
	var category: String = "modules"
	var payload: Dictionary = {}

	if tab == 0:
		category = "modules"
		payload = _collect_module_payload()
	elif tab == 1:
		category = "motors"
		payload = _collect_motor_payload()
	elif tab == 2:
		category = "props"
		payload = _collect_prop_payload()
	else:
		category = "frames"
		payload = _collect_frame_payload()

	var res: Dictionary = HardwareRegistry.save_custom_item(category, payload)
	if bool(res.get("ok", false)):
		var saved_id: String = str(payload["id"])
		_refresh_existing_dropdowns()
		_set_status("Saved %s/%s.json -> hot-reloaded in Workbench!" % [category, saved_id], Color(0.36, 0.94, 0.58))
		hardware_saved.emit(category, saved_id)
	else:
		var errs: Array = res.get("errors", [])
		_set_status("Validation failed: %s" % "; ".join(PackedStringArray(errs)), Color(0.98, 0.52, 0.44))


func _delete_custom(category: String, item_id: String) -> void:
	if item_id.is_empty():
		return
	if HardwareRegistry.delete_custom_item(category, item_id):
		_refresh_existing_dropdowns()
		_set_status("Deleted custom %s '%s'." % [category, item_id], Color(0.95, 0.80, 0.36))
		hardware_deleted.emit(category, item_id)
	else:
		_set_status("Could not delete '%s' (only user://custom/ items can be deleted)." % item_id, Color(0.98, 0.52, 0.44))


func _collect_module_payload() -> Dictionary:
	var proto: String = PROTOCOLS[clampi(_m_proto.selected, 0, PROTOCOLS.size() - 1)]
	var rail: String = RAILS[clampi(_m_rail.selected, 0, RAILS.size() - 1)]
	var pref_hp: String = HARDPOINT_IDS[clampi(_m_pref_hp.selected, 0, HARDPOINT_IDS.size() - 1)]
	var compat: Array[String] = []
	for hid in HARDPOINT_IDS:
		if (_m_hp_checks[hid] as CheckBox).button_pressed:
			compat.append(hid)
	if not compat.has(pref_hp):
		compat.insert(0, pref_hp)

	var caps: Array[String] = []
	for cap in CAPABILITY_LIST:
		if (_m_cap_checks[cap] as CheckBox).button_pressed:
			caps.append(cap)

	var slam_prof: Dictionary = {}
	var kind: String = SENSOR_KINDS[clampi(_m_slam_kind.selected, 0, SENSOR_KINDS.size() - 1)]
	if caps.has("slam_range"):
		var style: String = "mmwave" if kind == "mmwave_rf" else ("lidar" if kind == "lidar_2d" else "gemini2")
		slam_prof = {
			"sensor_kind": kind,
			"short_label": _m_slam_label.text.strip_edges() if not _m_slam_label.text.strip_edges().is_empty() else "Custom",
			"priority": 88,
			"fov_deg": _m_slam_fov.value,
			"vfov_slices_deg": [-12.0, 0.0, 22.0] if kind == "rgbd_3d" else [0.0],
			"ray_count": int(_m_slam_rays.value),
			"min_range_m": _m_slam_min_r.value,
			"max_range_m": _m_slam_max_r.value,
			"noise_base_m": _m_slam_noise.value,
			"noise_quad_m": 0.002 if kind == "rgbd_3d" else 0.0,
			"trust_weight": _m_slam_trust.value,
			"glass_mode": GLASS_MODES[clampi(_m_slam_glass.selected, 0, GLASS_MODES.size() - 1)],
			"glass_cos_min": 0.35 if kind == "mmwave_rf" else 0.96,
			"dark_capable": _m_slam_dark.button_pressed,
			"ray_style": style,
			"mount_height_m": 0.055 if pref_hp == "TOP_MAST" else 0.015,
			"mount_fwd_m": 0.08 if pref_hp == "NOSE_BAY" else 0.0,
		}

	var bus_ports: Dictionary = {"i2c": 1}
	match proto:
		"usb_cdc": bus_ports = {"usb": 1}
		"uart_ubx", "crsf": bus_ports = {"uart": 1}
		"spi_uart": bus_ports = {"spi": 1}
		"ethernet_udp": bus_ports = {"ethernet": 1}

	var mod_type: String = "mmwave_radar" if kind == "mmwave_rf" else ("lidar_360" if kind == "lidar_2d" else "custom_sensor")
	return {
		"schema_version": 1,
		"sort_order": 5,
		"id": _m_id.text.strip_edges().to_lower(),
		"display_name": _m_name.text.strip_edges(),
		"module_type": mod_type,
		"protocol": proto,
		"eeprom_address": _m_eeprom.text.strip_edges(),
		"mass_g": _m_mass.value,
		"power_draw_w": _m_power.value,
		"power_rail": rail,
		"bus_ports": bus_ports,
		"preferred_hardpoint": pref_hp,
		"compatible_hardpoints": compat,
		"mount_offset_m": [0.0, 0.0, 0.0],
		"enabled_by_default": false,
		"visual_size": [_m_sx.value / 1000.0, _m_sy.value / 1000.0, _m_sz.value / 1000.0],
		"visual_color": [_m_color.color.r, _m_color.color.g, _m_color.color.b],
		"capabilities": caps,
		"slam_profile": slam_prof,
		"driver_profile": {"custom": true},
	}


func _collect_motor_payload() -> Dictionary:
	var max_t: float = _mt_thrust.value
	var eff: float = maxf(_mt_eff.value, 1.0)
	var curve: Array[Dictionary] = [
		{"throttle": 0.25, "thrust_g": snappedf(max_t * 0.18, 1.0), "power_w": snappedf((max_t * 0.18) / (eff * 1.15), 1.0)},
		{"throttle": 0.50, "thrust_g": snappedf(max_t * 0.43, 1.0), "power_w": snappedf((max_t * 0.43) / eff, 1.0)},
		{"throttle": 0.75, "thrust_g": snappedf(max_t * 0.72, 1.0), "power_w": snappedf((max_t * 0.72) / (eff * 0.74), 1.0)},
		{"throttle": 1.00, "thrust_g": snappedf(max_t, 1.0), "power_w": snappedf(max_t / (eff * 0.50), 1.0)},
	]
	return {
		"schema_version": 1,
		"sort_order": 5,
		"id": _mt_id.text.strip_edges().to_lower(),
		"display_name": _mt_name.text.strip_edges(),
		"stator_size": _mt_stator.text.strip_edges(),
		"kv": _mt_kv.value,
		"mass_g": _mt_mass.value,
		"internal_resistance_ohm": _mt_rm.value,
		"max_current_a": _mt_max_a.value,
		"voltage_min_s": int(_mt_min_s.value),
		"voltage_max_s": int(_mt_max_s.value),
		"max_thrust_g": max_t,
		"hover_efficiency_g_per_w": _mt_eff.value,
		"thrust_curve": curve,
		"notes": _mt_notes.text.strip_edges(),
	}


func _collect_prop_payload() -> Dictionary:
	return {
		"schema_version": 1,
		"sort_order": 5,
		"id": _pr_id.text.strip_edges().to_lower(),
		"display_name": _pr_name.text.strip_edges(),
		"diameter_in": _pr_diam.value,
		"diameter_mm": snappedf(_pr_diam.value * 25.4, 0.1),
		"pitch_in": _pr_pitch.value,
		"blade_count": int(_pr_blades.value),
		"chord_mm": _pr_chord.value,
		"mass_g": _pr_mass.value,
		"ct": _pr_ct.value,
		"cq": _pr_cq.value,
		"ducted": _pr_ducted.button_pressed,
		"max_rpm": _pr_rpm.value,
		"notes": _pr_notes.text.strip_edges(),
	}


func _on_load_frame_selected(idx: int) -> void:
	var fid: String = str(_fr_existing.get_item_metadata(idx))
	if fid.is_empty():
		return
	var af: AirframeConfig = HardwareRegistry.get_frame(fid)
	if af == null:
		return
	_load_airframe_into_form(af)


func _load_airframe_into_form(af: AirframeConfig) -> void:
	_fr_id.text = af.id if af.is_custom else (af.id + "_cad")
	_fr_name.text = af.display_name if af.is_custom else (af.display_name + " (CAD)")
	_select_opt_text(_fr_topo, af.topology)
	_select_opt_text(_fr_xsec, af.frame_material)
	_fr_arm_len.value = af.get_effective_arm_length_mm()
	_fr_arm_w.value = af.arm_width_mm
	_fr_arm_h.value = af.arm_height_mm
	_fr_wall_t.value = af.wall_thickness_mm
	_fr_rib_sp.value = af.rib_spacing_mm
	_fr_e_mpa.value = af.youngs_modulus_mpa
	_fr_yield_mpa.value = af.yield_stress_mpa
	_fr_mass_g.value = af.frame_mass_g
	_fr_color.color = af.frame_color
	_fr_guards.button_pressed = af.prop_guards_enabled
	if _drone != null:
		_fr_heatmap.select(clampi(_drone.stress_heatmap_mode, 0, 2))
	_fr_del_btn.disabled = not af.is_custom
	_refresh_frame_fea_live()


func _reset_frame_form() -> void:
	_fr_existing.select(0)
	_fr_id.text = "frame_custom_deadcat"
	_fr_name.text = "Custom Deadcat 5\" CAD"
	_fr_topo.select(2)
	_fr_xsec.select(3)
	_fr_arm_len.value = 145.0
	_fr_arm_w.value = 18.0
	_fr_arm_h.value = 16.0
	_fr_wall_t.value = 2.4
	_fr_del_btn.disabled = true
	_refresh_frame_fea_live()


func _on_material_preset_selected(idx: int) -> void:
	if idx < 0 or idx >= FrameCadEngine.MATERIAL_PRESETS.size():
		return
	var mp: Dictionary = FrameCadEngine.MATERIAL_PRESETS[idx]
	_fr_e_mpa.value = float(mp["e_mpa"])
	_fr_yield_mpa.value = float(mp["yield_mpa"])
	_fr_density = float(mp["density"])
	_fr_color.color = mp["color"] as Color
	var af: AirframeConfig = _build_preview_airframe()
	_fr_mass_g.value = FrameCadEngine.estimate_frame_mass_g(af, _fr_density)
	_refresh_frame_fea_live()


func _build_preview_airframe() -> AirframeConfig:
	var base: AirframeConfig = _drone.airframe.duplicate(true) as AirframeConfig if (_drone != null and _drone.airframe != null) else AirframeConfig.new()
	base.id = _fr_id.text.strip_edges().to_lower()
	base.display_name = _fr_name.text.strip_edges()
	base.topology = TOPOLOGIES[clampi(_fr_topo.selected, 0, TOPOLOGIES.size() - 1)]
	base.frame_material = CROSS_SECTIONS[clampi(_fr_xsec.selected, 0, CROSS_SECTIONS.size() - 1)]
	base.arm_length_mm = _fr_arm_len.value
	base.arm_width_mm = _fr_arm_w.value
	base.arm_height_mm = _fr_arm_h.value
	base.wall_thickness_mm = _fr_wall_t.value
	base.rib_spacing_mm = _fr_rib_sp.value
	base.youngs_modulus_mpa = _fr_e_mpa.value
	base.yield_stress_mpa = _fr_yield_mpa.value
	base.frame_mass_g = _fr_mass_g.value
	base.frame_color = _fr_color.color
	base.prop_guards_enabled = _fr_guards.button_pressed
	return base


func _collect_frame_payload() -> Dictionary:
	var af: AirframeConfig = _build_preview_airframe()
	var d: Dictionary = af.to_dict()
	d["schema_version"] = 1
	d["sort_order"] = 5
	return d


func _refresh_frame_fea_live() -> void:
	if _fr_fea_lbl == null:
		return
	var af: AirframeConfig = _build_preview_airframe()
	var load_g: float = 5.0 if (_fr_heatmap != null and _fr_heatmap.selected == 2) else 2.5
	var mass_g: float = _drone.mass * 1000.0 if _drone != null else 900.0
	var fea: Dictionary = FrameCadEngine.analyze_frame(af, mass_g, load_g)
	var sf_col: String = "#4ade80" if bool(fea["structural_pass"]) else "#f87171"
	var freq_col: String = "#4ade80" if bool(fea["resonance_ok"]) else "#fbbf24"
	var peak_pct: float = float(fea["peak_utilization"]) * 100.0
	_fr_fea_lbl.text = (
		"[color=%s][b]%.1fG FEA:[/b] Defl [b]%.2f mm[/b] | SF [b]%.2f[/b] | Peak Root Stress [b]%.1f MPa[/b] (%.0f%% yield)[/color]\n" % [
			sf_col, load_g, float(fea["tip_deflection_mm"]), float(fea["safety_factor"]), float(fea["root_stress_mpa"]), peak_pct
		]
		+ "[color=%s]Torsion Twist: [b]%.2f°[/b] | Nat Freq: [b]%.1f Hz[/b] (%s) | Inertia I=%.0f mm⁴[/color]" % [
			freq_col, float(fea["twist_deg"]), float(fea["natural_freq_hz"]),
			"CLEAR >45Hz" if bool(fea["resonance_ok"]) else "RESONANCE RISK <45Hz",
			float(fea["inertia_mm4"])
		]
	)


func _apply_frame_preview_to_drone() -> void:
	if _drone == null:
		return
	var af: AirframeConfig = _build_preview_airframe()
	_drone.set_airframe(af)
	_drone.set_stress_heatmap_mode(_fr_heatmap.selected)
	_set_status("Applied live CAD preview (%s / %s) to 3D drone!" % [af.topology, af.frame_material], Color(0.36, 0.94, 0.58))


func _on_export_cad_pressed(fmt_code: String) -> void:
	var af: AirframeConfig = _build_preview_airframe()
	var res: Dictionary = {}
	match fmt_code:
		"SVG": res = FrameCadEngine.export_svg_2d(af)
		"DXF": res = FrameCadEngine.export_dxf_2d(af)
		"STL": res = FrameCadEngine.export_stl_3d(af)
		"OBJ": res = FrameCadEngine.export_obj_3d(af)
	if bool(res.get("ok", false)):
		_set_status("Exported %s -> %s" % [fmt_code, str(res.get("path", ""))], Color(0.36, 0.94, 0.58))
	else:
		_set_status("Export %s failed: %s" % [fmt_code, str(res.get("error", "unknown"))], Color(0.98, 0.52, 0.44))


func _on_cad_file_selected(file_path: String) -> void:
	var res: Dictionary = FrameCadEngine.import_cad_file(file_path)
	if bool(res.get("ok", false)):
		_fr_arm_len.value = float(res.get("suggested_arm_mm", _fr_arm_len.value))
		if _drone != null and res.get("mesh", null) is ArrayMesh:
			_drone.set_imported_cad_preview(res["mesh"] as ArrayMesh)
		_refresh_frame_fea_live()
		_set_status(str(res.get("summary", "Imported CAD!")), Color(0.36, 0.94, 0.58))
	else:
		_set_status(str(res.get("error", "CAD import failed")), Color(0.98, 0.62, 0.36))


func _section_lbl(text_str: String) -> Label:
	var lbl := Label.new()
	lbl.text = text_str
	lbl.add_theme_color_override("font_color", Color(0.36, 0.88, 0.98))
	lbl.add_theme_font_size_override("font_size", 10)
	return lbl


func _add_line(grid: GridContainer, label_text: String, default_val: String) -> LineEdit:
	var l := Label.new()
	l.text = label_text
	l.add_theme_font_size_override("font_size", 10)
	grid.add_child(l)
	var le := LineEdit.new()
	le.text = default_val
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(le)
	return le


func _add_spin(grid: GridContainer, label_text: String, min_v: float, max_v: float, step_v: float, val: float) -> SpinBox:
	var l := Label.new()
	l.text = label_text
	l.add_theme_font_size_override("font_size", 10)
	grid.add_child(l)
	var sb := SpinBox.new()
	sb.min_value = min_v
	sb.max_value = max_v
	sb.step = step_v
	sb.value = val
	sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(sb)
	return sb


func _add_opt(grid: GridContainer, label_text: String, items: PackedStringArray) -> OptionButton:
	var l := Label.new()
	l.text = label_text
	l.add_theme_font_size_override("font_size", 10)
	grid.add_child(l)
	var ob := OptionButton.new()
	for it in items:
		ob.add_item(it)
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(ob)
	return ob


func _select_opt_text(ob: OptionButton, target: String) -> void:
	for i in range(ob.item_count):
		if ob.get_item_text(i) == target:
			ob.select(i)
			return


func _set_status(msg: String, col: Color) -> void:
	_status_lbl.text = msg
	_status_lbl.add_theme_color_override("font_color", col)


## ============================================================================
## LIVE 3D COMPONENT PREVIEW (MOTOR / PROPELLER / SENSOR)
## ============================================================================

func _setup_3d_preview_stage() -> void:
	if _preview_viewport == null:
		return
	_preview_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_preview_root = Node3D.new()
	_preview_root.name = "PreviewStage"
	_preview_viewport.add_child(_preview_root)

	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.05, 0.08, 0.13)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.55, 0.68, 0.84)
	env.ambient_light_energy = 0.85
	var we := WorldEnvironment.new()
	we.environment = env
	_preview_root.add_child(we)

	var key_light := DirectionalLight3D.new()
	key_light.rotation_degrees = Vector3(-42.0, 35.0, 0.0)
	key_light.light_energy = 1.6
	_preview_root.add_child(key_light)

	var rim_light := DirectionalLight3D.new()
	rim_light.rotation_degrees = Vector3(-20.0, -145.0, 0.0)
	rim_light.light_color = Color(0.35, 0.82, 1.0)
	rim_light.light_energy = 0.85
	_preview_root.add_child(rim_light)

	## Subtle circular workbench pedestal
	var ped := MeshInstance3D.new()
	var ped_cyl := CylinderMesh.new()
	ped_cyl.top_radius = 0.095
	ped_cyl.bottom_radius = 0.10
	ped_cyl.height = 0.004
	ped.mesh = ped_cyl
	ped.position = Vector3(0.0, -0.025, 0.0)
	var ped_mat := StandardMaterial3D.new()
	ped_mat.albedo_color = Color(0.11, 0.16, 0.24)
	ped_mat.roughness = 0.55
	ped.material_override = ped_mat
	_preview_root.add_child(ped)

	_preview_turntable = Node3D.new()
	_preview_turntable.name = "Turntable"
	_preview_root.add_child(_preview_turntable)

	_preview_camera = Camera3D.new()
	_preview_camera.fov = 38.0
	_preview_camera.position = Vector3(0.0, 0.08, 0.14)
	_preview_root.add_child(_preview_camera)
	_preview_camera.look_at(Vector3.ZERO, Vector3.UP)


func _refresh_3d_preview() -> void:
	if _preview_turntable == null or _preview_column == null:
		return
	var tab: int = _tabs.current_tab
	## Hide side preview column on Frame CAD tab (Frame CAD previews directly on main 3D drone)
	_preview_column.visible = (tab != 3)
	if not _preview_column.visible:
		return

	for c in _preview_turntable.get_children():
		c.queue_free()

	if tab == 0:
		_build_sensor_preview_mesh()
	elif tab == 1:
		_build_motor_preview_mesh()
	elif tab == 2:
		_build_prop_preview_mesh()


func _build_sensor_preview_mesh() -> void:
	_preview_title_lbl.text = "LIVE 3D SENSOR MODEL"
	var sx: float = clampf(_m_sx.value / 1000.0, 0.01, 0.25)
	var sy: float = clampf(_m_sy.value / 1000.0, 0.008, 0.15)
	var sz: float = clampf(_m_sz.value / 1000.0, 0.01, 0.25)
	var kind: String = SENSOR_KINDS[clampi(_m_slam_kind.selected, 0, SENSOR_KINDS.size() - 1)]

	var body := MeshInstance3D.new()
	if kind == "lidar_2d" or kind == "mmwave_rf":
		var cyl := CylinderMesh.new()
		cyl.top_radius = sx * 0.5
		cyl.bottom_radius = sx * 0.5
		cyl.height = sy
		cyl.radial_segments = 8 if kind == "mmwave_rf" else 24
		body.mesh = cyl
	else:
		var box := BoxMesh.new()
		box.size = Vector3(sx, sy, sz)
		body.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = _m_color.color
	mat.roughness = 0.28
	mat.metallic = 0.45
	body.material_override = mat
	_preview_turntable.add_child(body)

	if kind == "rgbd_3d":
		var face := MeshInstance3D.new()
		var fbox := BoxMesh.new()
		fbox.size = Vector3(sx * 0.88, sy * 0.72, 0.003)
		face.mesh = fbox
		face.position = Vector3(0.0, 0.0, sz * 0.5 + 0.001)
		var fmat := StandardMaterial3D.new()
		fmat.albedo_color = Color(0.05, 0.07, 0.10)
		fmat.roughness = 0.12
		face.material_override = fmat
		_preview_turntable.add_child(face)

		for lx in [-sx * 0.28, 0.0, sx * 0.28]:
			var lens := MeshInstance3D.new()
			var lcyl := CylinderMesh.new()
			lcyl.top_radius = minf(sy * 0.22, 0.007)
			lcyl.bottom_radius = minf(sy * 0.22, 0.007)
			lcyl.height = 0.004
			lens.mesh = lcyl
			lens.rotation_degrees.x = 90.0
			lens.position = Vector3(lx, 0.0, sz * 0.5 + 0.0025)
			var lmat := StandardMaterial3D.new()
			lmat.albedo_color = Color(0.16, 0.65, 0.92)
			lmat.emission_enabled = true
			lmat.emission = Color(0.12, 0.52, 0.80)
			lmat.emission_energy_multiplier = 0.8
			lens.material_override = lmat
			_preview_turntable.add_child(lens)

	var max_d: float = maxf(sx, maxf(sy, sz))
	_frame_preview_camera(maxf(max_d * 2.1, 0.085))
	_preview_spec_lbl.text = (
		"[color=#94a3b8]Envelope:[/color] [b]%.0f × %.0f × %.0f mm[/b]\n" % [_m_sx.value, _m_sy.value, _m_sz.value]
		+ "[color=#94a3b8]Mass:[/color] [b]%.0f g[/b]  |  [color=#94a3b8]Power:[/color] [b]%.1f W[/b]" % [_m_mass.value, _m_power.value]
	)


func _build_motor_preview_mesh() -> void:
	_preview_title_lbl.text = "LIVE 3D MOTOR MODEL"
	var dims: Vector2 = _parse_stator_mm(_mt_stator.text.strip_edges())
	var stator_d_m: float = dims.x / 1000.0
	var stator_h_m: float = dims.y / 1000.0
	var bell_r: float = (stator_d_m + 0.0055) * 0.5
	var bell_h: float = stator_h_m + 0.0065

	var base_mat := StandardMaterial3D.new()
	base_mat.albedo_color = Color(0.16, 0.19, 0.24)
	base_mat.metallic = 0.80
	base_mat.roughness = 0.30

	var bell_mat := StandardMaterial3D.new()
	bell_mat.albedo_color = Color(0.24, 0.30, 0.38)
	bell_mat.metallic = 0.85
	bell_mat.roughness = 0.22

	var copper_mat := StandardMaterial3D.new()
	copper_mat.albedo_color = Color(0.84, 0.44, 0.16)
	copper_mat.metallic = 0.88
	copper_mat.roughness = 0.28

	var steel_mat := StandardMaterial3D.new()
	steel_mat.albedo_color = Color(0.82, 0.85, 0.90)
	steel_mat.metallic = 0.92
	steel_mat.roughness = 0.18

	## Mounting base flange
	var base := MeshInstance3D.new()
	var base_c := CylinderMesh.new()
	base_c.top_radius = bell_r * 0.96
	base_c.bottom_radius = bell_r * 1.04
	base_c.height = 0.0035
	base.mesh = base_c
	base.position = Vector3(0.0, -bell_h * 0.5 - 0.002, 0.0)
	base.material_override = base_mat
	_preview_turntable.add_child(base)

	## Inner visible copper stator windings
	var stator := MeshInstance3D.new()
	var st_c := CylinderMesh.new()
	st_c.top_radius = stator_d_m * 0.5
	st_c.bottom_radius = stator_d_m * 0.5
	st_c.height = stator_h_m
	stator.mesh = st_c
	stator.position = Vector3(0.0, -0.001, 0.0)
	stator.material_override = copper_mat
	_preview_turntable.add_child(stator)

	## Outer machined aluminum bell (slightly elevated so copper windings gleam beneath)
	var bell := MeshInstance3D.new()
	var bl_c := CylinderMesh.new()
	bl_c.top_radius = bell_r
	bl_c.bottom_radius = bell_r
	bl_c.height = bell_h * 0.72
	bell.mesh = bl_c
	bell.position = Vector3(0.0, bell_h * 0.16, 0.0)
	bell.material_override = bell_mat
	_preview_turntable.add_child(bell)

	## Top cooling hub collar + M5 threaded prop shaft
	var shaft := MeshInstance3D.new()
	var sh_c := CylinderMesh.new()
	sh_c.top_radius = 0.0025
	sh_c.bottom_radius = 0.0025
	sh_c.height = 0.013
	shaft.mesh = sh_c
	shaft.position = Vector3(0.0, bell_h * 0.52 + 0.0065, 0.0)
	shaft.material_override = steel_mat
	_preview_turntable.add_child(shaft)

	## 3 silicone ESC phase wires exiting the base
	for wi in range(-1, 2):
		var wire := MeshInstance3D.new()
		var wbox := BoxMesh.new()
		wbox.size = Vector3(0.0016, 0.0016, 0.016)
		wire.mesh = wbox
		wire.position = Vector3(float(wi) * 0.0026, -bell_h * 0.5 - 0.002, bell_r + 0.007)
		wire.material_override = base_mat
		_preview_turntable.add_child(wire)

	_frame_preview_camera(maxf(bell_r * 4.8, 0.068))
	_preview_spec_lbl.text = (
		"[color=#38bdf8][b]Stator %.0f×%.0f mm[/b][/color] · [b]%.0f KV[/b]\n" % [dims.x, dims.y, _mt_kv.value]
		+ "[color=#4ade80]Max Thrust: [b]%.0f g[/b][/color] · %.1f g/W\n" % [_mt_thrust.value, _mt_eff.value]
		+ "[color=#94a3b8]Mass:[/color] [b]%.1f g[/b] (4x = %.0f g)" % [_mt_mass.value, _mt_mass.value * 4.0]
	)


func _build_prop_preview_mesh() -> void:
	_preview_title_lbl.text = "LIVE 3D PROPELLER MODEL"
	var diam_m: float = clampf(_pr_diam.value * 0.0254, 0.05, 0.36)
	var radius_m: float = diam_m * 0.5
	var chord_m: float = clampf(_pr_chord.value / 1000.0, 0.005, 0.06)
	var blades: int = clampi(int(_pr_blades.value), 2, 6)
	var pitch_rad: float = atan2(_pr_pitch.value, PI * 0.70 * maxf(_pr_diam.value, 1.0))

	var hub_mat := StandardMaterial3D.new()
	hub_mat.albedo_color = Color(0.16, 0.19, 0.24)
	hub_mat.roughness = 0.35

	var blade_mat := StandardMaterial3D.new()
	blade_mat.albedo_color = Color(0.95, 0.48, 0.14) if not _pr_ducted.button_pressed else Color(0.24, 0.84, 0.76)
	blade_mat.roughness = 0.25
	blade_mat.metallic = 0.15

	## Center prop hub
	var hub := MeshInstance3D.new()
	var hc := CylinderMesh.new()
	hc.top_radius = maxf(diam_m * 0.055, 0.0055)
	hc.bottom_radius = maxf(diam_m * 0.062, 0.006)
	hc.height = 0.008
	hub.mesh = hc
	hub.material_override = hub_mat
	_preview_turntable.add_child(hub)

	## Angled blades with true geometric pitch twist
	for b in range(blades):
		var pivot := Node3D.new()
		pivot.rotation.y = (TAU / float(blades)) * float(b)
		var blade := MeshInstance3D.new()
		var bmesh := BoxMesh.new()
		bmesh.size = Vector3(chord_m, 0.0018, radius_m * 0.94)
		blade.mesh = bmesh
		blade.position = Vector3(0.0, 0.0, radius_m * 0.50)
		blade.rotation.z = pitch_rad
		blade.material_override = blade_mat
		pivot.add_child(blade)
		_preview_turntable.add_child(pivot)

	## Optional cinewhoop duct ring
	if _pr_ducted.button_pressed:
		var duct := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = radius_m + 0.003
		torus.outer_radius = radius_m + 0.010
		torus.rings = 32
		torus.ring_segments = 10
		duct.mesh = torus
		duct.scale = Vector3(1.0, 2.2, 1.0)
		var dmat := StandardMaterial3D.new()
		dmat.albedo_color = Color(0.24, 0.28, 0.35)
		dmat.roughness = 0.45
		duct.material_override = dmat
		_preview_turntable.add_child(duct)

	_frame_preview_camera(maxf(diam_m * 1.45, 0.14))
	_preview_spec_lbl.text = (
		"[color=#38bdf8][b]%.1f × %.1f in · %d-Blade[/b][/color]\n" % [_pr_diam.value, _pr_pitch.value, blades]
		+ "[color=#94a3b8]Pitch Angle:[/color] [b]%.1f°[/b] · Chord %.0f mm\n" % [rad_to_deg(pitch_rad), _pr_chord.value]
		+ "[color=#94a3b8]Mass:[/color] [b]%.1f g[/b] %s" % [_pr_mass.value, "[color=#4ade80]· DUCTED[/color]" if _pr_ducted.button_pressed else ""]
	)


func _frame_preview_camera(dist: float) -> void:
	if _preview_camera == null:
		return
	_preview_camera.position = Vector3(0.0, dist * 0.56, dist)
	_preview_camera.look_at(Vector3.ZERO, Vector3.UP)


static func _parse_stator_mm(stator_str: String) -> Vector2:
	var digits: String = ""
	for i in range(stator_str.length()):
		var ch: String = stator_str.substr(i, 1)
		if ch >= "0" and ch <= "9":
			digits += ch
	if digits.length() >= 4:
		var d_mm: float = clampf(float(digits.substr(0, 2)), 8.0, 60.0)
		var h_mm: float = clampf(float(digits.substr(2, 2)), 2.0, 30.0)
		return Vector2(d_mm, h_mm)
	return Vector2(22.0, 7.0)
