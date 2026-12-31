"""Schema-validated Blindspot Hardware Registry & Trade-Study engine (Python mirror).

Reads built-in JSON definitions from ``<repo>/data/`` and overlays user-custom entries from
Godot's ``user://custom/`` directory (or ``BLINDSPOT_CUSTOM_DIR``) so hardware generated from
datasheets hot-reloads directly inside a running Blindspot Workbench.
"""

from __future__ import annotations

import json
import math
import os
import re
import sys
from pathlib import Path
from typing import Any

SCHEMA_VERSION = 1
CATEGORIES = ("frames", "modules", "motors", "props", "profiles")
VALID_HARDPOINTS = ("NOSE_BAY", "TOP_MAST", "BELLY_BAY", "LEFT_RAIL", "RIGHT_RAIL", "REAR_BAY")
ID_PATTERN = re.compile(r"^[a-z0-9_-]{1,64}$")

# Physics constants matching scripts/core/trade_study_solver.gd
GRAVITY = 9.80665
LIPO_USABLE_FRACTION = 0.80
RANGE_RESERVE_FRACTION = 0.25
MAX_DEFLECTION_MM = 5.0
MIN_SAFETY_FACTOR = 1.5
MIN_TW_RATIO = 2.0
TARGET_ONE_WAY_RANGE_M = 1000.0
MIN_PROP_CLEARANCE_MM = 6.0
MAX_CG_ARM_FRACTION = 0.12
PROP_PLANE_Y_M = 0.034
PROP_DISC_HALF_H_M = 0.002


def default_repo_root() -> Path:
    """Resolve the Blindspot repository root relative to manufacturer/datasheet_mcp/."""
    env_repo = os.environ.get("BLINDSPOT_REPO_ROOT", "").strip()
    if env_repo:
        return Path(env_repo).expanduser().resolve()
    return Path(__file__).resolve().parents[2]


def default_custom_root() -> Path:
    """Resolve Godot's user://custom directory for instant Workbench hot-reload."""
    env_custom = os.environ.get("BLINDSPOT_CUSTOM_DIR", "").strip()
    if env_custom:
        return Path(env_custom).expanduser().resolve()

    home = Path.home()
    if sys.platform == "darwin":
        base = home / "Library" / "Application Support" / "Godot" / "app_userdata"
    elif sys.platform == "win32":
        appdata = Path(os.environ.get("APPDATA", str(home / "AppData" / "Roaming")))
        base = appdata / "Godot" / "app_userdata"
    else:
        xdg_data = Path(os.environ.get("XDG_DATA_HOME", str(home / ".local" / "share")))
        base = xdg_data / "godot" / "app_userdata"

    for project_name in ("step_sister", "Blindspot"):
        candidate = base / project_name
        if candidate.exists():
            return candidate / "custom"
    return base / "Blindspot" / "custom"


def create_default_hardpoints(arm_length_mm: float = 135.0) -> list[dict[str, Any]]:
    """Mirror AirframeConfig.create_default_hardpoints() for new frames."""
    sf = max(0.85, min(1.45, arm_length_mm / 135.0))
    return [
        {
            "id": "NOSE_BAY",
            "label": "Nose Bay",
            "pos_m": [0.0, 0.011, round(-0.072 * sf, 3)],
            "max_size_m": [0.115, 0.065, 0.060],
            "max_mass_g": 200.0,
            "capacity": 3,
        },
        {
            "id": "TOP_MAST",
            "label": "Top Mast",
            "pos_m": [0.0, 0.064, 0.0],
            "max_size_m": [0.095, 0.075, 0.095],
            "max_mass_g": 180.0,
            "capacity": 1,
        },
        {
            "id": "BELLY_BAY",
            "label": "Belly Bay",
            "pos_m": [0.0, -0.040, 0.0],
            "max_size_m": [0.095, 0.045, 0.095],
            "max_mass_g": 160.0,
            "capacity": 2,
        },
        {
            "id": "LEFT_RAIL",
            "label": "Left Rail",
            "pos_m": [round(-0.060 * sf, 3), 0.018, 0.0],
            "max_size_m": [0.060, 0.055, 0.090],
            "max_mass_g": 120.0,
            "capacity": 1,
        },
        {
            "id": "RIGHT_RAIL",
            "label": "Right Rail",
            "pos_m": [round(0.060 * sf, 3), 0.018, 0.0],
            "max_size_m": [0.060, 0.055, 0.090],
            "max_mass_g": 120.0,
            "capacity": 1,
        },
        {
            "id": "REAR_BAY",
            "label": "Rear Bay",
            "pos_m": [0.0, 0.022, round(0.064 * sf, 3)],
            "max_size_m": [0.090, 0.085, 0.065],
            "max_mass_g": 160.0,
            "capacity": 2,
        },
    ]


