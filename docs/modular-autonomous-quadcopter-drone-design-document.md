# **Modular Autonomous Quadcopter Drone — Design Document**

System Architecture, Simulation, and Hardware Implementation Plan for GPS-Denied Exploration

## **1\. Project Overview & Goals**

This document specifies the engineering architecture for an autonomous, scalable, and modular quadcopter platform engineered for GPS-denied reconnaissance, rapid indoor mapping, and computational vision tasks. The platform isolates mission compute from low-level dynamics, decoupling airframe sizing from software execution.

* **Scalable Physical Architecture:** Development begins with a rapid-prototyping, low-inertia corrugated cardboard mule to iterate dynamics and software safely before migrating to an endurance carbon-fiber payload frame.  
* **Universal "Brain" Carrier Sled:** A self-contained, vibration-isolated compute pack (flight controller, companion computer, power distribution, and primary sensors) capable of being transplanted between airframes with zero software reconfiguration.  
* **Modular Payload Bay:** Standardized quick-release rails and connectors providing plug-and-play modularity for RGB/stereo depth sensors, 2D/3D planar LiDAR, ToF altimetry, optical flow, and RTK GPS modules.  
* **Multi-Modal Operation:** Dynamic runtime switching between operator manual click-to-move, pre-compiled waypoint paths, and non-deterministic autonomous exploration.  
* **Zero-Infrastructure Autonomy:** High-assurance navigation without external radio links, base stations, or global navigation satellites using visual-inertial odometry (VIO), laser scan matching, and onboard spatial decision trees.  
* **Simulation-First Lifecycle:** Total pre-flight validation via Godot 4 digital twins communicating with firmware Software-in-the-Loop (SITL) prior to bench or flight tests.

## **2\. Milestone 1: Autonomous House Recon (GPS-Denied)**

The baseline operational milestone consists of an automated multi-room exploration mission starting from an unmapped, enclosed subterranean environment (e.g., an unfinished residential basement).

### **Mission Specification**

The drone is placed on a level surface in an unlit or partially lit subterranean basement with zero prior topological or spatial knowledge. A high-level command is dispatched via an onboard button or local web trigger. The platform must execute an autonomous takeoff, anchor its local coordinate frame at \$(0,0,0)\$ with the compass/IMU-aligned yaw heading, clear obstacles, systematically map contiguous traversable rooms, track vertical elevations (staircases, thresholds), and execute an optimal return-to-origin path before landing safely at \$(0,0,0)\$.

### **Core Autonomy & SLAM Pipeline**

* **Local Odometry Anchor:** Fusion of high-frequency IMU linear accelerations with downward optical flow velocity vectors and Time-of-Flight (ToF) ground distance to establish a reliable local state estimate \$(\\pm 2\\text{ cm error drift budget})\$.  
* **Spatial Mapping:** A planar 360° LiDAR generates 2D occupancy slices while a forward-facing stereo depth camera projects dense 3D point cloud frustums. These are integrated into an incremental, real-time spatial voxel structure (e.g., OctoMap or local 3D costmaps).  
* **Exploration Planner:** A frontier-exploration algorithm identifies boundaries between known free space and unmapped voxels, filtering clusters by platform transit clearance. The mission executive continually evaluates path cost, choosing frontiers based on an information-gain heuristic.  
* **Trajectory Generation & Return:** Dynamic trajectory replanning with minimum-snap profiles guarantees continuous obstacle clearance. When no accessible frontiers remain within the floor plan, the path executive executes a standard \$A^\*\$ or Jump Point Search back through known free space to \$(0,0,0)\$.

### **Dual-Mode Mapping Data Engine**

* **Online Mode (Connected):** Streams a downsampled 2D occupancy grid, target path vectors, and compressed H.264 camera frames via local Wi-Fi to a ground control station running Rviz or Foxglove Studio.  
* **Offline Mode (Disconnected):** When operating outside radio coverage, all ROS 2 telemetry topics, synchronized raw images, point clouds, and raw IMU bags are streamed to local high-speed NVMe/UHS-I storage in standardized MCAP container format. Upon mission completion or link restoration, the full-fidelity session is processed offline using graph-based SLAM (RTAB-Map/Cartographer) for dense 3D textured mesh and architectural 2D CAD export.

## **3\. System Architecture (Split-Brain Design)**

The system enforces a strict division of responsibilities: mission autonomy runs independently from aerodynamic stabilization, protecting fundamental flight stability from high-level operating system contention.

### **Layer 1: Low-Level Flight Controller (ArduPilot / PX4)**

