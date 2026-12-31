class_name GcsHud
extends CanvasLayer
## Blindspot Ground Control Station (GCS) HUD Controller.
## Scene-backed (`res://scenes/ui/gcs_hud.tscn`) with unified Blindspot Theme,
## uncluttered default flight viewport, collapsible drawers, expandable SLAM map,
## environment launcher popover, live toast feedback, and frame-budget profiler.

signal camera_mode_cycled
signal dark_mode_toggled(enabled: bool)
signal viewed_floor_changed(floor_idx: int)
signal blinds_mode_cycled
signal environment_cycled
signal environment_selected(env_idx: int)
signal main_menu_requested
signal feedback_requested

var _drone: QuadcopterController
var _airframe_presets: Array[AirframeConfig] = []
var _module_checks: Dictionary = {}
var _perf_accum_s: float = 0.0
var _toast_timer_s: float = 0.0
var _slam_expanded: bool = false
var _dock_collapsed: bool = false
var _flight_hud_visible: bool = true
var _update_url: String = AppVersion.RELEASES_PAGE_URL
var _has_pending_update: bool = false

## Scene-bound unique nodes
@onready var _mode_badge: Label = %ModeBadge
@onready var _telem_label: Label = %TelemetryLabel
@onready var _alert_badge: Label = %AlertBadge
@onready var _env_menu_btn: Button = %EnvMenuBtn
@onready var _cam_btn: Button = %CamCycleBtn
@onready var _bay_toggle_btn: Button = %BayToggleBtn
@onready var _log_toggle_btn: Button = %LogToggleBtn
@onready var _menu_return_btn: Button = %MenuReturnBtn
@onready var _top_feedback_btn: Button = %TopFeedbackBtn
@onready var _help_toggle_btn: Button = %HelpToggleBtn

@onready var _update_banner: PanelContainer = %UpdateBanner
@onready var _update_banner_label: Label = %UpdateBannerLabel
@onready var _update_open_btn: Button = %UpdateOpenBtn
@onready var _update_dismiss_btn: Button = %UpdateDismissBtn

@onready var _env_popover: PanelContainer = %EnvPopover
@onready var _env_house_btn: Button = %EnvHouseBtn
@onready var _env_neighborhood_btn: Button = %EnvNeighborhoodBtn
@onready var _env_mountain_btn: Button = %EnvMountainBtn
@onready var _blinds_btn: Button = %BlindsBtn
@onready var _dark_btn: Button = %DarkBtn
@onready var _ir_btn: Button = %IrBtn
@onready var _rays_btn: Button = %RaysBtn
@onready var _perf_toggle_btn: Button = %PerfToggleBtn
@onready var _hud_feedback_btn: Button = %HudFeedbackBtn

@onready var _bay_drawer: PanelContainer = %BayDrawer
@onready var _bay_close_btn: Button = %BayCloseBtn
@onready var _airframe_select: OptionButton = %AirframeSelect
@onready var _payload_slider: HSlider = %PayloadSlider
@onready var _payload_value_lbl: Label = %PayloadValueLbl
@onready var _trade_study_label: RichTextLabel = %TradeStudyLabel
@onready var _module_check_list: VBoxContainer = %ModuleCheckList
@onready var _gps_toggle_btn: CheckButton = %GpsToggleBtn
@onready var _sitl_toggle_btn: CheckButton = %SitlToggleBtn
@onready var _export_field_profile_btn: Button = %ExportFieldProfileBtn
@onready var _export_svg_btn: Button = %ExportSvgBtn
@onready var _export_status_lbl: Label = %ExportStatusLbl

@onready var _log_drawer: PanelContainer = %LogDrawer
@onready var _log_close_btn: Button = %LogCloseBtn
@onready var _audit_label: RichTextLabel = %AuditLabel
@onready var _toast_pill: PanelContainer = %ToastPill
@onready var _toast_label: Label = %ToastLabel

@onready var _takeoff_btn: Button = %TakeoffBtn
@onready var _auto_recon_btn: Button = %AutoReconBtn
@onready var _floor_toggle_btn: Button = %FloorToggleBtn
@onready var _rth_btn: Button = %RthBtn
@onready var _land_btn: Button = %LandBtn
@onready var _estop_btn: Button = %EstopBtn
@onready var _reset_dock_btn: Button = %ResetDockBtn