def create_default_bus_budget() -> dict[str, Any]:
    """Mirror AirframeConfig.create_default_bus_budget() (CORVON H743 + RPi 5 dev mule)."""
    return {
        "usb": 2,
        "uart": 4,
        "spi": 2,
        "i2c": 4,
        "ethernet": 1,
        "rail_5v_w": 15.0,
        "rail_12v_w": 24.0,
    }


def default_bus_ports_for_protocol(protocol: str) -> dict[str, int]:
    mapping = {
        "usb_cdc": {"usb": 1},
        "uart_ubx": {"uart": 1},
        "crsf": {"uart": 1},
        "spi_uart": {"spi": 1},
        "i2c_power": {"i2c": 1},
        "ethernet_udp": {"ethernet": 1},
    }
    return dict(mapping.get(protocol, {"i2c": 1}))


def validate_entry(category: str, data: dict[str, Any]) -> list[str]:
    """Validate a hardware JSON record using the exact rules of HardwareRegistry.gd."""
    issues: list[str] = []
    if category not in CATEGORIES:
        return [f"Unknown hardware category '{category}'"]

    sv = int(data.get("schema_version", 0))
    if sv < 1 or sv > SCHEMA_VERSION:
        issues.append(f"Unsupported schema_version {sv} (expected {SCHEMA_VERSION})")

    item_id = str(data.get("id", "")).strip()
    if not item_id:
        issues.append("Missing required non-empty 'id'")
    elif not ID_PATTERN.match(item_id):
        issues.append(f"Invalid id '{item_id}' (use lowercase letters, digits, '_' or '-')")

    if category == "frames":
        if not str(data.get("display_name", "")).strip():
            issues.append(f"Frame '{item_id}' missing 'display_name'")
        if float(data.get("prop_diameter_mm", 0.0)) <= 20.0:
            issues.append(f"Frame '{item_id}' invalid 'prop_diameter_mm'")
        if float(data.get("max_thrust_per_motor_g", 0.0)) <= 0.0:
            issues.append(f"Frame '{item_id}' invalid 'max_thrust_per_motor_g'")
    elif category == "modules":
        if not str(data.get("display_name", "")).strip():
            issues.append(f"Module '{item_id}' missing 'display_name'")
        if float(data.get("mass_g", -1.0)) < 0.0:
            issues.append(f"Module '{item_id}' negative 'mass_g'")
    elif category == "motors":
        if not str(data.get("display_name", "")).strip():
            issues.append(f"Motor '{item_id}' missing 'display_name'")
        if float(data.get("kv", 0.0)) <= 0.0:
            issues.append(f"Motor '{item_id}' invalid 'kv'")
        if float(data.get("max_thrust_g", 0.0)) <= 0.0:
            issues.append(f"Motor '{item_id}' invalid 'max_thrust_g'")
    elif category == "props":
        if not str(data.get("display_name", "")).strip():
            issues.append(f"Prop '{item_id}' missing 'display_name'")
        d_in = float(data.get("diameter_in", 0.0))
        if d_in < 1.0 or d_in > 24.0:
            issues.append(f"Prop '{item_id}' out-of-range 'diameter_in' ({d_in:.2f})")
    elif category == "profiles":
        if not str(data.get("name", "")).strip():
            issues.append(f"Profile '{item_id}' missing 'name'")
        if not str(data.get("airframe_id", "")).strip():
            issues.append(f"Profile '{item_id}' missing 'airframe_id'")

    return issues


