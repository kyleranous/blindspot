class_name HardwareRegistry
extends RefCounted
## Data-driven JSON Hardware Registry for Blindspot.
## Loads versioned built-in hardware definitions from `res://data/<category>/*.json`
## and overlays user/custom definitions from `user://custom/<category>/*.json` with hot-reload.
## Categories: `frames`, `modules`, `motors`, `props`, `profiles`.

const BUILTIN_ROOT: String = "res://data"
const CUSTOM_ROOT: String = "user://custom"
const SUPPORTED_SCHEMA_VERSION: int = 1
const CATEGORIES: PackedStringArray = ["frames", "modules", "motors", "props", "profiles"]

static var _loaded: bool = false
static var _frames: Array[AirframeConfig] = []
static var _modules: Array[DroneModuleConfig] = []
static var _motors: Array[MotorConfig] = []
static var _props: Array[PropellerConfig] = []
static var _profiles: Array[Dictionary] = []
static var _last_load_errors: PackedStringArray = PackedStringArray()
static var _custom_fingerprint: String = ""
static var _custom_item_count: int = 0


static func ensure_custom_dirs() -> void:
	for cat in CATEGORIES:
		var abs_dir: String = ProjectSettings.globalize_path("%s/%s" % [CUSTOM_ROOT, cat])
		DirAccess.make_dir_recursive_absolute(abs_dir)


static func get_custom_root_global_path() -> String:
	ensure_custom_dirs()
	return ProjectSettings.globalize_path(CUSTOM_ROOT)


static func get_last_load_errors() -> PackedStringArray:
	return _last_load_errors


static func get_custom_item_count() -> int:
	_ensure_loaded()
	return _custom_item_count


static func check_for_custom_changes() -> bool:
	if not _loaded:
		return true
	var fp: String = _compute_custom_fingerprint()
	return fp != _custom_fingerprint


static func reload_all() -> Dictionary:
	ensure_custom_dirs()
	_last_load_errors = PackedStringArray()
	_custom_item_count = 0

	var frames_map: Dictionary = _load_category_merged("frames")
	var modules_map: Dictionary = _load_category_merged("modules")
	var motors_map: Dictionary = _load_category_merged("motors")
	var props_map: Dictionary = _load_category_merged("props")
	var profiles_map: Dictionary = _load_category_merged("profiles")

	_frames.clear()
	for rec in frames_map.values():
		_frames.append(AirframeConfig.from_dict(rec["data"], str(rec["path"]), bool(rec["is_custom"])))
	_frames.sort_custom(func(a: AirframeConfig, b: AirframeConfig) -> bool:
		return a.sort_order < b.sort_order if a.sort_order != b.sort_order else a.display_name < b.display_name
	)

	_modules.clear()
	for rec in modules_map.values():
		_modules.append(DroneModuleConfig.from_dict(rec["data"], str(rec["path"]), bool(rec["is_custom"])))
	_modules.sort_custom(func(a: DroneModuleConfig, b: DroneModuleConfig) -> bool:
		return a.sort_order < b.sort_order if a.sort_order != b.sort_order else a.display_name < b.display_name
	)

	_motors.clear()
	for rec in motors_map.values():
		_motors.append(MotorConfig.from_dict(rec["data"], str(rec["path"]), bool(rec["is_custom"])))
	_motors.sort_custom(func(a: MotorConfig, b: MotorConfig) -> bool:
		return a.sort_order < b.sort_order if a.sort_order != b.sort_order else a.display_name < b.display_name
	)

	_props.clear()
	for rec in props_map.values():
		_props.append(PropellerConfig.from_dict(rec["data"], str(rec["path"]), bool(rec["is_custom"])))
	_props.sort_custom(func(a: PropellerConfig, b: PropellerConfig) -> bool:
		return a.sort_order < b.sort_order if a.sort_order != b.sort_order else a.display_name < b.display_name
	)

	_profiles.clear()
	for rec in profiles_map.values():
		var pd: Dictionary = (rec["data"] as Dictionary).duplicate(true)
		pd["is_custom"] = bool(rec["is_custom"])
		pd["source_path"] = str(rec["path"])
		_profiles.append(pd)
	_profiles.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa: int = int(a.get("sort_order", 100))
		var sb: int = int(b.get("sort_order", 100))
		return sa < sb if sa != sb else str(a.get("name", "")) < str(b.get("name", ""))
	)

	_custom_fingerprint = _compute_custom_fingerprint()
	_loaded = true

	return {
		"frames": _frames.size(),
		"modules": _modules.size(),
		"motors": _motors.size(),
		"props": _props.size(),
		"profiles": _profiles.size(),
		"custom_count": _custom_item_count,
		"errors": Array(_last_load_errors),
	}


