"""What the Bey Arena needs to know about a part, in one place.

The columns (diameterMm, contactPoints, tipShape, abilities, arenaMedal ...), what each one may hold, the abilities a
part can have (arena_abilities.json) and starting values for blank cells. Used by the schema, the missing data tool,
the packager, the catalog check and Clasher Studio, so they all agree. How originals and variants belong together:
part_family.py. Launchers, grips and stadiums: beyblade_gear.py.

Every arena column is optional: a blank cell means "not filled in" and the arena uses its usual value for that kind
of part. Filled cells are what make two attack blades play differently.
"""
import datetime as dt
import difflib
import json
import os
import re
from collections import OrderedDict

HERE = os.path.dirname(os.path.abspath(__file__))
ABILITIES_FILE = os.path.join(HERE, "arena_abilities.json")
# the app's copy of the same file, and the arena's own ability picks per part
APP_CONFIG = os.path.join(HERE, "app_features", "assets", "bey_arena", "config")

TIP_SHAPES = ["flat", "rush", "point", "taper", "needle", "ball", "orb", "gear", "rubber", "hexa"]
SPLIT_MODES = ["topBottom"]
ABILITIES = "abilities"
MEDAL = "arenaMedal"
ATTUNEMENTS = "arenaAttunements"
MAX_ATTUNEMENTS = 3
MAX_MEDAL = 100
# What an attunement makes stronger. Each part has three: the ones in arenaAttunements, else three that suit it.
ATTUNES = OrderedDict([
    ("attack", "Attack"), ("defense", "Defense"), ("stamina", "Stamina"), ("burst", "Burst resistance"), ("hp", "HP"),
    ("launch", "Launch RPM"), ("dash", "Dash speed"), ("knockback", "Knockback resistance"),
    ("ko_guard", "Ring-out resistance"), ("luck", "Luck"), ("fire", "Fire power"), ("ice", "Ice power"),
    ("storm", "Storm power"), ("water", "Water power"), ("earth", "Earth power"), ("arcane", "Arcane power"),
    ("focus", "Active cooldowns"), ("rhythm", "Passive cooldowns"), ("rush", "X-Dash cooldown"),
    ("might", "Ability damage"), ("reach", "Ability area"),
])


def _f(label, kind, hint, essential=True, **more):
    return dict(label=label, kind=kind, hint=hint, essential=essential, **more)


def _rating(label, low, high):
    return _f(label, "rating", f"0 = {low}, 10 = {high}", min=0, max=10, step=0.5)


_SIZE = dict(kind="number", unit="mm", step=0.1)
# The game's own two. on: "original" / "variant" = only rows of that sort have it.
_GAME = [
    (ATTUNEMENTS, _f("Attunements", "choices", "What the part makes stronger, up to three. Empty = the game picks three "
                     "that suit it", essential=False, on="original", max=MAX_ATTUNEMENTS, choices=list(ATTUNES),
                     choiceLabels=dict(ATTUNES))),
    (MEDAL, _f("Medal", "integer", "The medal that unlocks this look, from 1. Empty = the next free one",
               essential=False, on="variant", min=1, max=MAX_MEDAL)),
]
# kind: number (min, max, unit), integer, rating (0-10), choice, choices (several, at most max), part (a dataID of the
# same tab), abilities, and for beyblade_gear.py: flag, date, link, text.
# essential False = most parts leave it empty, so it's never listed as arena data that is missing.
FIELDS = OrderedDict([
    ("blades", OrderedDict([
        ("diameterMm", _f("Diameter", hint="Widest point, measured", min=20, max=100, **_SIZE)),
        ("contactPoints", _f("Contact points", "integer", "How many edges strike. Fewer hit harder", min=1, max=12)),
        ("unbalance", _rating("Unbalance", "perfectly even", "very lopsided")),
        ("recoil", _rating("Recoil", "keeps its place after a hit", "bounces far off")),
        (ABILITIES, _f("Abilities", "abilities", "Whacky powers in the arena, or none")),
        *_GAME,
        ("splitMode", _f("Comes apart", "choice", "topBottom for a blade that splits in two during a battle",
                         essential=False, choices=SPLIT_MODES)),
        ("splitTopDataId", _f("Top half", "part", "dataID of the top half", essential=False)),
        ("splitBottomDataId", _f("Bottom half", "part", "dataID of the bottom half", essential=False)),
    ])),
    ("ratchets", OrderedDict([
        ("diameterMm", _f("Diameter", hint="Widest point, measured", min=10, max=80, **_SIZE)),
        ("unbalance", _rating("Unbalance", "perfectly even", "very lopsided")),
        (ABILITIES, _f("Abilities", "abilities", "Whacky powers in the arena, or none")),
        *_GAME,
    ])),
    ("bits", OrderedDict([
        ("tipShape", _f("Tip shape", "choice", "The part that touches the floor", choices=TIP_SHAPES)),
        ("tipWidthMm", _f("Tip width", hint="Where it touches the floor, measured", min=0.2, max=30, **_SIZE)),
        ("friction", _rating("Grip", "slides like ice", "grips like rubber")),
        ("aggression", _rating("Aggression", "stays in the middle", "charges the rail all the time")),
        ("unbalance", _rating("Wobble", "runs straight", "wanders a lot")),
        ("orbitRadius", _rating("Orbit", "sits in the middle", "circles at the rail")),
        (ABILITIES, _f("Abilities", "abilities", "Whacky powers in the arena, or none")),
        *_GAME,
    ])),
])
PART_KIND = {"blades": "blade", "ratchets": "ratchet", "bits": "bit"}   # the word the abilities file uses
SPLIT_IDS = ("splitTopDataId", "splitBottomDataId")
ALL_COLUMNS = {c for fields in FIELDS.values() for c in fields}
OWN_COLUMNS = {*SPLIT_IDS, MEDAL, ATTUNEMENTS}   # each row has its own: a variant never takes them from its original
NUMBER_KINDS = {"number", "integer", "rating"}


