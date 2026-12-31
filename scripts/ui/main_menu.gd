class_name MainMenu
extends CanvasLayer
## Blindspot Startup Main Menu & Drone Shop Launcher.
## Displays live 3D orbiting drone preview in the center while letting the user pick
## an environment, select a ready-to-fly drone profile, or customize sensors/airframe in the Drone Shop.

signal launch_mission_requested(env_idx: int)
signal environment_preview_requested(env_idx: int)
signal profile_selected(profile: Dictionary)
signal drone_shop_toggled(is_open: bool)
signal custom_designer_requested(initial_tab: int)
signal feedback_requested
signal help_requested
signal quit_requested

var _drone: QuadcopterController
var _airframe_presets: Array[AirframeConfig] = []
var _motor_catalog: Array[MotorConfig] = []
var _prop_catalog: Array[PropellerConfig] = []
var _profiles: Array[Dictionary] = []
var _profile_buttons: Array[Button] = []
var _shop_module_checks: Dictionary = {}
var _shop_module_hp_selects: Dictionary = {}
var _arm_motor_selects: Array[OptionButton] = []
var _arm_prop_selects: Array[OptionButton] = []
var _selected_env_idx: int = 0
var _selected_profile_idx: int = 0
var _shop_open: bool = false
var _update_url: String = AppVersion.RELEASES_PAGE_URL
var _hot_reload_accum_s: float = 0.0

@onready var _version_badge: Label = %VersionBadge
@onready var _menu_update_btn: Button = %MenuUpdateBtn
@onready var _left_env_card: PanelContainer = %LeftEnvCard
@onready var _right_profile_card: PanelContainer = %RightProfileCard
@onready var _drone_shop_panel: PanelContainer = %DroneShopPanel

@onready var _env_house_btn: Button = %EnvCardHouse
@onready var _env_neighborhood_btn: Button = %EnvCardNeighborhood
@onready var _env_mountain_btn: Button = %EnvCardMountain
@onready var _env_details_lbl: RichTextLabel = %EnvDetailsLbl

@onready var _profile_list: VBoxContainer = %ProfileList
@onready var _profile_spec_lbl: RichTextLabel = %ProfileSpecLbl

@onready var _shop_back_btn: Button = %ShopBackBtn
@onready var _shop_airframe_select: OptionButton = %ShopAirframeSelect
@onready var _shop_motor_select: OptionButton = %ShopMotorSelect
@onready var _shop_prop_select: OptionButton = %ShopPropSelect
@onready var _shop_per_arm_toggle: Button = %ShopPerArmToggleBtn
@onready var _shop_per_arm_box: VBoxContainer = %ShopPerArmBox
@onready var _shop_per_arm_rows: VBoxContainer = %ShopPerArmRows
@onready var _shop_reset_arms_btn: Button = %ShopResetArmsBtn
@onready var _open_designer_btn: Button = %OpenDesignerBtn
@onready var _open_frame_cad_btn: Button = %OpenFrameCadBtn
@onready var _shop_heatmap_select: OptionButton = %ShopHeatmapSelect
@onready var _shop_export_profile_btn: Button = %ShopExportProfileBtn
@onready var _shop_export_status_lbl: Label = %ShopExportStatusLbl
@onready var _shop_payload_slider: HSlider = %ShopPayloadSlider
@onready var _shop_payload_val: Label = %ShopPayloadVal
@onready var _shop_trade_lbl: RichTextLabel = %ShopTradeLbl
@onready var _shop_module_list: VBoxContainer = %ShopModuleList

@onready var _drone_shop_btn: Button = %DroneShopBtn
@onready var _launch_btn: Button = %LaunchMissionBtn
@onready var _feedback_btn: Button = %MenuFeedbackBtn
@onready var _help_btn: Button = %MenuHelpBtn
@onready var _quit_btn: Button = %QuitBtn


func _ready() -> void:
	_version_badge.text = "v%s" % AppVersion.CURRENT
	_load_catalog_into_ui()
	_connect_signals()
	_update_env_cards(0)