* **Hardware Target:** STM32H7 or STM32F4 microcontroller with integrated dual/triple low-noise IMUs, barometer, and dedicated hardware timers.  
* **Operational Duties:** Executes low-latency attitude control, rate loops (\$\>1\\text{ kHz}\$ inner loops, \$400\\text{ Hz}\$ dynamic motor mixer, DShot600), hardware battery failsafes, low-level optical flow velocity integrations, and hardware-managed geofence disarms.  
* **Airframe Portability:** Transitioning from the indoor test mule to an industrial carbon-fiber lifter requires updating vehicle parameters (PID gains, mass properties, motor spacing) without code changes.

### **Layer 2: High-Level Companion Computer (Linux / ROS 2\)**

* **Operating System:** Ubuntu 24.04 LTS (real-time PREEMPT\_RT patched kernel) with ROS 2 Jazzy Jalisco or custom zero-copy Python/C++ microservices.  
* **Operational Duties:** Manages high-bandwidth computational workloads: local visual-inertial odometry (VIO), laser-scan matching, OctoMap construction, frontier path selection, edge neural inference, and network connectivity.  
* **Interface Protocol:** Bidirectional high-speed serial (UART @ 921,600 baud) or direct internal USB-CDC interface carrying MAVLink protocols via Micro-XRCE-DDS or MAVROS/pymavlink.

### **Modular Sensor Bay Interface**

The platform establishes an open physical and electrical footprint using standard quick-release dovetail brackets and unified interconnects:

* **Electrical Connections:** Molex Picoblade or JST-GH locking harnesses carrying regulated \$5\\text{V}/12\\text{V}\$ power, alongside USB 3.0 Type-C or breakout SPI/I2C connections.  
* **Vibration Isolation:** The core sensor pack sits atop an elastomer-damped sled (30-40 Shore A silicone bobbins) mechanically isolating high-frequency motor harmonics from the IMU, LiDAR mirrors, and camera lenses.

### **Standard Class Baselines & Calibration / Payload-Adaptation Workflow**

* **Core Principle (Unifying Airframe & Payload Variation):** Treat both arm-length/motor variation within an airframe class and variable attached payloads as the same control problem—shifts in effective mass, moment of inertia, and thrust ratio relative to a known baseline. Pair static class baseline profiles (for a safe first liftoff and accurate motor mixing) with a short onboard calibration/adaptation flight (to measure real-world dynamics and battery draw).  
* **Layer 1 — Standard "Class" Baseline Profiles (Airframe ID EEPROM / Config):** Instead of bespoke hand-tuned files for every millimeter of arm length, maintain 3–4 broad class baselines (e.g., `Class-A: 3" Indoor`, `Class-B: 5" Recon`, `Class-C: 7–10" Payload Lifter`). Each class profile specifies:  
  * **Frame Geometry & Layout:** Symmetric X vs. Deadcat/H-frame so the motor mixer avoids pitch/roll/yaw cross-coupling.  
  * **Conservative Starting Gains:** Slightly soft rate PIDs (`ATC_RAT_*`) and safe max-current/battery limits so the first 2 seconds of liftoff are stable rather than twitchy.  
  * **Estimated Hover Throttle (**`MOT_THST_HOVER`**):** Set conservatively at the lower end of the expected weight range (ArduPilot continuously adapts this during non-manual flight modes).  
* **Layer 2 — Shared Calibration & Payload-Adaptation Flow:**  
  * **1\. Liftoff Balance Check (2–3 s Hover):** Sample individual motor outputs and battery voltage sag. Flag excessive left/right or front/back motor spread (off-center CG) before committing to a mission, and log real-world watt-per-kg hover draw to feed back into the Godot 1 km range solver.  
  * **2\. Gain Tuning (**`AUTOTUNE`**):** On-demand automated pulse test measuring actual roll, pitch, and yaw angular acceleration to solve for the lumped control effectiveness ratio `(Thrust × Arm Length) / Inertia`. Uses ArduPilot `AUTOTUNE_AXES` with `AUTOTUNE_GMBK` (default 25% backoff margin) and `AUTOTUNE_AGGR` (`0.05–0.10` for flexible frames or heavy payloads) to update `ATC_RAT_*` / `ATC_ANG_*`.  
  * **3\. Operational Workflow Constraint:** Because mid-mission live PID rewriting isn't typically supported in ArduPilot (usually requires disarm/rearm or saving `AUTOTUNE` on disarm), the standard workflow is: *attach airframe or payload → run 2–3 s hover/balance check → fly on the conservative class profile (if within \~±20% weight) or run an on-demand `AUTOTUNE` pass before starting the mission.*  
