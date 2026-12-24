"""Stock combos out of the releases the parts name, and ids of the other workbook. Run: python -m unittest discover -s tests"""
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import beyblade_schema as S  # noqa: E402
import catalog_check as K  # noqa: E402
import missing_data_tool as M  # noqa: E402
import stock_combos as C  # noqa: E402
from beyblade_store import Book  # noqa: E402

X = {"hobbyName": "Beyblade", "hobbyGeneration": "X"}
PARTS = {
    "blades": [
        {"dataID": 1, "name": "DranSword", "code": "BX-01", "edition": "DranSword 3-60F"},
        {"dataID": 2, "name": "DranSword", "code": "BX-00", "edition": "DranSword 3-60F (Metal Coat: Gold)", "parentPartId": 1,
         "variantLabel": "Metal Coat: Gold"},
        {"dataID": 3, "name": "HellsScythe", "code": "BX-08", "edition": "3on3 Deck Set (HellsScythe 3-80B)"},
        {"dataID": 4, "name": "BulletGriffon", "code": "UX-19", "edition": "BulletGriffon H", "integratedRatchet": 1},
        {"dataID": 5, "name": "KnightShield", "code": "F9583", "edition": "Helm Knight 3-60F"}],
    "ratchets": [
        {"dataID": 1, "name": "3-60", "code": "BX-01", "edition": "DranSword 3-60F"},
        {"dataID": 2, "name": "3-80", "code": "BX-08", "edition": "3on3 Deck Set (HellsScythe 3-80B)"},
        {"dataID": 3, "name": "3-60", "code": "BX-08", "edition": "3on3 Deck Set (DranSword 3-60F)", "parentPartId": 1},
        {"dataID": 4, "name": "3-60", "code": "F9583", "edition": "Helm Knight 3-60F", "parentPartId": 1},
        {"dataID": 5, "name": "1-60", "code": "CX-13", "edition": "BahamutBlitz BK1-60F"},
        {"dataID": 6, "name": "1-60", "code": "CX-05 01", "edition": "Random Booster Vol. 6 01 (HellsReaper T1-60F)"}],
    "bits": [
        {"dataID": 1, "name": "Flat", "baseName": "F", "code": "BX-01", "edition": "DranSword 3-60F"},
        {"dataID": 2, "name": "Ball", "baseName": "B", "code": "BX-08", "edition": "3on3 Deck Set (HellsScythe 3-80B)"},
        {"dataID": 3, "name": "Hexa", "baseName": "H", "code": "UX-19", "edition": "BulletGriffon H"},
        {"dataID": 4, "name": "Flat", "baseName": "F", "code": "BX-08", "edition": "3on3 Deck Set (DranSword 3-60F)",
         "parentPartId": 1},
        {"dataID": 5, "name": "Flat", "baseName": "F", "code": "F9583", "edition": "Helm Knight 3-60F", "parentPartId": 1},
        {"dataID": 6, "name": "Flat", "baseName": "F", "code": "CX-13", "edition": "BahamutBlitz BK1-60F", "parentPartId": 1},
        {"dataID": 7, "name": "Flat", "baseName": "F", "code": "CX-05 01", "parentPartId": 1,
         "edition": "Random Booster Vol. 6 01 (HellsReaper T1-60F)"}],
    "lockChips": [{"dataID": 1, "name": "Bahamut", "code": "CX-13", "edition": "BahamutBlitz BK1-60F"},
                  {"dataID": 2, "name": "Hells", "code": "CX-05 01", "edition": "Random Booster Vol. 6 01 (HellsReaper T1-60F)"}],
    "metalBlades": [{"dataID": 1, "name": "Blitz", "code": "CX-13", "edition": "BahamutBlitz BK1-60F"}],
    "overBlades": [{"dataID": 1, "name": "Break", "code": "CX-13", "edition": "BahamutBlitz BK1-60F"}],
    "assistBlades": [{"dataID": 1, "name": "Knuckle", "code": "CX-13", "edition": "BahamutBlitz BK1-60F"},
                     {"dataID": 2, "name": "Turn", "code": "CX-05 01",
                      "edition": "Random Booster Vol. 6 01 (HellsReaper T1-60F)"}],
    "mainBlades": [{"dataID": 1, "name": "Reaper", "code": "CX-05 01",
                    "edition": "Random Booster Vol. 6 01 (HellsReaper T1-60F)"}],
}
PRODUCTS = [
    {"productID": "P1", "productName": "Starter DranSword 3-60F", "sku": "BX-01"},
    {"productID": "P2", "productName": "DranSword 3-60F (Metal Coat: Gold)", "sku": "BX-00"},
    {"productID": "P3", "productName": "3on3 Deck Set", "sku": "BX-08"},
    {"productID": "P4", "productName": "Booster BulletGriffon H", "sku": "UX-19"},
    {"productID": "P5", "productName": "Booster BahamutBlitz BK1-60F", "sku": "CX-13"},
    {"productID": "P6", "productName": "Random Booster Vol. 6", "sku": "CX-05"},
    {"productID": "P7", "productName": "Random Booster HellsReaper T1-60F", "sku": "CX-05 01", "parentProductId": "P6"},
    {"productID": "P8", "productName": "Helm Knight 3-60F", "sku": "F9583"},
    {"productID": "P9", "productName": "WizardRod 3-60B", "sku": "UX-03"},
    {"productID": "P10", "productName": "3-60 (Gold Ver.)", "sku": "BX-00"},
    {"productID": "P11", "productName": "Winder Launcher", "sku": "BX-11"},
]


