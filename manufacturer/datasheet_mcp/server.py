#!/usr/bin/env python3
"""Blindspot Manufacturer-Only Datasheet-to-Module MCP Server (stdio JSON-RPC 2.0).

Pure Python 3.11+ stdlib MCP server (zero third-party dependencies).
Reserves stdout strictly for JSON-RPC 2.0 frames; all diagnostic logs go to stderr.
"""

from __future__ import annotations

import argparse
import json
import logging
import sys
from pathlib import Path
from typing import Any

from registry import (
    CATEGORIES,
    SCHEMA_VERSION,
    BlindspotRegistry,
    create_default_bus_budget,
    create_default_hardpoints,
    default_bus_ports_for_protocol,
)

SERVER_NAME = "blindspot-datasheet-mcp"
SERVER_VERSION = "0.1.3a"
PROTOCOL_VERSION = "2024-11-05"

logging.basicConfig(
    stream=sys.stderr,
    level=logging.INFO,
    format="[blindspot-mcp] %(levelname)s: %(message)s",
)
logger = logging.getLogger(SERVER_NAME)


TOOL_DEFINITIONS: list[dict[str, Any]] = [
    {
        "name": "list_hardware",
        "description": "List built-in (res://data/) and custom (user://custom/) Blindspot hardware items.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "category": {
                    "type": "string",
                    "enum": list(CATEGORIES),
                    "description": "Optional category filter; omit to list all categories.",
                }
            },
        },
    },
    {
        "name": "create_module",
        "description": "Create or update a validated Blindspot sensor/payload module JSON from a datasheet (hot-reloads live in Workbench).",
        "inputSchema": {
            "type": "object",
            "required": ["id", "display_name", "mass_g", "power_draw_w"],
            "properties": {
                "id": {"type": "string", "description": "Unique lowercase slug (a-z, 0-9, _, -)."},
                "display_name": {"type": "string"},
                "module_type": {"type": "string", "default": "custom_sensor"},
                "protocol": {
                    "type": "string",
                    "enum": ["usb_cdc", "uart_ubx", "spi_uart", "i2c_power", "crsf", "ethernet_udp"],
                    "default": "spi_uart",
                },
                "eeprom_address": {"type": "string", "default": "0x60"},
                "mass_g": {"type": "number"},
                "power_draw_w": {"type": "number"},
                "power_rail": {"type": "string", "enum": ["5v", "12v"], "default": "5v"},
                "bus_ports": {"type": "object"},
                "preferred_hardpoint": {
                    "type": "string",
                    "enum": ["NOSE_BAY", "TOP_MAST", "BELLY_BAY", "LEFT_RAIL", "RIGHT_RAIL", "REAR_BAY"],
                    "default": "NOSE_BAY",
                },
                "compatible_hardpoints": {"type": "array", "items": {"type": "string"}},
                "mount_offset_m": {"type": "array", "items": {"type": "number"}},
                "visual_size_mm": {
                    "type": "array",
                    "items": {"type": "number"},
                    "description": "Physical [width_x, height_y, depth_z] in millimeters.",
                },
                "visual_color": {"type": "array", "items": {"type": "number"}},
                "capabilities": {"type": "array", "items": {"type": "string"}},
                "slam_profile": {"type": "object"},
                "driver_profile": {"type": "object"},
                "target": {"type": "string", "enum": ["custom", "builtin"], "default": "custom"},
            },
        },
    },
    {
        "name": "create_motor",
        "description": "Create or update a validated brushless motor JSON from datasheet specs (auto-generates 4-point thrust curve if omitted).",
        "inputSchema": {
            "type": "object",
            "required": ["id", "display_name", "kv", "mass_g", "max_thrust_g"],
            "properties": {
                "id": {"type": "string"},
                "display_name": {"type": "string"},
                "stator_size": {"type": "string", "default": "2207"},
                "kv": {"type": "number"},
                "mass_g": {"type": "number"},
                "internal_resistance_ohm": {"type": "number", "default": 0.068},
                "max_current_a": {"type": "number", "default": 38.0},
                "voltage_min_s": {"type": "integer", "default": 4},
                "voltage_max_s": {"type": "integer", "default": 6},
                "max_thrust_g": {"type": "number"},
                "hover_efficiency_g_per_w": {"type": "number", "default": 6.5},
                "thrust_curve": {"type": "array", "items": {"type": "object"}},
                "notes": {"type": "string", "default": ""},
                "target": {"type": "string", "enum": ["custom", "builtin"], "default": "custom"},
            },
        },
    },
    {
        "name": "create_prop",
        "description": "Create or update a validated propeller JSON from datasheet specs.",
        "inputSchema": {
            "type": "object",
            "required": ["id", "display_name", "diameter_in", "pitch_in"],
            "properties": {
                "id": {"type": "string"},
                "display_name": {"type": "string"},
                "diameter_in": {"type": "number"},
                "pitch_in": {"type": "number"},
                "blade_count": {"type": "integer", "default": 3},
                "chord_mm": {"type": "number", "default": 14.5},
                "mass_g": {"type": "number", "default": 4.2},
                "ct": {"type": "number", "default": 0.095},
                "cq": {"type": "number", "default": 0.0085},
                "ducted": {"type": "boolean", "default": False},
                "max_rpm": {"type": "number", "default": 28000.0},
                "notes": {"type": "string", "default": ""},
                "target": {"type": "string", "enum": ["custom", "builtin"], "default": "custom"},
            },
        },
    },
    {
        "name": "create_frame",
        "description": "Create or update a validated airframe JSON with hardpoints & companion bus budgets.",
        "inputSchema": {
            "type": "object",
            "required": ["id", "display_name", "frame_mass_g", "prop_diameter_mm", "arm_length_mm"],
            "properties": {
                "id": {"type": "string"},
                "display_name": {"type": "string"},
                "class_profile": {"type": "string", "default": "Class-B: 5\" Recon"},
                "frame_material": {"type": "string", "default": "carbon_tube_16mm"},
                "frame_mass_g": {"type": "number"},
                "sled_base_mass_g": {"type": "number", "default": 145.0},
                "avionics_base_power_w": {"type": "number", "default": 16.0},
                "prop_diameter_mm": {"type": "number"},
                "tip_clearance_mm": {"type": "number", "default": 18.0},
                "arm_length_mm": {"type": "number"},
                "arm_width_mm": {"type": "number", "default": 16.0},
                "arm_height_mm": {"type": "number", "default": 16.0},
                "wall_thickness_mm": {"type": "number", "default": 1.5},
                "youngs_modulus_mpa": {"type": "number", "default": 70000.0},
                "yield_stress_mpa": {"type": "number", "default": 450.0},
                "prop_guards_enabled": {"type": "boolean", "default": True},
                "default_motor_id": {"type": "string", "default": "motor_2207_1950kv"},
                "default_prop_id": {"type": "string", "default": "prop_5x43_3b"},
                "motor_kv": {"type": "number", "default": 1950.0},
                "motor_mass_each_g": {"type": "number", "default": 34.0},
                "max_thrust_per_motor_g": {"type": "number", "default": 1050.0},
                "hover_efficiency_g_per_w": {"type": "number", "default": 6.5},
                "battery_cells": {"type": "integer", "default": 4},
                "battery_capacity_mah": {"type": "number", "default": 3000.0},
                "battery_mass_g": {"type": "number", "default": 310.0},
                "cruise_speed_mps": {"type": "number", "default": 5.5},
                "hardpoints": {"type": "array", "items": {"type": "object"}},
                "bus_budget": {"type": "object"},
                "target": {"type": "string", "enum": ["custom", "builtin"], "default": "custom"},
            },
        },
    },
    {
        "name": "delete_custom_hardware",
        "description": "Delete a user-custom JSON entry from user://custom/<category>/<id>.json.",
        "inputSchema": {
            "type": "object",
            "required": ["category", "id"],
            "properties": {
                "category": {"type": "string", "enum": list(CATEGORIES)},
                "id": {"type": "string"},
            },
        },
    },
    {
        "name": "run_trade_study",
        "description": "Evaluate mass, T/W, 1 km range, cantilever deflection/SF, hardpoints, 3D prop clearance, bus/power budgets, and 3D CG for any Blindspot build.",
        "inputSchema": {
            "type": "object",
            "required": ["frame_id", "module_ids"],
            "properties": {
                "frame_id": {"type": "string"},
                "module_ids": {"type": "array", "items": {"type": "string"}},
                "motor_id": {"type": "string"},
                "prop_id": {"type": "string"},
                "extra_payload_g": {"type": "number", "default": 0.0},
                "hardpoint_assignments": {"type": "object"},
            },
        },
    },
]