* **What Must Stay Static vs. What Is Calibratable:**  
  * ***Static (Profile/EEPROM):*** Layout symmetry (X vs. Deadcat), ESC/battery current safety limits, safe initial PIDs for the first 2 seconds, and exact physical dimensions for the Godot digital twin.  
  * ***Calibratable (Flight Check):*** Effective hover throttle, real battery sag/internal resistance, CG motor-output asymmetry, and lumped control effectiveness / PID gains within \~±20–30% of the class baseline.

## **4\. Modular Airframe Progression**

Development progresses across two physical tiers, prioritizing cost-effective validation before deploying expensive composite materials.

### **Phase 1: Corrugated Cardboard Mule (Bench & Indoor Hover Testing)**

* **Structural Design:** Symmetrical X-frame laser-cut or precision-cut from heavy-duty double-wall corrugated cardboard (\$BC\\text{-flute}\$) or laminated architectural foam-core. Structural rigidity is maintained through orthogonal interlocking vertical spars.  
* **Motor & Stress Points:** Additive manufactured (PLA/PETG) motor anchor plates distributed over the frame extremities sandwich the corrugated matrix, preventing torsional deformation during motor spin-up. Outer flutes are protected using cyanoacrylate resin impregnation.  
* **Bumper Architecture:** Fully enclosing 3D-printed lightweight PETG ducts or EPP foam rings protecting high-speed propeller margins during close-proximity doorframe exploration.

#### **Folded Cardboard Monocoque, Support Ribs & Fabrication**

* **Closed Box-Beam Arms:** Score the inner liner only (leaving the outer kraft paper skin intact) and fold into a hollow square or rectangular tube (\~25–30 mm wide × 20–25 mm tall), overlapping a glue/tape tab. A closed box section provides dramatically higher bending and torsional stiffness than flat laminated sheets.  
* **Flute Orientation:** Always align cardboard flutes lengthwise along the arm span (hub to motor) so internal corrugations act as miniature vertical web spars resisting bending.  
* **Internal Bulkhead Ribs (Anti-Crushing):** Insert cross-section bulkhead discs/squares every \~40–50 mm inside each hollow arm, plus directly beneath the motor mount and center hub clamp to prevent wall buckling under bolt tension or hard landings.  
* **Gusseted Center Hub:** Fold the center hub into an octagonal or square double-deck sandwich with diagonal gusset tabs tying arm side walls into the hub body.  
* **Scoring & Fabrication:** Use half-cut scoring (A-fold/B-fold V-groove equal to board thickness) on the inner liner for crisp 90° corners with no spring-back.  
* **Motor Mount Interface:** Pair a small flat 3D-printed motor backing plate with 4 wide-flange M3 bolts and a bottom spreader plate compressing an internal cardboard bulkhead block rather than hollow flutes.  
* **Moisture & Edge Sealing:** Seal edges and folds with CA glue, PVA/wood glue, or fiberglass-reinforced packing tape to prevent humidity softening and vibration delamination.

### **Phase 2: Scalable 3D-Printed & Carbon-Tube Airframe**

* **Hub Construction:** Central load-bearing structure constructed from additive PETG, ABS, or ASA filament, incorporating internal wire routing, power distribution, and captive hardware channels.  
* **Structural Booms:** Rigid 16 mm roll-wrapped carbon fiber tubes secured via pinch-clamp collars, supporting varying arm lengths for \$5\\text{''}\$, \$7\\text{''}\$, or \$10\\text{''}\$ prop sizes.  
* **Transplantability:** The Phase 1 universal carrier sled transfers to the Phase 2 central hub using four mechanical retainers and one main power tap.

## **5\. Godot 4 Simulator & Software Stack**

### **Digital Twin Architecture**

Physical testing is preceded by a digital twin environment developed in Godot 4, bridging to an ArduPilot Software-In-The-Loop (SITL) container running headless under Docker on Linux.

* **Simulation Loop:** Godot 4 handles the rigid body physics, collision meshes, dynamic lighting, and multi-room residential geometry.  
* **Bridge Communication:** Vehicle kinematic state (linear/angular velocities, attitude, collisions) is published over a bidirectional UDP/JSON loop to the ArduPilot SITL binary. ArduPilot calculates flight stabilization and returns exact motor PWM/DShot values at \$400\\text{ Hz}\$ to drive the simulated quadcopter model.