def found(products=PRODUCTS, contents=(), combos=(), parts=PARTS):
    return C.suggest([{**X, **p} for p in products], contents, combos, parts)


class Suggest(unittest.TestCase):
    def of(self, pid, **k):
        return [x for x in found(**k) if x["productID"] == pid]

    def test_the_parts_of_that_release(self):
        one, = self.of("P1")
        self.assertEqual((one["name"], one["sure"], one["missing"]), ("DranSword 3-60F", True, []))
        self.assertEqual(one["parts"], {"bladeDataID": "1", "ratchetDataID": "1", "bitDataID": "1"})

    def test_a_colour_takes_its_own_blade_and_says_where_the_rest_is_from(self):
        one, = self.of("P2")
        self.assertEqual(one["parts"]["bladeDataID"], "2")
        self.assertFalse(one["sure"])
        self.assertTrue(any("ratchet" in w for w in one["why"]))

    def test_a_set_has_every_bey_its_parts_name(self):
        got = {x["name"]: x for x in self.of("P3")}
        self.assertEqual(set(got), {"HellsScythe 3-80B", "DranSword 3-60F"})
        self.assertEqual(got["DranSword 3-60F"]["parts"]["ratchetDataID"], "3")
        self.assertEqual(got["DranSword 3-60F"]["parts"]["bitDataID"], "4")

    def test_blades_with_their_own_ratchet_need_none(self):
        one, = self.of("P4")
        self.assertEqual((one["parts"], one["sure"]), ({"bladeDataID": "4", "bitDataID": "3"}, True))

    def test_custom_line(self):
        one, = self.of("P5")
        self.assertEqual(one["parts"], {"lockChipDataID": "1", "metalBladeDataID": "1", "overBladeDataID": "1",
                                        "assistBladeDataID": "1", "ratchetDataID": "5", "bitDataID": "6"})
        one, = self.of("P7")
        self.assertEqual(one["parts"], {"lockChipDataID": "2", "mainBladeDataID": "1", "assistBladeDataID": "2",
                                        "ratchetDataID": "6", "bitDataID": "7"})
        self.assertEqual(self.of("P6"), [])     # the numbered boosters of a volume hold the beys

    def test_hasbro_names(self):
        one, = self.of("P8")
        self.assertEqual((one["parts"]["bladeDataID"], one["sure"]), ("5", True))
        self.assertEqual(C.spellings("BisonValor"), {"bisonvalor", "valorbison"})

    def test_a_part_without_a_row_is_named(self):
        one, = self.of("P9")
        self.assertEqual((one["missing"], one["sure"]), (["blade"], False))

    def test_products_without_a_bey(self):
        self.assertEqual(self.of("P10") + self.of("P11"), [])

    def test_combos_that_exist_are_left_out(self):
        self.assertEqual(self.of("P1", combos=[{"productID": "P1", "name": "my own name", "bladeDataID": 1}]), [])
        self.assertEqual(self.of("P1", combos=[{"productID": "P1", "name": "Dran Sword 3-60F"}]), [])
        # named twice, once without its blade: the combo that has the same ratchet and bit is this one
        self.assertEqual(self.of("P9", parts={**PARTS, "ratchets": [{"dataID": 9, "name": "3-60", "code": "UX-03",
                                                                     "edition": "WizardRod 3-60B"}]},
                                 combos=[{"productID": "P9", "name": "Rod", "bladeDataID": 7, "ratchetDataID": 9,
                                          "bitDataID": 2}]), [])
        self.assertEqual(len(self.of("P3", combos=[{"productID": "P3", "name": "HellsScythe 3-80B", "bladeDataID": 3}])), 1)

    def test_box_contents(self):
        box = [{"productID": "P8", "partType": "Parts_X_Blades", "partDataID": 5},
               {"productID": "P8", "partType": "Parts_X_Ratchets", "partDataID": 1}]
        links = {c["partType"]: (c["old"], c["partDataID"]) for c in self.of("P8", contents=box)[0]["contents"]}
        # the blade is listed, the ratchet is the original instead of this release's, the bit isn't there
        self.assertEqual(links, {"Parts_X_Ratchets": ("1", "4"), "Parts_X_Bits": (None, "5")})


