# step_sister — Modular Autonomous Quadcopter Drone

**`step_sister`** is an autonomous, scalable, and modular quadcopter platform and **Godot 4.8 digital twin simulator** engineered for GPS-denied reconnaissance, rapid indoor mapping, and edge computer vision.

> **Project Planning & Design Docs:**
> - **Roadmap, Backlog & Bug Tracker:** [GitHub Issues](https://github.com/kyleranous/blindspot/issues) · [GitHub Milestones](https://github.com/kyleranous/blindspot/milestones)
> - **Engineering Style Guide & Workflows:** [STYLE_GUIDE.md](STYLE_GUIDE.md)
> - **Release History:** [CHANGELOG.md](CHANGELOG.md)
> - Local design snapshot: [docs/modular-autonomous-quadcopter-drone-design-document.md](docs/modular-autonomous-quadcopter-drone-design-document.md)
> - Live Google Doc: [Modular Autonomous Quadcopter Drone — Design Document](https://docs.google.com/document/d/1T5V5pqeKkuIQLS-mxX8bj8m-OZQ5Yyb9yXpN1Ds1VTw/edit)

---

## Table of Contents

1. [Project Vision & Core Pillars](#project-vision--core-pillars)
2. [Milestone 1: Autonomous House Recon (GPS-Denied)](#milestone-1-autonomous-house-recon-gps-denied)
3. [System Architecture (Split-Brain Design)](#system-architecture-split-brain-design)
4. [Universal Plug-and-Play Module Ecosystem (ID EEPROM)](#universal-plug-and-play-module-ecosystem-id-eeprom)
5. [Ground Control Station (GCS) & Command Hierarchy](#ground-control-station-gcs--command-hierarchy)
6. [Modular Airframe Progression](#modular-airframe-progression)
7. [Godot 4.8 Simulator & Software Stack](#godot-48-simulator--software-stack)
8. [Development Roadmap](#development-roadmap)
9. [Initial Bill of Materials (BoM)](#initial-bill-of-materials-bom)
10. [Open Questions & Key Risks](#open-questions--key-risks)
11. [Local Setup & Approved Godot Addons](#local-setup--approved-godot-addons)

---

## Project Vision & Core Pillars

The platform decouples mission autonomy from low-level flight dynamics and physical airframe sizing:

- **Scalable Physical Architecture:** Start with a low-inertia corrugated cardboard prototyping mule for safe indoor iteration before migrating to a 3D-printed / carbon-tube endurance payload frame.
- **Universal "Brain" Carrier Sled:** A self-contained, vibration-isolated compute and sensor pack (flight controller, companion computer, power distribution, core sensors) that transplants between airframes with zero software reconfiguration.
- **Self-Describing Modular Payload Bay:** Quick-release dovetail rails, unified 8-pin electrical connectors, and onboard ID EEPROMs for plug-and-play sensors, comms, and docking hardware.
- **Multi-Modal Operation:** Runtime switching across manual override, click-to-move, waypoint missions, and autonomous frontier exploration.
- **Zero-Infrastructure Autonomy:** GPS-denied, radio-independent navigation using visual-inertial odometry (VIO), 2D/3D SLAM, and onboard decision making.
- **Field-Repairable & Asymmetric-Hardware Resilient:** Designed to keep flying even after field repairs with mismatched parts (e.g., 1–2 different spare motors or a different propeller size/pitch/blade count on one arm). The Drone Builder models per-arm propulsion asymmetry and generates loadable base compensation profiles (mixer weights, yaw trim, CG offset, safe flight-envelope derating) that pair with onboard liftoff adaptation.
- **Simulation-First Lifecycle:** Full pre-flight validation inside a Godot 4.8 digital twin coupled with ArduPilot/PX4 Software-in-the-Loop (SITL) prior to bench or flight testing.

---

## Milestone 1: Autonomous House Recon (GPS-Denied)

**Mission Objective:** Launch autonomously from an unmapped, enclosed subterranean space (e.g., an unlit or partially lit unfinished basement), anchor the local frame at `(0, 0, 0)`, systematically explore and map contiguous traversable rooms (including vertical transitions/thresholds), and return to `(0, 0, 0)` to land safely.

### Autonomy & SLAM Pipeline
- **Local Odometry Anchor:** High-frequency IMU fused with downward optical flow and Time-of-Flight (ToF) altimetry (`±2 cm` drift budget).
- **Spatial Mapping:** 360° planar 2D LiDAR + forward stereo depth camera fused into an incremental 3D voxel map (OctoMap / local 3D costmaps).
- **Exploration Planner:** Frontier-based exploration filtering unknown/free boundaries by airframe clearance and information-gain cost.
- **Trajectory & Return-to-Origin:** Minimum-snap dynamic replanning for obstacle avoidance; A\* / Jump Point Search return path back to `(0, 0, 0)` when no reachable frontiers remain.

### Dual-Mode Mapping Data Engine
- **Online Mode (Connected):** Streams downsampled 2D occupancy grid, active paths, and compressed H.264 video over Wi-Fi to the GCS / Rviz / Foxglove Studio.
- **Offline Mode (Disconnected):** Logs synchronized ROS 2 telemetry, images, point clouds, and IMU data to local high-speed NVMe/MicroSD in `.mcap` format for post-mission graph SLAM (RTAB-Map / Cartographer) and dense 3D mesh / 2D CAD export.

---

## System Architecture (Split-Brain Design)

Mission autonomy runs separately from real-time aerodynamic stabilization so high-level OS workloads never compromise flight safety.

| Layer | Target / Stack | Responsibilities |
| :--- | :--- | :--- |
| **Layer 1 — Flight Controller** | STM32H7 / F4 · **C++ (ArduPilot / PX4)** | `>1 kHz` attitude/rate loops, `400 Hz` DShot600 motor mixing, IMU/EKF fusion, optical-flow integration, hardware battery/geofence failsafes. *(PX4 BSD preferred if modifying firmware directly.)* |
| **Layer 2 — Companion Computer / SoC** | **Prototyping:** RPi 5 + Hailo-8L (`Ubuntu 24.04` / `PREEMPT_RT`) · **Long-Term:** Custom Board or Ultra-Compact SoM + Stripped Custom Linux · **ROS 2 / Rust** | Hardware Discovery Daemon (ID EEPROM), Command Arbiter, MAVLink/Zenoh bridge (`921,600` baud UART or USB-CDC), VIO, SLAM, frontier exploration, edge AI inference, `.mcap` logging. |
| **Off-Drone / Workstation** | **Python** | Model/LoRA training (PyTorch), offline `.mcap` replay/analysis, simulation and mission glue scripts. |

### Long-Term Compute & Custom Linux Direction
The **Raspberry Pi 5 + Hailo-8L AI HAT** is a **prototyping and development platform only**—it is too expensive, bulky, and heavy to be the long-term production compute solution. Once the core autonomy stack is proven, the roadmap targets one of two paths (with a strong preference for full vertical customization):
- **Option A — Smaller, Lighter, Cheaper Off-the-Shelf SoM/SBC:** Evaluate compact, low-mass, lower-cost embedded Linux + NPU modules that trim size, weight, and BoM cost compared to the RPi 5 + AI HAT stack.
- **Option B — Custom Companion Compute Board + Stripped-Down Linux (Preferred Long-Term Path):** Design and build our own purpose-built compute PCB (e.g., around a compact SoM or bare SoC + integrated NPU/PCIe, direct UART/CAN/I2C ID-EEPROM headers, native regulated power rails, and zero wasted consumer ports like HDMI/USB-A/Ethernet jacks) running a **custom, heavily stripped-down and optimized Linux distribution** (e.g., Buildroot or Yocto with `PREEMPT_RT`, minimal kernel drivers, fast boot, read-only rootfs, and zero desktop/background bloat) tailored strictly to our Rust autonomy, sensor fusion, and edge CV workloads.

### Class Baselines, Field-Repair Profiles & Calibration / Payload-Adaptation
- **Static Class & Field-Repair Base Profiles (`Class-A: 3" Indoor`, `Class-B: 5" Recon`, `Class-C: 7–10" Lifter` + Custom Asymmetric Builds):** Generated by the **Drone Builder** to store frame geometry (X vs. Deadcat), **per-arm motor/propeller specs** (supporting mismatched motors or spare props on individual arms), computed mixer/thrust-gain allocation, yaw-torque trim, CG offsets, conservative initial PIDs (`ATC_RAT_*`), flight-envelope derates, and ESC/battery current limits—loadable onto the drone in the field as needed.
- **Pre-Mission Calibration Flow:** Load the matching base or field-repair profile → run a 2–3 s **Liftoff Balance Check** (verify per-motor hover throttle symmetry/asymmetry, yaw trim, voltage sag, and real W/kg hover draw) → fly with live trim compensation or run an on-demand `AUTOTUNE` pass before disarming/saving and starting the mission.

---

## Universal Plug-and-Play Module Ecosystem (ID EEPROM)

Every plug-in module carries a lightweight I2C ID EEPROM (e.g., `AT24C32` / `AT24CS01`) storing a serialized JSON/YAML manifest read at boot by the **Hardware Discovery Daemon** to dynamically load matching drivers, TF transforms, power/mass budgets, and mission behaviors.

### Standardized Module Descriptor Fields
- `module_type`: Functional profile (`gps_rtk`, `rc_elrs`, `fiber_tether`, `lidar_360`, `depth_cam`, `wireless_charger_dock`, `spotlight_ir`)
- `protocol`: Transport (`uart_ubx`, `crsf`, `ethernet_udp`, `usb_cdc`, `i2c_power`)
- `mass_g` & `power_draw_w`: Fed directly to the flight controller mixer/CoG estimator and the Godot 1 km trade-study solver
- `calibration_offsets`: Exact `(dx, dy, dz)` and orientation relative to the carrier sled origin
- `driver_profile`: Baud rates, ROS 2 composable node packages, topic remappings, and YAML overlays

### Unified 8-Pin Bay Connector (Keyed Dovetail Rails)
| Pins | Signal | Function |
| :--- | :--- | :--- |
| **1–2** | `5V / 12V + GND` | Regulated clean DC power rail (up to 3A) |
| **3–4** | `I2C_SDA + I2C_SCL` | Dedicated boot-time ID EEPROM discovery bus |
| **5–6** | `UART_TX/RX` (or `CAN_H/L`) | High-speed telemetry/data (MAVLink, CRSF, UBX, CAN) |
| **7–8** | `GPIO_DET + Optional ETH` | Insertion interrupt + optional differential Ethernet (e.g., jam-proof fiber-optic tether) |

### Reference Use Case: Persistent Home Surveillance & Redocking
Docked on an indoor inductive charging pad (`wireless_charger_dock`), the drone wakes on an external alert (e.g., Home Assistant / Project Argos), launches with IR illumination and stereo vision, transits via hybrid SLAM/GPS-RTK to inspect a perimeter while streaming live video + edge detection, then returns and precision-lands on the charging pad's fiducial/IR marker.

---

## Ground Control Station (GCS) & Command Hierarchy

### Client Types
- **Feed (Observer):** Read-only telemetry, video, SLAM map, and audit events.
- **GCS (Mission Control):** Browser-first **Progressive Web App (PWA)** served locally by the drone's Rust backend (works across Linux, Windows, iOS/Safari, and Android) supporting telemetry/health, mode selection, interactive 2D click-to-move map, WebRTC/MJPEG video with CV overlays, and offline `.mcap` bag sync.
- **Remote Control (Hardware Safety):** Physical ExpressLRS (`ELRS`) 2.4 GHz / 915 MHz transmitter talking directly to the flight controller, bypassing the companion computer.

### Priority Tiers (Rust Command Arbiter)
| Tier | Source / Role | Authority & Preemption |
| :--- | :--- | :--- |
| **Tier 0** | Physical ELRS RC / Kill Switch | Instant motor cutoff, emergency land, raw stick takeover; preempts everything unconditionally. |
| **Tier 1** | Flight Controller Failsafes | Low-battery RTH, thermal/vibration abort, geofence; yields only to Tier 0. |
| **Tier 2** | Primary Operator / Admin GCS | Full mission override and lower-tier lock; preempts Tiers 3–4 immediately. |
| **Tier 3** | Secondary Operator GCS | Runs missions when idle or requests redirect (subject to Strict Lock vs. Soft Override / Co-Op mode). |
| **Tier 4** | Smart Home / Automation | Triggers default recon routines (e.g., Home Assistant / Argos); yields to any human operator. |
| **Tier 5** | Feed Only (Observer) | Read-only streams; zero command authority. |

*Every command carries `{ sender_id, priority, command, timestamp }`, and state transitions broadcast `MISSION_OVERRIDDEN` audit events to all connected clients. Multi-GCS hub-and-spoke Deployment Profiles (Portable/Ad-Hoc, Persistent Base-Station, Hybrid Handoff) are tracked for upcoming design refinement.*

---

## Modular Airframe Progression

| Phase | Airframe | Structural Highlights |
| :--- | :--- | :--- |
| **Phase 1: Prototyping Mule** | Folded Double-Wall Corrugated Cardboard (`BC-flute`) | Hollow closed box-beam arms (`~25–30 × 20–25 mm`) with lengthwise flutes, internal bulkhead ribs every `40–50 mm`, gusseted double-deck center hub, 3D-printed motor backing/spreader plates, sealed edges, and PETG/EPP prop guards. |
| **Phase 2: Endurance Lifter** | 3D-Printed Hub + Carbon Fiber Booms | PETG/ABS/ASA central hub with integrated wire routing and `16 mm` roll-wrapped carbon-fiber tubes via pinch clamps supporting `5"`, `7"`, or `10"` props. Accepts the Phase 1 carrier sled via four retainers and one power tap. |

---

## Godot 4.8 Simulator & Software Stack

- **Digital Twin + SITL Bridge:** Godot 4.8 (`Forward Plus`, `Jolt Physics`) simulates rigid-body flight dynamics, collisions, lighting, and residential geometry, exchanging kinematic state and `400 Hz` motor PWM/DShot outputs over UDP/JSON with headless Docker ArduPilot/PX4 SITL.
- **Synthetic Sensors:**
  - **RGB + Metric Depth:** `SubViewport` + `DEPTH_TEXTURE` shader matching RealSense / OAK-D specs.
  - **360° Planar LiDAR:** Simultaneous `RayCast3D` ring with synthetic Gaussian noise.
  - **Optical Flow & Downward ToF:** Belly `RayCast3D` range + ground-plane velocity vectors.
  - **Toggleable GPS Emulator:** Programmatic signal degradation / GPS-denied switching.
- **Reactive & Edge CV Pipeline:** Sub-`20 ms` VFH+ obstacle avoidance on 2D LiDAR, `30–60 FPS` INT8 YOLOv8n / Depth Anything V2 Small perception, and high-level exploration state machine / VLA policy.
- **Parametric Airframe & 1 km Payload Trade-Study Solver:**
  - Component/module configs stored as Godot `.tres` resources or JSON (including virtual `eeprom_manifest` dictionaries) swappable live via an interactive **Modular Bay HUD**.
  - Live checks for **`≥ 2:1` Thrust-to-Weight**, **1 km range with 80% usable LiPo + 25–30% reserve**, and **cantilever arm deflection (`< 3–5 mm`, Safety Factor `> 1.5`)**.
  - Sweeps payload mass in `25 g` increments to report the first active bottleneck (Thrust, Battery/Range, or Structural) and exports approved cardboard folds as 2D SVG/DXF cut/score flat patterns.

---

## Development Roadmap

| Phase | Designation | Key Deliverables | Gate Criteria |
| :--- | :--- | :--- | :--- |
| **Phase 0** | Tooling & Setup | Godot 4.8 sim configured; Docker SITL operational; MCP toolchain active; Git repos initialized. | SITL communication confirmed over UDP bridge. |
| **Phase 1** | Design & Procurement | Carrier sled CAD; Phase 1 cardboard cutout templates; BoM ordered & inventoried. | Carrier sled geometry validated against sensor footprints. |
| **Phase 2** | Simulator Core | Multi-room residential house scene; synthetic sensors (depth, LiDAR, flow); click-to-move nav. | Virtual drone completes multi-room track without collisions. |
| **Phase 3** | Autonomy Stack | MAVLink/ROS 2 bridge; 2D/3D SLAM; frontier exploration; local `.mcap` logging. | Automated virtual recon and return-to-origin in simulation. |
| **Phase 4** | Cardboard Hardware | Cardboard mule fabricated; motor mounts & carrier sled wired; bench smoke test. | Motors respond accurately to RC/MAVLink manual commands. |
| **Phase 5** | Hover Verification | Tethered hover; PID tuning; optical flow + ToF position-hold; safety switch checks. | Stable untethered hover `> 60 s` without drift. |
| **Phase 6** | Milestone 1 Recon | GPS-denied basement launch; autonomous exploration; online/offline mapping; origin landing. | Full automated house recon mission and valid point cloud. |
| **Phase 7** | Airframe Scale-Up | PETG/carbon-tube assembly; sled migration; gain adaptation; outdoor payload tests. | High-speed outdoor hover and path-following with payload. |

---

## Initial Bill of Materials (BoM)

| Category | Candidate Hardware | Approx. Cost | Status |
| :--- | :--- | :--- | :--- |
| **Flight Controller** | CORVON H743 *(open-source Matek H743-Slim design)* | $40 – $85 | Ordered |
| **Companion Computer** | Raspberry Pi 5 + Hailo-8L AI HAT *(prototyping mule only — long-term target is a smaller/cheaper SoM or custom compute board + stripped Linux)* | $150 – $249 | Ordered (Dev Mule) |
| **Depth / RGB Camera** | OAK-D Lite *or* Intel RealSense D435i | $150 – $325 | To Order |
| **360° 2D LiDAR** | RPLIDAR A1 / C1 | $60 – $100 | To Order |
| **Optical Flow & ToF** | Matek 3901-L0X / MicoAir MTF-01 | $25 – $40 | To Order |
| **GPS / Compass** | Matek M10Q-5883 | $30 | To Order |
| **Motors & ESC** | 4× 2207 Brushless Motors + 4-in-1 45A ESC | $90 – $130 | To Order |
| **Props & Guards** | 5" 3-blade props + 3D-printed ducts | $15 – $25 | Fabricate |
| **Battery** | 4S 1500–2200 mAh LiPo (XT60) | $25 – $40 | To Order |
| **Radio / Safety Link** | ExpressLRS (ELRS) 2.4 GHz / 915 MHz RX | $15 – $20 | To Order |
| **Storage** | 256 GB High-Endurance MicroSD / NVMe | $25 – $50 | To Order |
| **Frame Mechanics** | Double-wall cardboard, standoffs, 3D mounts | $15 – $30 | Fabricate |

---

## Open Questions & Key Risks

- **Long-Term Compute & OS Architecture:** Raspberry Pi 5 + Hailo-8L AI HAT is strictly an initial prototyping stack. Long-term goal is migrating to either a cheaper, lighter, smaller embedded compute module or designing our own custom compute board (eliminating unused consumer I/O and integrating drone power/sensor buses directly) paired with a custom, stripped-down, real-time-optimized Linux image (e.g., Buildroot / Yocto).
- **Hover Endurance:** Confirm 4S LiPo budget sustains 4× 2207 motors + companion compute + LiDAR + stereo depth for `≥ 6–8 min` hover.
- **Low-Light Indoor Vision:** Evaluate auxiliary IR emitters or LED floods for dark basements so optical flow and stereo depth do not diverge.
- **Multi-Floor / Vertical Transitions:** Decide whether Milestone 1 stays on a fixed 2D height plane per room or tackles stairwell 3D costmaps and downwash.
- **Cardboard Fatigue:** Measure vibration/humidity creep and arm deflection limits under rapid maneuvers.
- **Offline `.mcap` Sync:** Automated home-Wi-Fi `rsync` vs. removable high-speed media / charging-dock relay.
- **Hardware Watchdog:** Ensure lost comms, CPU stalls, or position divergence cleanly hand off to ELRS hardware kill switch.
- **Multi-GCS Deployment Profiles:** Finalize discovery (mDNS / static IP / Zenoh), lease timeouts, lost-link fallback behavior, and token scaling.

---

## Local Setup & Approved Godot Addons

### Prerequisites
- **Godot Engine:** `4.8` (Forward Plus renderer, Jolt Physics)
- **Node.js:** `>= 18.0.0` (required only if using the Godot Antigravity MCP addon)

### Approved Addons (`addons/` is gitignored)

The `addons/` directory is intentionally excluded from Git via `.gitignore` to keep third-party plugin code out of version control. Install approved addons locally after cloning this repository.

#### 1. Godot Antigravity MCP (`v3.2.1`)
- **Repository:** https://github.com/kmaksuut/godot-antigravity-mcp
- **Purpose:** Real-time WebSocket (`ws://127.0.0.1:6572`) and HTTP fallback (`127.0.0.1:6571`) bridge connecting the live Godot 4 Editor and runtime playtests to Antigravity.

**Installation:**
1. Download or clone `godot-antigravity-mcp` (`v3.2.1`) and place `addons/godot_antigravity_mcp/` inside this project's `addons/` directory. *(If extracted into a nested folder, verify the enabled plugin path in `project.godot` matches.)*
2. Open the project in Godot 4.8.
3. Enable **Godot Antigravity MCP** under **Project → Project Settings → Plugins**.
4. Confirm the `GodotAntigravityRuntime` autoload is active under **Project → Project Settings → Globals → Autoload**.

**Antigravity MCP Configuration** (`~/.gemini/config/plugins/godot-antigravity-mcp/mcp_config.json` or `~/.gemini/config/mcp_config.json`):

```json
{
  "mcpServers": {
    "godot": {
      "command": "/path/to/node",
      "args": [
        "/path/to/step-sister/addons/godot_antigravity_mcp/server/godot-antigravity-mcp.mjs"
      ],
      "env": {
        "GODOT_BRIDGE_HOST": "127.0.0.1",
        "GODOT_BRIDGE_PORT": "6571",
        "GODOT_BRIDGE_WS_PORT": "6572",
        "GODOT_PATH": "/path/to/godot"
      }
    }
  }
}
```

> **Notes:**
> - Use a short server key (`"godot"`) to stay within Antigravity's 64-character MCP tool name limit.
> - Use absolute paths for `command` and `GODOT_PATH` so background services (e.g., `agy remote-control serve`) resolve Node and Godot without interactive shell profiles.
> - Verify connectivity by running `godot_status` with the Editor open and checking `"ws_connected": true` and `"reachable": true`.

#### Adding New Approved Addons
1. Install and test locally inside `addons/` (untracked by Git).
2. Document its name, pinned version/commit, source URL, and setup steps in this section before committing dependent scenes or scripts.
