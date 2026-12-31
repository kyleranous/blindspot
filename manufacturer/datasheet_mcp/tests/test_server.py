"""Unit & stdio JSON-RPC integration tests for Blindspot Datasheet MCP Server."""

from __future__ import annotations

import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

MCP_DIR = Path(__file__).resolve().parents[1]
if str(MCP_DIR) not in sys.path:
    sys.path.insert(0, str(MCP_DIR))

from registry import BlindspotRegistry  # noqa: E402
from server import handle_jsonrpc_message  # noqa: E402


class DatasheetMcpTest(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.custom_dir = Path(self._tmp.name) / "custom"
        self.registry = BlindspotRegistry(custom_root=self.custom_dir)
        self.registry.ensure_custom_dirs()

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def test_builtin_catalog_and_trade_study_parity(self) -> None:
        listed = self.registry.list_hardware()
        self.assertEqual(len(listed["categories"]["frames"]), 4)
        self.assertEqual(len(listed["categories"]["modules"]), 11)
        self.assertEqual(len(listed["categories"]["motors"]), 4)
        self.assertEqual(len(listed["categories"]["props"]), 5)

        ts = self.registry.run_trade_study(
            frame_id="cardboard_box_5in",
            module_ids=[
                "orbbec_gemini2",
                "optical_flow_tof",
                "ultrasonic_glass",
                "rc_elrs",
                "spotlight_ir",
                "wireless_charger_dock",
            ],
        )
        self.assertTrue(ts["ok"])
        res = ts["result"]
        self.assertTrue(res["all_pass"])
        self.assertAlmostEqual(res["total_mass_g"], 885.0, delta=0.5)
        self.assertAlmostEqual(res["tw_ratio"], 4.29, delta=0.02)
        self.assertGreaterEqual(res["min_prop_clearance_mm"], 8.0)

    def test_create_module_motor_prop_frame_and_trade_study(self) -> None:
        # 1. Create custom 60GHz mmWave radar from datasheet
        r_mod = handle_jsonrpc_message(
            self.registry,
            {
                "jsonrpc": "2.0",
                "id": 1,
                "method": "tools/call",
                "params": {
                    "name": "create_module",
                    "arguments": {
                        "id": "ti_iwr6843_isk",
                        "display_name": "TI IWR6843ISK 60GHz Radar",
                        "module_type": "mmwave_radar",
                        "protocol": "spi_uart",
                        "mass_g": 26.0,
                        "power_draw_w": 1.7,
                        "preferred_hardpoint": "LEFT_RAIL",
                        "visual_size_mm": [48, 16, 48],
                        "capabilities": ["slam_range", "glass_reflector"],
                        "slam_profile": {
                            "sensor_kind": "mmwave_rf",
                            "short_label": "IWR6843",
                            "fov_deg": 120.0,
                            "ray_count": 32,
                            "max_range_m": 15.0,
                            "trust_weight": 0.80,
                        },
                    },
                },
            },
        )
        assert r_mod is not None
        body = json.loads(r_mod["result"]["content"][0]["text"])
        self.assertTrue(body["ok"])
        self.assertTrue((self.custom_dir / "modules" / "ti_iwr6843_isk.json").is_file())

        # 2. Create custom motor + prop + frame
        for tool_name, arguments in (
            (
                "create_motor",
                {"id": "t_motor_f60", "display_name": "T-Motor F60 Pro 1950KV", "kv": 1950, "mass_g": 33.5, "max_thrust_g": 1320},
            ),
            (
                "create_prop",
                {"id": "hq_5x43_v2s", "display_name": "HQProp 5x4.3x3 V2S", "diameter_in": 5.0, "pitch_in": 4.3},
            ),
            (
                "create_frame",
                {"id": "custom_x5_proto", "display_name": "Custom X5 Carbon Proto", "frame_mass_g": 190, "prop_diameter_mm": 127, "arm_length_mm": 140},
            ),
        ):
            resp = handle_jsonrpc_message(
                self.registry,
                {"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {"name": tool_name, "arguments": arguments}},
            )
            assert resp is not None
            self.assertFalse(resp["result"]["isError"])

        # 3. Evaluate the brand-new custom stack end-to-end
        ts = self.registry.run_trade_study(
            frame_id="custom_x5_proto",
            motor_id="t_motor_f60",
            prop_id="hq_5x43_v2s",
            module_ids=["orbbec_gemini2", "ti_iwr6843_isk", "optical_flow_tof", "rc_elrs"],
        )
        self.assertTrue(ts["ok"])
        self.assertTrue(ts["result"]["all_pass"])
        self.assertLess(ts["result"]["cg_offset_mm"][0], 0.0)  # Shifted left by LEFT_RAIL radar

    def test_validation_rejects_bad_id(self) -> None:
        resp = handle_jsonrpc_message(
            self.registry,
            {
                "jsonrpc": "2.0",
                "id": 9,
                "method": "tools/call",
                "params": {
                    "name": "create_motor",
                    "arguments": {"id": "INVALID ID!", "display_name": "Bad", "kv": -1, "mass_g": 10, "max_thrust_g": 0},
                },
            },
        )
        assert resp is not None
        self.assertTrue(resp["result"]["isError"])
        data = json.loads(resp["result"]["content"][0]["text"])
        self.assertFalse(data["ok"])
        self.assertGreaterEqual(len(data["errors"]), 3)

    def test_stdio_jsonrpc_subprocess_roundtrip(self) -> None:
        server_py = MCP_DIR / "server.py"
        requests = "\n".join(
            json.dumps(r)
            for r in (
                {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}},
                {"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}},
                {
                    "jsonrpc": "2.0",
                    "id": 3,
                    "method": "tools/call",
                    "params": {"name": "list_hardware", "arguments": {"category": "motors"}},
                },
            )
        ) + "\n"
        proc = subprocess.run(
            [sys.executable, str(server_py), "--custom-dir", str(self.custom_dir)],
            input=requests,
            capture_output=True,
            text=True,
            timeout=10,
            check=True,
        )
        lines = [json.loads(ln) for ln in proc.stdout.strip().splitlines()]
        self.assertEqual(len(lines), 3)
        self.assertEqual(lines[0]["result"]["serverInfo"]["name"], "blindspot-datasheet-mcp")
        tool_names = {t["name"] for t in lines[1]["result"]["tools"]}
        self.assertTrue(
            {"create_module", "create_motor", "create_prop", "create_frame", "run_trade_study"}.issubset(tool_names)
        )
        motors_payload = json.loads(lines[2]["result"]["content"][0]["text"])
        self.assertEqual(len(motors_payload["categories"]["motors"]), 4)


if __name__ == "__main__":
    unittest.main()