class Workbooks(unittest.TestCase):
    def setUp(self):
        d = tempfile.TemporaryDirectory()
        self.addCleanup(d.cleanup)
        self.dir = d.name
        b = Book(os.path.join(d.name, S.BOOK_FILES["products"]), "products")
        for p in PRODUCTS:
            b.write(b.named_sheet("Products"), {**X, **p}, "productID")
        pc = b.named_sheet("ProductContents")
        b.write(pc, {"productID": "P8", "partType": "Parts_X_Ratchets", "partDataID": 1, "quantity": 1})
        b.save()

    def parts(self):
        b = Book(os.path.join(self.dir, S.BOOK_FILES["parts"]), "parts")
        for k, rows in PARTS.items():
            for r in rows:
                b.write(b.part_sheet("X", k), {**X, **r}, "dataID")
        for name in ("Ekusu", "Multi Nanairo"):
            b.write(b.named_sheet("Bladers"), {"name": name, **X}, "bladerID", "BL")
        ws = b.part_sheet("X", "blades")
        b.write(ws, {"bladerIDs": "BL2, BL1, BL9"}, "dataID", row=2)
        b.save()

    def engine(self, kind="products"):
        e = M.Engine(log=lambda m: None)
        e.open(os.path.join(self.dir, S.BOOK_FILES[kind]))
        return e

    def rows(self, e, tab):
        return [x for _, x in e.book.rows(e.book.wb[tab])]

    def test_add_undo_and_check(self):
        self.parts()
        e = self.engine()
        self.assertTrue(next(s for s in e.summary()["sheets"] if s["name"] == "StockCombos")["combos"])
        before = self.rows(e, "ProductContents")
        got = e.combo_proposals()
        res = e.add_combos(got)
        self.assertEqual(res["added"], len([x for x in got if not x["missing"]]))
        self.assertEqual(res["ids"][:2], ["SC1", "SC2"])
        self.assertEqual([x["productID"] for x in e.combo_proposals()], ["P9"])
        row = e.row("StockCombos", "SC1")
        self.assertEqual(row["values"]["bladeDataID"], 1)
        self.assertEqual(row["linkNames"]["productID"], "Starter DranSword 3-60F")
        self.assertEqual(row["linkNames"]["ratchetDataID"], "3-60")
        box = [(x["partType"], x["partDataID"]) for x in self.rows(e, "ProductContents") if x["productID"] == "P8"]
        self.assertEqual(box, [("Parts_X_Ratchets", 4), ("Parts_X_Blades", 5), ("Parts_X_Bits", 5)])

        sheets = {**{k: [{**x, "dataID": str(x["dataID"])} for x in v] for k, v in PARTS.items()},
                  "stockCombos": self.rows(e, "StockCombos"),
                  "productContents": [{**x, "partType": M.json_name(x["partType"])} for x in self.rows(e, "ProductContents")]}
        report = K.Report()
        K._check_stock_combos(sheets, {k: {str(x["dataID"]) for x in v} for k, v in PARTS.items()},
                              {p["productID"] for p in PRODUCTS}, report)
        self.assertEqual((report.errors, report.warnings), ([], []))

        self.assertIn("stock combos", e.undo()["undone"])
        self.assertEqual(self.rows(e, "StockCombos"), [])
        self.assertEqual(self.rows(e, "ProductContents"), before)

    def test_without_contents_and_recovered(self):
        self.parts()
        e = self.engine()
        e.add_combos([x for x in e.combo_proposals() if x["sure"]], contents=False)
        self.assertEqual(len(self.rows(e, "ProductContents")), 1)
        n = len(self.rows(e, "StockCombos"))
        again = self.engine()                       # the window was closed without saving
        self.assertEqual(len(self.rows(again, "StockCombos")), 0)
        self.assertEqual(again.recover()["failed"], [])
        self.assertEqual(len(self.rows(again, "StockCombos")), n)

    def test_renumbered_parts_keep_their_combos(self):
        self.parts()
        e = self.engine()
        e.add_combos([x for x in e.combo_proposals() if x["productID"] in ("P1", "P3")])
        e.save()
        p = self.engine("parts")
        p.delete_rows("Parts_X_Blades", ["1"])      # the blade of P1's combo; HellsScythe #3 becomes #2
        p.renumber("Parts_X_Blades")
        p.save()
        got = {x["name"]: x["bladeDataID"] for x in self.rows(self.engine(), "StockCombos")}
        self.assertEqual(got["HellsScythe 3-80B"], 2)
        self.assertIsNone([x for x in self.rows(self.engine(), "StockCombos") if x["productID"] == "P1"][0]["bladeDataID"])

    def test_needs_the_parts(self):
        e = self.engine()
        with self.assertRaisesRegex(ValueError, "beyblade_parts.xlsx"):
            e.combo_proposals()
        with self.assertRaisesRegex(ValueError, "beyblade_parts.xlsx"):
            e.lookup("Parts_X_Blades")

    def test_lookup(self):
        self.parts()
        e = self.engine()
        got = e.lookup("Parts_X_Blades", "gold dran")
        self.assertEqual([(r["id"], r["name"], r["edition"]) for r in got["rows"]], [(2, "DranSword", "Metal Coat: Gold")])
        self.assertEqual((e.lookup("Parts_X_Blades", limit=2)["total"], len(e.lookup("Parts_X_Blades", limit=2)["rows"])), (5, 2))
        self.assertEqual(e.lookup("Products", "BX-08")["rows"][0]["id"], "P3")
        info = e.field_info("StockCombos")["fields"]
        self.assertEqual((info["bladeDataID"]["kind"], info["bladeDataID"]["sheet"]), ("ref", "Parts_X_Blades"))

    def test_bladers_of_a_part(self):
        self.parts()
        e = self.engine("parts")
        self.assertEqual(e.row("Parts_X_Blades", 1)["linkNames"]["bladerIDs"], "Multi Nanairo, Ekusu, BL9?")
        info = e.field_info("Parts_X_Blades")["fields"]["bladerIDs"]
        self.assertEqual((info["kind"], info["sheet"], info["several"]), ("ref", "Bladers", True))


if __name__ == "__main__":
    unittest.main()