### **Sensor Simulation Implementations**

* **RGB & Depth Vision:** Implemented via Godot `SubViewport` nodes utilizing depth-buffer shader passes (`DEPTH_TEXTURE`) to generate per-pixel metric depth arrays matching RealSense/OAK-D specs.  
* **LiDAR Profiling:** 360-degree planar scanning created through an array of Godot `RayCast3D` nodes evaluated simultaneously, with synthetic Gaussian noise profiles applied to range returns.  
* **Optical Flow & Downward ToF:** Vertical belly-mounted `RayCast3D` determining true metric distance to floor models, paired with ground-plane relative motion vectors.  
* **GPS Emulation:** Synthetic GPS metadata injector with programmatic toggle to emulate sudden signal degradation or total signal denial.

### **Onboard Computer Vision & Edge AI Pipeline**

* **Reactive Navigation Layer (\$\<20\\text{ ms}\$ latency):** Local directional vector fields and Vector Field Histogram (VFH+) computations running directly on high-speed 2D LiDAR readings to prevent imminent collisions.  
* **Perception Layer (\$30\\text{--}60\\text{ FPS}\$):** Low-overhead object detection and segmentation running INT8-quantized YOLOv8n or lightweight monocular depth estimation (Depth Anything V2 Small) using NPU edge runtimes.  
* **High-Level Autonomy:** A compact, instruction-tuned state machine or local Vision-Language-Action (VLA) policy processing Godot-trained exploration workflows.  
* **Development Automation:** Bi-directional tool orchestrator utilizing the Godot Antigravity MCP plugin, enabling real-time telemetry inspection, scenario reloading, and test execution directly via natural system directives.

### **Parametric Airframe Design & 1 km Payload Trade-Study Solver**

* **Component Config Swapper:** Store batteries, motor/prop combos, frame materials (flat sheet, open C-channel, triangular truss, hollow box-beam), and sensor pods as Godot Resource (.tres) or JSON configs. Toggling a part updates arm span geometry, RigidBody3D mass properties, and HUD telemetry live.  
* **Mass Budget & Thrust-to-Weight (T/W) Gate:** Sum frame, motors/ESC, battery, compute/sensors, and payload. Enforce \>= 2:1 T/W ratio for maneuvering margin and auto-calculate minimum diagonal arm span from propeller diameter D and tip clearance c (\~15 mm): F \= sqrt(2) \* (D \+ c).  
* **Energy & Range Model (1 km Constraint):** Compute usable battery energy with an \~80% LiPo discharge buffer (E\_usable \= Ah \* V \* 0.80), total cruise power (propulsion \+ \~15–25 W constant avionics draw), and range \= flight\_time \* cruise\_speed. At \~5 m/s cruise, a 1 km one-way flight takes \~3.3 min (\~6.7 min round-trip; \~9–10 min target with 25–30% wind/avoidance reserve).  
* **Cantilever Arm Deflection & Safety Factor:** Model each arm as a clamped cantilever beam using cardboard effective Young's modulus (E), area moment of inertia (I) computed from the chosen cross-section and rib spacing, and arm length (L): tip deflection v \= (P \* L^3) / (3 \* E \* I). Enforce Safety Factor \> 1.5 and cap max tip deflection (\<3–5 mm) to prevent PID oscillation.  
* **Max Payload Solver:** Sweep payload mass upward in 25 g increments until hitting the first bottleneck—Thrust Limit (\<2:1 T/W), Battery/Range Limit (\<1 km with reserve), or Structural Limit (deflection/buckling)—and report the active limiting factor in the simulator HUD.  
* **Printable Flat-Pattern Export:** Utility script exporting approved folded arm/rib designs as 2D SVG/DXF unfolded templates (solid lines \= through-cut, dashed lines \= inner-liner score, rib slot markings) ready for printing or cutting.

## **6\. Suggested Roadmap (End-to-End to Milestone 1\)**

