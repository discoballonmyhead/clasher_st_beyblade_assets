"""The bladers:X scraper target, against a made-up wiki (no network). Run: python3 -m unittest discover -s tests"""
import copy
import io
import os
import shutil
import sys
import tempfile
import unittest

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, ROOT)

import blader_pages as B  # noqa: E402
import fandom_scraper as F  # noqa: E402
import missing_data_tool as M  # noqa: E402
from beyblade_store import Book  # noqa: E402


def png(kind):
    """cutout: a whole figure on a transparent background, arm raised; waist: the same cut off at the waist."""
    im = Image.new("RGBA", (400, 600), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    if kind == "shot":
        im.paste((30, 60, 90, 255), (0, 0, 400, 600))
    elif kind == "waist":
        d.ellipse((140, 60, 260, 200), fill="orange")
        d.rectangle((60, 200, 340, 600), fill="navy")
    else:
        d.ellipse((150, 60, 250, 170), fill="orange")
        d.rectangle((140, 170, 260, 380), fill="navy")
        d.rectangle((150, 380, 180, 590), fill="black")
        d.rectangle((220, 380, 250, 590), fill="black")
        d.rectangle((290, 20, 310, 200), fill="orange")
    out = io.BytesIO()
    im.save(out, "PNG")
    return out.getvalue()


KAI = """{{Character Infobox
|Image =<gallery>
Kai (Manga).png|Manga
Kai.png|Anime
</gallery>
|Beyblade = '''Primary Beys:'''<br>[[DranSword 3-60F|Sword Dran 3-60F]]<br>[[DranBrave S6-60V|Courage Dran S 6-60V]]<br>[[BearScratch 5-60F|Savage Bear 5-60F]]<br>[[Lost Bey 1-60A]]<br>'''Generic/Borrowed Beys:'''<br>[[SharkEdge 3-60LF|Keel Shark 3-60LF]]
}}'''Kai Test''', known as {{Translation|'''Kei Tesuto'''|x|Kei|Kei}} in Japan, is a made-up character of these tests only."""
MIA = """{{Character Infobox
|Image1 = Mia.png
|Image1Label = Anime<!--
|Image2 = Old.png-->
|Beyblade = [[DranSword 3-60F]]<br>[[SharkEdge 3-60LF]] (borrowed from [[Kai Test]])
}}{{Nihongo|Mia Test}} is a made-up character of these tests only."""


class FakeWiki:
    def __init__(self):
        self.pages = {"Kai Test": KAI, "Mia Test": MIA, "Rules": "Not a character page, only some text about the rules."}
        self.files = {"Kai.png": png("cutout"), "Kai (Manga).png": png("shot"), "Mia.png": png("waist")}
        self.count, self.asked = 0, []

    def category_members(self, category, depth=1, seen=None):
        assert category == "Beyblade X Characters"
        return list(self.pages)

    def fetch_pages(self, titles):
        return {t: {"wikitext": self.pages[t], "categories": [], "revid": 1, "url": "https://w/" + t}
                for t in titles if t in self.pages}

    def resolve_files(self, names, width=None):
        return {n: n for n in names if n in self.files}

    def request(self, url, binary=False, what=None, params=None):
        self.asked.append(url)
        return self.files[url]


class Pages(unittest.TestCase):
    def test_beys_that_are_theirs(self):
        self.assertEqual([p for p, _ in B.own_beys(KAI)],
                         ["DranSword 3-60F", "DranBrave S6-60V", "BearScratch 5-60F", "Lost Bey 1-60A"])
        self.assertEqual([p for p, _ in B.own_beys(MIA)], ["DranSword 3-60F"])

    def test_pictures_anime_first_and_comments_ignored(self):
        self.assertEqual([f for f, _ in B.pictures(KAI)], ["Kai.png", "Kai (Manga).png"])
        self.assertEqual(B.pictures(MIA), [("Mia.png", "Anime")])

    def test_a_whole_figure_gives_both_pictures(self):
        full, head = B.split_picture(png("cutout"))
        self.assertEqual(full.size, (400, 600))
        self.assertEqual(head.width, head.height)
        middle = head.getpixel((head.width // 2, head.height // 2))
        self.assertEqual(middle[3], 255)  # the figure, not the raised arm or the empty background
        self.assertLess(head.width, 320)

    def test_others_are_portraits_only(self):
        for kind in ("shot", "waist"):
            full, head = B.split_picture(png(kind))
            self.assertIsNone(full, kind)
            self.assertEqual(head.size, (400, 600), kind)

    def test_descriptions_keep_the_name(self):
        self.assertIn("known as Kei Tesuto in Japan", F.map_blader("X", "Kai Test", {"wikitext": KAI})["description"])
        self.assertTrue(F.map_blader("X", "Mia Test (Beyblade X)", {"wikitext": MIA})["description"]
                        .startswith("Mia Test is a made-up"))


class Target(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.dir)
        self.path = os.path.join(self.dir, "beyblade_parts.xlsx")
        b = Book(self.path, "parts")
        for key, names in (("blades", ["DranSword", "DranSword", "DranBrave", "SharkEdge", "Savage Bear"]),
                           ("lockChips", ["Dran", "Shark"]), ("mainBlades", ["Brave"])):
            for n in names:
                b.write(b.part_sheet("X", key), {"name": n, "hobbyGeneration": "X"}, "dataID")
        b.save()
        self.cfg = copy.deepcopy(F.DEFAULT_CONFIG)
        self.cfg["workbooks"] = {k: os.path.join(self.dir, v) for k, v in self.cfg["workbooks"].items()}
        self.cfg["state_dir"] = os.path.join(self.dir, "state")
        self.wiki = FakeWiki()
        F._LOG_SINK = lambda line: None
        self.addCleanup(setattr, F, "_LOG_SINK", None)

    def run_target(self, **kw):
        sc = F.Scraper(self.cfg, **kw)
        sc.client = self.wiki
        sc.run_target("bladers:X")
        return Book(self.path, "parts")

    def bladers(self, b):
        return {x["name"]: x for _, x in b.rows(b.named_sheet("Bladers"))}

    def ids(self, b, key="blades"):
        return [(x["name"], x.get("bladerIDs")) for _, x in b.rows(b.part_sheet("X", key))]

    def test_rows_pictures_and_links(self):
        b = self.run_target()
        rows = self.bladers(b)
        self.assertEqual(list(rows), ["Kai Test", "Mia Test"])
        self.assertEqual((rows["Kai Test"]["bladerID"], rows["Kai Test"]["hobbyGeneration"]), ("BL1", "X"))
        ws = b.named_sheet("Bladers")
        self.assertEqual([[b.has_image(ws, r, c) for c in ("image", "minifiedImage", "fullBodyImage",
                                                           "minifiedFullBodyImage")] for r in (2, 3)],
                         [[True] * 4, [True, True, False, False]])
        self.assertEqual(self.ids(b), [("DranSword", "BL1, BL2"), ("DranSword", "BL1, BL2"), ("DranBrave", "BL1"),
                                       ("SharkEdge", None), ("Savage Bear", "BL1")])
        self.assertEqual(self.ids(b, "lockChips"), [("Dran", "BL1"), ("Shark", None)])

    def test_again_changes_nothing_and_finds_new_ones(self):
        self.run_target()
        b = Book(self.path, "parts")
        ws = b.part_sheet("X", "blades")
        b.write(ws, {"bladerIDs": "BL2"}, "dataID", row=2, overwrite=True)  # Kai taken off by hand
        ws.cell(4, b.headers(ws)["bladerIDs"]).value = None
        b.write(b.named_sheet("Bladers"), {"description": "Mine"}, "bladerID", row=2, overwrite=True)
        b.save()
        self.wiki.pages["Zoe Test"] = MIA.replace("Mia", "Zoe")
        self.wiki.asked = []
        b = self.run_target(refresh_existing=True)
        self.assertEqual(list(self.bladers(b)), ["Kai Test", "Mia Test", "Zoe Test"])
        self.assertEqual(self.bladers(b)["Kai Test"]["description"], "Mine")
        self.assertEqual(self.ids(b)[0][1], "BL2, BL3")
        self.assertEqual(self.ids(b)[2][1], None)
        self.assertEqual(self.wiki.asked, [])  # Zoe's picture isn't on this wiki, the others are kept

    def test_deleted_bladers_stay_deleted(self):
        self.run_target()
        b = Book(self.path, "parts")
        b.write(b.named_sheet("Bladers"), {"deleted": True}, "bladerID", row=3, overwrite=True)
        b.save()
        b = self.run_target(refresh_existing=True)
        self.assertEqual(len(self.bladers(b)), 2)

    def test_a_blader_added_by_hand_is_filled_in(self):
        b = Book(self.path, "parts")
        b.write(b.named_sheet("Bladers"), {"name": "mia test"}, "bladerID", "BL")
        b.save()
        rows = self.bladers(self.run_target())
        self.assertEqual({n: x["bladerID"] for n, x in rows.items()}, {"mia test": "BL1", "Kai Test": "BL2"})
        self.assertTrue(rows["mia test"]["description"])

    def test_a_workbook_open_in_studio_keeps_both_sides(self):
        eng = M.Engine(log=lambda m: None)
        eng.open(self.path)
        eng.set_values("Parts_X_Blades", 4, {"description": "Typed in Studio"})
        self.run_target()  # the scraper saves the same file
        eng.save()
        b = Book(self.path, "parts")
        self.assertEqual(len(self.bladers(b)), 2)
        self.assertEqual(self.ids(b)[0][1], "BL1, BL2")
        self.assertEqual(dict(b.rows(b.part_sheet("X", "blades")))[5]["description"], "Typed in Studio")
        self.assertFalse(os.path.exists(M.journal_path(self.path)))
        self.assertEqual(M.pending_journals(self.path), [])

    def test_added_rows_are_not_mixed_up(self):
        eng = M.Engine(log=lambda m: None)
        eng.open(self.path)
        eng.add_row("Bladers", {"name": "Mine"})
        self.run_target()
        with self.assertRaisesRegex(RuntimeError, "Save again"):
            eng.save()
        self.assertEqual(len(self.bladers(Book(self.path, "parts"))), 2)
        eng.save()
        self.assertEqual(list(self.bladers(Book(self.path, "parts"))), ["Mine"])
        self.assertTrue(os.listdir(os.path.join(self.dir, "backups")))

    def test_fill_from_wiki_knows_the_page(self):
        b = Book(self.path, "parts")
        b.write(b.named_sheet("Bladers"), {"name": "Mia Test"}, "bladerID", "BL")
        self.assertEqual(M.wiki_pages_for(b, "Bladers", ["BL1"]), (["Mia Test"], "bladers:X"))


if __name__ == "__main__":
    unittest.main()
