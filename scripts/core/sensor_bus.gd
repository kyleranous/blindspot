class_name SensorBus
extends Node
## Decoupled pub/sub Sensor Bus sitting between physical/simulated hardware modules (SensorSuite)
## and the onboard autonomy/SLAM brain (AutonomyNavigator).
## Every sensor emits canonical packets tagged with its ID EEPROM `module_id`;
## the central SLAM module reads each module's capability manifest and fuses them cleanly.

signal registry_updated(active_modules: Array[DroneModuleConfig], slam_modules: Array[DroneModuleConfig])
signal range_scan_published(packet: Dictionary)
signal glass_barrier_published(module_id: String, hit_points_xz: PackedVector2Array, hit_normals_xz: PackedVector2Array)
signal odometry_published(packet: Dictionary)

var active_modules: Array[DroneModuleConfig] = []
var slam_modules: Array[DroneModuleConfig] = []
var _modules_by_id: Dictionary = {}
var _capabilities: Dictionary = {}

var active_slam_label: String = "NONE"
var combined_fov_rad: float = TAU
var last_odometry: Dictionary = {}


func register_active_modules(mods: Array[DroneModuleConfig]) -> void:
	active_modules = mods.duplicate()
	slam_modules.clear()
	_modules_by_id.clear()
	_capabilities.clear()

	for mod in active_modules:
		_modules_by_id[mod.id] = mod
		for cap in mod.capabilities:
			_capabilities[cap] = true
		if mod.is_slam_capable():
			slam_modules.append(mod)

	## Sort SLAM-capable sensors by priority descending so primary visual/telemetry ordering is deterministic
	slam_modules.sort_custom(func(a: DroneModuleConfig, b: DroneModuleConfig) -> bool:
		return int(a.slam_profile.get("priority", 0)) > int(b.slam_profile.get("priority", 0))
	)

	if slam_modules.is_empty():
		active_slam_label = "NONE"
		combined_fov_rad = TAU
	else:
		var labels: PackedStringArray = PackedStringArray()
		var max_fov_deg: float = 0.0
		for sm in slam_modules:
			var sl: String = str(sm.slam_profile.get("short_label", sm.id))
			if labels.size() < 2:
				labels.append(sl)
			max_fov_deg = maxf(max_fov_deg, float(sm.slam_profile.get("fov_deg", 360.0)))
		if slam_modules.size() > 2:
			labels.append("+%d" % (slam_modules.size() - 2))
		active_slam_label = "+".join(labels)
		combined_fov_rad = TAU if max_fov_deg >= 355.0 else deg_to_rad(max_fov_deg)

	registry_updated.emit(active_modules, slam_modules)


func has_capability(cap: String) -> bool:
	return _capabilities.has(cap)


func get_module(module_id: String) -> DroneModuleConfig:
	return _modules_by_id.get(module_id, null) as DroneModuleConfig


func get_slam_modules() -> Array[DroneModuleConfig]:
	return slam_modules


func publish_range_scan(packet: Dictionary) -> void:
	range_scan_published.emit(packet)


func publish_glass_barriers(
	module_id: String,
	hit_points_xz: PackedVector2Array,
	hit_normals_xz: PackedVector2Array
) -> void:
	if hit_points_xz.is_empty():
		return
	glass_barrier_published.emit(module_id, hit_points_xz, hit_normals_xz)


func publish_odometry(packet: Dictionary) -> void:
	last_odometry = packet
	odometry_published.emit(packet)