def fields(json_sheet):
    """{column: info} for a JSON sheet (blades, ratchets, bits); empty for every other sheet."""
    return FIELDS.get(json_sheet or "", {})


def columns(json_sheet):
    return list(fields(json_sheet))


def essential(json_sheet):
    """The columns every part of this kind should have for a proper battle."""
    return [c for c, f in fields(json_sheet).items() if f["essential"]]


# ── abilities ─────────────────────────────────────────────────────────────────

_cache = {}


def _load(path):
    try:
        mtime = os.path.getmtime(path)
    except OSError:
        return {}
    hit = _cache.get(path)
    if hit is None or hit[0] != mtime:
        with open(path, encoding="utf-8") as f:
            hit = _cache[path] = (mtime, json.load(f))
    return hit[1]


def abilities():
    """{id: {id, name, for, description, params: {name: [usual, min, max]}}} in the file's order."""
    return OrderedDict((a["id"], a) for a in _load(ABILITIES_FILE).get("abilities", []))


_ABILITY = re.compile(r"^\s*([A-Za-z][\w -]*?)\s*(?:\((.*)\))?\s*$", re.S)
_NUMBER = re.compile(r"-?(?:\d+(?:\.\d+)?|\.\d+)")


def _plain_number(v):
    v = float(v)
    return int(v) if v.is_integer() else round(v, 4)


def parse_abilities(text):
    """'harden; magnet(seconds=3)' -> ([("harden", {}), ("magnet", {"seconds": 3})], [what is wrong with it]).
    A blank cell -> (None, []): not filled in. 'none' -> ([], []): this part has no abilities."""
    raw = "" if text is None else str(text).strip()
    if not raw:
        return None, []
    known, out, wrong = abilities(), [], []
    for piece in re.split(r"[;\n]+", raw):
        if not piece.strip():
            continue
        m = _ABILITY.match(piece)
        if not m:
            wrong.append(f"can't read {piece.strip()!r} (write it like magnet(seconds=3, range=6))")
            continue
        aid = re.sub(r"[\s-]+", "_", m.group(1).lower())
        if aid == "none":
            continue
        info = known.get(aid)
        if info is None:
            near = difflib.get_close_matches(aid, known, 1)
            wrong.append(f"unknown ability {aid!r}" + (f" (did you mean {near[0]}?)" if near else ""))
            continue
        if aid in (a for a, _ in out):
            wrong.append(f"{aid} is listed twice")
            continue
        params = OrderedDict()
        for p in filter(None, (x.strip() for x in (m.group(2) or "").split(","))):
            name, eq, value = (x.strip() for x in p.partition("="))
            rng = info.get("params", {}).get(name)
            if not eq or not _NUMBER.fullmatch(value):
                wrong.append(f"{aid}: {p!r} should look like name=number")
            elif rng is None:
                wrong.append(f"{aid} has no number called {name!r} (it has {', '.join(info.get('params', {}))})")
            elif not rng[1] <= float(value) <= rng[2]:
                wrong.append(f"{aid}: {name} must be between {rng[1]} and {rng[2]}, not {value}")
            else:
                params[name] = _plain_number(value)
        out.append((aid, params))
    if not out and not wrong and "none" not in raw.lower():
        return None, []
    return out, wrong