| Phase | Designation | Key Technical Deliverables | Gate Criteria |
| :---- | :---- | :---- | :---- |
| **Phase 0** | Tooling & Setup | Godot 4 simulation engine configured; ArduPilot Docker SITL operational; MCP toolchain active; Git source repos initialized. | SITL communication confirmed via UDP bridge. |
| **Phase 1** | Design & Procurement | CAD models for universal carrier sled; Phase 1 cardboard cutout layouts; BoM parts ordered and inventoried. | Carrier sled geometry validated against sensor footprints. |
| **Phase 2** | Simulator Core | Procedural multi-room residential house scene; synthetic sensor models (depth, LiDAR, flow); click-to-move navigation. | Virtual drone completes multi-room track without collisions. |
| **Phase 3** | Autonomy Stack | MAVLink/ROS 2 bridge; 2D/3D SLAM integration; frontier-exploration algorithm; local MCAP logging nodes. | Automated virtual recon and return-to-base in simulation. |
| **Phase 4** | Cardboard Hardware | Cardboard mule cut; motor mounts fitted; carrier sled built and wired; power-on bench smoke testing. | Motors respond correctly to RC/MAVLink manual commands. |
| **Phase 5** | Hover Verification | Tethered bench hover; PID rate adjustments; optical flow \+ ToF position-hold tuning; safety switch validation. | Stable untethered hover maintained for \$\>60\\text{ s}\$ without drift. |
| **Phase 6** | Milestone 1 Recon | GPS-denied autonomous launch in basement; full dynamic frontier exploration; offline/online mapping; landing at origin. | Successful automated house recon mission and valid point cloud. |
| **Phase 7** | Airframe Scale-Up | Assembly of PETG/carbon tube frame; migration of sled; motor/battery gain adjustments; external payload tests. | High-speed exterior hover and path-following with payload. |

## **7\. Initial Bill of Materials (BoM)**

| Category | Component / Model | Purpose | Approx. Cost | Status |
| :---- | :---- | :---- | :---- | :---- |
| Flight Controller | SpeedyBee F405 V4 / Matek H743-Slim | Low-level rate loops, sensor fusion, motor mixing | \$40 – \$85 | To Order |
| Companion Computer | Raspberry Pi 5 (8GB) \+ Hailo-8L AI Kit *OR* Jetson Orin Nano Super | ROS 2, VIO, local costmaps, SLAM, edge inference | \$150 – \$249 | To Order |
| Depth / RGB Camera | OAK-D Lite *OR* Intel RealSense D435i | Stereo metric depth mapping, forward obstacle avoidance | \$150 – \$325 | To Order |
| 360° 2D LiDAR | RPLIDAR A1 / C1 | Rapid 2D planar scan matching and continuous SLAM | \$60 – \$100 | To Order |
| Optical Flow & ToF | Matek 3901-L0X / MicoAir MTF-01 | Low-altitude position lock and indoor speed metrics | \$25 – \$40 | To Order |
| GPS / Compass | Matek M10Q-5883 | Global heading reference, open-field position lock | \$30 | To Order |
| Motors & ESC | 4x 2207 Brushless Motors \+ 4-in-1 45A ESC | Phase 1 dynamic propulsion system | \$90 – \$130 | To Order |
| Propellers & Guards | 5-inch 3-blade props \+ 3D-printed ducts | Aerodynamic thrust with wall-strike protection | \$15 – \$25 | Fabricate |
| Battery Unit | 4S 1500–2200mAh LiPo (XT60) | High-discharge system power supply | \$25 – \$40 | To Order |
| Radio / Safety Link | ExpressLRS (ELRS) 2.4GHz / 915MHz RX | Zero-latency emergency pilot override and kill switch | \$15 – \$20 | To Order |
| Solid-State Storage | 256GB High-Endurance MicroSD / NVMe | Local high-bandwidth MCAP and video bag recording | \$25 – \$50 | To Order |
| Frame Mechanics | Double-wall cardboard, standoffs, 3D mounts | Rapid-prototyping structural chassis and sled | \$15 – \$30 | Fabricate |

## **8\. Open Questions & Risks to Resolve**

* **Compute Selection Tradeoffs:** Evaluate Raspberry Pi 5 (8GB) paired with a Hailo-8L M.2 accelerator (superior power/thermal profile, lightweight, simplified packaging) versus the Nvidia Jetson Orin Nano Super (unified GPU memory, superior native TensorRT performance for VLMs, higher idle power draw and weight).  
* **Hover Endurance & Power Demands:** The Phase 1 4S LiPo power bus must supply four 2207 motors in ground effect alongside an active companion computer, spinning LiDAR, and stereo depth cameras. Power model profiles must confirm whether achievable hover time exceeds target mission profiles (\$6\\text{ to }8\\text{ minutes minimum}\$).  
* **Degraded-Visual Indoor Lighting:** Basements and interior utility rooms frequently lack ambient illumination. Determine whether onboard optical flow and stereo cameras require auxiliary infrared (IR) emitters or high-efficiency LED flood illumination to avoid odometry divergence.  
* **Vertical Dimension Management:** Address whether Phase 1 autonomy should restrict operations to a 2D height plane (fixed clearance altitude per room) or incorporate full stairwell exploration, which introduces complex multi-floor costmap architectures and vertical downwash hazards.  
* **Cardboard Structural Fatigue:** Assess long-term frame structural integrity when subjected to dynamic motor vibrations, ducted propeller backpressures, and ambient humidity. Determine the failure point where motor arms may flex out of thrust alignment during high-acceleration maneuvers.  
* **Offline Bag Offloading Architecture:** Define the optimal data synchronization mechanism post-mission: configure automated ROS 2 MCAP background rsync triggers on home Wi-Fi discovery, or standardize on a physically removable high-speed external memory interface.  
* **Safety Protocols:** Implement a fail-safe software watchdog architecture, ensuring that lost communications, CPU thread stalls, or out-of-bounds position variances trigger an immediate low-level hardware kill switch managed via direct ExpressLRS radio interrupts.

