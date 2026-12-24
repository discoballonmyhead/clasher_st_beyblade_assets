"""Launchers, grips and stadiums: their columns and what each one may hold, in one place.

They have their own tabs in the products workbook (Launchers, Grips, Stadiums) and are packaged as launchers.json,
grips.json and stadiums.json. Used by the schema, the missing data tool, the packager, the catalog check, the scraper
and Clasher Studio. Older rows of these kinds sit in the Accessories tab; the missing data tool moves them here
(Clasher Studio: "Move" on the Accessories tab), with the same ids.

One id is used once over the three tabs and Accessories: the app keeps them in one list. New ids look like LN-0001.
"""
import re
from collections import OrderedDict

LAUNCHER_TYPES = ["string", "winder", "other"]
GRIP_STYLES = ["straight", "pistol", "rubber", "other"]
STADIUM_TYPES = ["standard", "xtreme", "wide", "double", "other"]
STADIUM_SHAPES = ["round", "oval", "triangle", "square", "hexagon", "other"]
STADIUM_LEGALITY = ["legal", "illegal", "unknown"]
ARENA_STADIUMS = ["standard", "twin_oval", "tri_breaker", "hex_citadel", "tilt_deck", "obstacles"]
SPIN = ["right", "left", "both"]
SOURCE_URL = "sourceUrl"          # where a row was checked; stays in the workbook


def _f(label, kind, hint, essential=True, **more):
    return dict(label=label, kind=kind, hint=hint, essential=essential, **more)


_HEAD = [
    ("parentPartId", _f("Variant of", "id", "dataID of the original, for a recolor, a reprint or another brand's "
                        "version. Empty for the original", essential=False)),
    ("variantLabel", _f("Variant label", "text", "What makes this variant different: the color, 'Hasbro', 'Limited'",
                        essential=False)),
]
_CODE = ("code", _f("Code", "text", "Code on the box, e.g. BX-18. Empty if it was never sold with one", essential=False))
_TAIL = [
    ("mass", _f("Weight", "number", "Weighed, in grams", unit="g", min=0, max=3000, step=0.1)),
    ("itemCost", _f("Price", "number", "When sold on its own. Empty when it only comes in sets", essential=False, min=0)),
    ("releaseDate", _f("Release date", "date", "YYYY-MM-DD. Only the month known: use the 1st")),
]
_SOURCE = (SOURCE_URL, _f("Checked against", "link", "The page this row was checked against. Not shown in the app"))
_STAMP = ["description", "credits"]