def format_abilities(items):
    """The stored spelling. [] -> 'none'; numbers equal to the usual ones are left out."""
    if items is None:
        return None
    known, out = abilities(), []
    for aid, params in items:
        usual = known.get(aid, {}).get("params", {})
        own = [f"{k}={_plain_number(v)}" for k, v in params.items() if k not in usual or float(v) != usual[k][0]]
        out.append(aid + (f"({', '.join(own)})" if own else ""))
    return "; ".join(out) or "none"


def misfits(json_sheet, items):
    """Abilities made for another kind of part. They still work; worth a second look."""
    kind, known = PART_KIND.get(json_sheet), abilities()
    return [a for a, _ in items or [] if kind not in known.get(a, {}).get("for", [kind])]


# ── values ────────────────────────────────────────────────────────────────────

def clean(json_sheet, column, value):
    """A cell in its stored form: numbers as numbers ("45.2 mm" -> 45.2), choices in their usual spelling.
    -> (value, problem or None). A value with a problem comes back as it was."""
    info = fields(json_sheet).get(column)
    return (value, None) if info is None else clean_as(info, value)


def split_choices(value):
    """'Fire, ice;ice' -> ['fire', 'ice']"""
    return list(OrderedDict.fromkeys(x.strip().lower() for x in re.split(r"[,;\n]+", str(value)) if x.strip()))


_TRUE, _FALSE = {"1", "1.0", "true", "yes", "y", "x"}, {"0", "0.0", "false", "no", "n"}


def clean_as(info, value):
    """clean() for a column described by info (one of the _f above)."""
    if value is None or (isinstance(value, str) and not value.strip()):
        return None, None
    label, kind = info["label"], info["kind"]
    if kind == "abilities":
        items, wrong = parse_abilities(value)
        return (value, "; ".join(wrong)) if wrong else (format_abilities(items), None)
    text = str(value).strip()
    if kind == "choice":
        hit = next((c for c in info["choices"] if c.lower() == text.lower()), None)
        return (hit, None) if hit else (value, f"{label} is one of {', '.join(info['choices'])}, not {text!r}")
    if kind == "choices":
        given = split_choices(value)
        unknown = [x for x in given if x not in info["choices"]]
        if unknown:
            near = difflib.get_close_matches(unknown[0], info["choices"], 1)
            return value, (f"{label}: {', '.join(map(repr, unknown))} is not one of {', '.join(info['choices'])}"
                           + (f" (did you mean {near[0]}?)" if near else ""))
        if len(given) > info.get("max", len(given)):
            return value, f"{label}: {len(given)} given, {info['max']} at most"
        return ", ".join(given), None
    if kind == "flag":
        t = text.lower()
        return (1, None) if t in _TRUE else (0, None) if t in _FALSE else (value, f"{label} is yes or no, not {text!r}")
    if kind == "date":
        if isinstance(value, dt.date):   # what Excel makes of a typed date
            return value.strftime("%Y-%m-%d"), None
        try:
            return dt.datetime.strptime(text[:10], "%Y-%m-%d").strftime("%Y-%m-%d"), None
        except ValueError:
            return value, f"{label} is written YYYY-MM-DD, not {text!r}"
    if kind == "link":
        return (text, None) if re.match(r"https?://\S+$", text, re.I) else (value, f"{label} is a web address (https://...)")
    if kind == "text":
        return value, None
    if kind == "part":
        m = re.fullmatch(r"(\d+)(?:\.0)?", text)
        return (int(m.group(1)), None) if m else (value, f"{label} is a dataID (a whole number), not {text!r}")
    unit = info.get("unit")
    if unit:
        text = re.sub(rf"\s*{unit}\s*$", "", text, flags=re.I)
    if isinstance(value, bool) or not _NUMBER.fullmatch(text):
        return value, f"{label} is a number, not {value!r}"
    n = _plain_number(text)
    if kind == "integer" and not isinstance(n, int):
        return value, f"{label} is a whole number, not {text}"
    low, high = info["min"], info.get("max")
    if n < low or (high is not None and n > high):
        return value, f"{label} must be " + (f"{low} or more" if high is None else f"between {low} and {high}") + f", not {n}"
    return n, None