def _handle_tool_call(
    registry: BlindspotRegistry, name: str, args: dict[str, Any]
) -> dict[str, Any]:
    if name == "list_hardware":
        return registry.list_hardware(args.get("category"))

    if name == "create_module":
        proto = str(args.get("protocol", "spi_uart"))
        pref_hp = str(args.get("preferred_hardpoint", "NOSE_BAY"))
        compat = list(args.get("compatible_hardpoints") or [pref_hp, "LEFT_RAIL", "RIGHT_RAIL"])
        if pref_hp not in compat:
            compat.insert(0, pref_hp)
        vsz_mm = args.get("visual_size_mm", [50.0, 22.0, 35.0])
        vsz_m = [round(float(x) / 1000.0, 4) for x in vsz_mm[:3]]
        payload: dict[str, Any] = {
            "schema_version": SCHEMA_VERSION,
            "id": str(args["id"]).strip().lower(),
            "display_name": str(args["display_name"]).strip(),
            "module_type": str(args.get("module_type", "custom_sensor")),
            "protocol": proto,
            "eeprom_address": str(args.get("eeprom_address", "0x60")),
            "mass_g": float(args["mass_g"]),
            "power_draw_w": float(args["power_draw_w"]),
            "power_rail": str(args.get("power_rail", "5v")).lower(),
            "bus_ports": args.get("bus_ports") or default_bus_ports_for_protocol(proto),
            "preferred_hardpoint": pref_hp,
            "compatible_hardpoints": compat,
            "mount_offset_m": [float(x) for x in args.get("mount_offset_m", [0.0, 0.0, 0.0])[:3]],
            "enabled_by_default": False,
            "visual_size": vsz_m,
            "visual_color": [float(x) for x in args.get("visual_color", [0.22, 0.80, 0.94])[:3]],
            "capabilities": list(args.get("capabilities", [])),
            "slam_profile": dict(args.get("slam_profile", {})),
            "driver_profile": dict(args.get("driver_profile", {"source": "datasheet_mcp"})),
        }
        return registry.save_entry("modules", payload, target=str(args.get("target", "custom")))

    if name == "create_motor":
        max_t = float(args["max_thrust_g"])
        eff = max(float(args.get("hover_efficiency_g_per_w", 6.5)), 1.0)
        curve = args.get("thrust_curve") or [
            {"throttle": 0.25, "thrust_g": round(max_t * 0.18, 1), "power_w": round((max_t * 0.18) / (eff * 1.15), 1)},
            {"throttle": 0.50, "thrust_g": round(max_t * 0.43, 1), "power_w": round((max_t * 0.43) / eff, 1)},
            {"throttle": 0.75, "thrust_g": round(max_t * 0.72, 1), "power_w": round((max_t * 0.72) / (eff * 0.74), 1)},
            {"throttle": 1.00, "thrust_g": round(max_t, 1), "power_w": round(max_t / (eff * 0.50), 1)},
        ]
        payload = {
            "schema_version": SCHEMA_VERSION,
            "id": str(args["id"]).strip().lower(),
            "display_name": str(args["display_name"]).strip(),
            "stator_size": str(args.get("stator_size", "2207")),
            "kv": float(args["kv"]),
            "mass_g": float(args["mass_g"]),
            "internal_resistance_ohm": float(args.get("internal_resistance_ohm", 0.068)),
            "max_current_a": float(args.get("max_current_a", 38.0)),
            "voltage_min_s": int(args.get("voltage_min_s", 4)),
            "voltage_max_s": int(args.get("voltage_max_s", 6)),
            "max_thrust_g": max_t,
            "hover_efficiency_g_per_w": eff,
            "thrust_curve": curve,
            "notes": str(args.get("notes", "")),
        }
        return registry.save_entry("motors", payload, target=str(args.get("target", "custom")))

    if name == "create_prop":
        diam_in = float(args["diameter_in"])
        payload = {
            "schema_version": SCHEMA_VERSION,
            "id": str(args["id"]).strip().lower(),
            "display_name": str(args["display_name"]).strip(),
            "diameter_in": diam_in,
            "diameter_mm": round(diam_in * 25.4, 1),
            "pitch_in": float(args["pitch_in"]),
            "blade_count": int(args.get("blade_count", 3)),
            "chord_mm": float(args.get("chord_mm", 14.5)),
            "mass_g": float(args.get("mass_g", 4.2)),
            "ct": float(args.get("ct", 0.095)),
            "cq": float(args.get("cq", 0.0085)),
            "ducted": bool(args.get("ducted", False)),
            "max_rpm": float(args.get("max_rpm", 28000.0)),
            "notes": str(args.get("notes", "")),
        }
        return registry.save_entry("props", payload, target=str(args.get("target", "custom")))

    if name == "create_frame":
        arm_mm = float(args["arm_length_mm"])
        payload = {
            "schema_version": SCHEMA_VERSION,
            "id": str(args["id"]).strip().lower(),
            "display_name": str(args["display_name"]).strip(),
            "class_profile": str(args.get("class_profile", "Class-B: 5\" Recon")),
            "frame_material": str(args.get("frame_material", "carbon_tube_16mm")),
            "frame_mass_g": float(args["frame_mass_g"]),
            "sled_base_mass_g": float(args.get("sled_base_mass_g", 145.0)),
            "avionics_base_power_w": float(args.get("avionics_base_power_w", 16.0)),
            "prop_diameter_mm": float(args["prop_diameter_mm"]),
            "tip_clearance_mm": float(args.get("tip_clearance_mm", 18.0)),
            "arm_length_mm": arm_mm,
            "arm_width_mm": float(args.get("arm_width_mm", 16.0)),
            "arm_height_mm": float(args.get("arm_height_mm", 16.0)),
            "wall_thickness_mm": float(args.get("wall_thickness_mm", 1.5)),
            "rib_spacing_mm": float(args.get("rib_spacing_mm", 0.0)),
            "youngs_modulus_mpa": float(args.get("youngs_modulus_mpa", 70000.0)),
            "yield_stress_mpa": float(args.get("yield_stress_mpa", 450.0)),
            "prop_guards_enabled": bool(args.get("prop_guards_enabled", True)),
            "frame_color": [0.18, 0.22, 0.26],
            "default_motor_id": str(args.get("default_motor_id", "motor_2207_1950kv")),
            "default_prop_id": str(args.get("default_prop_id", "prop_5x43_3b")),
            "motor_kv": float(args.get("motor_kv", 1950.0)),
            "motor_mass_each_g": float(args.get("motor_mass_each_g", 34.0)),
            "max_thrust_per_motor_g": float(args.get("max_thrust_per_motor_g", 1050.0)),
            "hover_efficiency_g_per_w": float(args.get("hover_efficiency_g_per_w", 6.5)),
            "battery_cells": int(args.get("battery_cells", 4)),
            "battery_capacity_mah": float(args.get("battery_capacity_mah", 3000.0)),
            "battery_mass_g": float(args.get("battery_mass_g", 310.0)),
            "battery_internal_resistance_ohm": 0.040,
            "cruise_speed_mps": float(args.get("cruise_speed_mps", 5.5)),
            "hardpoints": args.get("hardpoints") or create_default_hardpoints(arm_mm),
            "bus_budget": args.get("bus_budget") or create_default_bus_budget(),
        }
        return registry.save_entry("frames", payload, target=str(args.get("target", "custom")))

    if name == "delete_custom_hardware":
        return registry.delete_custom_entry(str(args["category"]), str(args["id"]))

    if name == "run_trade_study":
        return registry.run_trade_study(
            frame_id=str(args["frame_id"]),
            module_ids=[str(m) for m in args.get("module_ids", [])],
            motor_id=args.get("motor_id"),
            prop_id=args.get("prop_id"),
            extra_payload_g=float(args.get("extra_payload_g", 0.0)),
            hardpoint_assignments=args.get("hardpoint_assignments"),
        )

    raise KeyError(f"Unknown tool '{name}'")


