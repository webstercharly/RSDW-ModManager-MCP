from __future__ import annotations

import importlib.util
from pathlib import Path
import unittest
from unittest.mock import patch

MODULE_PATH = Path(__file__).resolve().parents[1] / "dragonwilds_mcp.py"
SPEC = importlib.util.spec_from_file_location("dragonwilds_public_mcp", MODULE_PATH)
assert SPEC and SPEC.loader
SERVER = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(SERVER)


class PublicBoundaryTests(unittest.TestCase):
    def test_capabilities_are_read_only(self) -> None:
        result = SERVER.capabilities()
        self.assertEqual(result["mode"], "read_only")
        self.assertFalse(result["live_actions_enabled"])
        self.assertEqual(result["capabilities"]["actions"], {})
        self.assertFalse(result["safety"]["game_state_writes"])

    def test_player_status_uses_observation_request(self) -> None:
        with patch.object(SERVER, "request_game", return_value={"world_ready": True}) as request:
            self.assertTrue(SERVER.player_status()["world_ready"])
        request.assert_called_once_with("player_status", 6)

    def test_scan_is_bounded(self) -> None:
        with patch.object(SERVER, "request_game", return_value={"samples": []}) as request:
            SERVER.scan_nearby("chests", 250, 2, True)
        request.assert_called_once_with(
            "scan", 15, category="chests", range_m=250, samples=2, include_emptied=True
        )

    def test_boss_states_is_observation_only(self) -> None:
        with patch.object(SERVER, "request_game", return_value={"bosses": []}) as request:
            SERVER.boss_states("all", 2000)
        request.assert_called_once_with("boss_states", 15, scope="all", range_m=2000)

    def test_profile_counts_saved_move_warnings_and_redacts_timings(self) -> None:
        game = "[2026.11.24-21.08.52:476][655]LogNetPlayerMovement: Warning: CreateSavedMove: Hit limit of 96 saved moves"
        loader = r"[2026-11-24 21:06:19.207] [Lua] [ModManager] Store save C:\Users\alice\settings"
        with patch.object(SERVER, "tail", side_effect=[game, loader]), patch.object(SERVER, "request_game") as request:
            result = SERVER.profile_session()
        self.assertEqual(result["saved_move_limit_warnings"], 1)
        self.assertEqual(result["last_saved_move_limit_warning_times"], ["2026.11.24-21.08.52:476"])
        self.assertIn("%USERPROFILE%", result["mod_timings"][0])
        request.assert_not_called()

    def test_redaction(self) -> None:
        text = r"C:\Users\alice\file aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
        self.assertEqual(SERVER.redact(text), r"%USERPROFILE%\file <redacted-id>")


if __name__ == "__main__":
    unittest.main()