## **9\. Design Theory: Universal Plug-and-Play Module Ecosystem (Self-Describing Hardware & Mission Profiles)**

### **Core Philosophy — Hardware Self-Identification (ID EEPROM Architecture)**

To support seamless rapid reconfiguration across airframes and operational missions, the platform adopts an open, self-describing modular bay standard. Every plug-in module—spanning navigation, communications, sensing, and autonomous power/docking (GPS/RTK, RC override receiver, jam-proof fiber-optic tether, planar LiDAR, depth camera, or wireless inductive charging dock)—incorporates a lightweight onboard non-volatile memory chip (e.g., I2C EEPROM such as AT24C32 or AT24CS01, weighing \<0.1 g, or internal micro-controller flash).  
This hardware self-identification paradigm prevents companion computer bloat by eliminating hardcoded configurations and fragile manual calibration routines for every conceivable peripheral. On system boot, the companion computer runs a Hardware Discovery Daemon that enumerates all bay interfaces via an I2C discovery bus, extracts each peripheral's serialized JSON/YAML manifest, and dynamically instantiates only the matching ROS 2 composable nodes, transforms, and mission policies.

### **Standardized Module Descriptor Schema**

* **module\_type:** Identifies the functional domain and profile (e.g., `"gps_rtk"`, `"rc_elrs"`, `"fiber_tether"`, `"lidar_360"`, `"depth_cam"`, `"wireless_charger_dock"`, `"spotlight_ir"`).  
* **protocol:** Defines the data communication layer (e.g., `"uart_ubx"`, `"crsf"`, `"ethernet_udp"`, `"usb_cdc"`, `"i2c_power"`).  
* **mass\_g & power\_draw\_w:** Calibrated mass and peak/nominal power consumption parameters automatically dispatched to the low-level flight controller for dynamic Center-of-Gravity (CoG) and motor mixer updates, as well as the Godot simulator's 1 km payload trade-study solver.  
* **calibration\_offsets:** Exact mounting translation `(dx, dy, dz)` and orientation matrices relative to the universal carrier sled origin, guaranteeing sub-millimeter TF transforms and flawless EKF/SLAM sensor alignment across module swaps.  
* **driver\_profile:** Specifies serial baud rates, ROS 2 composable container packages (pluginlib targets), topic remappings, and YAML parameter overlays.

### **Standardized Physical & Electrical Bay Bus**

All physical payload bays feature a standardized 8-pin unified interface connector paired with keyed quick-release dovetail rails:

| Pin(s) | Signal | Purpose |
| :---- | :---- | :---- |
| **1–2** | 5V / 12V \+ GND | Regulated clean DC power rail delivering up to 3A for active sensors or transceivers. |
| **3–4** | I2C\_SDA \+ I2C\_SCL | Dedicated ID/Discovery bus queried at boot by the Hardware Discovery Daemon to read module EEPROMs. |
| **5–6** | UART\_TX/RX (or CAN\_H/L) | High-speed telemetry and data transport (MAVLink, CRSF, UBX GPS packets, or CAN bus frames). |
| **7–8** | GPIO\_DET \+ Optional ETH | Active-low module insertion interrupt pin plus optional high-speed differential Ethernet lines (for fiber-optic links). |

### **Universal Application Across All Plugins (Control, Comms, Sensors & Power)**

