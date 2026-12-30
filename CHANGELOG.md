# Changelog

All notable changes to **Blindspot** are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), with alpha/pre-release tags (`0.1.xa`) during early development.

---

## [0.1.2a] — In Development (`dev`)

### Added
- **2.5D / Altitude-Aware SLAM & A\* Routing:**
  - Upgraded [sensor_suite.gd](scripts/drone/sensor_suite.gd) and [catalog.gd](resources/catalog.gd) to estimate obstacle top height (`hit_top_y`) and overhead airspace clearance (`clear_above`) purely from 3D RGB-D elevation slices (`+24°` Gemini 2, `+22°` OAK-D Lite) and 3D mmWave overhead probes.
  - Upgraded [autonomy_navigator.gd](scripts/drone/autonomy_navigator.gd) with per-cell 2.5D height layers (`grid_obs_top_y`, `grid_clear_above`), climb-penalized A\* fly-over traversal, and smooth lookahead elevation (`_compute_path_flyover_altitude`) so the drone rises cleanly over parked cars, fences, and low furniture instead of treating every low object as an infinite wall.
- **Environment-Aware Auto-Recon Policies (`AutonomyNavigator.ReconPolicy`):**
  - **House (`INDOOR_MULTI_FLOOR`):** Multi-floor basement + stairwell + Floor 2 recon + RTH.
  - **Neighborhood (`NEIGHBORHOOD_STREET_SWEEP`):** 9-leg outdoor Maple Ave & Oak Ln street sweep at `4.8 m` AGL with clean Home Base walkout exit/re-entry and RTH (zero stairwell looping).
  - **Mountain 5km (`MOUNTAIN_CORRIDOR_RECON`):** Wilderness search & 1 km range corridor (`Valley Entry Overlook → Alpine Lake Basin → 500 m Beacon → 1.0 km Fire Lookout → RTH`) at `10 m` terrain-following AGL.

### Fixed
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