func _process(delta: float) -> void:
	if not visible:
		return
	_hot_reload_accum_s += delta
	if _hot_reload_accum_s >= 1.5:
		_hot_reload_accum_s = 0.0
		if HardwareRegistry.check_for_custom_changes():
			reload_from_registry()


func _load_catalog_into_ui() -> void:
	_airframe_presets = SimulatorCatalog.create_airframe_presets()
	_motor_catalog = SimulatorCatalog.create_motor_catalog()
	_prop_catalog = SimulatorCatalog.create_propeller_catalog()
	_profiles = SimulatorCatalog.create_drone_profiles()

	_shop_airframe_select.fit_to_longest_item = false
	_shop_airframe_select.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_shop_airframe_select.clear()
	for af in _airframe_presets:
		var lbl: String = "%s [Custom]" % af.display_name if af.is_custom else af.display_name
		_shop_airframe_select.add_item(lbl)

	_shop_motor_select.fit_to_longest_item = false
	_shop_motor_select.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_shop_motor_select.clear()
	for mt in _motor_catalog:
		var mlbl: String = "%s [Custom]" % mt.display_name if mt.is_custom else mt.display_name
		_shop_motor_select.add_item(mlbl)

	_shop_prop_select.fit_to_longest_item = false
	_shop_prop_select.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_shop_prop_select.clear()
	for pr in _prop_catalog:
		var plbl: String = "%s [Custom]" % pr.display_name if pr.is_custom else pr.display_name
		_shop_prop_select.add_item(plbl)

	_shop_heatmap_select.fit_to_longest_item = false
	_shop_heatmap_select.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_shop_heatmap_select.clear()
	_shop_heatmap_select.add_item("Stress Map: Off", 0)
	_shop_heatmap_select.add_item("Stress: 2.5G Flight", 1)
	_shop_heatmap_select.add_item("Stress: 5.0G Crash", 2)

	_populate_per_arm_controls()
	_populate_profile_buttons()


func reload_from_registry() -> void:
	if _drone != null:
		_drone.reload_hardware_catalog()
	else:
		HardwareRegistry.reload_all()
	_load_catalog_into_ui()
	_populate_shop_modules()
	_sync_shop_controls_from_drone()


func _connect_signals() -> void:
	_env_house_btn.pressed.connect(func() -> void: _select_env(0))
	_env_neighborhood_btn.pressed.connect(func() -> void: _select_env(1))
	_env_mountain_btn.pressed.connect(func() -> void: _select_env(2))

	_drone_shop_btn.toggled.connect(_set_shop_open)
	_shop_back_btn.pressed.connect(func() -> void:
		_drone_shop_btn.button_pressed = false
	)
	_launch_btn.pressed.connect(func() -> void:
		launch_mission_requested.emit(_selected_env_idx)
	)
	_feedback_btn.pressed.connect(func() -> void: feedback_requested.emit())
	_help_btn.pressed.connect(func() -> void: help_requested.emit())
	_quit_btn.pressed.connect(func() -> void: quit_requested.emit())
	_menu_update_btn.pressed.connect(func() -> void:
		OS.shell_open(_update_url)
	)

	_shop_airframe_select.item_selected.connect(func(idx: int) -> void:
		if _drone != null and idx >= 0 and idx < _airframe_presets.size():
			_drone.set_airframe(_airframe_presets[idx])
	)
	_shop_motor_select.item_selected.connect(func(idx: int) -> void:
		if _drone != null and idx >= 0 and idx < _motor_catalog.size():
			_drone.apply_motor_config(_motor_catalog[idx])
	)
	_shop_prop_select.item_selected.connect(func(idx: int) -> void:
		if _drone != null and idx >= 0 and idx < _prop_catalog.size():
			_drone.apply_propeller_config(_prop_catalog[idx])
	)
	_shop_per_arm_toggle.toggled.connect(func(open: bool) -> void:
		_shop_per_arm_box.visible = open
		_update_per_arm_toggle_label()
	)
	_shop_reset_arms_btn.pressed.connect(func() -> void:
		if _drone != null:
			_drone.reset_arm_overrides()
	)
	_open_designer_btn.pressed.connect(func() -> void:
		custom_designer_requested.emit(0)
	)
	_open_frame_cad_btn.pressed.connect(func() -> void:
		custom_designer_requested.emit(3)
	)
	_shop_heatmap_select.item_selected.connect(func(idx: int) -> void:
		if _drone != null:
			_drone.set_stress_heatmap_mode(idx)
	)
	_shop_export_profile_btn.pressed.connect(_on_export_field_profile_pressed)
	_shop_payload_slider.value_changed.connect(func(val: float) -> void:
		_shop_payload_val.text = "%.0f g" % val
		if _drone != null:
			_drone.set_extra_payload_g(val)
	)


