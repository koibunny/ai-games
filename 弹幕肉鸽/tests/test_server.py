"""使用临时配置与战绩文件验证服务端，不修改玩家记录。"""
import json
import os
import sys
import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor
from unittest.mock import patch

sys.path.insert(0, os.path.dirname(os.path.dirname(__file__)))
import bullet_rogue as game


class ServerTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        for key, name in [("LB_F", "scores.json"), ("CFG_F", "config.json")]:
            patcher = patch.object(game, key, os.path.join(self.tmp.name, name))
            patcher.start()
            self.addCleanup(patcher.stop)
        self.cfg = dict(game.DEFAULT_CFG)
        self.app = game.create_app(lambda: self.cfg, lambda: game.DEFAULT_CARDS)
        self.app.testing = True
        self.client = self.app.test_client()

    def record(self, difficulty="normal", score=100, **extra):
        rid = self.client.post("/api/run", json={"difficulty": difficulty}).json["run_id"]
        value = dict(run_id=rid, name="试飞员", score=score, wave=1, time=0,
                     graze=0, kills=1, cards=1, difficulty=difficulty)
        value.update(extra)
        return value

    def test_page_and_modules(self):
        res = self.client.get("/")
        self.assertEqual(res.status_code, 200)
        self.assertIn(b"GAME_RULES", res.data)
        for asset in ["game.css", "flight-theme.css", "systems.js", "ship.js", "favicon.svg"]:
            with self.client.get("/static/" + asset) as response:
                self.assertEqual(response.status_code, 200)

    def test_json_and_number_validation(self):
        for body in [[], [1], 42, "text"]:
            self.assertEqual(self.client.post("/api/score", json=body).status_code, 400)
        for number in [-1, "100", 1.5, True, 2_000_000_001]:
            self.assertEqual(self.client.post("/api/score", json=self.record(score=number)).status_code, 400)

    def test_run_timing_and_difficulty(self):
        value = self.record(time=50)
        self.assertEqual(self.client.post("/api/score", json=value).status_code, 400)
        value = self.record(wave=5)
        self.assertEqual(self.client.post("/api/score", json=value).status_code, 400)
        value = self.record()
        value["difficulty"] = "hell"
        self.assertEqual(self.client.post("/api/score", json=value).status_code, 400)

    def test_idempotent_submission(self):
        value = self.record(name="<b>名字</b>")
        a = self.client.post("/api/score", json=value)
        b = self.client.post("/api/score", json=value)
        self.assertEqual(a.status_code, 200)
        self.assertEqual(a.json, b.json)
        self.assertEqual(len(game.load_lb()), 1)

    def test_failed_write_can_retry(self):
        value = self.record()
        with patch.object(game, "save_lb", side_effect=OSError("disk full")):
            self.assertEqual(self.client.post("/api/score", json=value).status_code, 503)
        self.assertEqual(self.client.post("/api/score", json=value).status_code, 200)

    def test_difficulties_keep_separate_records(self):
        self.cfg["max_leaderboard"] = 1
        for difficulty in game.DIFF_NAME:
            for score in (10, 20):
                self.assertEqual(self.client.post("/api/score", json=self.record(difficulty, score)).status_code, 200)
        rows = game.load_lb()
        self.assertEqual(len(rows), 3)
        self.assertTrue(all(r["score"] == 20 for r in rows))

    def test_parallel_writers_do_not_lose_scores(self):
        records = [self.record(score=i) for i in range(12)]
        def submit(value):
            with self.app.test_client() as client:
                return client.post("/api/score", json=value).status_code
        with ThreadPoolExecutor(max_workers=4) as executor:
            self.assertEqual(list(executor.map(submit, records)), [200] * 12)
        self.assertEqual(len(game.load_lb()), 12)

    def test_untrusted_card_data(self):
        for card in [dict(id="constructor"), dict(id="custom", stat="damage", value=float("nan")),
                     dict(id="custom", stat="unknown", value=1), dict(id="custom")]:
            with self.assertRaises(ValueError):
                game.norm_card(card)
        for card in game.DEFAULT_CARDS:
            self.assertEqual(game.norm_card(card)["id"], card["id"])

    def test_config_clamps_and_preserves_zero(self):
        game.atomic_json(game.CFG_F, {"difficulty": "bad", "fx_level": 99, "music_volume": 0, "bg_alpha": 0})
        cfg = game.load_cfg()
        self.assertEqual(cfg["difficulty"], "normal")
        self.assertEqual(cfg["fx_level"], 2)
        self.assertEqual(cfg["music_volume"], 0)
        self.assertEqual(cfg["bg_alpha"], 0)
        self.assertEqual(cfg["sakura_public_url"], "")

    def test_request_size_limit(self):
        self.assertEqual(self.client.post("/api/event", json={"text": "x" * 17000}).status_code, 413)


if __name__ == "__main__":
    unittest.main(verbosity=2)
