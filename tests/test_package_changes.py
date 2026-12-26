"""The "What changed" report of the packager. Run: python -m unittest discover -s tests"""
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import beyblade_data as D  # noqa: E402
import beyblade_schema as S  # noqa: E402


class Changes(unittest.TestCase):
    def report(self, prev, new):
        with tempfile.TemporaryDirectory() as d:
            for name, rows in new.items():
                (Path(d) / f"{name}.json").write_text(json.dumps(rows), encoding="utf-8")
            lines = []
            D.report_changes(d, prev, "2026-12-16T16:14:36+00:00", [], [], {"packagedAt": "now"}, lines.append)
            return json.loads((Path(d) / "_package_diff.json").read_text(encoding="utf-8"))["sheets"], "\n".join(lines)

    def test_first_bladers(self):
        """bladers.json was there, empty: this stopped the packager."""
        diff, text = self.report({"bladers": []}, {"bladers": [{"bladerID": f"BL{i}", "name": "x"} for i in range(1, 11)]})
        self.assertEqual(diff["bladers"]["rowsAdded"][:2], ["BL1", "BL2"])
        self.assertIn("bladers: +10 rows (BL1, BL2", text)

    def test_every_combo_of_a_set_counts(self):
        old = [{"stockComboID": "SC1", "productID": "P1", "name": "a"}, {"stockComboID": "SC2", "productID": "P1", "name": "b"}]
        new = [dict(old[0], name="changed"), old[1], {"stockComboID": "SC3", "productID": "P1", "name": "c"}]
        diff, _ = self.report({"stockCombos": old}, {"stockCombos": new})
        self.assertEqual((diff["stockCombos"]["rowsAdded"], diff["stockCombos"]["rowsChanged"]), (["SC3"], ["SC1"]))

    def test_every_tab_has_a_key(self):
        for cfg in S.SHEETS.values():
            for row in ({c: "1" for c in cfg["columns"]}, {"name": "no id"}):
                self.assertIsInstance(D._row_key(cfg["json"], row), str)


if __name__ == "__main__":
    unittest.main()