func bind_drone(drone: QuadcopterController) -> void:
	_drone = drone
	if not _drone.configuration_changed.is_connected(_on_drone_config_changed):
		_drone.configuration_changed.connect(_on_drone_config_changed)
	_populate_shop_modules()
	_sync_shop_controls_from_drone()
	_on_drone_config_changed(_drone.last_trade_study, _drone.get_active_modules())


func sync_selected_environment(env_idx: int) -> void:
	_selected_env_idx = clampi(env_idx, 0, 2)
	_update_env_cards(_selected_env_idx)


func show_update_available(latest_tag: String, release_url: String) -> void:
	_update_url = release_url
	if _menu_update_btn != null:
		_menu_update_btn.text = "Update %s ↗" % latest_tag
		_menu_update_btn.visible = true


func set_update_status_text(status_text: String) -> void:
	if _version_badge != null:
		_version_badge.text = "v%s · %s" % [AppVersion.CURRENT, status_text]


func open_menu(open_shop_directly: bool = false) -> void:
	visible = true
	if HardwareRegistry.check_for_custom_changes():
		reload_from_registry()
	else:
		_sync_shop_controls_from_drone()
	_drone_shop_btn.button_pressed = open_shop_directly


func close_menu() -> void:
	if _shop_open:
		_drone_shop_btn.button_pressed = false
	if _drone != null:
		_drone.set_workbench_overlays_visible(false)
	visible = false


func is_shop_open() -> bool:
	return visible and _shop_open


func _populate_profile_buttons() -> void:
	for c in _profile_list.get_children():
		c.queue_free()
	_profile_buttons.clear()

	for i in range(_profiles.size()):
		var p: Dictionary = _profiles[i]
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(0, 50)
		btn.toggle_mode = true
		btn.button_pressed = (i == _selected_profile_idx)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.clip_text = true
		var custom_tag: String = " [Custom]" if bool(p.get("is_custom", false)) else ""
		btn.text = "%s%s\n%s" % [str(p["name"]), custom_tag, str(p.get("subtitle", ""))]
		var idx: int = i
		btn.pressed.connect(func() -> void:
			_select_profile(idx)
		)
		_profile_list.add_child(btn)
		_profile_buttons.append(btn)


