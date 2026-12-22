"""Bey Arena data from the workbook to the packaged JSON. Run: python3 -m unittest discover -s tests"""
import json
import os
import re
import shutil
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, ROOT)

import beyblade_arena as ARENA  # noqa: E402
import beyblade_data  # noqa: E402
import beyblade_schema as S  # noqa: E402
import catalog_check  # noqa: E402
import missing_data_tool as M  # noqa: E402
import wanted  # noqa: E402


class Values(unittest.TestCase):
    def test_abilities_text(self):
        self.assertEqual(ARENA.parse_abilities(None), (None, []))
        self.assertEqual(ARENA.parse_abilities(" ; "), (None, []))
        self.assertEqual(ARENA.parse_abilities("none"), ([], []))
        items, wrong = ARENA.parse_abilities("Harden; second wind; magnet(seconds=3, pull=-500)")
        self.assertEqual(wrong, [])
        self.assertEqual([a for a, _ in items], ["harden", "second_wind", "magnet"])
        self.assertEqual(ARENA.format_abilities(items), "harden; second_wind; magnet(seconds=3, pull=-500)")
        # the usual number needs no writing down
        self.assertEqual(ARENA.format_abilities(ARENA.parse_abilities("harden(seconds=2.5)")[0]), "harden")

    def test_abilities_mistakes_are_explained(self):
        for text, says in [("hardn", "did you mean harden"), ("harden(secs=3)", "no number called"),
                           ("harden(seconds=99)", "between 0.5 and 10"), ("harden(seconds=x)", "name=number"),
                           ("harden; harden", "twice"), ("harden(", "can't read")]:
            wrong = ARENA.parse_abilities(text)[1]
            self.assertTrue(wrong and says in wrong[0], (text, wrong))

    def test_clean(self):
        for sheet, col, value, want in [
                ("blades", "diameterMm", "45.2 mm", 45.2), ("blades", "contactPoints", "3.0", 3),
                ("bits", "tipShape", "Flat", "flat"), ("bits", "friction", 0, 0), ("blades", "splitMode", "topbottom", "topBottom"),
                ("blades", "splitTopDataId", 12.0, 12), ("blades", "recoil", "", None), ("blades", "name", "x", "x")]:
            self.assertEqual(ARENA.clean(sheet, col, value), (want, None), (col, value))
        for sheet, col, value in [("blades", "recoil", 11), ("blades", "contactPoints", 2.5), ("bits", "tipShape", "star"),
                                  ("blades", "diameterMm", "wide"), ("blades", "splitTopDataId", "Dran")]:
            kept, problem = ARENA.clean(sheet, col, value)
            self.assertEqual(kept, value)
            self.assertTrue(problem)

    def test_tip_shape_from_name(self):
        for name, want in [("Low Flat", "flat"), ("Gear Needle", "needle"), ("Gear Flat", "gear"),
                           ("Rubber Accel", "rubber"), ("Quake", None), ("", None)]:
            self.assertEqual(ARENA.tip_shape_from_name(name), want, name)

    def test_same_numbers_as_the_app(self):
        with open(os.path.join(ROOT, "app_features/bey_arena/engine/config/feel_config.dart"), encoding="utf-8") as f:
            dart = f.read()
        tip = r"TipFeel\(aggression: ([\d.]+), unbalance: ([\d.]+), orbitRadius: ([\d.]+), grip: ([\d.]+)\)"
        shapes = {k: tuple(map(float, v)) for k, *v in re.findall(rf"'(\w+)': {tip}", dart)}
        self.assertEqual(shapes, {k: tuple(map(float, v)) for k, v in ARENA.USUAL_TIP.items()})
        self.assertEqual(set(shapes), set(ARENA.TIP_SHAPES))
        kinds = {k: tuple(map(float, v)) for k, *v in re.findall(rf"Archetype\.(\w+): {tip}", dart)}
        self.assertEqual({k: v for k, v in kinds.items() if k != "unknown"},
                         {k: tuple(map(float, v)) for k, v in ARENA.USUAL_BIT.items()})
        for i, name in enumerate(["bladeContactPoints", "bladeUnbalance", "bladeRecoil"]):
            block = re.search(rf"this\.{name} = const \{{(.*?)\}}", dart, re.S).group(1)
            got = {k: float(v) for k, v in re.findall(r"Archetype\.(\w+): ([\d.]+)", block)}
            self.assertEqual({k: got[k] for k in ARENA.USUAL_BLADE},
                             {k: float(v[i]) for k, v in ARENA.USUAL_BLADE.items()}, name)
        self.assertIn(f"this.ratchetUnbalance = {ARENA.USUAL_RATCHET_UNBALANCE}", dart)

    def test_app_has_the_same_abilities_file(self):
        self.assertFalse(ARENA.app_copy_differs())

    def test_arena_picks_exist_in_the_catalog(self):
        self.assertEqual(ARENA.arena_pick("blades", "KnightShield"), "harden")
        self.assertEqual(ARENA.arena_pick("blades", "GolemRock"), "harden(seconds=3)")
        self.assertEqual(ARENA.arena_pick("bits", "Ignition"), "blaze_trail")
        self.assertIsNone(ARENA.arena_pick("bits", "Flat"))