# kinds: see beyblade_arena.py. essential False = fine to leave empty, never counted as missing.
FIELDS = OrderedDict([
    ("launchers", OrderedDict([
        *_HEAD, _CODE,
        ("launcherType", _f("Launcher type", "choice", "string = pull cord, winder = ripcord strip. The scorekeeper and "
                            "the statistics use exactly these two", choices=LAUNCHER_TYPES)),
        ("spinDir", _f("Spin", "choice", "Which way it can launch", choices=SPIN)),
        ("takesGrip", _f("Takes a grip", "flag", "A grip can be attached")),
        ("pullLengthMm", _f("Pull length", "number", "Length of the cord or the winder strip", unit="mm", min=50,
                            max=1500, step=1)),
        *_TAIL, _SOURCE])),
    ("grips", OrderedDict([
        *_HEAD, _CODE,
        ("fits", _f("Fits", "choices", "The launcher types it attaches to", choices=LAUNCHER_TYPES,
                    max=len(LAUNCHER_TYPES))),
        ("gripStyle", _f("Style", "choice", "Shape in the hand", choices=GRIP_STYLES)),
        *_TAIL, _SOURCE])),
    ("stadiums", OrderedDict([
        *_HEAD, _CODE,
        ("stadiumType", _f("Stadium type", "choice", "xtreme = has the Xtreme Line rail", choices=STADIUM_TYPES)),
        ("shape", _f("Shape", "choice", "Outline of the battle floor", choices=STADIUM_SHAPES)),
        ("diameterMm", _f("Diameter", "number", "Longest side of the battle floor", unit="mm", min=100, max=1500, step=1)),
        ("overPockets", _f("Over pockets", "integer", "How many", min=0, max=12)),
        ("xtremePockets", _f("Xtreme pockets", "integer", "How many", min=0, max=6)),
        ("players", _f("Players", "integer", "How many can launch at once", min=2, max=8)),
        ("wbolegality", _f("WBO events", "choice", "unknown unless a rulebook says so", choices=STADIUM_LEGALITY)),
        ("arenaStadiumId", _f("Bey Arena stadium", "choice", "Only when the game has a matching stadium",
                              essential=False, choices=ARENA_STADIUMS)),
        *_TAIL, _SOURCE])),
])
TABS = OrderedDict([   # tab -> (json sheet, id prefix, accessoryType in the older Accessories tab)
    ("Launchers", ("launchers", "LN-", "Launcher")),
    ("Grips", ("grips", "GR-", "Grip")),
    ("Stadiums", ("stadiums", "ST-", "Stadium")),
])
JSON_SHEETS = [v[0] for v in TABS.values()]
COPY_MARK = "copyOf"   # on the copies older app versions read in accessories.json (beyblade_data.py)
TYPE_OF = {v[0]: v[2] for v in TABS.values()}      # launchers -> Launcher
TAB_OF = {v[2]: k for k, v in TABS.items()}        # Launcher -> Launchers
SHARED_IDS = ("Accessories", *TABS)                # one id is used once over these tabs
# What a variant shares with its original, and rows of one name with each other.
SHARED = {"launcherType", "spinDir", "takesGrip", "pullLengthMm", "fits", "gripStyle", "stadiumType", "shape",
          "diameterMm", "overPockets", "xtremePockets", "players", "wbolegality", "arenaStadiumId", "mass"}
# What the app can't do without; without them a row is left out of its lists or shows the wrong thing.
SHOULD_HAVE = {"launchers": ["launcherType", "spinDir"], "grips": ["fits"], "stadiums": []}


def fields(json_sheet):
    return FIELDS.get(json_sheet or "", {})


def columns(json_sheet):
    """The tab's columns, in order (without pictures)."""
    own = [c for c in FIELDS[json_sheet] if c not in ("parentPartId", "variantLabel", "code")]
    at = own.index(SOURCE_URL)
    return (["dataID", "parentPartId", "variantLabel", "manufacturer", "hobbyName", "hobbyGeneration", "code", "name"]
            + own[:at] + _STAMP + own[at:] + ["incompleteData", "updated_at", "deleted"])


def optional(json_sheet):
    return {c for c, f in fields(json_sheet).items() if not f["essential"]}


def next_id(prefix, ids):
    """'LN-', ['7', 'LN-0002'] -> 'LN-0003'"""
    nums = [int(m.group(1)) for m in (re.fullmatch(re.escape(prefix) + r"(\d+)", str(i or "").strip()) for i in ids) if m]
    return f"{prefix}{max(nums, default=0) + 1:04d}"


def from_name(json_sheet, name):
    """[(column, value)] that the product's name says outright: 'Winder Launcher L' -> winder, left. Nothing is
    guessed: a name that doesn't say leaves the cell empty."""
    words = re.findall(r"[a-z]+", str(name or "").lower())
    out = []
    if json_sheet == "launchers":
        kinds = {k for k in ("string", "winder") if k in words} | ({"winder"} if "ripcord" in words else set())
        if len(kinds) == 1:
            out.append(("launcherType", kinds.pop()))
        if re.search(r"\bleft[- ]?spin\b|\blauncher L\b", str(name or ""), re.I):
            out.append(("spinDir", "left"))
    elif json_sheet == "grips":
        out += [("gripStyle", s) for s in ("rubber", "pistol") if s in words][:1]
    elif json_sheet == "stadiums":
        style = next((s for s in ("double", "wide", "xtreme", "standard") if s in words), None)
        if style:
            out.append(("stadiumType", style))
    return out