def handle_jsonrpc_message(
    registry: BlindspotRegistry, msg: dict[str, Any]
) -> dict[str, Any] | None:
    """Process one MCP JSON-RPC 2.0 request and return the response object (or None for notifications)."""
    method = msg.get("method", "")
    req_id = msg.get("id")
    params = msg.get("params") or {}

    if req_id is None:
        return None

    if method == "initialize":
        return {
            "jsonrpc": "2.0",
            "id": req_id,
            "result": {
                "protocolVersion": PROTOCOL_VERSION,
                "capabilities": {"tools": {}},
                "serverInfo": {"name": SERVER_NAME, "version": SERVER_VERSION},
            },
        }
    if method == "ping":
        return {"jsonrpc": "2.0", "id": req_id, "result": {}}
    if method == "tools/list":
        return {"jsonrpc": "2.0", "id": req_id, "result": {"tools": TOOL_DEFINITIONS}}
    if method == "tools/call":
        tool_name = str(params.get("name", ""))
        tool_args = params.get("arguments") or {}
        try:
            data = _handle_tool_call(registry, tool_name, tool_args)
            is_err = not bool(data.get("ok", True))
            return {
                "jsonrpc": "2.0",
                "id": req_id,
                "result": {
                    "content": [{"type": "text", "text": json.dumps(data, indent=2)}],
                    "isError": is_err,
                },
            }
        except (KeyError, ValueError, TypeError) as exc:
            return {
                "jsonrpc": "2.0",
                "id": req_id,
                "result": {
                    "content": [{"type": "text", "text": json.dumps({"ok": False, "error": str(exc)})}],
                    "isError": True,
                },
            }

    return {
        "jsonrpc": "2.0",
        "id": req_id,
        "error": {"code": -32601, "message": f"Method not found: {method}"},
    }