* **Control & Comms Modules:** Hot-swappable radio links including low-latency manual overrides (`rc_elrs`), high-precision RTK satellite positioning (`gps_rtk`), and jam-proof spooling micro-tether transceivers (`fiber_tether`). The fiber transceiver converts optical Ethernet frames to local IP, unlocking RF-silent, unjammable multi-gigabit video and full-fidelity telemetry transmission across high-threat or electronically jammed spaces.  
* **Sensor Modules:** Standardized quick-attach payload mounts for stereo depth cameras, 360° planar LiDARs, downward optical flow/ToF sensors, and specialized night-vision/IR matrix illumination pods.  
* **Power & Autonomous Docking Module:** A belly-mounted wireless inductive charging receiver coil (`wireless_charger_dock`). The manifest advertises `charging_dock_capability`, inductive receiver coil alignment offsets, and specialized precision-landing behavioral routines.

### **Reference Use Case: Home Surveillance & Autonomous Redocking**

A practical implementation of the universal ecosystem is persistent autonomous residential monitoring:

* **Scenario:** The drone rests indefinitely docked upon an indoor inductive charging pad in an unfinished basement or garage. At 02:00, an external acoustic anomaly or smart home security trigger (e.g., via Home Assistant or Argos integration) issues a priority mission command: *"I heard a sound in the back yard."*  
* **1\. Wake & Launch:** The platform disengages charging circuitry, performs self-diagnostics, activates auxiliary IR illumination and stereo depth vision, and executes a smooth vertical takeoff from the pad.  
* **2\. Autonomous Transit:** Using local VIO and LiDAR obstacle avoidance, the drone exits the home portal or basement aperture, transits out to the rear perimeter using hybrid SLAM/GPS-RTK waypoints, and scans the target perimeter.  
* **3\. Live Broadcast:** Edge neural models run person/intruder classification while low-latency H.264 video streams over local Wi-Fi or tether directly to the resident's mobile dashboard.  
* **4\. End Mission & Redock:** Upon clearance or operator command, the drone returns along known free-space trajectories to the charging bay, aligns downward vision with the dock's fiducial/IR marker, touches down smoothly, verifies inductive handshake telemetry over I2C, and returns to low-power standby.

### **Godot 4 Simulator Integration**

* **Virtual Manifest Modeling:** Every simulated modular component is backed by a Godot Resource (`.tres`) or JSON file carrying a simulated `eeprom_manifest` dictionary containing mass, power consumption, spatial transform offsets, control modes, and docking flags.  
* **Interactive Modular Bay HUD:** The Godot GUI provides an interactive "Modular Bay" selector that allows developers to dynamically attach or swap control, sensor, and docking modules in real time. The engine automatically emulates the boot-time EEPROM discovery daemon, updates the parametric 1 km payload trade-study solver live, and validates end-to-end "Launch \-\> Recon \-\> Stream \-\> Return & Redock" mission lifecycles in simulation prior to cutting hardware.

## **10\. Ground Control Station (GCS), Controller Roles & Command Hierarchy**

### **Three Distinct Client Types**

* **Feed (Observer):** Read-only telemetry, live video/map stream, and audit notifications (e.g., wall-mounted tablet, browser window, or secondary phone). Zero command authority.  
* **GCS (Mission Control):** High-level command interface for click-to-move, waypoint routes, autonomous recon/mission triggers, and offline MCAP bag sync. Delivered as a single browser-first Progressive Web App (PWA) hosted locally by the drone's Rust backend (works across Linux, Windows, iOS/Safari, and Android without separate native apps).  
* **Remote Control (Safety / Manual Override):** Dedicated physical hardware sticks \+ ExpressLRS (ELRS) 2.4GHz/915MHz transmitter communicating directly with the flight controller, bypassing the companion computer for manual takeover and hard motor cutoff.

### **Companion / Controller Language Split**

* **Flight Controller (C++ — ArduPilot GPLv3 or PX4 BSD):** Stabilization, IMU/EKF, motor mixing, and hardware failsafes. Note: PX4 (BSD) is preferred if modifying flight firmware directly without GPLv3 copyleft obligations; both speak MAVLink/ROS 2 behind the companion-computer boundary.  
* **Companion Computer / SoC (Rust):** Hardware Discovery Daemon (ID EEPROMs), Command Arbiter, MAVLink/Zenoh bridge, local occupancy/costmap logic, deterministic obstacle avoidance, and `.mcap` recording.  
* **Workstation / Off-Drone & Glue (Python):** Model/LoRA training (PyTorch), offline log replay/analysis, and quick on-demand simulation/mission scripts.

### **Command Hierarchy & Priority Tiers (Rust Command Arbiter)**