@onready var _sensor_dock: PanelContainer = %SensorDock
@onready var _sensor_dock_body: HBoxContainer = %SensorDockBody
@onready var _slam_view: SlamMapView = %SlamView
@onready var _slam_floor_btn: Button = %SlamFloorBtn
@onready var _clear_slam_btn: Button = %ClearSlamBtn
@onready var _expand_slam_btn: Button = %ExpandSlamBtn
@onready var _toggle_pip_btn: Button = %TogglePipBtn
@onready var _collapse_dock_btn: Button = %CollapseDockBtn
@onready var _cam_pip_column: VBoxContainer = %CamPipColumn
@onready var _rgb_rect: TextureRect = %RgbRect
@onready var _depth_rect: TextureRect = %DepthRect
@onready var _depth_feed_label: Label = %DepthFeedLabel

@onready var _perf_panel: PanelContainer = %PerfPanel
@onready var _perf_label: Label = %PerfLabel

@onready var _help_modal: PanelContainer = %HelpModal
@onready var _help_close_btn: Button = %HelpCloseBtn


func _ready() -> void:
	_airframe_presets = SimulatorCatalog.create_airframe_presets()
	for af in _airframe_presets:
		_airframe_select.add_item(af.display_name)
	_connect_ui_signals()
	_refresh_sensor_dock_layout()


func _connect_ui_signals() -> void:
	_env_menu_btn.toggled.connect(func(on: bool) -> void:
		_env_popover.visible = on
	)
	_cam_btn.pressed.connect(func() -> void: camera_mode_cycled.emit())
	_bay_toggle_btn.toggled.connect(func(on: bool) -> void:
		_bay_drawer.visible = on
	)
	_bay_close_btn.pressed.connect(func() -> void:
		_bay_toggle_btn.button_pressed = false
	)
	_log_toggle_btn.toggled.connect(func(on: bool) -> void:
		_log_drawer.visible = on
	)
	_log_close_btn.pressed.connect(func() -> void:
		_log_toggle_btn.button_pressed = false
	)
	_menu_return_btn.pressed.connect(func() -> void:
		main_menu_requested.emit()
	)
	_top_feedback_btn.pressed.connect(func() -> void:
		feedback_requested.emit()
	)
	_help_toggle_btn.toggled.connect(func(on: bool) -> void:
		_help_modal.visible = on
		layer = 20 if on else 1
	)
	_help_close_btn.pressed.connect(func() -> void:
		_help_toggle_btn.button_pressed = false
	)
	_update_open_btn.pressed.connect(func() -> void:
		OS.shell_open(_update_url)
	)
	_update_dismiss_btn.pressed.connect(func() -> void:
		_has_pending_update = false
		_update_banner.visible = false
	)

	_env_house_btn.pressed.connect(func() -> void: _select_env_from_popover(0))
	_env_neighborhood_btn.pressed.connect(func() -> void: _select_env_from_popover(1))
	_env_mountain_btn.pressed.connect(func() -> void: _select_env_from_popover(2))

	_blinds_btn.pressed.connect(func() -> void: blinds_mode_cycled.emit())
	_dark_btn.toggled.connect(func(on: bool) -> void: dark_mode_toggled.emit(on))
	_ir_btn.toggled.connect(func(on: bool) -> void:
		if _drone != null:
			_drone.sensor_suite.spotlight_enabled = on
	)
	_rays_btn.toggled.connect(func(on: bool) -> void:
		if _drone != null:
			_drone.sensor_suite.show_lidar_rays_3d = on
	)
	_perf_toggle_btn.toggled.connect(func(on: bool) -> void:
		_perf_panel.visible = on
	)
	_hud_feedback_btn.pressed.connect(func() -> void:
		_env_menu_btn.button_pressed = false
		feedback_requested.emit()
	)

	_airframe_select.item_selected.connect(_on_airframe_selected)
	_payload_slider.value_changed.connect(_on_payload_changed)
	_gps_toggle_btn.toggled.connect(func(on: bool) -> void:
		if _drone != null:
			_drone.sensor_suite.gps_denied_mode = on
	)
	_sitl_toggle_btn.toggled.connect(func(on: bool) -> void:
		if _drone != null:
			_drone.sitl_bridge.enabled = on
	)
	_export_field_profile_btn.pressed.connect(_on_export_field_profile_pressed)
	_export_svg_btn.pressed.connect(_on_export_svg_pressed)

	_takeoff_btn.pressed.connect(func() -> void:
		if _drone != null:
			_drone.navigator.request_mode(AutonomyNavigator.FlightMode.HOVER_MANUAL, "GCS_ADMIN", 2, "Operator Takeoff/Hover")
	)
	_auto_recon_btn.pressed.connect(func() -> void:
		if _drone != null:
			_drone.navigator.request_mode(AutonomyNavigator.FlightMode.AUTO_RECON, "GCS_ADMIN", 2, "Operator Auto-Recon")
	)
	_floor_toggle_btn.pressed.connect(func() -> void:
		if _drone != null:
			var next_f: int = 1 if _drone.navigator.current_floor == 0 else 0
			_drone.navigator.command_go_to_floor(next_f, "GCS_ADMIN", 2)
	)
	_rth_btn.pressed.connect(func() -> void:
		if _drone != null:
			_drone.navigator.request_mode(AutonomyNavigator.FlightMode.RETURN_TO_ORIGIN, "GCS_ADMIN", 2, "Operator RTH")
	)
	_land_btn.pressed.connect(func() -> void:
		if _drone != null:
			_drone.navigator.request_mode(AutonomyNavigator.FlightMode.LANDING, "GCS_ADMIN", 2, "Operator Land")
	)
	_estop_btn.pressed.connect(func() -> void:
		if _drone != null:
			_drone.navigator.request_mode(AutonomyNavigator.FlightMode.EMERGENCY_STOP, "ELRS_KILL_SW", 0, "HUD Tier-0 Kill")
	)
	_reset_dock_btn.pressed.connect(func() -> void:
		if _drone != null:
			_drone.reset_to_origin_dock()
	)

	_slam_floor_btn.pressed.connect(_on_toggle_slam_floor)
	_clear_slam_btn.pressed.connect(func() -> void:
		if _drone != null:
			_drone.navigator.reset_slam_map()
	)
	_expand_slam_btn.toggled.connect(func(on: bool) -> void:
		_slam_expanded = on
		if on and _dock_collapsed:
			_dock_collapsed = false
			_collapse_dock_btn.button_pressed = false
		_refresh_sensor_dock_layout()
	)
	_toggle_pip_btn.toggled.connect(func(on: bool) -> void:
		_cam_pip_column.visible = on
		_refresh_sensor_dock_layout()
	)
	_collapse_dock_btn.toggled.connect(func(on: bool) -> void:
		_dock_collapsed = on
		if on and _slam_expanded:
			_slam_expanded = false
			_expand_slam_btn.button_pressed = false
		_refresh_sensor_dock_layout()
	)