class BlindspotRegistry:
    """Loads, validates, writes, and evaluates Blindspot JSON hardware catalogs."""

    def __init__(self, repo_root: Path | None = None, custom_root: Path | None = None) -> None:
        self.repo_root = (repo_root or default_repo_root()).resolve()
        self.builtin_root = self.repo_root / "data"
        self.custom_root = (custom_root or default_custom_root()).resolve()

    def ensure_custom_dirs(self) -> None:
        for cat in CATEGORIES:
            (self.custom_root / cat).mkdir(parents=True, exist_ok=True)

    def load_category(self, category: str) -> dict[str, dict[str, Any]]:
        if category not in CATEGORIES:
            raise ValueError(f"Unknown category '{category}'")
        merged: dict[str, dict[str, Any]] = {}
        for root, is_custom in ((self.builtin_root, False), (self.custom_root, True)):
            cat_dir = root / category
            if not cat_dir.is_dir():
                continue
            for path in sorted(cat_dir.glob("*.json")):
                try:
                    data = json.loads(path.read_text(encoding="utf-8"))
                except (OSError, json.JSONDecodeError):
                    continue
                if not isinstance(data, dict):
                    continue
                if validate_entry(category, data):
                    continue
                item = dict(data)
                item["_source_path"] = str(path)
                item["_is_custom"] = is_custom
                merged[str(item["id"])] = item
        return merged

    def list_hardware(self, category: str | None = None) -> dict[str, Any]:
        cats = (category,) if category else CATEGORIES
        out: dict[str, Any] = {
            "builtin_root": str(self.builtin_root),
            "custom_root": str(self.custom_root),
            "categories": {},
        }
        for cat in cats:
            items = self.load_category(cat)
            out["categories"][cat] = [
                {
                    "id": v["id"],
                    "display_name": v.get("display_name", v.get("name", v["id"])),
                    "is_custom": bool(v.get("_is_custom", False)),
                    "source_path": v.get("_source_path", ""),
                }
                for v in sorted(
                    items.values(),
                    key=lambda x: (int(x.get("sort_order", 100)), str(x.get("id", ""))),
                )
            ]
        return out

    def save_entry(
        self, category: str, data: dict[str, Any], target: str = "custom"
    ) -> dict[str, Any]:
        normalized = dict(data)
        normalized.setdefault("schema_version", SCHEMA_VERSION)
        normalized.setdefault("sort_order", 5 if target == "custom" else 100)
        issues = validate_entry(category, normalized)
        if issues:
            return {"ok": False, "path": "", "errors": issues}

        base_dir = self.builtin_root if target == "builtin" else self.custom_root
        out_dir = base_dir / category
        out_dir.mkdir(parents=True, exist_ok=True)
        out_path = out_dir / f"{normalized['id']}.json"
        out_path.write_text(json.dumps(normalized, indent=2) + "\n", encoding="utf-8")
        return {
            "ok": True,
            "id": normalized["id"],
            "category": category,
            "target": target,
            "path": str(out_path),
            "errors": [],
        }

    def delete_custom_entry(self, category: str, item_id: str) -> dict[str, Any]:
        if category not in CATEGORIES or not ID_PATTERN.match(item_id):
            return {"ok": False, "error": "Invalid category or id"}
        target = self.custom_root / category / f"{item_id}.json"
        if not target.is_file():
            return {"ok": False, "error": f"Custom file not found: {target}"}
        target.unlink()
        return {"ok": True, "deleted": str(target)}

    def run_trade_study(
        self,
        frame_id: str,
        module_ids: list[str],
        motor_id: str | None = None,
        prop_id: str | None = None,
        extra_payload_g: float = 0.0,
        hardpoint_assignments: dict[str, str] | None = None,
    ) -> dict[str, Any]:
        frames = self.load_category("frames")
        modules_all = self.load_category("modules")
        motors = self.load_category("motors")
        props = self.load_category("props")

        if frame_id not in frames:
            return {"ok": False, "error": f"Unknown frame_id '{frame_id}'"}
        frame = dict(frames[frame_id])

        if motor_id:
            if motor_id not in motors:
                return {"ok": False, "error": f"Unknown motor_id '{motor_id}'"}
            mt = motors[motor_id]
            frame["motor_kv"] = float(mt["kv"])
            frame["motor_mass_each_g"] = float(mt["mass_g"])
            frame["max_thrust_per_motor_g"] = float(mt["max_thrust_g"])
            frame["hover_efficiency_g_per_w"] = float(mt["hover_efficiency_g_per_w"])

        if prop_id:
            if prop_id not in props:
                return {"ok": False, "error": f"Unknown prop_id '{prop_id}'"}
            pr = props[prop_id]
            frame["prop_diameter_mm"] = float(pr.get("diameter_mm", float(pr["diameter_in"]) * 25.4))

        active_modules: list[dict[str, Any]] = []
        missing_modules: list[str] = []
        for mid in module_ids:
            if mid in modules_all:
                active_modules.append(modules_all[mid])
            else:
                missing_modules.append(mid)
        if missing_modules:
            return {"ok": False, "error": f"Unknown module_ids: {', '.join(missing_modules)}"}

        res = _evaluate_trade_study(
            frame, active_modules, extra_payload_g, hardpoint_assignments or {}
        )
        return {"ok": True, "frame_id": frame_id, "result": res}


