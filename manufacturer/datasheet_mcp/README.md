# Blindspot Datasheet-to-Module MCP Server (`manufacturer/` Only)

> **Build Isolation:** This directory lives under `manufacturer/` and is automatically excluded from all Public Release `.pck` exports (`export_presets.cfg`).

A zero-dependency Python 3.11+ **Model Context Protocol (MCP)** stdio server that lets an AI agent ingest a real hardware PDF datasheet (e.g., a TI 60 GHz mmWave radar array, 3D RGB-D camera, brushless motor, or propeller) and directly generate validated Blindspot `schema_version: 1` JSON files that hot-reload live inside the **Blindspot Workbench**.

## Exposed MCP Tools
- `list_hardware` — Inspect built-in (`res://data/`) and custom (`user://custom/`) hardware entries.
- `create_module` — Create/update a validated sensor/payload module JSON (hardpoints, bus ports, power rail, visual envelope, capabilities, and SLAM profile).
- `create_motor` — Create/update a validated brushless motor JSON (auto-generates a 4-point thrust curve if omitted).
- `create_prop` — Create/update a validated propeller JSON (`diameter_in`, `pitch_in`, `blade_count`, `chord_mm`, `ct`, `cq`, `ducted`, `max_rpm`).
- `create_frame` — Create/update a validated airframe JSON (auto-populates scaled default hardpoints & companion bus budgets if omitted).
- `delete_custom_hardware` — Delete a custom entry from `user://custom/`.
- `run_trade_study` — Run the exact Blindspot mass, T/W, 1 km range, cantilever deflection/SF, hardpoint, 3D prop-clearance, bus/power rail, and 3D CG solver against any built-in + custom build.

## MCP Client Configuration
Add this entry to your local MCP client config (Antigravity / Claude / Cursor):

```json
{
  "mcpServers": {
    "blindspot-datasheet": {
      "command": "python3",
      "args": ["/home/kyle/step-sister/manufacturer/datasheet_mcp/server.py"]
    }
  }
}
```

Optional environment variables:
- `BLINDSPOT_REPO_ROOT` — Override path to the Blindspot repo root.
- `BLINDSPOT_CUSTOM_DIR` — Override target `user://custom/` directory (auto-detects Godot's `app_userdata/{step_sister,Blindspot}/custom` by default).

## Running Tests
```bash
python3 -m unittest discover -s manufacturer/datasheet_mcp/tests -v
```