| Tier | Role / Source | Permissions | Override Behavior |
| :---- | :---- | :---- | :---- |
| **Tier 0** | Hardware Safety / Kill Switch (Physical ELRS RC) | Instant motor cutoff, emergency land, raw manual stick takeover | Unconditionally preempts all software tiers instantly |
| **Tier 1** | Flight Controller Failsafes (ArduPilot/PX4) | Low-battery RTH, thermal/vibration abort, geofence | Overrides Tiers 2–4; yields only to Tier 0 |
| **Tier 2** | Primary Operator / Admin GCS | Full mission override, lock out lower tiers, reassign waypoints | Preempts Tier 3 & Tier 4 immediately |
| **Tier 3** | Secondary Operator GCS | Issue missions when idle, or request a mission redirect | Can take over idle/automated tasks; cannot override an active Tier 2 lock without timeout/release |
| **Tier 4** | Automation / Smart Home (Home Assistant / Project Argos) | Trigger default recon routines on sensor/acoustic alerts | Lowest priority; yields to any human operator |
| **Tier 5** | Feed Only (Observer / Viewer) | Read-only live video, SLAM map, and telemetry | Zero command authority |

### **Conflict Resolution & Audit Logging**

* **Strict Lock Mode (Default for alerts):** Lower-tier redirect requests are rejected/queued while notifying the active higher-tier operator, preventing mid-mission ping-ponging.  
* **Soft Override / Co-Op Mode:** Allows a secondary operator to divert an active mission while immediately alerting the primary operator with a one-tap **Reclaim / Counter** control.  
* **MVP Auth & Messaging:** Static YAML/TOML mapping of `sender_id` / device token to Tier (2–5) on the drone; every command carries `{ sender_id, priority, command, timestamp }`.  
* **Audit Events:** Every state change broadcasts an audit event (`MISSION_OVERRIDDEN`, `OLD_OWNER`, `NEW_OWNER`, `REASON`) to all connected Feed and GCS clients.

### **Bare Minimum GCS MVP Functions (Milestone 1\)**

* **Always-visible telemetry & health strip:** Displays battery %, active ID EEPROM modules, localization confidence, and online/offline logging status.  
* **Command & mode selector:** Quick access to `Manual Override`, `Click-to-Move`, `Waypoint Route`, `Autonomous Recon`, `Return to Origin (0,0,0)`, plus `Arm/Disarm/Emergency Land`.  
* **Interactive 2D occupancy map:** Live SLAM viewing and direct tap/click target assignment.  
* **Low-latency video feed:** WebRTC / MJPEG over WebSocket with CV overlay support.  
* **Offline MCAP bag management:** Local bag listing with one-button sync and replay triggers.

### **Deployment Profiles & Multi-GCS Architecture (TBD)**

* **Overview:** Deployment Profiles will serve as a first-class configuration concept alongside Airframe and Sensor profiles, defining how a given platform handles network topology, active controller authority, and lost-link behavior depending on where and how it is deployed.  
* **Core Architecture Principle (Placeholder):** Hub-and-spoke authority with the drone's onboard Rust Command Arbiter as the single source of truth—no peer-to-peer GCS-to-GCS state syncing. Multi-GCS handoffs use short heartbeat-backed leases and idempotent state snapshots on reconnect.  
* **Target Deployment Topologies to Flesh Out:**  
  * *Portable / Ad-Hoc:* Single mobile device (e.g., iPhone PWA over local AP/hotspot) acting as primary Tier 2 GCS.  
  * *Persistent / Base-Station Mode:* Smart charging dock running a lightweight SBC/Rust bridge as a Tier 4 automated GCS and offline `.mcap` relay, with mobile devices retaining Tier 2 override.  
  * *Hybrid / Multi-GCS Handoff:* Simultaneous connection across phone, base station, and desktop where one active lease holder controls missions and other clients default to Feed view.  
* **Open Architecture Questions:**  
  * How should clients discover the drone across different topologies (mDNS/AP broadcast, static LAN/mesh IPs, or Zenoh scouting) without manual IP entry?  
  * What should the default lease duration and heartbeat timeout be per deployment profile (e.g., tight 5 s indoor vs. longer field timeouts)?  
  * When the active GCS lease expires or link is lost, which fallback action applies per profile (hand off to next-highest active GCS, hold position, finish mission offline, or immediate RTH)?  
  * How should static device-token mappings scale when swapping the same drone brain between a home dock and an ad-hoc field deployment?  
  * What local caching/sync rules apply when a charging base station acts as an intermediary relay for offline `.mcap` bags?