def _effective_arm_length_mm(frame: dict[str, Any]) -> float:
    prop_d = float(frame.get("prop_diameter_mm", 127.0))
    tip_c = float(frame.get("tip_clearance_mm", 18.0))
    min_arm = (prop_d + tip_c) / math.sqrt(2.0)
    return max(float(frame.get("arm_length_mm", 135.0)), min_arm)


def _area_moment_of_inertia_mm4(frame: dict[str, Any]) -> float:
    mat = str(frame.get("frame_material", "cardboard_box_beam"))
    w = float(frame.get("arm_width_mm", 28.0))
    h = float(frame.get("arm_height_mm", 24.0))
    t = float(frame.get("wall_thickness_mm", 5.0))
    if mat == "cardboard_box_beam":
        bi = max(w - 2.0 * t, 1.0)
        hi = max(h - 2.0 * t, 1.0)
        return (w * (h**3) - bi * (hi**3)) / 12.0
    if mat == "cardboard_flat":
        tf = max(t, 2.0)
        return (w * (tf**3)) / 12.0
    if mat == "carbon_tube_16mm":
        di = max(w - 2.0 * t, 1.0)
        return math.pi * ((w**4) - (di**4)) / 64.0
    return (w * (h**3)) / 12.0


def _evaluate_trade_study(
    frame: dict[str, Any],
    active_modules: list[dict[str, Any]],
    extra_payload_g: float,
    hardpoint_assignments: dict[str, str],
) -> dict[str, Any]:
    modules_mass_g = sum(float(m.get("mass_g", 0.0)) for m in active_modules)
    modules_power_w = sum(float(m.get("power_draw_w", 0.0)) for m in active_modules)
    propulsion_mass_g = 4.0 * float(frame.get("motor_mass_each_g", 34.0))
    total_mass_g = (
        float(frame.get("frame_mass_g", 175.0))
        + float(frame.get("sled_base_mass_g", 145.0))
        + propulsion_mass_g
        + float(frame.get("battery_mass_g", 245.0))
        + modules_mass_g
        + extra_payload_g
    )
    max_thrust_each = float(frame.get("max_thrust_per_motor_g", 950.0))
    total_max_thrust_g = 4.0 * max_thrust_each
    tw_ratio = total_max_thrust_g / max(total_mass_g, 1.0)
    tw_pass = tw_ratio >= MIN_TW_RATIO

    hover_eff = max(float(frame.get("hover_efficiency_g_per_w", 6.2)), 1.0)
    hover_prop_w = total_mass_g / hover_eff
    cruise_prop_w = hover_prop_w * 1.18
    avionics_w = float(frame.get("avionics_base_power_w", 16.0)) + modules_power_w
    total_hover_w = hover_prop_w + avionics_w
    total_cruise_w = cruise_prop_w + avionics_w

    nom_v = float(frame.get("battery_cells", 4)) * 3.7
    usable_wh = (float(frame.get("battery_capacity_mah", 2200.0)) / 1000.0) * nom_v * LIPO_USABLE_FRACTION
    hover_min = (usable_wh / max(total_hover_w, 1.0)) * 60.0
    cruise_min = (usable_wh / max(total_cruise_w, 1.0)) * 60.0
    total_path_range_m = cruise_min * 60.0 * (1.0 - RANGE_RESERVE_FRACTION) * float(frame.get("cruise_speed_mps", 5.0))
    one_way_1km_pass = total_path_range_m >= TARGET_ONE_WAY_RANGE_M

    arm_mm = _effective_arm_length_mm(frame)
    cant_mm = max(arm_mm - 42.0, 40.0)
    maneuver_g = min((total_mass_g / 4.0) * 2.5, max_thrust_each)
    load_n = (maneuver_g / 1000.0) * GRAVITY
    inertia_mm4 = max(_area_moment_of_inertia_mm4(frame), 0.01)
    e_mpa = max(float(frame.get("youngs_modulus_mpa", 380.0)), 1.0)
    tip_defl_mm = (load_n * (cant_mm**3)) / (3.0 * e_mpa * inertia_mm4)

    half_h = (
        float(frame.get("wall_thickness_mm", 5.0)) * 0.5
        if frame.get("frame_material") == "cardboard_flat"
        else float(frame.get("arm_height_mm", 24.0)) * 0.5
    )
    bending_mpa = (load_n * cant_mm * half_h) / inertia_mm4
    rib_sp = float(frame.get("rib_spacing_mm", 45.0))
    rib_factor = (
        max(0.45, min(1.0, 50.0 / rib_sp))
        if frame.get("frame_material") == "cardboard_box_beam" and rib_sp > 50.0
        else 1.0
    )
    sf = (float(frame.get("yield_stress_mpa", 14.0)) * rib_factor) / max(bending_mpa, 0.001)
    structural_pass = tip_defl_mm <= MAX_DEFLECTION_MM and sf >= MIN_SAFETY_FACTOR

    # Hardpoints, 3D prop clearance, bus/power budgets & true 3D CG
    hps = frame.get("hardpoints") or create_default_hardpoints(arm_mm)
    hp_by_id = {str(h["id"]): h for h in hps}
    hp_usage = {
        str(h["id"]): {
            "count": 0,
            "capacity": int(h.get("capacity", 1)),
            "mass_g": 0.0,
            "max_mass_g": float(h.get("max_mass_g", 150.0)),
        }
        for h in hps
    }
    bus_limits = dict(create_default_bus_budget())
    bus_limits.update(frame.get("bus_budget") or {})
    bus_usage: dict[str, Any] = {
        "usb": 0, "uart": 0, "spi": 0, "i2c": 0, "ethernet": 0,
        "rail_5v_w": 0.0, "rail_12v_w": 0.0,
    }

    arm_m = arm_mm / 1000.0
    prop_r_m = (float(frame.get("prop_diameter_mm", 127.0)) / 1000.0) * 0.5
    arm_tips_xz = [
        (math.sin(math.radians(d)) * arm_m, -math.cos(math.radians(d)) * arm_m)
        for d in (45.0, 135.0, 225.0, 315.0)
    ]

    wx = wy = wz = 0.0
    cg_mass = 0.0
    for pos_y, m_g in (
        (0.0, float(frame.get("frame_mass_g", 175.0))),
        (0.028, float(frame.get("sled_base_mass_g", 145.0))),
        (-0.028, float(frame.get("battery_mass_g", 245.0))),
        (0.018, propulsion_mass_g),
    ):
        wy += pos_y * m_g
        cg_mass += m_g
    if extra_payload_g > 0.0:
        wy += -0.045 * extra_payload_g
        cg_mass += extra_payload_g

    warnings: list[str] = []
    seen_eeprom: dict[str, str] = {}
    min_prop_clr_mm = 999.0
    hp_pass = prop_pass = bus_pass = True

    for mod in active_modules:
        mid = str(mod["id"])
        pref_hp = str(mod.get("preferred_hardpoint", "NOSE_BAY"))
        assigned = hardpoint_assignments.get(mid, pref_hp)
        if assigned not in hp_by_id:
            assigned = pref_hp
        compat = list(mod.get("compatible_hardpoints") or [pref_hp, "LEFT_RAIL", "RIGHT_RAIL"])
        if assigned not in compat:
            hp_pass = False
            warnings.append(f"INCOMPATIBLE BAY: {mid} not rated for {assigned}")

        vsz = [float(x) for x in mod.get("visual_size", [0.04, 0.025, 0.04])]
        hp = hp_by_id.get(assigned)
        if hp:
            hp_pos = [float(x) for x in hp.get("pos_m", [0.0, 0.0, 0.0])]
            hp_max = [float(x) for x in hp.get("max_size_m", [0.1, 0.1, 0.1])]
            moff = [float(x) for x in mod.get("mount_offset_m", [0.0, 0.0, 0.0])] if assigned == pref_hp else [0.0, 0.0, 0.0]
            mpos = [hp_pos[i] + moff[i] for i in range(3)]
            u = hp_usage[assigned]
            u["count"] += 1
            u["mass_g"] += float(mod.get("mass_g", 0.0))
            if any(vsz[i] > hp_max[i] + 0.002 for i in range(3)):
                hp_pass = False
                warnings.append(f"ENVELOPE EXCEEDED: {mid} too large for {assigned}")
        else:
            mpos = [float(x) for x in mod.get("calibration_offset", [0.0, 0.0, 0.0])]
            hp_pass = False
            warnings.append(f"MISSING BAY: {mid} assigned to unknown '{assigned}'")

        mg = float(mod.get("mass_g", 0.0))
        wx += mpos[0] * mg
        wy += mpos[1] * mg
        wz += mpos[2] * mg
        cg_mass += mg

        # 3D rotor disc clearance
        bmin = [mpos[i] - vsz[i] * 0.5 for i in range(3)]
        bmax = [mpos[i] + vsz[i] * 0.5 for i in range(3)]
        mod_clr = 999.0
        for tx, tz in arm_tips_xz:
            px = max(bmin[0], min(tx, bmax[0]))
            py = max(bmin[1], min(PROP_PLANE_Y_M, bmax[1]))
            pz = max(bmin[2], min(tz, bmax[2]))
            hd = max(0.0, math.hypot(px - tx, pz - tz) - prop_r_m)
            vd = max(0.0, abs(py - PROP_PLANE_Y_M) - PROP_DISC_HALF_H_M)
            mod_clr = min(mod_clr, math.hypot(hd, vd) * 1000.0)
        min_prop_clr_mm = min(min_prop_clr_mm, mod_clr)
        if mod_clr < MIN_PROP_CLEARANCE_MM:
            prop_pass = False
            warnings.append(f"PROP STRIKE: {mid} on {assigned} ({mod_clr:.1f}mm clr < {MIN_PROP_CLEARANCE_MM:.0f}mm)")

        ports = mod.get("bus_ports") or default_bus_ports_for_protocol(str(mod.get("protocol", "i2c_power")))
        for bk, cnt in ports.items():
            if bk in bus_usage:
                bus_usage[bk] += int(cnt)
        rail = str(mod.get("power_rail", "5v")).lower()
        bus_usage["rail_12v_w" if rail == "12v" else "rail_5v_w"] += float(mod.get("power_draw_w", 0.0))

        addr = str(mod.get("eeprom_address", "")).strip()
        if addr:
            if addr in seen_eeprom:
                bus_pass = False
                warnings.append(f"EEPROM CONFLICT: {mid} shares {addr} with {seen_eeprom[addr]}")
            else:
                seen_eeprom[addr] = mid

    for hid, u in hp_usage.items():
        if u["count"] > u["capacity"]:
            hp_pass = False
            warnings.append(f"BAY FULL: {hid} ({u['count']}/{u['capacity']} slots)")
        if u["mass_g"] > u["max_mass_g"] + 0.1:
            hp_pass = False
            warnings.append(f"BAY OVERWEIGHT: {hid} ({u['mass_g']:.0f}/{u['max_mass_g']:.0f}g)")

    for bk in ("usb", "uart", "spi", "i2c", "ethernet"):
        if int(bus_usage[bk]) > int(bus_limits.get(bk, 0)):
            bus_pass = False
            warnings.append(f"BUS OVERLOAD: {bk.upper()} {bus_usage[bk]}/{bus_limits[bk]} ports")
    if bus_usage["rail_5v_w"] > float(bus_limits.get("rail_5v_w", 15.0)) + 0.05:
        bus_pass = False
        warnings.append(f"5V RAIL OVERLOAD: {bus_usage['rail_5v_w']:.1f}/{bus_limits['rail_5v_w']:.1f}W")
    if bus_usage["rail_12v_w"] > float(bus_limits.get("rail_12v_w", 24.0)) + 0.05:
        bus_pass = False
        warnings.append(f"12V RAIL OVERLOAD: {bus_usage['rail_12v_w']:.1f}/{bus_limits['rail_12v_w']:.1f}W")

    cg_mm = [(wx / max(cg_mass, 1.0)) * 1000.0, (wy / max(cg_mass, 1.0)) * 1000.0, (wz / max(cg_mass, 1.0)) * 1000.0]
    cg_horiz_mm = math.hypot(cg_mm[0], cg_mm[2])
    cg_max_mm = arm_mm * MAX_CG_ARM_FRACTION
    cg_pass = cg_horiz_mm <= cg_max_mm
    if not cg_pass:
        warnings.append(f"CG OFFSET: {cg_horiz_mm:.1f}mm horiz (limit {cg_max_mm:.1f}mm)")

    all_pass = tw_pass and structural_pass and one_way_1km_pass and hp_pass and prop_pass and bus_pass and cg_pass
    return {
        "total_mass_g": round(total_mass_g, 1),
        "modules_mass_g": round(modules_mass_g, 1),
        "tw_ratio": round(tw_ratio, 2),
        "tw_pass": tw_pass,
        "hover_time_min": round(hover_min, 2),
        "total_path_range_m": round(total_path_range_m, 1),
        "one_way_1km_pass": one_way_1km_pass,
        "tip_deflection_mm": round(tip_defl_mm, 3),
        "safety_factor": round(sf, 2),
        "structural_pass": structural_pass,
        "hardpoints_pass": hp_pass,
        "prop_clearance_pass": prop_pass,
        "min_prop_clearance_mm": round(min_prop_clr_mm if min_prop_clr_mm < 900.0 else 99.0, 1),
        "bus_budget_pass": bus_pass,
        "bus_usage": {k: (round(v, 2) if isinstance(v, float) else v) for k, v in bus_usage.items()},
        "bus_limits": bus_limits,
        "cg_pass": cg_pass,
        "cg_offset_mm": [round(x, 2) for x in cg_mm],
        "cg_horiz_mm": round(cg_horiz_mm, 2),
        "cg_max_horiz_mm": round(cg_max_mm, 2),
        "warnings": warnings,
        "all_pass": all_pass,
    }