# ── starting values ───────────────────────────────────────────────────────────
# The arena's usual numbers for a blank cell (app: bey_arena/engine/config/feel_config.dart;
# tests/test_arena_data.py compares the two). Offered as fills, so a part starts from them and is then tuned.

_TIP = ("aggression", "unbalance", "orbitRadius", "friction")
USUAL_TIP = {"flat": (8, 6, 7.5, 7), "rush": (7, 5, 6.5, 6), "gear": (8.5, 7, 8, 7.5), "rubber": (9, 7, 8, 9.5),
             "point": (5, 4.5, 4.5, 5), "taper": (5.5, 4, 5, 5.5), "hexa": (4.5, 3.5, 4, 5),
             "needle": (1.5, 2, 1, 2.5), "ball": (2, 2.5, 1.5, 3), "orb": (2.5, 3, 2, 3.5)}
USUAL_BIT = {"attack": (7.5, 6, 7, 7), "balance": (5, 4.5, 5, 5), "stamina": (2, 2.5, 1.5, 2.5),
             "defense": (1.5, 2, 1, 3)}
USUAL_BLADE = {   # contactPoints, unbalance, recoil
    "attack": (3, 6.5, 6), "balance": (4, 4.5, 4), "stamina": (5, 3, 3), "defense": (6, 2, 2.5)}
USUAL_RATCHET_UNBALANCE = 3.5


def tip_shape_from_name(name):
    """'Low Flat' -> flat, 'Gear Needle' -> needle, 'Gear Flat' -> gear, 'Rubber Accel' -> rubber. None when the
    name doesn't say (Accel, Quake ...)."""
    words = re.findall(r"[a-z]+", str(name or "").lower())
    if not words:
        return None
    if "rubber" in words:
        return "rubber"
    if words[0] == "gear" and words[-1] in ("flat", "rush"):
        return "gear"
    return words[-1] if words[-1] in TIP_SHAPES else None


# The three attunements the game gives a part without its own (app: bey_arena/game/attunements.dart).
_ATTUNE_BY_TYPE = {"attack": ["attack", "fire", "might", "rush", "storm"],
                   "defense": ["defense", "earth", "knockback", "hp", "ice"],
                   "stamina": ["stamina", "water", "launch", "rhythm", "ice"],
                   "balance": ["luck", "focus", "arcane", "reach", "storm"]}
_ATTUNE_RATCHET = ["burst", "hp", "ko_guard", "knockback", "defense", "luck", "earth"]
_ATTUNE_BIT = ["dash", "launch", "stamina", "rush", "ko_guard", "attack", "water"]