func _populate_shop_modules() -> void:
	if _drone == null:
		return
	for c in _shop_module_list.get_children():
		c.queue_free()
	_shop_module_checks.clear()
	_shop_module_hp_selects.clear()

	var hp_labels: Dictionary = {}
	if _drone.airframe != null:
		for hp in _drone.airframe.get_effective_hardpoints():
			hp_labels[str(hp.get("id", ""))] = str(hp.get("label", hp.get("id", "")))

	for mod in _drone.module_catalog:
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 4)

		var cb := CheckBox.new()
		var custom_tag: String = " [Custom]" if mod.is_custom else ""
		cb.text = "%s%s (%.0fg | %.1fW)" % [mod.display_name, custom_tag, mod.mass_g, mod.power_draw_w]
		cb.clip_text = true
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var is_on: bool = bool(_drone.enabled_module_ids.get(mod.id, false))
		cb.button_pressed = is_on

		var hp_sel := OptionButton.new()
		hp_sel.custom_minimum_size = Vector2(96, 0)
		hp_sel.clip_text = true
		var compat: PackedStringArray = mod.get_effective_compatible_hardpoints()
		var assigned_hp: String = _drone.get_module_hardpoint(mod.id)
		var sel_idx: int = 0
		for ci in range(compat.size()):
			var hid: String = compat[ci]
			hp_sel.add_item(str(hp_labels.get(hid, hid)), ci)
			hp_sel.set_item_metadata(ci, hid)
			if hid == assigned_hp:
				sel_idx = ci
		hp_sel.select(sel_idx)
		hp_sel.disabled = not is_on

		var mod_id: String = mod.id
		cb.toggled.connect(func(on: bool) -> void:
			hp_sel.disabled = not on
			if _drone != null:
				_drone.set_module_enabled(mod_id, on)
		)
		hp_sel.item_selected.connect(func(idx: int) -> void:
			if _drone != null:
				var chosen_hp: String = str(hp_sel.get_item_metadata(idx))
				_drone.set_module_hardpoint(mod_id, chosen_hp)
		)

		row.add_child(cb)
		row.add_child(hp_sel)
		_shop_module_list.add_child(row)
		_shop_module_checks[mod.id] = cb
		_shop_module_hp_selects[mod.id] = hp_sel


func _populate_per_arm_controls() -> void:
	for c in _shop_per_arm_rows.get_children():
		c.queue_free()
	_arm_motor_selects.clear()
	_arm_prop_selects.clear()

	for i in range(4):
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 4)

		var lbl := Label.new()
		lbl.custom_minimum_size = Vector2(54, 0)
		lbl.text = PropulsionSolver.ARM_LABELS[i]
		lbl.add_theme_font_size_override("font_size", 10)
		lbl.add_theme_color_override("font_color", Color(0.66, 0.80, 0.92))

		var m_sel := OptionButton.new()
		m_sel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		m_sel.fit_to_longest_item = false
		m_sel.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		m_sel.clip_text = true
		m_sel.add_item("Default 4x", 0)
		m_sel.set_item_metadata(0, "")
		for mi in range(_motor_catalog.size()):
			var mt: MotorConfig = _motor_catalog[mi]
			m_sel.add_item(mt.display_name, mi + 1)
			m_sel.set_item_metadata(mi + 1, mt.id)

		var p_sel := OptionButton.new()
		p_sel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		p_sel.fit_to_longest_item = false
		p_sel.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		p_sel.clip_text = true
		p_sel.add_item("Default 4x", 0)
		p_sel.set_item_metadata(0, "")
		for pi in range(_prop_catalog.size()):
			var pr: PropellerConfig = _prop_catalog[pi]
			p_sel.add_item(pr.display_name, pi + 1)
			p_sel.set_item_metadata(pi + 1, pr.id)

		var arm_idx: int = i
		m_sel.item_selected.connect(func(idx: int) -> void:
			if _drone != null:
				_drone.set_arm_motor_override(arm_idx, str(m_sel.get_item_metadata(idx)))
		)
		p_sel.item_selected.connect(func(idx: int) -> void:
			if _drone != null:
				_drone.set_arm_prop_override(arm_idx, str(p_sel.get_item_metadata(idx)))
		)

		row.add_child(lbl)
		row.add_child(m_sel)
		row.add_child(p_sel)
		_shop_per_arm_rows.add_child(row)
		_arm_motor_selects.append(m_sel)
		_arm_prop_selects.append(p_sel)


func _update_per_arm_toggle_label() -> void:
	var arrow: String = "▾" if _shop_per_arm_box.visible else "▸"
	var asym_tag: String = " [ASYMMETRIC]" if (_drone != null and _drone.airframe != null and _drone.airframe.has_arm_overrides()) else ""
	_shop_per_arm_toggle.text = "%s Field Repair — Per-Arm Overrides (M1–M4)%s" % [arrow, asym_tag]