static func get_frames() -> Array[AirframeConfig]:
	_ensure_loaded()
	var out: Array[AirframeConfig] = []
	for f in _frames:
		out.append(f.duplicate(true) as AirframeConfig)
	return out


static func get_frame(frame_id: String) -> AirframeConfig:
	_ensure_loaded()
	for f in _frames:
		if f.id == frame_id:
			return f.duplicate(true) as AirframeConfig
	return null


static func get_modules() -> Array[DroneModuleConfig]:
	_ensure_loaded()
	var out: Array[DroneModuleConfig] = []
	for m in _modules:
		out.append(m.duplicate(true) as DroneModuleConfig)
	return out


static func get_module(module_id: String) -> DroneModuleConfig:
	_ensure_loaded()
	for m in _modules:
		if m.id == module_id:
			return m.duplicate(true) as DroneModuleConfig
	return null


static func get_motors() -> Array[MotorConfig]:
	_ensure_loaded()
	var out: Array[MotorConfig] = []
	for m in _motors:
		out.append(m.duplicate(true) as MotorConfig)
	return out


static func get_motor(motor_id: String) -> MotorConfig:
	_ensure_loaded()
	for m in _motors:
		if m.id == motor_id:
			return m.duplicate(true) as MotorConfig
	return null


static func get_props() -> Array[PropellerConfig]:
	_ensure_loaded()
	var out: Array[PropellerConfig] = []
	for p in _props:
		out.append(p.duplicate(true) as PropellerConfig)
	return out


static func get_prop(prop_id: String) -> PropellerConfig:
	_ensure_loaded()
	for p in _props:
		if p.id == prop_id:
			return p.duplicate(true) as PropellerConfig
	return null


static func get_profiles() -> Array[Dictionary]:
	_ensure_loaded()
	var out: Array[Dictionary] = []
	for p in _profiles:
		out.append(p.duplicate(true))
	return out


static func get_profile(profile_id: String) -> Dictionary:
	_ensure_loaded()
	for p in _profiles:
		if str(p.get("id", "")) == profile_id:
			return p.duplicate(true)
	return {}


static func validate_entry(category: String, data: Dictionary) -> PackedStringArray:
	var issues := PackedStringArray()
	if not CATEGORIES.has(category):
		issues.append("Unknown hardware category '%s'" % category)
		return issues

	var sv: int = int(data.get("schema_version", 0))
	if sv < 1 or sv > SUPPORTED_SCHEMA_VERSION:
		issues.append("Unsupported schema_version %d (expected 1)" % sv)

	var item_id: String = str(data.get("id", "")).strip_edges()
	if item_id.is_empty():
		issues.append("Missing required non-empty 'id'")
	elif not _is_valid_id(item_id):
		issues.append("Invalid id '%s' (use lowercase letters, digits, '_' or '-')" % item_id)

	match category:
		"frames":
			if str(data.get("display_name", "")).strip_edges().is_empty():
				issues.append("Frame '%s' missing 'display_name'" % item_id)
			if float(data.get("prop_diameter_mm", 0.0)) <= 20.0:
				issues.append("Frame '%s' invalid 'prop_diameter_mm'" % item_id)
			if float(data.get("max_thrust_per_motor_g", 0.0)) <= 0.0:
				issues.append("Frame '%s' invalid 'max_thrust_per_motor_g'" % item_id)
		"modules":
			if str(data.get("display_name", "")).strip_edges().is_empty():
				issues.append("Module '%s' missing 'display_name'" % item_id)
			if float(data.get("mass_g", -1.0)) < 0.0:
				issues.append("Module '%s' negative 'mass_g'" % item_id)
		"motors":
			if str(data.get("display_name", "")).strip_edges().is_empty():
				issues.append("Motor '%s' missing 'display_name'" % item_id)
			if float(data.get("kv", 0.0)) <= 0.0:
				issues.append("Motor '%s' invalid 'kv'" % item_id)
			if float(data.get("max_thrust_g", 0.0)) <= 0.0:
				issues.append("Motor '%s' invalid 'max_thrust_g'" % item_id)
		"props":
			if str(data.get("display_name", "")).strip_edges().is_empty():
				issues.append("Prop '%s' missing 'display_name'" % item_id)
			var d_in: float = float(data.get("diameter_in", 0.0))
			if d_in < 1.0 or d_in > 24.0:
				issues.append("Prop '%s' out-of-range 'diameter_in' (%.2f)" % [item_id, d_in])
		"profiles":
			if str(data.get("name", "")).strip_edges().is_empty():
				issues.append("Profile '%s' missing 'name'" % item_id)
			if str(data.get("airframe_id", "")).strip_edges().is_empty():
				issues.append("Profile '%s' missing 'airframe_id'" % item_id)

	return issues