func bind_drone(drone: QuadcopterController) -> void:
	_drone = drone
	_slam_view.bind(drone)
	_slam_view.target_clicked.connect(_on_slam_target_clicked)
	_drone.telemetry_updated.connect(_on_telemetry_updated)
	_drone.configuration_changed.connect(_on_configuration_changed)
	_drone.hardware_catalog_reloaded.connect(_on_hardware_catalog_reloaded)
	_drone.navigator.audit_event_logged.connect(_on_audit_event)
	_drone.navigator.floor_changed.connect(_on_drone_floor_changed)

	_rgb_rect.texture = _drone.sensor_suite.get_rgb_texture()
	_depth_rect.texture = _drone.sensor_suite.get_depth_texture()

	_populate_module_checkboxes()
	_on_configuration_changed(_drone.last_trade_study, _drone.get_active_modules())
	_refresh_audit_log()


func set_environment_button_label(text_label: String) -> void:
	if _env_menu_btn != null:
		_env_menu_btn.text = "World: %s ▾" % text_label
	var low: String = text_label.to_lower()
	_env_house_btn.set_pressed_no_signal(low.contains("house"))
	_env_neighborhood_btn.set_pressed_no_signal(low.contains("neighbor"))
	_env_mountain_btn.set_pressed_no_signal(low.contains("mountain"))


func set_camera_button_label(text_label: String) -> void:
	if _cam_btn != null:
		_cam_btn.text = "Cam: %s" % text_label


func set_blinds_button_label(text_label: String) -> void:
	if _blinds_btn != null:
		_blinds_btn.text = "Blinds: %s (B)" % text_label
		_blinds_btn.disabled = (text_label == "N/A")


func toggle_perf_overlay() -> void:
	if _perf_panel != null:
		var next_vis: bool = not _perf_panel.visible
		_perf_panel.visible = next_vis
		if _perf_toggle_btn != null:
			_perf_toggle_btn.set_pressed_no_signal(next_vis)


func toggle_bay_drawer() -> void:
	if _bay_toggle_btn != null:
		_bay_toggle_btn.button_pressed = not _bay_toggle_btn.button_pressed


