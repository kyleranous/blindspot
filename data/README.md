# Blindspot JSON Hardware Registry (`res://data/` & `user://custom/`)

All built-in airframes, plug-and-play modules, brushless motors, propellers, and drone profiles are stored as versioned JSON (`"schema_version": 1`).

## Categories
| Folder | Config Class | Key Fields |
| :--- | :--- | :--- |
| `frames/` | `AirframeConfig` | `id`, `display_name`, `frame_material`, `frame_mass_g`, `prop_diameter_mm`, `arm_length_mm`, `hardpoints`, `bus_budget`, `default_motor_id`, `default_prop_id`, `max_thrust_per_motor_g`, `battery_cells`, `battery_capacity_mah` |
| `modules/` | `DroneModuleConfig` | `id`, `display_name`, `module_type`, `protocol`, `mass_g`, `power_draw_w`, `power_rail`, `bus_ports`, `preferred_hardpoint`, `compatible_hardpoints`, `mount_offset_m`, `capabilities`, `slam_profile`, `driver_profile`, `visual_size`, `visual_color` |
| `motors/` | `MotorConfig` | `id`, `display_name`, `stator_size`, `kv`, `mass_g`, `internal_resistance_ohm`, `max_current_a`, `max_thrust_g`, `hover_efficiency_g_per_w`, `thrust_curve` |
| `props/` | `PropellerConfig` | `id`, `display_name`, `diameter_in`, `diameter_mm`, `pitch_in`, `blade_count`, `chord_mm`, `mass_g`, `ct`, `cq`, `ducted`, `max_rpm` |
| `profiles/` | Profile `Dictionary` | `id`, `name`, `subtitle`, `airframe_id`, `extra_payload_g`, `modules` |

## User Overrides & Hot-Reload (`user://custom/`)
- Drop any `.json` file into `user://custom/<category>/<id>.json` (same directory structure).
- Matching an existing `id` cleanly overrides the built-in entry; using a new `id` adds a new item to the Workbench.
- While the **Main Menu / Workbench** is open, Blindspot automatically detects changes in `user://custom/` every `1.5 s` and hot-reloads the catalog without restarting.
- Malformed or invalid JSON files are skipped safely and logged via `HardwareRegistry.get_last_load_errors()`.
