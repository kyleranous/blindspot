class_name SimulatorCatalog
extends RefCounted
## Backwards-compatible facade over `HardwareRegistry` (data-driven JSON catalog).
## Built-in definitions live in `res://data/<category>/*.json` and are overlaid
## automatically by user definitions in `user://custom/<category>/*.json`.


static func create_airframe_presets() -> Array[AirframeConfig]:
	return HardwareRegistry.get_frames()


static func create_module_catalog() -> Array[DroneModuleConfig]:
	return HardwareRegistry.get_modules()


static func create_motor_catalog() -> Array[MotorConfig]:
	return HardwareRegistry.get_motors()


static func create_propeller_catalog() -> Array[PropellerConfig]:
	return HardwareRegistry.get_props()


static func create_drone_profiles() -> Array[Dictionary]:
	return HardwareRegistry.get_profiles()


static func reload() -> Dictionary:
	return HardwareRegistry.reload_all()