func toggle_help_overlay() -> void:
	if _help_toggle_btn != null:
		_help_toggle_btn.button_pressed = not _help_toggle_btn.button_pressed


func toggle_slam_expanded() -> void:
	if _expand_slam_btn != null:
		_expand_slam_btn.button_pressed = not _expand_slam_btn.button_pressed


func set_flight_hud_visible(vis: bool) -> void:
	_flight_hud_visible = vis
	var hud_root: Control = get_node_or_null("HudRoot") as Control
	if hud_root == null:
		return
	for child in hud_root.get_children():
		if child == _help_modal:
			continue
		if child is CanvasItem:
			if not vis:
				(child as CanvasItem).visible = false
	if vis:
		for keep_name in ["TopLeftPill", "TopRightCluster", "BottomCommandDock", "SensorDock"]:
			var n: CanvasItem = hud_root.get_node_or_null(keep_name) as CanvasItem
			if n != null:
				n.visible = true
		_env_popover.visible = _env_menu_btn.button_pressed
		_bay_drawer.visible = _bay_toggle_btn.button_pressed
		_log_drawer.visible = _log_toggle_btn.button_pressed
		_perf_panel.visible = _perf_toggle_btn.button_pressed
		_update_banner.visible = _has_pending_update
		_sync_drawer_controls_from_drone()
	else:
		_env_menu_btn.set_pressed_no_signal(false)
		_toast_pill.visible = false


func _sync_drawer_controls_from_drone() -> void:
	if _drone == null:
		return
	for i in range(_airframe_presets.size()):
		if _airframe_presets[i].id == _drone.airframe.id:
			_airframe_select.select(i)
			break
	_payload_slider.set_value_no_signal(_drone.extra_payload_g)
	_payload_value_lbl.text = "%.0f g" % _drone.extra_payload_g
	for mod_id in _module_checks.keys():
		var cb: CheckBox = _module_checks[mod_id]
		cb.set_pressed_no_signal(bool(_drone.enabled_module_ids.get(mod_id, false)))


func show_update_banner(message: String, release_url: String = AppVersion.RELEASES_PAGE_URL) -> void:
	_update_url = release_url
	_has_pending_update = true
	if _update_banner != null and _update_banner_label != null:
		_update_banner_label.text = message
		if _flight_hud_visible:
			_update_banner.visible = true


func _select_env_from_popover(env_idx: int) -> void:
	_env_menu_btn.button_pressed = false
	environment_selected.emit(env_idx)


func _refresh_sensor_dock_layout() -> void:
	if _sensor_dock == null:
		return
	_sensor_dock_body.visible = not _dock_collapsed
	_collapse_dock_btn.text = "+" if _dock_collapsed else "−"
	_expand_slam_btn.text = "Compact" if _slam_expanded else "Expand"

	if _dock_collapsed:
		_sensor_dock.offset_left = -280.0
		_sensor_dock.offset_top = -46.0
		return

	var vp_h: float = get_viewport().get_visible_rect().size.y if get_viewport() != null else 720.0
	var max_exp: float = clampf(vp_h - 130.0, 260.0, 420.0)
	var slam_px: float = max_exp if _slam_expanded else 192.0
	_slam_view.custom_minimum_size = Vector2(slam_px, slam_px)
	var pip_w: float = 160.0 if _cam_pip_column.visible else 0.0
	var total_w: float = maxf(290.0, slam_px + pip_w + 30.0)
	var total_h: float = slam_px + 48.0
	_sensor_dock.offset_left = -12.0 - total_w
	_sensor_dock.offset_top = -12.0 - total_h


func _process(delta: float) -> void:
	if _toast_timer_s > 0.0:
		_toast_timer_s -= delta
		if _toast_timer_s <= 0.0:
			_toast_pill.visible = false
		elif _toast_timer_s < 0.8:
			_toast_pill.modulate.a = clampf(_toast_timer_s / 0.8, 0.0, 1.0)

	if _perf_panel == null or not _perf_panel.visible or _drone == null:
		return
	_perf_accum_s += delta
	if _perf_accum_s < 0.25:
		return
	_perf_accum_s = 0.0
	var fps: float = Performance.get_monitor(Performance.TIME_FPS)
	var proc_ms: float = Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
	var phys_ms: float = Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
	var draws: int = int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var tris_k: float = Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000.0
	_perf_label.text = (
		"FPS: %.0f | Frame: %.1fms | Phys: %.1fms | Draws: %d | Tris: %.0fk\n%s: %.2fms | SLAM: %.2fms | Front: %.2fms | A*: %.2fms"
		% [
			fps, proc_ms, phys_ms, draws, tris_k,
			_drone.sensor_suite.active_range_sensor_name,
			_drone.sensor_suite.last_lidar_ms,
			_drone.navigator.last_slam_ingest_ms,
			_drone.navigator.last_frontier_ms,
			_drone.navigator.last_astar_ms,
		]
	)


