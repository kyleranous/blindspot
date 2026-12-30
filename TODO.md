# Project TODO & Engineering Backlog

Tracking active bugs uncovered during playtesting, sim-to-real onboard autonomy migration, upcoming simulator features, architecture polish, and documentation.

---

## 0. Core Architectural Rule — Sim-to-Real Parity (Godot Twin ↔ Onboard Pi 5 Brain)

> **Non-Negotiable Principle:** All navigation, SLAM, obstacle avoidance, glass-sealing, mission state machine, and Command Arbiter logic currently prototyped in GDScript **must ultimately run on the onboard companion computer (Raspberry Pi 5 + Hailo-8L, Rust / ROS 2)** and behave identically in simulation and real flight.

- [ ] **Enforce a strict Sensor/Command Boundary between Godot and Autonomy:**
  - **Godot Digital Twin owns ONLY:** Jolt flight physics, 3D worlds, synthetic sensors (LiDAR, RGB/Depth, Optical Flow/ToF, Ultrasonic, GPS, ID EEPROM manifests, battery/dock), and visualization.
  - **Onboard Brain owns ONLY:** Hardware Discovery Daemon, Command Arbiter (Tiers 0–5), SLAM occupancy mapping, glass-barrier fusion, frontier/search planning, A\* / VFH+ avoidance, and GCS telemetry snapshots.
- [ ] **Eliminate "Simulator Cheats" from Autonomy Logic:**
  - Remove direct references to `HouseBuilder.STAIR_X / STAIR_RUN_*` (detect stairwells & vertical transitions from sensors/SLAM instead).
  - Remove direct calls to `mountain.sample_height(x, z)` terrain oracle (use downward ToF + forward depth/LiDAR pitch rays + barometer/VIO for real terrain-following AGL!).
  - Ensure `AutonomyNavigator` consumes **only** standardized sensor packets and outputs **only** standardized flight-controller velocity/attitude/PWM setpoints.
- [x] **Modular Sensor Bus → Central SLAM Fusion (Self-Describing Plug-and-Play Modules):**
  - Refactored [sensor_suite.gd](scripts/drone/sensor_suite.gd) into a pure data-driven hardware producer reading declarative `capabilities` & `slam_profile` manifests from [drone_module_config.gd](scripts/core/drone_module_config.gd) / [catalog.gd](resources/catalog.gd), emitting canonical `RangeScan` / `GlassBarrier` / `Odometry` packets tagged by `module_id` onto [sensor_bus.gd](scripts/core/sensor_bus.gd).
  - Refactored [autonomy_navigator.gd](scripts/drone/autonomy_navigator.gd) into a central multi-sensor SLAM consumer subscribing to `SensorBus`, fusing all active SLAM-capable modules simultaneously by `trust_weight` (e.g., `Gemini2+mmWave` 360° + 3D RGB-D fusion into one occupancy map and unified 72-bin VFH+ histogram).
- [ ] **Dual-Mode Autonomy & Flight Control Architecture (`Embedded` ↔ `External HIL/SITL`):**
  - Define one clean, pluggable **Sensor-In → Setpoint-Out** backend interface in Godot supporting two seamless operating modes:
    1. **Standalone Embedded Mode** *(Operator Training, Sensor Prototyping, Drone Design Mode — zero external processes)*: Runs completely inside Godot using the exact same shared Rust `autonomy_core` compiled as a GDExtension (with GDScript fallback) + built-in inertia-scaled FC physics and USB/HID ELRS controller input for operator training.
    2. **External Controller / HIL-SITL Mode** *(Development & Hardware Verification)*: Connects Godot over localhost/LAN UDP/WebSocket/Zenoh to the real **Raspberry Pi 5** companion computer and/or **CORVON H743** / Docker ArduPilot/PX4 SITL, streaming synthetic sensors out and receiving real controller/autonomy commands back.
  - Because both modes share the same `autonomy_core` crate and sensor/command schema, behavior stays 1:1 identical across standalone training, SITL/HIL dev, and real flight.
