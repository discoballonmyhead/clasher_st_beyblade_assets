"""Originals and variants, the game's columns, and the Launchers / Grips / Stadiums tabs, from the workbook to the
packaged JSON. Run: python3 -m unittest discover -s tests"""
import io
import json
import os
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, ROOT)

from PIL import Image  # noqa: E402

import beyblade_arena as ARENA  # noqa: E402
import beyblade_data  # noqa: E402
import beyblade_gear as GEAR  # noqa: E402
import beyblade_schema as S  # noqa: E402
import catalog_check  # noqa: E402
import missing_data_tool as M  # noqa: E402
import part_family as FAMILY  # noqa: E402
import wanted  # noqa: E402
from beyblade_store import Book  # noqa: E402

BLADE = {"manufacturer": "Takara-Tomy", "hobbyName": "Beyblade", "hobbyGeneration": "X", "code": "BX-01",
         "type": "attack", "spinDir": "right", "wbolegality": 1}
BLADES = [
    {"dataID": 1, "name": "DranSword"},
    {"dataID": 2, "name": "DranSword", "parentPartId": 1, "variantLabel": "Gold", "arenaMedal": 2},
    {"dataID": 3, "name": "DranSword", "parentPartId": 1, "edition": "DranSword 3-60F (Metal Coat: Blue) - Released in a set"},
    {"dataID": 4, "name": "DranSword", "parentPartId": 2, "variantLabel": "Red"},           # points at a variant
    {"dataID": 5, "name": "HellsScythe", "variantLabel": "Black", "arenaMedal": 1},          # a label and a medal
    {"dataID": 6, "name": "HellsScythe", "type": None, "arenaAttunements": "fire, fyre"},
    {"dataID": 7, "name": "WizardRod", "parentPartId": 99, "variantLabel": "x", "arenaAttunements": "luck"},
    {"dataID": 8, "name": "KnightShield", "parentPartId": 8, "variantLabel": "y"},
]


def picture(color="red"):
    b = io.BytesIO()
    Image.new("RGB", (40, 30), color).save(b, "PNG")
    return b.getvalue()


def rows(extra):
    return [{**BLADE, "mass": 30, "diameterMm": 48, **r} for r in extra]


class Points(unittest.TestCase):
    def points(self):
        return FAMILY.open_points("blades", rows(BLADES), lambda r: True)

    def test_every_kind_is_found_with_a_way_out(self):
        got = {i: {p["code"]: p["fix"] for p in ps} for i, ps in self.points().items()}
        self.assertEqual(got["3"]["label"], {"variantLabel": "Metal Coat: Blue"})
        self.assertEqual(got["4"]["parent"], {"parentPartId": 1})
        self.assertEqual(got["5"]["medal"], {"arenaMedal": None})
        self.assertEqual(got["5"]["label"], {"parentPartId": 6})       # there is another original of that name
        self.assertEqual((got["5"]["sameName"], got["6"]["sameName"]), (None, {"parentPartId": 5}))
        self.assertIn("type", got["6"])
        self.assertEqual(got["6"]["attunements"], {"arenaAttunements": "fire"})
        self.assertIsNone(got["7"]["parent"])                          # nothing of that name to point at
        self.assertEqual(got["7"]["attunements"], {"arenaAttunements": None})
        self.assertEqual(got["8"]["parent"], {"parentPartId": None})
        self.assertEqual(set(got["1"]), {"gameExtras"})
        self.assertNotIn("2", got)
        self.assertEqual([e["code"] for e in FAMILY.summary(self.points())],
                         ["parent", "sameName", "label", "type", "medal", "attunements", "gameExtras"])

    def test_circles_end(self):
        found = FAMILY.open_points("blades", rows([{"dataID": 1, "name": "A", "parentPartId": 2, "variantLabel": "a"},
                                                   {"dataID": 2, "name": "B", "parentPartId": 1, "variantLabel": "b"}]))
        self.assertTrue(all("circle" in found[i][0]["message"] for i in "12"))

    def test_nice_to_have(self):
        found = FAMILY.open_points("blades", rows([{"dataID": 1, "name": "A", "mass": None}]), lambda r: False)
        self.assertEqual(found["1"][-1]["message"], "No weight, picture: it works, but feels like any other")

    def test_the_games_own_choices(self):
        # three values worked out by the app's own code (bey_arena/game/attunements.dart)
        self.assertEqual(ARENA.usual_attunements("blades", 12, "Attack"), WANT["blades"])
        self.assertEqual(ARENA.usual_attunements("ratchets", "12"), WANT["ratchets"])
        self.assertEqual(ARENA.usual_attunements("bits", 12, "attack"), WANT["bits"])
        got = FAMILY.suggestions("blades", rows(BLADES))
        self.assertEqual([(i, got[i][0][:2]) for i in ("3", "4")], [("3", ("arenaMedal", 1)), ("4", ("arenaMedal", 3))])
        self.assertNotIn("2", got)
        self.assertEqual(got["1"][0][0], "arenaAttunements")

    def test_values(self):
        for v, want in [("Fire; ice , fire", "fire, ice"), ("ko_guard", "ko_guard"), ("", None)]:
            self.assertEqual(ARENA.clean("blades", "arenaAttunements", v), (want, None))
        for col, v, says in [("arenaAttunements", "fyre", "did you mean fire"), ("arenaMedal", 0, "between 1 and 100"),
                             ("arenaAttunements", "fire,ice,luck,hp", "3 at most"), ("arenaMedal", 1.5, "whole number")]:
            self.assertIn(says, ARENA.clean("blades", col, v)[1])
        self.assertFalse({"arenaMedal", "arenaAttunements"} & (M.INHERIT | M.STABLE))
        self.assertFalse({"arenaMedal", "arenaAttunements"} & set(ARENA.essential("blades")))
        self.assertLessEqual({"arenaMedal", "arenaAttunements"}, wanted.NEVER_ASK)

    def test_parts_file(self):
        doc, report = FAMILY.arena_parts({"blades": rows(BLADES)})
        by = {p["id"]: p for p in doc["parts"]}
        self.assertEqual(by["blade:2"], {"id": "blade:2", "name": "DranSword", "archetype": "attack", "parent": "blade:1",
                                         "variant": "Gold", "medal": 2})
        self.assertNotIn("medal", by["blade:3"])
        self.assertNotIn("medal", by["blade:5"])                       # on an original it means nothing
        self.assertEqual(by["blade:6"]["attunements"], ["fire"])
        self.assertEqual((by["blade:6"]["archetype"], by["blade:7"]["parent"]), ("unknown", None))
        self.assertEqual(report[0], ["blade", "1", "DranSword", 3, "Gold; 3; Red"])