def serve_stdio(registry: BlindspotRegistry) -> None:
    """Serve MCP JSON-RPC 2.0 over stdin/stdout (newline-delimited JSON)."""
    logger.info(
        "Started %s v%s (builtin=%s, custom=%s)",
        SERVER_NAME,
        SERVER_VERSION,
        registry.builtin_root,
        registry.custom_root,
    )
    for raw_line in sys.stdin:
        line = raw_line.strip()
        if not line:
            continue
        try:
            msg = json.loads(line)
        except json.JSONDecodeError as exc:
            err_resp = {
                "jsonrpc": "2.0",
                "id": None,
                "error": {"code": -32700, "message": f"Parse error: {exc}"},
            }
            sys.stdout.write(json.dumps(err_resp) + "\n")
            sys.stdout.flush()
            continue

        resp = handle_jsonrpc_message(registry, msg)
        if resp is not None:
            sys.stdout.write(json.dumps(resp) + "\n")
            sys.stdout.flush()


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Blindspot Manufacturer Datasheet MCP Server")
    parser.add_argument("--repo-root", type=Path, default=None, help="Path to Blindspot repo root")
    parser.add_argument("--custom-dir", type=Path, default=None, help="Path to Godot user://custom directory")
    parsed = parser.parse_args(argv)
    registry = BlindspotRegistry(repo_root=parsed.repo_root, custom_root=parsed.custom_dir)
    registry.ensure_custom_dirs()
    serve_stdio(registry)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