- [ ] **Head-to-Head Flight Controller Evaluation (PX4 vs. ArduPilot on CORVON H743 & SITL):**
  - Keep the companion MAVLink bridge and Drone Builder profile exporter **firmware-agnostic** (supporting both PX4 `CA_ROTOR*` Control Allocation overlays and ArduPilot `MOT_*` / Lua mixer + `AUTOTUNE` overlays).
  - Benchmark both stacks head-to-head on identical cardboard/asymmetric motor+prop test cases (indoor GPS-denied optical flow + ToF stability, asymmetric field-repair handling, hover tuning effort, and companion latency) before locking in the long-term FC firmware.
- [ ] **Public Release vs. Manufacturer Edition Build Isolation:**
  - Isolate manufacturer-only tooling (PX4 vs. ArduPilot SITL benches, raw FC/mixer calibration harnesses, internal EEPROM/diagnostic utilities) under `res://manufacturer/` and load dynamically via `OS.has_feature("manufacturer")` + `ResourceLoader.exists()` + `load()` (never `preload()`).
  - Configure separate Godot Export Presets (`Manufacturer Edition` with custom feature tag `manufacturer`, vs. `Public Release` with `manufacturer/*` excluded from the `.pck`), and gate native manufacturer modules behind Cargo `--features manufacturer` (`#[cfg(feature = "manufacturer")]`) in the future Rust `autonomy_core` GDExtension so public builds never compile or ship manufacturer code.

---

## 1. Confirmed Bugs Found in Code Audit (High Priority) ✅ Completed

- [x] **Fix scale-dependent obstacle inflation closing doorways in Neighborhood & Mountain (`autonomy_navigator.gd`)**
  - Replaced hardcoded 2-cell inflation with meter-aware cell radii (`_get_hard_inflate_cells`, `_get_soft_inflate_cells`, `_get_frontier_safe_cells`, `_get_blacklist_radius_cells`), tightened Neighborhood grid to `0.55 m/cell`, disabled hardcoded Home Base stair transitions outside `House (M1)`, and prevented blind straight-line flight through walls when A\* fails (`_has_clear_lidar_los` guard + `PATH_BLOCKED` safe hover).
  - *(Note: Dedicated high-res sliding local grid alongside macro tactical maps remains tracked under Section 2/3 for full multi-building & wilderness recon.)*

- [x] **Fix VFH+ reactive obstacle avoidance being overwhelmed at outdoor speeds (`autonomy_navigator.gd`)**
  - Replaced hardcoded `0.68 m` / `2.0 m/s` additive repulsion with a true **speed-scaled 72-bin Polar Histogram VFH+ steering & stopping-distance braking controller** (`_apply_vfh_avoidance`) that angularly inflates obstacles by drone clearance radius and scales lookahead dynamically from indoor (`1.5 m/s`) up to forest cruise (`8+ m/s`).

- [x] **Fix non-uniform scaling on `StaticBody3D` tree colliders (`mountain_builder.gd`)**
  - Replaced non-uniform `body.scale` tree colliders with 3 unscaled Jolt size tiers (`body.scale = Vector3.ONE`), each pairing a trunk `CylinderShape3D` and a wider pine-canopy `CylinderShape3D`, plus lowered tree `CylinderMesh.rings = 1`.

---

## 2. Auto-Recon Mode — Rules & Multi-Environment Logic

- [ ] **Define explicit environment-aware Auto-Recon policies** instead of one hardcoded indoor basement state machine:
  - **House (Indoor Recon):** Room-by-room frontier exploration → stairwell detection (not hardcoded coordinates) → Floor 2 recon → RTH to `(0,0,0)` dock.
  - **Neighborhood (Outdoor + Multi-Building Recon):**
    - Mission rules: stay within geofence / street perimeter, choose outdoor street/yard sweep vs. entering discovered open doorways, track which buildings/floors have already been cleared, avoid getting trapped looping up/down Home Base stairs.
    - Never blindly trigger Home Base's hardcoded stairwell coordinates when the drone isn't inside Home Base.
  - **Mountain 5km (Wilderness Search / Corridor Recon):**
    - Replace indoor frontier-chasing with real outdoor search patterns: **lawnmower/expanding-spiral search**, **ridge/valley corridor sweep**, **waypoint-to-waypoint recon** (e.g., Launch → 500 m Beacon → 1 km Fire Lookout → RTH), and true 3D canopy/slope avoidance.