func _on_export_field_profile_pressed() -> void:
	if _drone == null:
		return
	var res: Dictionary = FieldProfileExporter.export_bundle(
		_drone.airframe,
		_drone.get_active_modules(),
		_drone.last_trade_study,
		_drone.extra_payload_g,
		_drone.module_hardpoints
	)
	_shop_export_status_lbl.visible = true
	if bool(res.get("ok", false)):
		_shop_export_status_lbl.add_theme_color_override("font_color", Color(0.45, 0.90, 0.66))
		_shop_export_status_lbl.text = "Exported 5 files [%s] -> %s" % [str(res["status"]), str(res["bundle_dir"])]
	else:
		_shop_export_status_lbl.add_theme_color_override("font_color", Color(0.98, 0.42, 0.42))
		_shop_export_status_lbl.text = "Export failed: %s" % str(res.get("error", "unknown"))


func _sync_shop_controls_from_drone() -> void:
	if _drone == null:
		return
	for i in range(_airframe_presets.size()):
		if _airframe_presets[i].id == _drone.airframe.id:
			_shop_airframe_select.select(i)
			break
	for i in range(_motor_catalog.size()):
		if _motor_catalog[i].id == _drone.airframe.default_motor_id:
			_shop_motor_select.select(i)
			break
	for i in range(_prop_catalog.size()):
		if _prop_catalog[i].id == _drone.airframe.default_prop_id:
			_shop_prop_select.select(i)
			break
	for i in range(mini(4, _arm_motor_selects.size())):
		var m_ovr: String = _drone.airframe.arm_motor_ids[i] if i < _drone.airframe.arm_motor_ids.size() else ""
		var m_sel: OptionButton = _arm_motor_selects[i]
		m_sel.select(0)
		for idx in range(m_sel.item_count):
			if str(m_sel.get_item_metadata(idx)) == m_ovr:
				m_sel.select(idx)
				break
		var p_ovr: String = _drone.airframe.arm_prop_ids[i] if i < _drone.airframe.arm_prop_ids.size() else ""
		var p_sel: OptionButton = _arm_prop_selects[i]
		p_sel.select(0)
		for idx in range(p_sel.item_count):
			if str(p_sel.get_item_metadata(idx)) == p_ovr:
				p_sel.select(idx)
				break
	_update_per_arm_toggle_label()
	if _shop_heatmap_select != null and _shop_heatmap_select.item_count >= 3:
		_shop_heatmap_select.select(clampi(_drone.stress_heatmap_mode, 0, 2))
	_shop_payload_slider.set_value_no_signal(_drone.extra_payload_g)
	_shop_payload_val.text = "%.0f g" % _drone.extra_payload_g
	for mod_id in _shop_module_checks.keys():
		var cb: CheckBox = _shop_module_checks[mod_id]
		var is_on: bool = bool(_drone.enabled_module_ids.get(mod_id, false))
		cb.set_pressed_no_signal(is_on)
		if _shop_module_hp_selects.has(mod_id):
			var hp_sel: OptionButton = _shop_module_hp_selects[mod_id]
			hp_sel.disabled = not is_on
			var assigned: String = _drone.get_module_hardpoint(mod_id)
			for idx in range(hp_sel.item_count):
				if str(hp_sel.get_item_metadata(idx)) == assigned:
					hp_sel.select(idx)
					break


func _select_env(env_idx: int) -> void:
	_selected_env_idx = env_idx
	_update_env_cards(env_idx)
	environment_preview_requested.emit(env_idx)


func _update_env_cards(env_idx: int) -> void:
	_env_house_btn.set_pressed_no_signal(env_idx == 0)
	_env_neighborhood_btn.set_pressed_no_signal(env_idx == 1)
	_env_mountain_btn.set_pressed_no_signal(env_idx == 2)

	match env_idx:
		0:
			_env_details_lbl.text = (
				"[b][color=#38bdf8]Milestone 1 — Indoor GPS-Denied Recon[/color][/b]\n"
				+ "Launch from the basement inductive charging dock at (0,0,0), map multi-room obstacles & clear glass windows (with interactive Venetian blinds), climb the 14-step stairwell to Floor 2, and return home."
			)
		1:
			_env_details_lbl.text = (
				"[b][color=#38bdf8]Two-Street Suburban Neighborhood[/color][/b]\n"
				+ "Indoor-to-outdoor hybrid testing across Maple Ave & Oak Ln with 8 enterable buildings (Home Base, Ranch, Colonial, Cottage, Townhouse, Split-Level, High-Bay Garage/Warehouse & L-Shaped Courtyard Ranch), street trees, lamps, and parked cars."
			)
		2:
			_env_details_lbl.text = (
				"[b][color=#38bdf8]Wooded Mountains — 5 km × 5 km Basin[/color][/b]\n"
				+ "High-speed outdoor endurance & obstacle-avoidance range course featuring ~12,600 conifers, an alpine lake, trailhead cabin, 500 m valley relay beacon, and 1.0 km Fire Lookout Tower."
			)