class Workbook(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)

    def path(self, name):
        return os.path.join(self.dir.name, name)

    def parts(self):
        b = Book(self.path("beyblade_parts.xlsx"), "parts")
        ws = b.part_sheet("X", "blades")
        for r in BLADES:
            b.write(ws, {**BLADE, **r}, "dataID")
        b.save()
        e = M.Engine(log=lambda m: None)
        e.open(b.path)
        return e

    def products(self):
        """A workbook from before the new tabs."""
        b = Book(self.path("beyblade_products.xlsx"), "products")
        prods, acc, pc = (b.named_sheet(n) for n in ("Products", "Accessories", "ProductContents"))
        base = {"manufacturer": "Takara-Tomy", "hobbyName": "Beyblade", "hobbyGeneration": "X"}
        b.write(prods, {"productID": "P1", "productName": "String Launcher", **base}, "productID")
        for i, (kind, name, more) in enumerate([
                ("DeckBox", "Gear Case", {}), ("Launcher", "String Launcher", {"code": "BX-18", "itemCost": 990}),
                ("Launcher", "String Launcher (White Ver.)", {"parentPartId": 2, "variantLabel": "White Ver."}),
                ("Launcher", "Winder Launcher L", {"subType": "Winder"}), ("Grip", "Rubber Custom Grip", {}),
                ("Stadium", "Wide Xtreme Stadium", {"subType": "Home"})], 1):
            r, _, _ = b.write(acc, {"dataID": i, "accessoryType": kind, "name": name, **base, **more}, "dataID")
            b.set_image(acc, r, "imageUrl", picture())
            b.set_image(acc, r, "minifiedImage", picture(), "min")
        b.write(pc, {"productID": "P1", "partType": "Accessories", "partDataID": 2, "quantity": 1})
        b.save()
        e = M.Engine(log=lambda m: None)
        e.open(b.path)
        return e

    def sheet(self, e, name):
        return {str(x["dataID"]): x for _, x in e.book.rows(e.book.wb[name])}

    def test_points_in_the_tool(self):
        e = self.parts()
        self.assertEqual(next(s for s in e.summary()["sheets"] if s["name"] == "Parts_X_Blades")["points"], 6)
        label = next(p for p in e.points("Parts_X_Blades") if p["code"] == "label")
        self.assertEqual((label["rows"], label["fixes"], label["error"]), (2, 2, True))
        self.assertEqual([r["id"] for r in e.rows("Parts_X_Blades", point="label")["rows"]], [3, 5])
        row = e.row("Parts_X_Blades", 4)
        self.assertEqual((row["points"][0]["code"], row["gamePicks"]), ("parent", {"arenaMedal": 3}))
        fixes = e.point_fixes("Parts_X_Blades", "parent")
        self.assertEqual([(f["id"], f["old"], f["value"]) for f in fixes], [(4, 2, 1), (8, 8, None)])
        e.set_values("Parts_X_Blades", 8, {"parentPartId": 1})           # changed since: that fix no longer applies
        self.assertEqual(e.apply("Parts_X_Blades", fixes)["filled"], 1)
        got = self.sheet(e, "Parts_X_Blades")
        self.assertEqual((got["4"]["parentPartId"], got["8"]["parentPartId"]), (1, 1))
        self.assertNotIn("parent", [p["code"] for p in e.row("Parts_X_Blades", 4)["points"]])
        e.undo()
        self.assertEqual(self.sheet(e, "Parts_X_Blades")["4"]["parentPartId"], 2)

    def test_game_extras_fill_only_empty_cells(self):
        e = self.parts()
        code = "gameExtras"
        items = e.point_fixes("Parts_X_Blades", code)
        self.assertEqual(next(p for p in e.points("Parts_X_Blades") if p["code"] == code)["fixes"], len(items))
        self.assertEqual({p["field"] for p in items}, {"arenaMedal", "arenaAttunements"})
        self.assertEqual(e.apply("Parts_X_Blades", items)["filled"], len(items))
        self.assertEqual(e.point_fixes("Parts_X_Blades", code), [])

    def test_auto_fill_medals_only_when_asked(self):
        e = self.parts()
        self.assertFalse([p for p in e.proposals("Parts_X_Blades") if p["field"] in ("arenaMedal", "arenaAttunements")])
        items = [p for p in e.proposals("Parts_X_Blades", False, False, False, True) if p["field"] == "arenaMedal"]
        self.assertEqual([(p["id"], p["value"]) for p in items], [(3, 1), (4, 3)])
        copy = e.add_row("Parts_X_Blades", copy_from=2, mode="copy")["id"]
        self.assertIsNone(self.sheet(e, "Parts_X_Blades")[str(copy)]["arenaMedal"])

    def test_new_tabs_and_what_they_take(self):
        e = self.products()
        info = e.field_info("Stadiums")["fields"]
        self.assertEqual((info["wbolegality"]["kind"], info["wbolegality"]["choices"]), ("choice", GEAR.STADIUM_LEGALITY))
        self.assertEqual(info["mass"]["unit"], "g")
        self.assertEqual(e.field_info("Grips")["fields"]["fits"]["kind"], "choices")
        first = e.add_row("Launchers", {"name": "Test", "launcherType": "String", "takesGrip": "yes",
                                        "releaseDate": "2024-07-13"})["id"]
        self.assertEqual((first, e.add_row("Launchers", {"name": "B"})["id"]), ("LN-0001", "LN-0002"))
        x = self.sheet(e, "Launchers")["LN-0001"]
        self.assertEqual((x["launcherType"], x["takesGrip"], x["releaseDate"]), ("string", 1, "2024-07-13"))
        for col, v in [("launcherType", "rope"), ("pullLengthMm", 10), ("releaseDate", "13.7.2024"), ("sourceUrl", "wiki")]:
            with self.assertRaises(ValueError):
                e.set_values("Launchers", first, {col: v})
        missing = e.row("Launchers", first)["missing"]
        self.assertTrue({"spinDir", "mass", "sourceUrl", "image"} <= set(missing))
        self.assertFalse({"code", "itemCost", "variantLabel", "description"} & set(missing))
        self.assertIn("diameterMm", e.row("Stadiums", e.add_row("Stadiums", {"name": "S"})["id"])["missing"])

    def test_move_out_of_accessories(self):
        e = self.products()
        self.assertEqual(next(s for s in e.summary()["sheets"] if s["name"] == "Accessories")["movable"], 5)
        res = e.move_gear()
        self.assertEqual(res["moved"], {"Launchers": 3, "Grips": 1, "Stadiums": 1})
        self.assertEqual(res["left"], ["#4 Winder Launcher L: subType = Winder", "#6 Wide Xtreme Stadium: subType = Home"])
        launchers = self.sheet(e, "Launchers")
        self.assertEqual((launchers["4"]["launcherType"], launchers["4"]["spinDir"]), ("winder", "left"))
        self.assertEqual((launchers["2"]["itemCost"], launchers["2"]["spinDir"]), (990, None))
        self.assertEqual(self.sheet(e, "Grips")["5"]["gripStyle"], "rubber")
        self.assertEqual(list(self.sheet(e, "Accessories")), ["1"])
        self.assertTrue(e.row("Launchers", 3)["image"])
        self.assertEqual(e.row("Accessories", 3)["values"]["name"], "String Launcher (White Ver.)")  # still found
        # ids are shared: a new accessory doesn't take a launcher's, and the numbers aren't closed up
        self.assertEqual(e.add_row("Accessories", {"name": "Tool"})["id"], 7)
        self.assertFalse(e.id_check())
        with self.assertRaises(ValueError):
            e.renumber("Accessories")
        e.undo()
        e.undo()
        self.assertEqual(len(self.sheet(e, "Accessories")), 6)
        self.assertEqual(self.sheet(e, "Launchers"), {})
        self.assertTrue(all(e.row("Accessories", i)["image"] for i in range(1, 7)))

    def test_move_survives_a_crash_and_a_save(self):
        e = self.products()
        e.move_gear()
        again = M.Engine(log=lambda m: None)
        again.open(e.path)
        self.assertEqual(again.recover()["failed"], [])
        self.assertEqual(len(self.sheet(again, "Launchers")), 3)
        again.save()
        saved = M.Engine(log=lambda m: None)
        saved.open(e.path)
        self.assertTrue(saved.row("Launchers", 4)["image"])
        self.assertEqual(saved.move_gear(), {"moved": {}, "left": []})

    def test_packaged(self):
        self.parts().save()
        e = self.products()
        e.move_gear()
        e.set_values("Grips", 5, {"fits": "string; winder", "sourceUrl": "https://example.com/grip"})
        e.set_values("Stadiums", 6, {"wbolegality": "legal", "players": 2})
        e.add_row("Launchers", {"name": "New Launcher", "manufacturer": "Hasbro", "hobbyGeneration": "X",
                                "hobbyName": "Beyblade"})
        e.set_image("Launchers", "LN-0001", picture("blue"))
        e.save()
        out = self.path("data")
        beyblade_data.package([self.path("beyblade_parts.xlsx"), e.path], out, "https://x/", lambda m: None)
        data = catalog_check.load_sheets(out)
        self.assertEqual([r["dataID"] for r in data["launchers"]], ["2", "3", "4", "LN-0001"])
        self.assertEqual(data["launchers"][3]["imageUrl"], "https://x/images/launchers-LN-0001.webp")
        self.assertTrue(os.path.exists(os.path.join(out, "images", "launchers-LN-0001-min.webp")))
        self.assertEqual(data["grips"][0]["fits"], ["string", "winder"])
        self.assertNotIn("sourceUrl", data["grips"][0])
        self.assertEqual(data["stadiums"][0]["wbolegality"], "legal")
        # older app versions still find them in accessories.json
        old = {r["dataID"]: r for r in data["accessories"]}
        self.assertEqual((len(old), old["4"]["accessoryType"], old["4"]["subType"]), (7, "Launcher", "winder"))
        self.assertEqual(M.load_package(out, "Accessories").keys(), {"1"})
        rep = catalog_check.check(data)
        about = [m for s, _, m in rep.errors + rep.warnings if s in ("productContents", *GEAR.JSON_SHEETS)]
        self.assertEqual([m for m in about if "not found" in m or "also used" in m], [])
        self.assertTrue(any("no launcherType" in m for m in about))
        self.assertTrue(any(s == "blades" and "variant label missing" in m for s, _, m in rep.warnings))
        with open(os.path.join(out, "_arena", "arena_parts.json"), encoding="utf-8") as f:
            self.assertEqual(len(json.load(f)["parts"]), 8)
        asks = {(i["sheet"], i["id"]): i["missing"] for i in wanted.build(data)["items"]}
        self.assertIn("launcherType", asks["launchers", "LN-0001"])
        self.assertNotIn(("accessories", "4"), asks)
        # packaging again: same files, and a deleted launcher takes its picture along
        e.delete_rows("Launchers", ["LN-0001"])
        e.save()
        beyblade_data.package([self.path("beyblade_parts.xlsx"), e.path], out, "https://x/", lambda m: None)
        self.assertFalse(os.path.exists(os.path.join(out, "images", "launchers-LN-0001.webp")))
        self.assertTrue(os.path.exists(os.path.join(out, "images", "launchers-4.webp")))

    def test_an_id_used_twice_stops_the_release(self):
        base = {"dataID": "3", "manufacturer": "a", "hobbyName": "b", "hobbyGeneration": "X", "name": "n"}
        r = catalog_check.Report()
        catalog_check._check_gear({"accessories": [{**base, "accessoryType": "DeckBox"}], "launchers": [base],
                                   "grips": [{**base, "dataID": "4", "fits": ["string"]}]}, r)
        self.assertEqual(len(r.errors), 1)
        self.assertIn("also used in accessories", r.errors[0][2])

    def test_dropdown_values_match_the_columns(self):
        for sheet, js in ((t, v[0]) for t, v in GEAR.TABS.items()):
            for c, info in GEAR.fields(js).items():
                if info["kind"] == "choice":
                    self.assertEqual(S.lists()[S.dropdown(sheet, c)], info["choices"], (sheet, c))


WANT = {"blades": ["attack", "fire", "might"], "ratchets": ["earth", "defense", "luck"], "bits": ["attack", "rush", "dash"]}

if __name__ == "__main__":
    unittest.main()