class Workbook(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.dir)
        self.path = os.path.join(self.dir, "beyblade_parts.xlsx")
        shutil.copy(os.path.join(ROOT, "samples", "beyblade_parts.xlsx"), self.path)
        shutil.copytree(os.path.join(ROOT, "samples", "models"), os.path.join(self.dir, "models"))
        self.eng = M.Engine(log=lambda m: None)
        self.eng.open(self.path)

    def test_edit_scope_and_fill(self):
        e, sheet = self.eng, "Parts_X_Blades"
        ordinary = {f["field"] for f in e.analyze(sheet)["fields"]}
        self.assertFalse(ordinary & ARENA.ALL_COLUMNS, "arena columns never count as ordinary gaps")
        arena = e.analyze(sheet, "arena")
        self.assertEqual([f["field"] for f in arena["fields"]], ARENA.essential("blades"))
        row = next(r for r in e.rows(sheet, include_optional="arena")["rows"] if "recoil" in r["missing"])
        before = next(s for s in e.summary()["sheets"] if s["name"] == sheet)["arenaMissing"]
        e.set_values(sheet, row["id"], {"diameterMm": "48", "contactPoints": 3, "unbalance": 5, "recoil": "6.5",
                                        "abilities": "Harden ; ghost(seconds=1.5)"})
        got = e.row(sheet, row["id"], with_image=False)
        self.assertEqual(got["arenaMissing"], [])
        self.assertEqual(got["values"]["abilities"], "harden; ghost(seconds=1.5)")
        after = next(s for s in e.summary()["sheets"] if s["name"] == sheet)["arenaMissing"]
        self.assertEqual(after, before - 1)
        with self.assertRaisesRegex(ValueError, "between 0 and 10"):
            e.set_values(sheet, row["id"], {"recoil": 12})
        with self.assertRaisesRegex(ValueError, "did you mean harden"):
            e.set_values(sheet, row["id"], {"abilities": "hardenn"})
        self.assertFalse([p for p in e.proposals(sheet) if p["source"].startswith("arena")])
        fills = e.proposals(sheet, arena=True)
        self.assertIn("contactPoints", {p["field"] for p in fills})
        self.assertNotIn("diameterMm", {p["field"] for p in fills if p["source"].startswith("arena")})
        e.apply(sheet, fills)
        left = {f["field"]: f["missing"] for f in e.analyze(sheet, "arena")["fields"]}
        self.assertEqual(left["recoil"], 0)

    def test_set_many_is_one_undo_step(self):
        e, sheet = self.eng, "Parts_X_Blades"
        ids = [r["id"] for r in e.rows(sheet)["rows"]]
        kept = e.row(sheet, 65, False)["values"]["recoil"]
        res = e.set_many(sheet, ids, {"recoil": "4"}, only_empty=True)
        self.assertEqual(res, {"changed": len(ids) - 1, "rows": len(ids) - 1})
        self.assertEqual(e.row(sheet, 65, False)["values"]["recoil"], kept)
        with self.assertRaises(ValueError):
            e.set_many(sheet, ids, {"recoil": "40"})
        e.undo()
        left = {f["field"]: f["missing"] for f in e.analyze(sheet, "arena")["fields"]}
        self.assertEqual(left["recoil"], len(ids) - 1)

    def test_field_info_covers_every_column(self):
        for s in M.data_sheets(self.eng.book):
            info = self.eng.field_info(s)["fields"]
            self.assertEqual(set(info), set(self.eng.book.headers(self.eng.book.wb[s])))
        blades = self.eng.field_info("Parts_X_Blades")["fields"]
        self.assertEqual((blades["recoil"]["kind"], blades["recoil"]["group"]), ("rating", "arena"))
        self.assertEqual(blades["type"]["choices"], S.BEY_TYPES)
        self.assertEqual(blades["wbolegality"]["kind"], "flag")
        json.dumps(self.eng.arena_info())

    def test_renumber_follows_split_halves(self):
        e, sheet = self.eng, "Parts_X_Blades"
        ids = [r["id"] for r in e.rows(sheet)["rows"]]
        e.set_values(sheet, ids[0], {"splitTopDataId": ids[1], "splitBottomDataId": ids[2]})
        names = {r["id"]: r["name"] for r in e.rows(sheet)["rows"]}
        want = [names[ids[1]], names[ids[2]]]
        me = names[ids[0]]
        e.renumber(sheet)
        now = {r["id"]: r["name"] for r in e.rows(sheet)["rows"]}
        rid = next(i for i, n in now.items() if n == me and e.row(sheet, i, False)["values"].get("splitTopDataId"))
        v = e.row(sheet, rid, False)
        self.assertEqual([now[v["values"][c]] for c in ARENA.SPLIT_IDS], want)
        self.assertEqual(v["linkNames"]["splitTopDataId"], want[0])

    def test_old_workbook_gets_the_columns_and_lists(self):
        import openpyxl
        wb = openpyxl.load_workbook(self.path)
        ws = wb["Lists"]
        for c in list(ws[1]):
            if c.value in ("tipShape", "splitMode"):
                for r in range(1, ws.max_row + 1):
                    ws.cell(r, c.column).value = None
        bits = wb["Parts_X_Bits"]
        for c in list(bits[1]):
            if c.value in ARENA.ALL_COLUMNS:
                c.value = f"old_{c.value}"
        old = os.path.join(self.dir, "old_parts.xlsx")
        wb.save(old)
        e = M.Engine(log=lambda m: None)
        added = e.open(old)["addedColumns"]
        self.assertIn("Parts_X_Bits.tipShape", added)
        heads = [c.value for c in e.book.wb["Lists"][1]]
        self.assertEqual(heads.count("tipShape"), 1)

    def test_packaged_and_checked(self):
        e = self.eng
        blade, bit = (e.rows(s)["rows"][0]["id"] for s in ("Parts_X_Blades", "Parts_X_Bits"))
        e.set_values("Parts_X_Blades", blade, {"diameterMm": 47.5, "abilities": "none"})
        e.set_values("Parts_X_Bits", bit, {"tipShape": "Flat", "friction": 7, "abilities": "blaze_trail"})
        ws = e.book.wb["Parts_X_Bits"]  # typed in Excel, past the tool's checks
        ws.cell(M.find_row(e.book, "Parts_X_Bits", bit), e.book.headers(ws)["aggression"]).value = "very"
        e.book.dirty = True
        e.save()
        out = os.path.join(self.dir, "data")
        log = []
        beyblade_data.package([self.path], out, "https://example.com/", log=log.append)
        sheets = catalog_check.load_sheets(out)
        b = next(x for x in sheets["blades"] if x["dataID"] == str(blade))
        t = next(x for x in sheets["bits"] if x["dataID"] == str(bit))
        self.assertEqual((b["diameterMm"], b["abilities"]), (47.5, "none"))
        self.assertEqual((t["tipShape"], t["friction"], t["abilities"], t["aggression"]), ("flat", 7, "blaze_trail", "very"))
        r = catalog_check.check(sheets)
        self.assertTrue(any("aggression" in m for _, _, m in r.warnings))
        self.assertFalse(any("aggression" in m for _, _, m in r.errors))
        asked = {f for i in wanted.build(sheets)["items"] for f in i["missing"]}
        self.assertFalse(asked & ARENA.ALL_COLUMNS)

    def test_split_checks(self):
        rows = [{"dataID": "1", "splitTopDataId": "2"}, {"dataID": "2", "splitTopDataId": "2", "splitBottomDataId": "9"}]
        said = " / ".join(m for _, m in ARENA.check_rows("blades", rows))
        for part in ("only one half", "own half", "#9 is not"):
            self.assertIn(part, said)


if __name__ == "__main__":
    unittest.main()