def usual_attunements(json_sheet, data_id, style=None):
    """What the game picks for a part whose arenaAttunements is empty: the same three every time."""
    kind = PART_KIND.get(json_sheet)
    if not kind or data_id in (None, ""):
        return []
    pool = {"ratchet": _ATTUNE_RATCHET, "bit": _ATTUNE_BIT}.get(kind) or _ATTUNE_BY_TYPE.get(
        str(style or "").strip().lower(), _ATTUNE_BY_TYPE["balance"])
    h, n = 7, len(pool)
    for c in f"{kind}:{data_id}":
        h = (h * 131 + ord(c)) % 1000003
    a = 0 if kind == "blade" else h % n
    b = (a + 1 + (h // 7) % (n - 1)) % n
    c = (b + 1 + (h // 53) % (n - 1)) % n
    while c in (a, b):
        c = (c + 1) % n
    return [pool[a], pool[b], pool[c]]


def _plain(s):
    return re.sub(r"[^a-z0-9]", "", str(s or "").lower())


def arena_pick(json_sheet, name):
    """The abilities the arena itself gives this part (part_mechanics.json), in the column's spelling, or None."""
    kind, plain, known = PART_KIND.get(json_sheet), _plain(name), abilities()
    if not kind or not plain:
        return None
    for p in _load(os.path.join(APP_CONFIG, "part_mechanics.json")).get("parts", []):
        m = p.get("match") or {}
        whole = m.get("is") or []
        whole = whole if isinstance(whole, list) else [whole]
        if m.get("kind") in (None, kind) and (plain in map(_plain, whole)
                                              or (m.get("name") and _plain(m["name"]) in plain)):
            items = [(k["id"], k.get("params") or {}) for k in p.get("keywords", []) if k.get("id") in known]
            return format_abilities(items) if items else None
    return None


def suggestions(json_sheet, row):
    """[(column, value, why)] for a part: what the arena would assume. Sizes are never guessed: measure them."""
    out = []
    if json_sheet == "bits":
        shape = str(row.get("tipShape") or "").strip().lower()
        if not shape:
            shape = tip_shape_from_name(row.get("name")) or tip_shape_from_name(row.get("baseName"))
            if shape:
                out.append(("tipShape", shape, "arena: from the name"))
        style = str(row.get("movementStyle") or "").strip().lower()
        usual, why = ((USUAL_TIP[shape], f"a {shape} tip") if shape in USUAL_TIP else
                      (USUAL_BIT.get(style), f"{style} bits"))
        if usual:
            out += [(c, v, f"arena: usual for {why}") for c, v in zip(_TIP, usual)]
    elif json_sheet == "blades":
        style = str(row.get("type") or "").strip().lower()
        if style in USUAL_BLADE:
            out += [(c, v, f"arena: usual for {style} blades")
                    for c, v in zip(("contactPoints", "unbalance", "recoil"), USUAL_BLADE[style])]
    elif json_sheet == "ratchets":
        out.append(("unbalance", USUAL_RATCHET_UNBALANCE, "arena: usual for ratchets"))
    pick = arena_pick(json_sheet, row.get("name"))
    if pick:
        out.append((ABILITIES, pick, "arena: its own pick for this part"))
    return out


# ── checks ────────────────────────────────────────────────────────────────────

def check_rows(json_sheet, rows):
    """[(dataID, problem)] over packaged rows of one sheet."""
    out = []
    cols = fields(json_sheet)
    if not cols:
        return out
    ids = {str(r.get("dataID")) for r in rows if isinstance(r, dict)}
    for r in rows:
        if not isinstance(r, dict):
            continue
        rid = r.get("dataID")
        for c in cols:
            value, problem = clean(json_sheet, c, r.get(c))
            if problem:
                if c not in (MEDAL, ATTUNEMENTS):   # part_family.py lists those
                    out.append((rid, f"{c}: {problem} - the arena uses its usual value"))
            elif c == ABILITIES and value:
                odd = misfits(json_sheet, parse_abilities(value)[0])
                if odd:
                    out.append((rid, f"abilities: {', '.join(odd)} is made for another kind of part"))
        halves = [r.get(c) for c in SPLIT_IDS if c in cols]
        given = [h for h in halves if h not in (None, "")]
        if given:
            if len(given) < 2:
                out.append((rid, "splits in two but only one half is filled in"))
            for h in given:
                if str(h) not in ids:
                    out.append((rid, f"half #{h} is not in {json_sheet}"))
                elif str(h) == str(rid):
                    out.append((rid, "is its own half"))
    return out


def coverage(json_sheet, rows):
    """{column: how many rows have it} for the essential columns."""
    return OrderedDict((c, sum(1 for r in rows if r.get(c) not in (None, ""))) for c in essential(json_sheet))


def app_copy_differs():
    """True when the app's abilities.json isn't the same file as arena_abilities.json."""
    path = os.path.join(APP_CONFIG, "abilities.json")
    if not (os.path.exists(path) and os.path.exists(ABILITIES_FILE)):
        return False
    with open(path, "rb") as a, open(ABILITIES_FILE, "rb") as b:
        return a.read().split() != b.read().split()


def describe():
    """Everything an editor needs, as plain data."""
    return {"sheets": {s: [dict(name=c, **i) for c, i in f.items()] for s, f in FIELDS.items()},
            "abilities": [{"id": a["id"], "name": a.get("name", a["id"]), "for": a.get("for", []),
                           "description": a.get("description", ""),
                           "params": [{"name": k, "usual": v[0], "min": v[1], "max": v[2]}
                                      for k, v in a.get("params", {}).items()]} for a in abilities().values()]}
