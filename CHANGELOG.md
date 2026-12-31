# Changelog

All notable changes to **Blindspot** are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), with alpha/pre-release tags (`0.1.xa`) during early development.

---

## [0.2.0a] — In Development (`dev`)

_Tracked via [GitHub Milestone `0.2.0a — Sim-to-Real Hardware Bring-Up`](https://github.com/kyleranous/blindspot/milestone/3)._

---

## [0.1.4a] — 2026-12-31

_Tracked via [GitHub Milestone `0.1.4a`](https://github.com/kyleranous/blindspot/milestone/2)._

### Added
- **Parametric Frame CAD, 3D Structural Stress Heatmap, SVG/DXF/STL/OBJ Export & STEP/DXF/DWG Import ([#11](https://github.com/kyleranous/blindspot/issues/11)):**
  - Added [frame_cad_engine.gd](scripts/core/frame_cad_engine.gd) (`FrameCadEngine`) providing parametric material presets (`BC-Flute Cardboard`, `PETG`, `PA12-CF Nylon`, `3K Carbon Fiber`, `6061-T6 Aluminum`), automated frame mass estimation, live structural FEA (cantilever bending, Bredt torsional twist angle, fundamental cantilever natural frequency with `<45 Hz` resonance warning, and 8-station von Mises stress ratios), and a vertex-colored 3D Stress Heatmap mesh generator (`green → yellow → orange → red`, `vertex_color_is_srgb = true`).
  - Added 2D & 3D CAD exporters (`export_svg_2d`, `export_dxf_2d` R12, `export_stl_3d` ASCII, `export_obj_3d`) writing to `user://exports/cad/`, plus external CAD import (`import_cad_file`) supporting `.step`/`.stp` (ISO 10303-21 `PRODUCT` + `CARTESIAN_POINT`), `.dxf` (ASCII `LINE`/`CIRCLE`), `.dwg` (header detection + automatic LibreDWG `dwg2dxf` conversion when installed), `.stl` (ASCII & binary), and `.obj` with live 3D Workbench preview overlays.
  - Added 4th **`Frame CAD`** studio tab to [workbench_designer_modal.tscn](scenes/ui/workbench_designer_modal.tscn) & [workbench_designer_modal.gd](scripts/ui/workbench_designer_modal.gd) (wired in [main_simulator.gd](scripts/main_simulator.gd)), plus **`Frame CAD & FEA`** launcher and live **`Stress Map: Off / 2.5G Flight / 5.0G Crash`** selector in [main_menu.tscn](scenes/ui/main_menu.tscn), [main_menu.gd](scripts/ui/main_menu.gd), and [quadcopter_controller.gd](scripts/drone/quadcopter_controller.gd).
- **Live 3D Component Preview in Hardware Designer ([#23](https://github.com/kyleranous/blindspot/issues/23)):**
  - Added an orbiting 3D `SubViewport` turntable preview inside [workbench_designer_modal.tscn](scenes/ui/workbench_designer_modal.tscn) / [workbench_designer_modal.gd](scripts/ui/workbench_designer_modal.gd) that updates in real time as you edit **Motor** (`stator_size` bell, copper windings, M5 shaft, phase wires), **Propeller** (diameter, geometric blade pitch twist, 2–6 blades, chord, optional cinewhoop duct), and **Sensor / Module** dimensions & colors.
- **In-Flight HUD Feedback Button ([#25](https://github.com/kyleranous/blindspot/issues/25)):**
  - Added a direct **`Feedback`** button to the top-right in-flight GCS HUD bar ([gcs_hud.tscn](scenes/ui/gcs_hud.tscn) / [gcs_hud.gd](scripts/ui/gcs_hud.gd)) so testers can submit bug reports & feature ideas anytime while the simulation is running.

### Fixed
- **Prioritized Yaw-Desaturated Control Allocation (`PropulsionSolver` / `QuadcopterController`):**
  - Replaced unprioritized motor clamping in [propulsion_solver.gd](scripts/core/propulsion_solver.gd) with PX4/Betaflight-style **Prioritized Control Allocation** (Collective Thrust → Roll/Pitch → Analytical Yaw Desaturation) and realistic ESC idle floor (`min(4%, 12g)`) plus realistic physical yaw torque caps in [quadcopter_controller.gd](scripts/drone/quadcopter_controller.gd), eliminating yaw-induced vertical thrust spikes and pitch/roll cross-coupling during turns and high-T/W motor swaps.
- **4-Tier A* Pathing & Floor-2 RTH Recovery Fallback ([#24](https://github.com/kyleranous/blindspot/issues/24)):**
  - Upgraded [autonomy_navigator.gd](scripts/drone/autonomy_navigator.gd) so critical navigation (`RTH`, `STAIR_TRANSITION`, `CLICK_TO_MOVE`) never freezes indefinitely on `PATH_BLOCKED`: **Tier 1** strict inflated A* (allowing unknown cells & wall-adjacent start/goal escape) → **Tier 2** tight-clearance A* (`hard_r = 0` with steep wall-hug penalty for narrow stairwells) → **Tier 3** visited breadcrumb trail backtrack (`trail_points`) → **Tier 4** VFH+ reactive obstacle-avoidance recovery.
- **Deployable Field-Repair Base Profile Export (PX4, ArduPilot & TOML/JSON, [#10](https://github.com/kyleranous/blindspot/issues/10)):**
  - Added [field_profile_exporter.gd](scripts/core/field_profile_exporter.gd) (`FieldProfileExporter`) exporting a complete 5-file deployment bundle under `user://exports/field_profiles/<airframe>_<timestamp>/`:
    - `blindspot_field_profile.json` & `blindspot_field_profile.toml` (firmware-agnostic manifest with FRD CG/rotor geometry, per-arm hover throttle/mixer scales, envelope derating, and structured **2.5 s Liftoff Balance Check** acceptance & auto-abort thresholds).
    - `px4_ca_overlay.params` (QGroundControl-compatible PX4 Control Allocation `CA_ROTOR0..3_{PX,PY,PZ,CT,KM}` shifted to true FRD CG + `MPC_TILTMAX_AIR`, `MPC_XY_VEL_MAX`, `MC_*RATE_MAX`).
    - `ardupilot_field_overlay.param` (Mission Planner / MAVProxy `MOT_THST_HOVER`, `ANGLE_MAX`, `WPNAV_SPEED`, `ATC_ANG_*_P`, `INS_POS1_{X,Y,Z}`, `SCR_ENABLE`) + companion `ardupilot_asymmetric_mixer.lua` H743 script running the live 2.5 s Liftoff Balance Check state machine.
  - Added one-click **`Export Field-Repair Profile (PX4 / ArduPilot / TOML)`** actions in both Workbench ([main_menu.tscn](scenes/ui/main_menu.tscn) / [main_menu.gd](scripts/ui/main_menu.gd)) and the in-flight GCS Bay Drawer ([gcs_hud.tscn](scenes/ui/gcs_hud.tscn) / [gcs_hud.gd](scripts/ui/gcs_hud.gd)).
- **Per-Arm Asymmetric Propulsion Physics (`M1–M4`) & Saturation/Yaw Solver ([#9](https://github.com/kyleranous/blindspot/issues/9)):**
  - Added [propulsion_solver.gd](scripts/core/propulsion_solver.gd) (`PropulsionSolver`) modeling individual `M1 (FR)`–`M4 (FL)` motor/prop thrust scaling, reaction yaw-torque coefficients ($k_q$), frame topology geometry (`true_x`, `wide_x`, `deadcat`, `h_frame`), exact `4×4` Control Effectiveness Matrix $B$ around the shifted 3D CG, hover equilibrium throttle/mixer solve, saturation margin, yaw bias, and automatic flight-envelope derating (`SYMMETRIC` / `ASYMMETRIC_SAFE` / `DERATED_FIELD_REPAIR` / `UNSAFE_MISMATCH`).
  - Extended [airframe_config.gd](scripts/core/airframe_config.gd) and [trade_study_solver.gd](scripts/core/trade_study_solver.gd) with per-arm motor/prop overrides (`arm_motor_ids`, `arm_prop_ids`), per-arm mass moments in true 3D CG calculation, per-arm prop-disc clearance checks, and live mixer hover throttle/derate telemetry.
  - Wired real `4×4` wrench allocation with physical motor thrust clamping (`allocate_wrench`), auto-derated tilt envelope, multi-topology arm rendering, and per-arm 3D prop blade count / radius / amber-magenta spare-arm highlighting in [quadcopter_controller.gd](scripts/drone/quadcopter_controller.gd), plus collapsible **`Field Repair — Per-Arm Overrides (M1–M4)`** controls in [main_menu.tscn](scenes/ui/main_menu.tscn) & [main_menu.gd](scripts/ui/main_menu.gd).

---

## [0.1.3a] — 2026-12-31

### Added
- **3 New Reusable `.tres` Building Templates ([#8](https://github.com/kyleranous/blindspot/issues/8)):**
  - Extended [house_template_config.gd](scripts/world/house_template_config.gd) & [modular_house_instance.gd](scripts/world/modular_house_instance.gd) with optional per-floor `wall_height_m`, per-stairwell `step_count` (7-step half-flights), and multi-wing/stepped `roof_sections`.
  - Authored and validated 3 new `.tres` archetypes under `resources/houses/` via [house_template_library.gd](scripts/world/house_template_library.gd): `split_level.tres` (3 staggered levels + dual 7-step half-flights + stepped gable roof), `garage_warehouse.tres` (5.4 m high-bay clear-span shop + 4.4 m roll-up bay door + pallet racking + east mezzanine), and `l_shaped_ranch.tres` (non-rectangular L-footprint + open 8×7 m inner courtyard + intersecting gable roofs) — `0` wall-window overlap issues across all 8 templates.
  - Wired all 3 new archetypes live into [neighborhood_builder.gd](scripts/world/neighborhood_builder.gd) (8 enterable buildings total, `223` draw calls, `1.06 ms` physics).
- **Blindspot Datasheet-to-Module MCP Server (`manufacturer/` Only, [#7](https://github.com/kyleranous/blindspot/issues/7)):**
  - Added zero-dependency Python 3.11+ stdio JSON-RPC 2.0 MCP server under [manufacturer/datasheet_mcp/](manufacturer/datasheet_mcp/README.md) (`server.py`, `registry.py`, `tests/test_server.py`) — excluded automatically from all Public Release exports.
  - Exposes `create_module`, `create_motor`, `create_prop`, `create_frame`, `run_trade_study`, `list_hardware`, and `delete_custom_hardware`, validating against `schema_version: 1` and writing directly into Godot's `user://custom/` directory for live Workbench hot-reload.
- **In-App Workbench Custom Sensor, Motor & Propeller Designers ([#6](https://github.com/kyleranous/blindspot/issues/6)):**
  - Added [workbench_designer_modal.tscn](scenes/ui/workbench_designer_modal.tscn) & [workbench_designer_modal.gd](scripts/ui/workbench_designer_modal.gd) with 3 dedicated tabs (**Sensor / Module**, **Motor**, **Propeller**) supporting clone/edit of existing items, blank creation, schema validation, custom deletion, and direct save to `user://custom/` with instant live Workbench hot-reload.
  - Added live **Motors (4x)** and **Propellers (4x)** dropdown selectors plus **`+ Design Custom Sensor / Motor / Prop (JSON)`** launcher in [main_menu.tscn](scenes/ui/main_menu.tscn) / [main_menu.gd](scripts/ui/main_menu.gd), wired to `QuadcopterController.apply_motor_config()` and `apply_propeller_config()` so custom propulsion immediately updates 3D geometry, T/W, prop clearance, and flight physics.
- **Physical Frame Hardpoints, Bus/Power Budgets & Real CG Physics ([#5](https://github.com/kyleranous/blindspot/issues/5)):**
  - Extended [airframe_config.gd](scripts/core/airframe_config.gd), [drone_module_config.gd](scripts/core/drone_module_config.gd), and all built-in `data/frames/*.json` & `data/modules/*.json` with 6 typed default hardpoints (`NOSE_BAY`, `TOP_MAST`, `BELLY_BAY`, `LEFT_RAIL`, `RIGHT_RAIL`, `REAR_BAY`), compatible hardpoint lists, mount offsets, `5V`/`12V` power rails, and CORVON H743 + RPi 5 bus budgets (`USB`, `UART`, `SPI`, `I2C`, `ETH`).
  - Upgraded [trade_study_solver.gd](scripts/core/trade_study_solver.gd) with hardpoint capacity/mass/envelope audits, true 3D rotor-disc prop-clearance checks (`<6 mm` flags `PROP STRIKE`), companion bus/rail overload & duplicate EEPROM address checks, and true 3D CG offset computation — flagging failures clearly while keeping sandbox flight unlocked.
  - Upgraded [quadcopter_controller.gd](scripts/drone/quadcopter_controller.gd) to mount 3D module meshes at assigned hardpoints, render Workbench-only hardpoint pads & glowing 3D CG sphere, and enable real Jolt `CENTER_OF_MASS_MODE_CUSTOM` physics with thrust-vs-CG lever-arm torque and bounded attitude integral trim.
  - Added per-module hardpoint reassignment dropdowns and live CG/clearance/bus/rail readouts in [main_menu.gd](scripts/ui/main_menu.gd) Workbench and [gcs_hud.gd](scripts/ui/gcs_hud.gd).
- **Engineering Style Guide & Workflow Handbook ([#22](https://github.com/kyleranous/blindspot/issues/22)):** Added [STYLE_GUIDE.md](STYLE_GUIDE.md) defining standards for GDScript 2.0 (Godot 4.8, Jolt/Forward+ guardrails, UI theme tokens), Python tooling/MCP servers, Rust (`autonomy_core`, GDExtension & companion flight-safety rules), Git branching & commit conventions, GitHub Issue/Milestone approval workflows, and the release publishing checklist.
- **Data-Driven JSON Hardware Registry ([#4](https://github.com/kyleranous/blindspot/issues/4)):**
  - Added versioned (`schema_version: 1`) JSON catalog configs under `data/` (`4` frames, `11` modules, `4` brushless motors, `5` propellers, `4` drone profiles) + schema docs in [data/README.md](data/README.md).
  - Added [motor_config.gd](scripts/core/motor_config.gd) (`MotorConfig` with thrust curve sampling), [propeller_config.gd](scripts/core/propeller_config.gd) (`PropellerConfig`), JSON serialization on [airframe_config.gd](scripts/core/airframe_config.gd) & [drone_module_config.gd](scripts/core/drone_module_config.gd), and [hardware_registry.gd](scripts/core/hardware_registry.gd) (`HardwareRegistry`) with schema validation, `user://custom/` overlay CRUD, and automatic `1.5 s` Workbench hot-reload.
  - Refactored [catalog.gd](resources/catalog.gd) (`SimulatorCatalog`) from `418 → 31` lines as a clean facade over `HardwareRegistry`, updated [export_presets.cfg](export_presets.cfg) to pack `data/**/*.json`, and wired live catalog reload across `QuadcopterController`, `MainMenu` Workbench, and `GcsHud`.

---

## [0.1.2a] — 2026-12-30

### Added
- **2.5D / Altitude-Aware SLAM & A\* Routing:**
  - Upgraded [sensor_suite.gd](scripts/drone/sensor_suite.gd) and [catalog.gd](resources/catalog.gd) to estimate obstacle top height (`hit_top_y`) and overhead airspace clearance (`clear_above`) purely from 3D RGB-D elevation slices (`+24°` Gemini 2, `+22°` OAK-D Lite) and 3D mmWave overhead probes.
  - Upgraded [autonomy_navigator.gd](scripts/drone/autonomy_navigator.gd) with per-cell 2.5D height layers (`grid_obs_top_y`, `grid_clear_above`), climb-penalized A\* fly-over traversal, and smooth lookahead elevation (`_compute_path_flyover_altitude`) so the drone rises cleanly over parked cars, fences, and low furniture instead of treating every low object as an infinite wall.
- **Environment-Aware Auto-Recon Policies (`AutonomyNavigator.ReconPolicy`):**
  - **House (`INDOOR_MULTI_FLOOR`):** Multi-floor basement + stairwell + Floor 2 recon + RTH.
  - **Neighborhood (`NEIGHBORHOOD_STREET_SWEEP`):** 9-leg outdoor Maple Ave & Oak Ln street sweep at `4.8 m` AGL with clean Home Base walkout exit/re-entry and RTH (zero stairwell looping).
  - **Mountain 5km (`MOUNTAIN_CORRIDOR_RECON`):** Wilderness search & 1 km range corridor (`Valley Entry Overlook → Alpine Lake Basin → 500 m Beacon → 1.0 km Fire Lookout → RTH`) at `10 m` terrain-following AGL.

- **Reusable House Template Resources (`.tres`) & Modular Builder:**
  - Added [house_template_config.gd](scripts/world/house_template_config.gd) (`HouseTemplateConfig` Resource) storing parametric floor slabs, exterior walls with real window/door cutouts, interior partitions, stairwells, furniture, lighting, PBR-ready placeholder color slots, and an automatic `validate_openings()` partition-vs-window overlap auditor.
  - Added [modular_house_instance.gd](scripts/world/modular_house_instance.gd) (`ModularHouseInstance`) building any `HouseTemplateConfig` with per-floor `MultiMeshInstance3D` batching (`vertex_color_is_srgb = true`), physical clear glass panes, MultiMesh Venetian blinds (`Open` / `Tilted` / `Closed`), floor cutaway support, and dark-mode lighting.
  - Generated 5 validated `.tres` templates under `resources/houses/` via [house_template_library.gd](scripts/world/house_template_library.gd): `home_base_2f_basement.tres`, `ranch_1f_nobasement.tres`, `colonial_2f_nobasement.tres`, `cottage_1f_basement.tres`, and `townhouse_2f_narrow.tres` (`0` wall-window overlap issues across all 5).
  - Refactored [neighborhood_builder.gd](scripts/world/neighborhood_builder.gd) to instantiate all 5 `.tres` house templates as live enterable homes (cutting script size from `1,200 → 397` lines and reducing Neighborhood draw calls from `254 → 179`).

- **No-Login In-App Feedback Modal & Cloudflare Worker GitHub Issue Relay:**
  - Replaced external browser GitHub login requirement with a native in-app [feedback_modal.tscn](scenes/ui/feedback_modal.tscn) / [feedback_modal.gd](scripts/ui/feedback_modal.gd) modal accessible from both `MainMenu` and `GcsHud` (Category, optional Name/Contact, Summary, Description, Steps to Reproduce, auto-captured diagnostics preview, `Copy Summary`, and offline backup queue in `user://feedback_queue/`).
  - Upgraded [feedback_reporter.gd](scripts/core/feedback_reporter.gd) with Cloudflare Worker relay submission (`ENDPOINT_URL`, plus `BLINDSPOT_FEEDBACK_URL` / `user://feedback_endpoint.txt` overrides) and added UI text-focus guards in [quadcopter_controller.gd](scripts/drone/quadcopter_controller.gd) and [main_simulator.gd](scripts/main_simulator.gd) so typing never triggers flight controls or E-STOP.
  - Added ready-to-deploy free-tier Cloudflare Worker under [tools/feedback_worker/](tools/feedback_worker/README.md) (`wrangler.toml`, `src/index.js`) that validates, rate-limits, sanitizes, and automatically converts tester reports into labeled GitHub Issues on `kyleranous/blindspot` via an encrypted `GITHUB_TOKEN` secret.

### Fixed
- **Manual Stairwell Descent & High-Altitude Landing Blocked at Floor 2 Level ([#3](https://github.com/kyleranous/blindspot/issues/3)):** Replaced the `current_floor == 1 -> FLOOR2_Y` altitude floor clamp in [quadcopter_controller.gd](scripts/drone/quadcopter_controller.gd) (`KEY_F` manual descent) and [autonomy_navigator.gd](scripts/drone/autonomy_navigator.gd) (`FlightMode.LANDING`) with real downward ToF surface clearance published over `SensorBus` ([sensor_suite.gd](scripts/drone/sensor_suite.gd)). Manual pilots can now descend smoothly down stairwells and from high outdoor altitudes without stalling at `3.75 m`, and `LANDING` no longer disarms in mid-air above `3.05 m`.
- **Neighborhood Auto-Recon 3 FPS Freeze on Maple Ave West ([autonomy_navigator.gd](scripts/drone/autonomy_navigator.gd)):** Clamped A\* start/goal coordinates inside the navigable SLAM interior (`[1 .. GRID_SIZE - 2]`), kept all Neighborhood street-sweep legs inside the map footprint, strictly enforced the A\* replan cooldown with outdoor VFH+ fallback, and locked `current_floor = 0` during outdoor street sweeps so climbing to `4.8 m` AGL never flips the active SLAM grid to Floor 2.
- **Neighborhood Window/Wall Geometry Splits ([neighborhood_builder.gd](scripts/world/neighborhood_builder.gd)):** Re-centered windows in Enterable House #2 (Ranch front & rear) and Enterable House #3 (Colonial north) so no interior partition walls bisect window cutouts, and shifted Home Base's walkout doorway slightly left (`x[0.8..3.4]`) for a clean concrete pier before the East partition.

---

## [0.1.1a] — 2026-12-30

### Added
- **In-Simulator Startup Update Checker:**
  - Added [app_version.gd](scripts/core/app_version.gd) as the single version source of truth (`0.1.1a`) with SemVer + prerelease suffix (`a` / `b` / `rc`) comparison.
  - Added [update_checker.gd](scripts/core/update_checker.gd) querying `kyleranous/blindspot` GitHub Releases via non-blocking `HTTPRequest` with a `4.0 s` offline-safe timeout.
  - Wired clickable **`Update <tag> ↗`** / **`Download ↗`** banners (with dismiss `×` and live `Up to date` / `Offline` status) into `MainMenu` and `GcsHud`.
- **In-App Tester Feedback & Bug Reporting:**
  - Added [feedback_reporter.gd](scripts/core/feedback_reporter.gd) wired to **`Feedback`** / **`Report Bug / Feedback ↗`** buttons on `MainMenu` and `GcsHud`, auto-bundling version, OS/GPU, active world, airframe/sensor loadout, FPS/draw calls, and recent audit log into a pre-filled GitHub Issue URL (plus offline `user://feedback_report.json`).
  - Added `.github/ISSUE_TEMPLATE/bug_report.yml` and `feature_request.yml`.
- **Automated Release & Nightly CI Workflow:** Added [.github/workflows/build-releases.yml](.github/workflows/build-releases.yml) exporting Linux and Windows Public Release binaries cleanly via Godot 4.8 headless templates.
- **Decoupled `SensorBus` & Self-Describing Module Manifests:**
  - Added declarative `capabilities` and `slam_profile` fusion descriptors to [drone_module_config.gd](scripts/core/drone_module_config.gd) and every catalog module in [catalog.gd](resources/catalog.gd) (`fov_deg`, `vfov_slices_deg`, `ray_count`, `min/max_range_m`, noise curves, `trust_weight`, glass reflection rules, dark-mode behavior, and 3D ray styling).
  - Added [sensor_bus.gd](scripts/core/sensor_bus.gd) pub/sub bus (`registry_updated`, `range_scan_published`, `glass_barrier_published`, `odometry_published`) decoupling hardware/simulated sensors from onboard autonomy.
- **Changelog:** Started [CHANGELOG.md](CHANGELOG.md) to track releases and patch milestones.

### Changed
- **Renamed "Drone Shop" → "Workbench"** across `MainMenu`, HUD, and roadmap docs.
- **Pure Data-Driven Sensor Producer ([sensor_suite.gd](scripts/drone/sensor_suite.gd)):** Removed hardcoded per-sensor `if/elif` chains—`SensorSuite` now iterates over all active `slam_capable` modules registered on `SensorBus`, samples each from its manifest, renders all active sensor beams simultaneously, and publishes canonical `RangeScan` packets tagged by `module_id`.
- **Central Multi-Sensor SLAM & VFH+ Fusion ([autonomy_navigator.gd](scripts/drone/autonomy_navigator.gd), [quadcopter_controller.gd](scripts/drone/quadcopter_controller.gd)):** Central SLAM subscribes to `SensorBus`, weights occupancy grid log-odds updates by each module's `trust_weight`, and fuses scans from multiple simultaneous sensors (e.g. `Gemini2+mmWave`) into one occupancy map and unified 72-bin polar VFH+ obstacle array.

---

## [0.1.0a] — 2026-12-30 (Initial Alpha Release)

### Added
- **Godot 4.8 Digital Twin Core:** Rigid-body Jolt Physics quadcopter controller with critically damped inertia-scaled attitude control, cascaded velocity/altitude stabilization, battery voltage sag & inductive dock recharging, 1 km payload trade-study solver, cardboard arm SVG flat-pattern exporter, and optional UDP SITL bridge.
- **Main Menu, Drone Shop Preview & Redesigned `Blindspot` GCS HUD:**
  - Scene-based [main_menu.tscn](scenes/ui/main_menu.tscn), [gcs_hud.tscn](scenes/ui/gcs_hud.tscn), and unified [blindspot_theme.tres](resources/ui/blindspot_theme.tres) (~88% clear default flight viewport).
  - Live 3D orbiting drone showcase, 4 ready-to-fly drone profiles, interactive Drone Shop airframe/payload/sensor builder, expandable 2D SLAM map (`M`), collapsible Modular Bay (`Tab`) & Audit Log, Environment Popover, Frame-Budget Profiler (`P`), and Controls Cheat-Sheet (`H`).
- **Plug-and-Play Sensor Ecosystem (Virtual ID EEPROM):**
  - **Orbbec Gemini 2** (`98 g`, `2.5 W`, 91° × 66° active-IR 3D RGB-D + IMU, dark-ready default).
  - **OAK-D Lite** (`61 g`, `3.5 W`, 73° × 58° passive stereo RGB-D).
  - **60GHz mmWave Radar Array** (`38 g`, `1.8 W`, 360° solid-state RF with direct glass reflection).
  - **RPLIDAR C1** (`110 g`, `2.5 W`, 360° 2D optical LiDAR) + **4x CH101 Ultrasonic Glass Array**, **Matek 3901-L0X Flow + ToF**, **ExpressLRS 2.4GHz RX**, **IR Floodlight**, **M10Q GPS**, **Inductive Charging Coil**, and **Fiber-Optic Tether**.
- **Autonomy & Multi-Floor SLAM:** 2-floor occupancy grid SLAM, 8-connected frontier exploration, binary min-heap A\* path planner with Pure-Pursuit lookahead, limited-FOV vision-SLAM 360° look-around & turn-before-fly, speed-scaled Polar Histogram VFH+ avoidance, protected glass-pane sealing (`state = 2`), autonomous stairwell transitions, Tier 0–5 Command Arbiter, and Return-to-Origin `(0,0,0)`.
- **Three Simulation Environments:**
  - **House (M1):** 2-floor residential basement + main level, 8 clear-glass window cutouts with interactive Venetian blinds (`Open` / `Tilted` / `Closed`), 14-step stairwell, and exterior yard.
  - **Neighborhood:** Two-street layout (Maple Ave & Oak Ln) with 3 enterable homes, 11 neighbor houses, street trees, lamps, and parked cars.
  - **Wooded Mountains (5 km × 5 km):** Procedural alpine basin (`HeightMapShape3D` + `ArrayMesh`), ~12,600 centroid-chunked conifer trees, dynamic Jolt tree collider pool, alpine lake, trailhead cabin, 500 m relay beacon, and 1.0 km Fire Lookout Tower.
- **Standalone Release Builds:** Export presets (`Linux Public Release`, `Linux Manufacturer Edition`, `Windows Public Release`) and [build_release.sh](scripts/build_release.sh) producing self-contained Linux (`x86_64`) and Windows (`.exe`) binaries published to GitHub Releases.

### Performance
- Zero-allocation flat-array binary min-heap A\*, dirty-bbox 4 Hz frontier refresh, and packed-byte 8 Hz SLAM texture uploads.
- MultiMesh batching cut Neighborhood draw calls by **74.9%** (`1,011 → 254`) and House draw calls by **50.9%** (`409 → 201`).
- Centroid-anchored 5×5 Mountain forest chunks + simplified conifer geometry cut Mountain primitives by **66.5%** (`2.68M → 897k`) and physics tick time by **73.8%** (`4.30 ms → 1.13 ms`).