- [ ] **Dynamic Stairwell Detection** (replace hardcoded `HouseBuilder.STAIR_X` coordinates so enterable houses #2/#3 and future buildings work generically).
- [ ] **2.5D / 3D Altitude-Aware A\* Routing:** Upgrade occupancy cells to track obstacle height & ceiling clearance (populated from 3D RGB-D depth slices + ToF) so `AUTO_RECON` and waypoint routing can climb cleanly *over* cars, fences, and low furniture instead of always detouring at a single fixed elevation.
- [ ] **Safe A\* Failure Handling:** Hover/re-evaluate/abort cleanly if no valid obstacle-free path exists (never fly blind in a straight line through walls).

---

## 3. Game Loop & Performance Optimizations (Workstation & Laptop Friendly)

- [x] **Eliminate per-scan main-thread stutters in `AutonomyNavigator` (`autonomy_navigator.gd`):**
  - Replaced full `120 × 120 × 25` `_refresh_frontiers()` grid scan at `15 Hz` with dirty-bounding-box + `4 Hz` throttled incremental frontier updates (`0.02–2.5 ms`).
  - Replaced O(N²) linear-scan `open_list` in `_plan_path_to()` with a zero-allocation flat-array **binary min-heap** priority queue (`~4.0 ms` full house plan) and capped A\* replans to **1 per tick** (never `8 × 2400` expansions in a single frame!).
  - Replaced `14,400` per-pixel `_img.set_pixel()` calls in `SlamMapView._rebuild_grid_texture()` with a pre-allocated RGB8 `PackedByteArray` + `_img.set_data()` throttled to `8 Hz` (vector overlay throttled to `20 Hz` with `clip_contents = true`).
- [x] **Reduce Draw Calls & Triangle Count on Larger Levels:**
  - **Mountain 5km (`mountain_builder.gd`):** Reduced conifer geometry (`radial_segments = 5, rings = 0`, no unused caps), split ~12,600 trees into a centroid-anchored `5 × 5` (`1 km × 1 km`) frustum-culled `MultiMeshInstance3D` grid (`visibility_range_end = 750 m` trunks / `1550 m` crowns), and tightened SubViewport camera far clips (`900 m` RGB, `16 m` Depth). Measured **primitives dropped `2,675,988 → 896,981` (-66.5%)** and **`physics_ms` dropped `4.3 ms → 1.13 ms` (-73.8%)**.
  - **Neighborhood (`neighborhood_builder.gd`) & House (`house_builder.gd`):** Batched all 11 neighbor houses, roofs, street trees, lamps, cars, static opaque enterable-house boxes/cylinders, and Venetian blind slats into `MultiMeshInstance3D`s (with `vertex_color_is_srgb = true` and cutaway-group preservation). Measured **Neighborhood draw calls dropped `1,011 → 254` (-74.9%)**, nodes `1,668 → 986` (-40.9%), and **House (M1) draw calls dropped `409 → 201` (-50.9%)**.
- [x] **Profile & Frame-Budget Telemetry:** Added toggleable (`P` key) `PerfProfilerPanel` overlay in `GcsHud` displaying `FPS`, `Frame ms`, `Phys ms`, `Draws`, `Tris`, `LiDAR ms`, `SLAM ms`, `Front ms`, and `A* ms` at `4 Hz`.
- [ ] **Targeted Stutter & Peak-Spike Follow-Up Pass (Post-UI / Sensor-Bus):** Extend the profiler with worst-case `max_ms` / 1% low spike tracking and eliminate remaining runtime hitches (SubViewport GPU syncs, shader prewarm, GDScript GC/SLAM raytrace spikes).

---

## 4. UI / GCS HUD Redesign ✅ Completed

- [x] **Replace the clunky prototype HUD (`gcs_hud.gd`) with a clean, modern, uncluttered `Blindspot` GCS interface:**
  - Established a proper scene-based UI layout ([gcs_hud.tscn](scenes/ui/gcs_hud.tscn)) + unified Godot `Theme` resource ([blindspot_theme.tres](resources/ui/blindspot_theme.tres)) with clean `%UniqueName` bindings in [gcs_hud.gd](scripts/ui/gcs_hud.gd).
  - Clean, minimal flight HUD by default (~88% clear 3D viewport: compact `BLINDSPOT` telemetry pill, tight top-right utility cluster, bottom-left tactical command dock, auto-fading toast notifications, collapsible `Bay` & `Log` drawers hidden by default).
  - Resizable / expandable 2D SLAM map (`Expand` / `M` key), toggleable camera PiP strip (`Cam`), and collapsible sensor dock (`−`/`+`).
  - Clean Environment & Scene Launcher popover (`World: House ▾`) grouping `House`, `Neighborhood`, `Mountain 5km`, `Blinds`, `Dark Mode`, `IR Flood`, `3D Rays`, and `Profiler (P)`.
  - Contextual alert badges (`E-STOP`, `LOW BATT`, `GLASS LEAK`, `NO RANGE SENSOR`, `SITL LIVE`), update-banner slot for future nightly auto-updates, and centered Controls Cheat-Sheet overlay (`H` / `?`).

---

## 5. Drone Design Mode & Field-Repairable Asymmetric Propulsion Workbench

- [ ] **Dedicated Drone Design Mode** (accessible from the main UI / mode switcher, orbiting the drone on a clean studio workbench before launching into any environment — built specifically to support **field-repairable, mismatched hardware**):
  - **Per-Arm (Asymmetric) Motor & Propeller Configurator:** Configure all 4 arms together *or* override individual arms (`M1`–`M4`) with mismatched motors (stator size e.g. `1404`/`2207`/`2306`/`2807`, KV rating, mass, peak current, thrust/torque curve) and mismatched propellers (diameter `3"`–`10"`, blade count `2`/`3`/`4`, pitch, ducted/open guards).
  - **Asymmetric Physics & Control-Authority Solver:**
    - Compute real-time **center-of-gravity (CG) shift**, **static hover throttle per motor**, **net yaw torque bias** (when one arm has a higher-drag or different-pitch prop), and **worst-case roll/pitch/yaw control margin** before motor saturation.
    - Flag unsafe mismatches automatically (e.g., an arm hitting `>80%` throttle just to hover or insufficient yaw authority) and auto-derate max speed, tilt angle, and vertical climb rate for safe limp-home or field-repaired flight.
    - Feed per-arm motor/prop dynamics directly into `QuadcopterController` so mismatched builds fly realistically in House, Neighborhood, and Mountain 5km.
  - **Airframe, Battery & Payload Bay Builder:** Frame layout (True-X, Wide-X, Deadcat), arm cross-section (Folded Cardboard Box-Beam, Flat Sheet, 16 mm Carbon Tube, 3D-Printed Truss), battery pack (`3S`/`4S`/`6S`, mAh, C-rating), and ID EEPROM bay modules on visual rail slots with live CG marker and cantilever deflection readout.
  - **Deployable Field Base Profile Export (Sim & Real Drone):**
    - Generate loadable **Airframe/Propulsion Base Profiles** (JSON/TOML + ArduPilot/PX4 parameter overlay + custom mixer weights `CA_ROTOR*` / `MOT_*` / per-motor thrust-scaling & yaw-trim tables + conservative PID/accel derates) that can be flashed/loaded onto the drone in the field as a starting point before the 2–3 s **Liftoff Balance Check** fine-tunes live trim.
    - Support saving/loading a library of field-repair presets (e.g., *"Nominal 5-inch"*, *"Field Swap: 1× 2-blade spare on M3"*, *"Field Swap: Mixed 1750KV/1950KV"*) and exporting SVG flat patterns + 25 g payload sweep results.

---

## 6. Project Style Guide & Housekeeping

- [ ] **Write `STYLE_GUIDE.md`** covering:
  - GDScript 2.0 conventions (strict static typing, naming, signal/node lifecycle, folder structure, scene-first vs. procedural guidelines).
  - Physics & collision layer standards (`LAYER_PHYSICAL`, `LAYER_LIDAR_OPAQUE`, `LAYER_GLASS`, Jolt inertia/scaling rules).
  - UI & visual design system (color palette, typography, spacing, theme tokens, HUD ergonomics).
  - Cross-stack conventions (Godot sim ↔ ArduPilot/PX4 SITL ↔ future Rust/ROS 2 companion stack) and Public vs. `res://manufacturer/` isolation rules (no `preload()` crossings, feature-tag & export-filter enforcement).
- [ ] **Rename project** from `step_sister` to **`Blindspot`** (`blindspot`) across `project.godot`, docs, repo metadata, and UI.

---

## 7. Ground Control Station (GCS) Control Software (Desktop First → iOS & Android)

- [ ] **Unified Drone/Sim GCS API Contract (WebSocket + WebRTC/MJPEG):**
  - Define one transport protocol served identically by **both** the Raspberry Pi 5 Rust backend and the Godot Simulator bridge, so the real GCS app can fly and test against the simulator before connecting to real hardware.
  - Endpoints/streams: live telemetry & battery/EEPROM strip, Tier 0–5 Command Arbiter requests + `MISSION_OVERRIDDEN` audit stream, 2D/multi-floor SLAM occupancy map + Click-to-Move / Waypoint / Auto-Recon / RTH commands, low-latency video + CV overlay feed, and offline `.mcap` bag sync/replay.
- [ ] **Single-Codebase Cross-Platform App Architecture (Desktop First, then iOS & Android):**
  - **Recommended Stack — TypeScript UI + Tauri v2 (Rust shell):**
    - Ship a fast native **Desktop app (Linux / Windows / macOS)** first.
    - Keep **browser PWA mode** for zero-install Feed/Observer tablets directly from the Pi 5.
    - Package the exact same UI into native **iOS (Apple)** and **Android** apps via Tauri v2 Mobile for native mDNS/LAN discovery, background alert notifications (Home Assistant / Argos), local `.mcap` storage, and mobile controller support.
  - *(Alternative to evaluate before starting: **Flutter** if preferring a single Dart canvas renderer across Desktop/iOS/Android.)*
- [ ] **Core GCS MVP Views (Shared Across Desktop & Mobile):**
  - Always-visible health/telemetry strip + active ID EEPROM bay status + online/offline sync badge.
  - Interactive 2D/multi-floor SLAM map (pan/zoom, click/tap-to-move, waypoint builder, geofence/search-area drawer).
  - Live video feed with toggleable CV bounding-box / depth overlays and manual/virtual-stick fallback.
  - Multi-GCS role switching (**Tier 2 Admin**, **Tier 3 Secondary**, **Tier 5 Feed-Only Observer**) with lease status and audit log.

---

## 8. Worlds, Building Geometry Polish & Visual Realism

- [ ] **House & Neighborhood Geometry Cleanup:** Fix interior partition walls intersecting/splitting window cutouts in [house_builder.gd](file:///home/kyle/step-sister/scripts/world/house_builder.gd) and [neighborhood_builder.gd](file:///home/kyle/step-sister/scripts/world/neighborhood_builder.gd); validate partition endpoints against window intervals or migrate to clean modular `.tscn` building blocks.
- [ ] **Realistic PBR Textures (Later Pass):** Upgrade flat vertex-colored surfaces to realistic PBR materials (siding, drywall, asphalt, wood, grass, pine bark) grouped by material family / texture atlas to preserve low draw calls.

---

## 9. Nightly Builds, Distribution & In-App Update Checker

- [ ] **Automated Nightly Public Builds (GitHub Actions):** Set up headless Godot export presets (`Public Release`, excluding `res://manufacturer/*`) for Linux, Windows, and macOS published to GitHub Releases with a `version.json` manifest.
- [x] **In-Simulator Startup Update Check:** Implemented [app_version.gd](scripts/core/app_version.gd) (`0.1.1a`) and [update_checker.gd](scripts/core/update_checker.gd) (`HTTPRequest` against `kyleranous/blindspot` GitHub Releases with 4 s offline-safe timeout & SemVer/alpha comparator), wired into non-blocking clickable update banners on both `MainMenu` and `GcsHud`.