func _populate_module_checkboxes() -> void:
	if _module_check_list == null or _drone == null:
		return
	for c in _module_check_list.get_children():
		c.queue_free()
	_module_checks.clear()

	for mod in _drone.module_catalog:
		var cb := CheckBox.new()
		cb.text = "%s (%.0fg | %.1fW)" % [mod.display_name, mod.mass_g, mod.power_draw_w]
		cb.clip_text = true
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cb.button_pressed = bool(_drone.enabled_module_ids.get(mod.id, false))
		var mod_id: String = mod.id
		cb.toggled.connect(func(on: bool) -> void:
			_drone.set_module_enabled(mod_id, on)
		)
		_module_check_list.add_child(cb)
		_module_checks[mod.id] = cb


func _on_airframe_selected(idx: int) -> void:
	if _drone != null and idx >= 0 and idx < _airframe_presets.size():
		_drone.set_airframe(_airframe_presets[idx])


func _on_payload_changed(val: float) -> void:
	_payload_value_lbl.text = "%.0f g" % val
	if _drone != null:
		_drone.set_extra_payload_g(val)


func _on_slam_target_clicked(world_xz: Vector2, target_floor: int) -> void:
	if _drone != null:
		_drone.navigator.set_click_to_move_target(world_xz, target_floor, "GCS_ADMIN", 2)


func _on_toggle_slam_floor() -> void:
	var next_f: int = 1 if _slam_view.viewed_floor == 0 else 0
	_slam_view.set_viewed_floor(next_f)
	_slam_floor_btn.text = "F%d" % (next_f + 1)
	viewed_floor_changed.emit(next_f)


func _on_drone_floor_changed(new_floor: int) -> void:
	if _slam_floor_btn != null:
		_slam_floor_btn.text = "F%d" % (new_floor + 1)
	viewed_floor_changed.emit(new_floor)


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
	if bool(res.get("ok", false)):
		_export_status_lbl.text = "Exported 5 field-repair files [%s] -> %s" % [str(res["status"]), str(res["bundle_dir"])]
	else:
		_export_status_lbl.text = "Field profile export failed: %s" % str(res.get("error", "unknown"))


func _on_export_svg_pressed() -> void:
	if _drone == null:
		return
	var out_path: String = "res://exports/%s_arm_pattern.svg" % _drone.airframe.id
	var err: Error = TradeStudySolver.export_cardboard_flat_pattern_svg(_drone.airframe, out_path)
	if err == OK:
		_export_status_lbl.text = "Exported 1:1 mm SVG -> %s" % out_path
	else:
		_export_status_lbl.text = "SVG export failed (err %d)" % err


func _on_hardware_catalog_reloaded(_summary: Dictionary) -> void:
	_airframe_presets = SimulatorCatalog.create_airframe_presets()
	_airframe_select.clear()
	for af in _airframe_presets:
		var lbl: String = "%s [Custom]" % af.display_name if af.is_custom else af.display_name
		_airframe_select.add_item(lbl)
	_populate_module_checkboxes()
	_sync_drawer_controls_from_drone()