static func save_custom_item(category: String, data: Dictionary) -> Dictionary:
	ensure_custom_dirs()
	var normalized: Dictionary = data.duplicate(true)
	if not normalized.has("schema_version"):
		normalized["schema_version"] = SUPPORTED_SCHEMA_VERSION

	var issues: PackedStringArray = validate_entry(category, normalized)
	if not issues.is_empty():
		return {"ok": false, "path": "", "errors": Array(issues)}

	var item_id: String = str(normalized["id"]).strip_edges()
	var out_path: String = "%s/%s/%s.json" % [CUSTOM_ROOT, category, item_id]
	var f: FileAccess = FileAccess.open(out_path, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "path": out_path, "errors": ["Failed to open '%s' for writing" % out_path]}
	f.store_string(JSON.stringify(normalized, "  ") + "\n")
	f.close()

	reload_all()
	return {"ok": true, "path": ProjectSettings.globalize_path(out_path), "errors": []}


static func delete_custom_item(category: String, item_id: String) -> bool:
	if not CATEGORIES.has(category) or not _is_valid_id(item_id):
		return false
	var target: String = ProjectSettings.globalize_path("%s/%s/%s.json" % [CUSTOM_ROOT, category, item_id])
	if not FileAccess.file_exists(target):
		return false
	var err: Error = DirAccess.remove_absolute(target)
	if err == OK:
		reload_all()
		return true
	return false


static func _ensure_loaded() -> void:
	if not _loaded:
		reload_all()


static func _load_category_merged(category: String) -> Dictionary:
	var merged: Dictionary = {}
	_scan_dir_into(category, "%s/%s" % [BUILTIN_ROOT, category], false, merged)
	_scan_dir_into(category, "%s/%s" % [CUSTOM_ROOT, category], true, merged)
	return merged


static func _scan_dir_into(category: String, dir_path: String, is_custom: bool, out_map: Dictionary) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return

	var files: PackedStringArray = PackedStringArray()
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	while not fname.is_empty():
		if not dir.current_is_dir() and fname.ends_with(".json"):
			files.append(fname)
		fname = dir.get_next()
	dir.list_dir_end()
	files.sort()

	for f_item in files:
		var full_path: String = "%s/%s" % [dir_path, f_item]
		var fh: FileAccess = FileAccess.open(full_path, FileAccess.READ)
		if fh == null:
			_last_load_errors.append("Cannot read %s" % full_path)
			continue
		var text: String = fh.get_as_text()
		fh.close()

		var parsed: Variant = JSON.parse_string(text)
		if not (parsed is Dictionary):
			_last_load_errors.append("Invalid JSON object in %s" % full_path)
			continue

		var d: Dictionary = parsed as Dictionary
		var issues: PackedStringArray = validate_entry(category, d)
		if not issues.is_empty():
			for iss in issues:
				_last_load_errors.append("%s: %s" % [full_path, iss])
			continue

		var item_id: String = str(d["id"]).strip_edges()
		if is_custom:
			_custom_item_count += 1
		out_map[item_id] = {
			"data": d,
			"path": full_path,
			"is_custom": is_custom,
		}


static func _compute_custom_fingerprint() -> String:
	var entries: PackedStringArray = PackedStringArray()
	for cat in CATEGORIES:
		var dir_path: String = "%s/%s" % [CUSTOM_ROOT, cat]
		var dir: DirAccess = DirAccess.open(dir_path)
		if dir == null:
			continue
		dir.list_dir_begin()
		var fname: String = dir.get_next()
		while not fname.is_empty():
			if not dir.current_is_dir() and fname.ends_with(".json"):
				var full_path: String = "%s/%s" % [dir_path, fname]
				var mtime: int = FileAccess.get_modified_time(full_path)
				var f: FileAccess = FileAccess.open(full_path, FileAccess.READ)
				var flen: int = f.get_length() if f != null else 0
				if f != null:
					f.close()
				entries.append("%s/%s:%d:%d" % [cat, fname, mtime, flen])
			fname = dir.get_next()
		dir.list_dir_end()
	entries.sort()
	return "|".join(entries)


static func _is_valid_id(item_id: String) -> bool:
	if item_id.is_empty() or item_id.length() > 64:
		return false
	for i in range(item_id.length()):
		var ch: String = item_id.substr(i, 1)
		var is_alnum: bool = (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9")
		if not is_alnum and ch != "_" and ch != "-":
			return false
	return true
