# -*- coding: utf-8 -*-
"""合成标识闸门自证 (v1.20.1)。

闸门本身是 CI 的第一道防线, 但此前没有任何测试: 正则漏掉 /home/<user> 这种
路径时闸门会安静放行。这里对 check() 直接喂样本字符串, 断言会报/不会报。
注意: 违规样本用字符串拼接写, 避免测试文件自己被闸门扫到。
"""
import importlib.util
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
GATE = ROOT / "tests" / "check_synthetic_ids.py"


def load_gate():
    spec = importlib.util.spec_from_file_location("check_synthetic_ids", GATE)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class SyntheticIdGateTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.gate = load_gate()

    def scan(self, text):
        found = []
        self.gate.check("sample.R", text, found)
        return found

    def test_home_user_path_is_flagged(self):
        bad = "setwd('" + "/home/" + "labuser/project')"
        self.assertTrue(self.scan(bad))

    def test_share_home_user_path_is_flagged(self):
        bad = "out <- '" + "/share/" + "home/labuser/out'"
        self.assertTrue(self.scan(bad))

    def test_allowlisted_home_paths_pass(self):
        self.assertEqual(self.scan('x <- "/home/demo/data"\ny <- "/share/home/demo/out"'), [])

    def test_windows_drive_outside_allowlist_is_flagged(self):
        bad = "D" + ":" + chr(92) + "project" + chr(92) + "data"
        self.assertTrue(self.scan(bad))

    def test_allowlisted_drive_passes(self):
        self.assertEqual(self.scan('C:\\Users\\demo\\data'), [])


if __name__ == "__main__":
    unittest.main()