func _on_configuration_changed(trade_study: Dictionary, _active_mods: Array[DroneModuleConfig]) -> void:
	var cur: Dictionary = trade_study.get("current", {})
	if cur.is_empty():
		return

	if _rays_btn != null and _drone != null:
		_rays_btn.text = "Rays: %s" % _drone.sensor_suite.active_range_sensor_name
	_sync_drawer_controls_from_drone()
	if _depth_feed_label != null and _drone != null:
		if _drone.sensor_suite.has_gemini2:
			_depth_feed_label.text = "Gemini 2 Depth (0.2-8.5m)"
		elif _drone.sensor_suite.has_depth_cam:
			_depth_feed_label.text = "OAK-D Depth (0.3-7.5m)"
		else:
			_depth_feed_label.text = "Depth Feed (OFFLINE)"

	var tw_col: String = "#4ade80" if cur["tw_pass"] else "#f87171"
	var rng_col: String = "#4ade80" if cur["one_way_1km_pass"] else "#f87171"
	var str_col: String = "#4ade80" if cur["structural_pass"] else "#f87171"
	var overall_col: String = "#4ade80" if cur["all_pass"] else "#f87171"

	_trade_study_label.text = (
		"[color=#94a3b8]Mass:[/color] [b]%.0f g[/b] (Mods: %.0fg)  |  [color=#94a3b8]Span:[/color] %.0f mm\n" % [
			cur["total_mass_g"], cur["modules_mass_g"], cur["diagonal_span_mm"]
		]
		+ "[color=%s]T/W: [b]%.2f:1[/b][/color]  |  [color=%s]Range: [b]%.0f m[/b] (%.1fm)[/color]\n" % [
			tw_col, cur["tw_ratio"], rng_col, cur["total_path_range_m"], cur["hover_time_min"]
		]
		+ "[color=%s]Defl: [b]%.2f mm[/b] | SF: [b]%.2f[/b][/color]  |  [color=%s]Max Pay: [b]%.0f g[/b][/color]\n" % [
			str_col, cur["tip_deflection_mm"], cur["safety_factor"], overall_col, float(trade_study.get("max_payload_g", 0.0))
		]
		+ TradeStudySolver.format_integration_bbcode(cur) + "\n"
		+ "[color=#fbbf24]Status: %s[/color]" % str(trade_study.get("bottleneck", "NONE"))
	)


func _on_telemetry_updated(t: Dictionary) -> void:
	var mode_str: String = str(t["mode"])
	_mode_badge.text = "[%s | T%d]" % [mode_str, int(t["owner_tier"])]
	if mode_str.begins_with("E-STOP"):
		_mode_badge.add_theme_color_override("font_color", Color(1.0, 0.32, 0.28))
	elif bool(t["is_charging"]):
		_mode_badge.add_theme_color_override("font_color", Color(0.32, 0.96, 0.55))
	elif mode_str.begins_with("AUTO"):
		_mode_badge.add_theme_color_override("font_color", Color(0.25, 0.88, 1.0))
	else:
		_mode_badge.add_theme_color_override("font_color", Color(0.95, 0.84, 0.35))

	var batt_pct: float = float(t["battery_pct"])
	var rng_name: String = str(t.get("range_sensor", "Gemini2"))
	var chg_tag: String = " CHG" if bool(t["is_charging"]) else ""
	_telem_label.text = (
		"F%d · %s · Batt %.0f%% (%.1fV)%s · Alt %.2fm · VIO %.0f%% · %.0fm²"
		% [
			int(t.get("floor", 1)),
			rng_name,
			batt_pct,
			float(t["battery_v"]),
			chg_tag,
			float(t["tof_alt_m"]),
			float(t["odometry_conf"]) * 100.0,
			float(t["explored_m2"]),
		]
	)

	## Surface crisp contextual alerts only when active
	var alerts: PackedStringArray = PackedStringArray()
	if mode_str.begins_with("E-STOP"):
		alerts.append("E-STOP")
	if rng_name == "NONE":
		alerts.append("NO RANGE SENSOR")
	if batt_pct < 20.0:
		alerts.append("LOW BATT")
	var glass_rays: int = int(t.get("glass_leak_rays", 0))
	if glass_rays > 0:
		alerts.append("GLASS LEAK (%d)" % glass_rays)
	if bool(t["sitl_active"]):
		alerts.append("SITL LIVE")

	if alerts.is_empty():
		_alert_badge.visible = false
	else:
		_alert_badge.text = " · ".join(alerts)
		_alert_badge.visible = true


func _on_audit_event(entry: Dictionary) -> void:
	_refresh_audit_log()
	if _flight_hud_visible and _toast_pill != null and _toast_label != null and not _log_drawer.visible:
		_toast_label.text = "%s · %s" % [str(entry.get("event", "")), str(entry.get("reason", ""))]
		_toast_pill.modulate.a = 1.0
		_toast_pill.visible = true
		_toast_timer_s = 3.6


func _refresh_audit_log() -> void:
	if _drone == null or _audit_label == null:
		return
	var log_arr: Array[Dictionary] = _drone.navigator.audit_log
	var start_idx: int = maxi(0, log_arr.size() - 16)
	var lines: PackedStringArray = PackedStringArray()
	for i in range(start_idx, log_arr.size()):
		var e: Dictionary = log_arr[i]
		lines.append("[color=#64748b]%s[/color] [color=#38bdf8]%s[/color] %s" % [e["time"], e["event"], e["reason"]])
	_audit_label.text = "\n".join(lines)
