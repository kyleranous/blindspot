# step_sister — Modular Autonomous Quadcopter Drone (Godot 4 Simulator)

Godot 4.8 digital twin and simulation project for the **Modular Autonomous Quadcopter Drone** platform.

See [docs/modular-autonomous-quadcopter-drone-design-document.md](docs/modular-autonomous-quadcopter-drone-design-document.md) for the full system architecture, Milestone 1 GPS-denied recon spec, hardware modularity design, and simulator requirements.

---

## Prerequisites

- **Godot Engine:** `4.8` (Forward Plus renderer, Jolt Physics)
- **Node.js:** `>= 18.0.0` (required only if using the Godot Antigravity MCP addon)

---

## Approved Addons (`addons/` is gitignored)

The `addons/` directory is intentionally excluded from Git via `.gitignore` to keep third-party plugin code out of version control. Install approved addons locally after cloning this repository.

### 1. Godot Antigravity MCP (`v3.2.1`)

- **Repository:** https://github.com/kmaksuut/godot-antigravity-mcp
- **Purpose:** Real-time WebSocket (`ws://127.0.0.1:6572`) and HTTP fallback (`127.0.0.1:6571`) bridge connecting the live Godot 4 Editor and runtime playtests to Antigravity.

#### Installation
1. Download or clone `godot-antigravity-mcp` (`v3.2.1`) and copy its `addons/godot_antigravity_mcp/` directory into this project's `addons/` folder:
   ```text
   addons/godot_antigravity_mcp/
   ```
   *(If installed via a GitHub archive into a nested folder, ensure the enabled plugin path in `project.godot` matches your local folder path.)*
2. Open the project in Godot 4.8.
3. Go to **Project → Project Settings → Plugins** and enable **Godot Antigravity MCP**.
4. Verify the `GodotAntigravityRuntime` autoload is registered under **Project → Project Settings → Globals → Autoload** (the plugin registers this automatically when enabled).

#### Antigravity MCP Configuration
In `~/.gemini/config/plugins/godot-antigravity-mcp/mcp_config.json` (or your global `~/.gemini/config/mcp_config.json`):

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

**Configuration notes:**
- **Use a short server key (`"godot"`):** Antigravity enforces a 64-character limit on internal MCP tool names (`mcp_<plugin>_<server>_<tool>`). Using a long server key like `"godot-antigravity-mcp"` causes most Godot tools to be dropped.
- **Use absolute paths for `command` and `GODOT_PATH`:** Background services (such as `agy remote-control serve`) do not load interactive shell profiles like NVM or `~/.local/bin` into `$PATH`. Point `command` directly to your `node` binary (e.g., `~/.nvm/versions/node/<version>/bin/node`) and `GODOT_PATH` to your `godot` binary (e.g., `~/.local/bin/godot`).
- **Verify:** With the Godot Editor open, ask Antigravity to run `godot_status` and confirm `"ws_connected": true` and `"reachable": true`.

---

## Adding New Approved Addons

When introducing a new third-party Godot addon to the project:
1. Install and test it locally inside `addons/` (remains untracked by Git).
2. Document its name, pinned version/commit, source URL, and setup/configuration steps in the **Approved Addons** section above before committing scenes or scripts that depend on it.