func _select_profile(idx: int) -> void:
	if idx < 0 or idx >= _profiles.size():
		return
	_selected_profile_idx = idx
	for i in range(_profile_buttons.size()):
		_profile_buttons[i].set_pressed_no_signal(i == idx)
	profile_selected.emit(_profiles[idx])
	_sync_shop_controls_from_drone()


func _set_shop_open(open: bool) -> void:
	_shop_open = open
	_left_env_card.visible = not open
	_right_profile_card.visible = not open
	_drone_shop_panel.visible = open
	_drone_shop_btn.text = "← Back to Menu" if open else "Workbench"
	_launch_btn.text = "FLY THIS BUILD  →" if open else "LAUNCH MISSION  →"
	if _drone != null:
		_drone.set_workbench_overlays_visible(open)
	if open:
		_sync_shop_controls_from_drone()
	drone_shop_toggled.emit(open)


func _on_drone_config_changed(trade_study: Dictionary, active_mods: Array[DroneModuleConfig]) -> void:
	var cur: Dictionary = trade_study.get("current", {})
	if cur.is_empty():
		return

	var tw_col: String = "#4ade80" if cur["tw_pass"] else "#f87171"
	var rng_col: String = "#4ade80" if cur["one_way_1km_pass"] else "#f87171"
	var str_col: String = "#4ade80" if cur["structural_pass"] else "#f87171"
	var overall_col: String = "#4ade80" if cur["all_pass"] else "#f87171"

	var integration_bbcode: String = TradeStudySolver.format_integration_bbcode(cur)
	var summary_bbcode: String = (
		"[color=#94a3b8]Mass:[/color] [b]%.0f g[/b] (Mods: %.0fg)  |  [color=#94a3b8]Span:[/color] %.0f mm\n" % [
			cur["total_mass_g"], cur["modules_mass_g"], cur["diagonal_span_mm"]
		]
		+ "[color=%s]T/W Ratio: [b]%.2f : 1[/b] (req >=2.0)[/color]  |  [color=%s]Range: [b]%.0f m[/b] (%.1f min)[/color]\n" % [
			tw_col, cur["tw_ratio"], rng_col, cur["total_path_range_m"], cur["hover_time_min"]
		]
		+ "[color=%s]Deflection: [b]%.2f mm[/b] | SF: [b]%.2f[/b][/color]  |  [color=%s]Max Pay: [b]%.0f g[/b][/color]\n" % [
			str_col, cur["tip_deflection_mm"], cur["safety_factor"], overall_col, float(trade_study.get("max_payload_g", 0.0))
		]
		+ integration_bbcode + "\n"
		+ "[color=#fbbf24]Status: %s[/color]" % str(trade_study.get("bottleneck", "NONE"))
	)
	_shop_trade_lbl.text = summary_bbcode

	var sensor_names: PackedStringArray = PackedStringArray()
	for m in active_mods:
		sensor_names.append(m.display_name.split("(")[0].strip_edges())
	var sensor_str: String = ", ".join(sensor_names) if not sensor_names.is_empty() else "None"
	_profile_spec_lbl.text = (
		summary_bbcode
		+ "\n\n[color=#38bdf8][b]Active Loadout (%d modules):[/b][/color]\n[color=#cbd5e1]%s[/color]"
		% [active_mods.size(), sensor_str]
	)
	_sync_shop_controls_from_drone()
