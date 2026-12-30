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

- [x] **Define explicit environment-aware Auto-Recon policies** (`AutonomyNavigator.ReconPolicy`) instead of one hardcoded indoor basement state machine:
  - **House (`INDOOR_MULTI_FLOOR`):** Room-by-room frontier exploration + vision 360° look-around → stairwell climb → Floor 2 recon → RTH to `(0,0,0)` dock.
  - **Neighborhood (`NEIGHBORHOOD_STREET_SWEEP`):** Exits Home Base walkout portal cleanly at `1.25 m`, climbs to `4.8 m` street-recon altitude to sweep Maple Ave & Oak Ln with 2.5D fly-over routing, then descends and re-enters Home Base to dock at `(0,0,0)` (never loops Home Base stairs).
  - **Mountain 5km (`MOUNTAIN_CORRIDOR_RECON`):** Wilderness corridor search & 1 km range mission (`Valley Entry Overlook → Alpine Lake Basin → 500 m Relay Beacon → 1.0 km Fire Lookout Tower → RTH`) at `10 m` terrain-following AGL with VFH+ tree avoidance.
- [ ] **Dynamic Stairwell Detection** (replace remaining hardcoded `HouseBuilder.STAIR_X` coordinates so enterable houses #2/#3 and future buildings work generically).
- [x] **2.5D / 3D Altitude-Aware A\* Routing:** Upgraded `SensorSuite` (`hit_top_y` + `clear_above` from 3D RGB-D `+24°`/`+22°` vertical slices & mmWave overhead probes) and `AutonomyNavigator` (`grid_obs_top_y`, `grid_clear_above`, climb-penalized A\* traversal, and smooth `_compute_path_flyover_altitude` lookahead) so the drone climbs cleanly *over* cars, fences, and low furniture while routing *around* full-height walls and sealed glass.
- [x] **Safe A\* Failure Handling:** Hover/re-evaluate/abort cleanly if no valid obstacle-free path exists (`_has_clear_lidar_los` guard + `PATH_BLOCKED` safe hover, never flying blind through walls).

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

## 5. The Workbench — Hardware Design, Hardpoints, Custom Sensors, Parametric CAD & Field-Repair Propulsion

> *Renamed from "Drone Shop" to **Workbench** to reflect its role as an engineering, CAD, sensor-prototyping, and field-repair studio.*

- [x] **Rename "Drone Shop" → "Workbench"** across `MainMenu`, HUD, and docs.
- [ ] **Data-Driven JSON Hardware Registry (`res://data/` + `user://custom/`):**
  - Move hardcoded catalog presets out of `catalog.gd` into clean versioned JSON schemas for **Modules (`modules/`)**, **Motors (`motors/`)**, **Propellers (`props/`)**, **Frames (`frames/`)**, and **Saved Builds (`profiles/`)** so users and external tools can create/edit hardware without touching GDScript.
- [ ] **Physical Hardpoints & Practical Resource Budgets:**
  - Define typed mounting hardpoints on each frame (`NOSE_BAY`, `TOP_MAST`, `BELLY_BAY`, `LEFT_RAIL`, `RIGHT_RAIL`, `REAR_BAY`) with exact `(dx, dy, dz)` transforms and physical envelope/prop-clearance checks.
  - Enforce real companion compute bus & power limits (USB ports, UARTs, SPI/I2C slots, 5V/12V rail current caps) so impossible sensor stacks are flagged and CG shift is computed from true hardpoint locations.
- [ ] **In-App Sensor Module Designer + Blindspot Datasheet-to-Module MCP Server:**
  - Build a Workbench **Module Designer** UI to define custom sensors (physical dimensions, mass, power, protocol, compatible hardpoints, capabilities, HFOV/VFOV/custom antenna array beam patterns, range/noise curves, glass & dark-mode behavior) saved directly to JSON.
  - Build a local **Blindspot MCP Server** (gated inside `res://manufacturer/` so Public Releases never ship it) exposing tools (`create_module`, `create_motor`, `create_prop`, `create_frame`, `run_trade_study`) so dropping a real hardware PDF datasheet (e.g. a specific mmWave antenna array) generates an accurate live module directly in the simulator.
- [ ] **Custom Motor & Propeller Catalog + Per-Arm (Asymmetric) Field-Repair Configurator:**
  - Let users define custom motors (stator size, KV, mass, $R_m$, peak current, thrust curve) and propellers (diameter `3"`–`10"`, pitch, blade count `2`/`3`/`4`, chord, $C_T$/$C_Q$, ducted/open).
  - Configure all 4 arms together *or* override individual arms (`M1`–`M4`) to test field repairs with mismatched spare motors or props.
  - **Asymmetric Physics & Control-Authority Solver:** Compute real-time CG shift, per-motor hover throttle, net yaw torque bias, saturation margin, unsafe-mismatch warnings, and automatic flight-envelope derating—feeding per-arm dynamics directly into `QuadcopterController`.
  - **Deployable Field Base Profile Export (Sim & Real Drone):** Export loadable JSON/TOML + PX4 `CA_ROTOR*` / ArduPilot `MOT_*` / Lua mixer + PID derate overlays for field deployment before the 2–3 s **Liftoff Balance Check**.
- [ ] **Parametric Frame CAD, DWG/STEP Import & Structural Stress Simulation:**
  - Parametric frame designer inside the Workbench (topology: `True-X`, `Wide-X`, `Deadcat`, `H-Frame`; arm length/angles, cross-section: folded cardboard box-beam, flat sheet, carbon tube, 3D-printed truss; wall thickness, rib spacing, material $E$/$\sigma_y$/density, hardpoint rail placement).
  - **External CAD Import (`STEP` / `STP` & `DWG` / `DXF`):** Future milestone to import real 3D solid assemblies (`.step`/`.stp`) and 2D engineering drawings (`.dwg`/`.dxf`) directly into the Workbench for custom frames, sensor brackets, and structural testing.
  - Live structural simulation (cantilever bending, torsional twist, crash-load stress heatmap on the 3D frame mesh, natural frequency estimate) + **2D SVG/DXF** (cardboard/laser) and **3D STL/OBJ** (3D-print) export.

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

- [x] **House & Neighborhood Geometry Cleanup:** Fixed all interior partition walls intersecting/splitting exterior window cutouts and doorway jambs in [neighborhood_builder.gd](file:///home/kyle/step-sister/scripts/world/neighborhood_builder.gd) (Ranch front/rear windows, Colonial north wall, and Home Base walkout doorway pier).
- [x] **Reusable House Template Resources (`.tres`):** Added `HouseTemplateConfig` (with `validate_openings()`), `ModularHouseInstance` (per-floor MultiMesh batching), `HouseTemplateLibrary`, and 5 validated `.tres` residential templates under `resources/houses/` (`home_base_2f_basement`, `ranch_1f_nobasement`, `colonial_2f_nobasement`, `cottage_1f_basement`, `townhouse_2f_narrow`), all live and enterable in Neighborhood (`179` draw calls).
- [ ] **Expanded Building Templates (`0.1.3a`):** Add `split_level`, `garage_warehouse`, and `l_shaped_ranch` `.tres` templates to `resources/houses/`.
- [ ] **Realistic PBR Textures (Later Pass):** Upgrade flat vertex-colored surfaces to realistic PBR materials (siding, drywall, asphalt, wood, grass, pine bark) grouped by material family / texture atlas to preserve low draw calls.

---

## 9. Nightly Builds, Distribution & In-App Update Checker

- [x] **Automated Nightly / Release Public Builds (GitHub Actions):** Added [.github/workflows/build-releases.yml](.github/workflows/build-releases.yml) compiling `Linux Public Release` and `Windows Public Release` (excluding `res://manufacturer/*` and `addons/*`) on tags, nightly schedule, or manual trigger.
- [x] **In-Simulator Startup Update Check:** Implemented [app_version.gd](scripts/core/app_version.gd) (`0.1.1a`) and [update_checker.gd](scripts/core/update_checker.gd) (`HTTPRequest` against `kyleranous/blindspot` GitHub Releases with 4 s offline-safe timeout & SemVer/alpha comparator), wired into non-blocking clickable update banners on both `MainMenu` and `GcsHud`.
- [x] **In-App Tester Feedback & Bug Reporting (No GitHub Account Required):** Built native in-app [feedback_modal.tscn](scenes/ui/feedback_modal.tscn) + [feedback_reporter.gd](scripts/core/feedback_reporter.gd) wired to both `MainMenu` and `GcsHud`, plus a free-tier Cloudflare Worker relay ([tools/feedback_worker/](tools/feedback_worker/README.md)) that validates, rate-limits, and auto-creates labeled GitHub Issues on `kyleranous/blindspot` (with automatic offline backup in `user://feedback_queue/`).

---

## 10. Release Roadmap & Critical-Path Blockers

| Milestone | Scope | Key Unblocks / Dependencies |
| :--- | :--- | :--- |
| **`0.1.1a` (Current `dev`)** | Startup Update Checker ✅ · `SensorBus` Multi-Sensor SLAM ✅ · Rename "Drone Shop" → **Workbench** · In-App Feedback/Bug Report button · GitHub Actions Nightly Builds | Unblocks external alpha testers with frictionless updates + structured bug reports. |
| **`0.1.2a` — Autonomy & Worlds** | 2.5D/3D Altitude-Aware A\* (fly over cars/fences/tables) · Environment-Aware Auto-Recon (House / Neighborhood / Mountain policies + dynamic stairwells) · House window/wall geometry cleanup | Unblocks real Neighborhood & Mountain 5km autonomous recon testing; removes remaining indoor world-oracle cheats. |
| **`0.1.3a` — Data-Driven Workbench Core** | JSON Hardware Registry (`modules/`, `motors/`, `props/`, `frames/`) · Physical Hardpoints + USB/UART/Power budgets · Custom Sensor / Motor / Prop Designers · **Blindspot Datasheet MCP Server** (`res://manufacturer/`) · 3 new building templates (`split-level`, `garage/warehouse`, `L-shaped ranch`) | **Critical Blocker #1 & #2:** Unlocks real datasheet-accurate sensors (e.g., exact mmWave antenna array) without editing GDScript. |
| **`0.1.4a` — Field-Repair & Frame CAD** | Per-arm asymmetric propulsion physics (`M1`–`M4`) + saturation/yaw solver · Deployable PX4/ArduPilot base profile export · Parametric Frame CAD + 3D structural stress heatmap + SVG/STL export *(+ future `.step`/`.dwg` CAD import)* | Enables full field-repair testing & printable/cuttable custom frames before physical fabrication. |
| **`0.2.0a` — Sim-to-Real Hardware Bring-Up** | Full rename (`step_sister` → `blindspot`) + `STYLE_GUIDE.md` · Shared Rust `autonomy_core` (GDExtension + Pi 5 Linux) · Head-to-head **PX4 vs. ArduPilot** bench & SITL tests on **CORVON H743 + RPi 5 + Hailo-8L** · Targeted 1% low stutter pass | Transitions Blindspot from pure simulator to real flying hardware with 1:1 sim-to-real parity. |
| **`0.3.0a` — Cross-Platform GCS & Realism** | Desktop-first → iOS & Android GCS app (Tauri v2 + unified WebSocket/WebRTC API) · PBR world textures · Long-term custom compute board + stripped Linux R&D | Ships operator control software across desktop/mobile and advances toward custom production hardware. |
