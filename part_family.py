"""Originals and their variants ("looks"), and what is still open about them.

A part with an empty parentPartId is an original; one with a parentPartId is a look of that original. The Bey Arena
unlocks looks with medals and gives each original three attunements, so the links have to be right. This module finds
what isn't (open_points, shown in Clasher Studio) and writes the file the admin app takes (arena_parts, written with
every package).
"""
import csv
import io
import json
import re
from collections import OrderedDict

import beyblade_arena as ARENA
import beyblade_gear as GEAR

STYLE_COLUMN = {"blades": "type", "bits": "movementStyle"}
# code -> (title, needs fixing?), in the order they matter
POINTS = OrderedDict([
    ("parent", ("Variant points at the wrong part", True)),
    ("sameName", ("Two originals with the same name", True)),
    ("label", ("Variant label missing, or on an original", True)),
    ("type", ("Type missing or not one of the four", True)),
    ("medal", ("Medal that can't be right", True)),
    ("attunements", ("Attunements that can't be right", True)),
    ("gameExtras", ("No attunements or medal of its own", False)),
    ("feel", ("No spin, weight, size or picture", False)),
])
SHEETS = [*ARENA.FIELDS, *GEAR.JSON_SHEETS]


def _s(v):
    """A cell as text: 12.0 -> '12', None -> ''."""
    if isinstance(v, float) and v.is_integer():
        v = int(v)
    return "" if v is None else str(v).strip()


def _number(data_id):
    return int(data_id) if data_id.isdigit() else 0


class Family:
    """The rows of one sheet by dataID, and who belongs to whom."""

    def __init__(self, rows):
        self.by_id = OrderedDict()
        for r in rows:
            i = _s(r.get("dataID"))
            if i:
                self.by_id.setdefault(i, r)

    def parent(self, i):
        return _s(self.by_id[i].get("parentPartId"))

    def root(self, i):
        """-> (the original's id, None) or (the last id that could be followed, "missing" / "circle")."""
        seen = [i]
        while True:
            up = self.parent(seen[-1])
            if not up:
                return seen[-1], None
            if up not in self.by_id:
                return seen[-1], "missing"
            if up in seen:
                return i, "circle"
            seen.append(up)

    def looks(self):
        """{original id: [variant ids in dataID order]}"""
        out = OrderedDict((i, []) for i in self.by_id if self.root(i)[0] == i)
        for i in self.by_id:
            root = self.root(i)[0]
            if root != i:
                out.setdefault(root, []).append(i)
        for v in out.values():
            v.sort(key=_number)
        return out


def _name(r):
    return re.sub(r"\s+", " ", _s(r.get("name")).lower())


def label_from_edition(row):
    """A variantLabel from the row's edition: 'CrocoCrunch 2-60Q (Metal Coat: Green)' -> 'Metal Coat: Green'."""
    t = re.split(r"\s+-\s+(?:Released|Given|Sold)\b", _s(row.get("edition")))[0]
    coat = re.search(r"Metal(?:lic)? Coat\s*:?\s*[^\"()\[\];,.]+", t)
    if coat:
        return re.sub(r"\s*:\s*", ": ", coat.group(0)).strip()
    code = _s(row.get("code"))
    for lead in filter(None, (code, code.split(" ")[0])):
        if t.lower().startswith(lead.lower()):
            t = t[len(lead):]
            break
    t = t.strip(" .:-")
    if len(t) > 80:
        t = t.split(" (")[0][:80].strip()
    return t[:1].upper() + t[1:] if t else None


def usual_medals(family):
    """{variant id: medal} for looks without one: the next free medal in dataID order, as the game counts them."""
    out = {}
    for looks in family.looks().values():
        own = {i: ARENA.clean_as(_MEDAL, family.by_id[i].get(ARENA.MEDAL)) for i in looks}
        taken = {v for v, problem in own.values() if v is not None and problem is None}
        n = 1
        for i in looks:
            if own[i][0] is None:
                while n in taken:
                    n += 1
                out[i] = n
                n += 1
    return out


_MEDAL = ARENA.fields("blades")[ARENA.MEDAL]


def suggestions(json_sheet, rows):
    """{dataID: [(column, value, why)]}: what the game itself does for a blank medal or blank attunements."""
    out = {}
    if json_sheet not in ARENA.FIELDS:
        return out
    fam = Family(rows)
    for i, n in usual_medals(fam).items():
        out.setdefault(i, []).append((ARENA.MEDAL, n, "arena: the next free medal"))
    style = STYLE_COLUMN.get(json_sheet)
    for i, r in fam.by_id.items():
        if not fam.parent(i):
            three = ARENA.usual_attunements(json_sheet, i, r.get(style) if style else None)
            out.setdefault(i, []).append((ARENA.ATTUNEMENTS, ", ".join(three), "arena: what the game picks for it"))
    return out


def open_points(json_sheet, rows, has_picture=None):
    """What to look at, row by row: {dataID: [{"code", "message", "fix", "fixLabel"}]}. fix: {column: value} that
    settles the point (None = empty the cell), or None when only a person can tell. Rows in the sheet's order."""
    out = OrderedDict()
    if json_sheet not in SHEETS:
        return out
    fam, game = Family(rows), json_sheet in ARENA.FIELDS

    def add(i, code, message, fix=None, label=None):
        out.setdefault(i, []).append({"code": code, "message": message, "fix": fix, "fixLabel": label if fix else None})

    originals = {}
    for i, r in fam.by_id.items():
        if not fam.parent(i) and _name(r):
            originals.setdefault(_name(r), []).append(i)

    def twin(i):
        """The original this row most likely belongs to: the oldest other one of the same name."""
        others = [x for x in originals.get(_name(fam.by_id[i]), []) if x != i]
        return others[0] if others else None

    def ref(i):
        return int(i) if i.isdigit() else i

    def to_original(target):
        r = fam.by_id[target]
        return {"parentPartId": ref(target)}, f"Point at #{target} {_s(r.get('name'))}"

    style = STYLE_COLUMN.get(json_sheet)
    for i, r in fam.by_id.items():
        up, label = fam.parent(i), _s(r.get("variantLabel"))
        # 1. the link
        if up:
            root, broken = fam.root(i)
            other = twin(i)
            if up == i:
                add(i, "parent", "Is a variant of itself", *(to_original(other) if other else
                                                             ({"parentPartId": None}, "Make it an original")))
            elif up not in fam.by_id:
                add(i, "parent", f"Its original #{up} is not in this tab", *(to_original(other) if other else ()))
            elif broken == "circle":
                add(i, "parent", "Its originals point at each other in a circle", *(to_original(other) if other else ()))
            elif fam.parent(up):
                add(i, "parent", f"#{up} {_s(fam.by_id[up].get('name'))} is a variant itself",
                    *(to_original(root) if not broken else ()))
        # 2. two originals of one name
        elif len(originals.get(_name(r), [])) > 1:
            same = originals[_name(r)]
            first = i == same[0]
            rest = ", ".join(f"#{x}" for x in same if x != i)
            add(i, "sameName", f"{rest} {'is' if len(same) == 2 else 'are'} also an original called {_s(r.get('name'))}. "
                "Is one a variant?", *(() if first else to_original(same[0])))
        # 3. the label
        if up and not label:
            text = label_from_edition(r)
            taken = {_s(x.get("variantLabel")).lower() for j, x in fam.by_id.items() if fam.parent(j) == up}
            if text and text.lower() in taken and _s(r.get("code")):
                text = f"{text} ({_s(r.get('code'))})"
            add(i, "label", "A variant without a label: players can't tell it apart",
                {"variantLabel": text} if text else None, f"Call it “{text}”")
        elif label and not up:
            other = twin(i)
            add(i, "label", f"Has the label “{label}” but no original. Is it one itself?",
                *(to_original(other) if other else ({"variantLabel": None}, "It is an original: clear the label")))
        if not game:
            continue
        # 4. the type
        if style:
            value = _s(r.get(style)).lower()
            if value not in ARENA.USUAL_BLADE:
                mine = _s(fam.by_id[up].get(style)).lower() if up in fam.by_id else ""
                add(i, "type", f"{style} is {'empty' if not value else repr(value)}: attack, defense, stamina or balance",
                    {style: mine} if mine in ARENA.USUAL_BLADE else None, f"{mine}, like its original")
        # 5. and 6. the game's own columns
        medal, attune = r.get(ARENA.MEDAL), r.get(ARENA.ATTUNEMENTS)
        value, problem = ARENA.clean_as(_MEDAL, medal)
        if _s(medal) and not up:
            add(i, "medal", "Has a medal, but only variants are unlocked with one", {ARENA.MEDAL: None}, "Clear it")
        elif problem:
            add(i, "medal", problem, {ARENA.MEDAL: None}, "Clear it (the game counts on)")
        value, problem = ARENA.clean(json_sheet, ARENA.ATTUNEMENTS, attune)
        if _s(attune) and up:
            add(i, "attunements", "Has attunements, but a variant uses its original's", {ARENA.ATTUNEMENTS: None}, "Clear them")
        elif problem:
            good = [x for x in ARENA.split_choices(attune) if x in ARENA.ATTUNES][:ARENA.MAX_ATTUNEMENTS]
            add(i, "attunements", problem, {ARENA.ATTUNEMENTS: ", ".join(good) or None},
                f"Keep {', '.join(good)}" if good else "Clear them (the game picks)")
        # 7. nice to have
        if up and not _s(medal):
            add(i, "gameExtras", "No medal of its own: the game counts by dataID")
        elif not up and not _s(attune):
            add(i, "gameExtras", "No attunements of its own: the game picks three that suit it")
        # 8. works, but feels like any other
        if not up:
            words = {"spinDir": "spin", "mass": "weight", "diameterMm": "diameter"}
            gone = [w for c, w in words.items() if c in r and not _s(r.get(c))]
            if has_picture is not None and not has_picture(r):
                gone.append("picture")
            if gone:
                add(i, "feel", f"No {', '.join(gone)}: it works, but feels like any other")
    return out


def summary(points):
    """[{"code", "title", "error", "rows"}] over the result of open_points, in order; only what occurs."""
    out = []
    for code, (title, error) in POINTS.items():
        n = sum(1 for ps in points.values() if any(p["code"] == code for p in ps))
        if n:
            out.append({"code": code, "title": title, "error": error, "rows": n})
    return out


# ── the file for the admin app ────────────────────────────────────────────────

def arena_parts(sheets):
    """Packaged rows {json sheet: rows} -> ({"parts": [...]}, report rows). The parts file of the admin app
    (Bey Arena > Parts > Upload). An empty medal or empty attunements are left out: what is set there stays."""
    parts, report = [], []
    for sheet, kind in ARENA.PART_KIND.items():
        fam = Family(sheets.get(sheet) or [])
        for i, r in fam.by_id.items():
            up = fam.parent(i)
            style = (_s(r.get("type")) or _s(r.get("movementStyle"))).lower()
            p = {"id": f"{kind}:{i}", "name": _s(r.get("name")) or _s(r.get("code")) or i,
                 "archetype": style if style in ARENA.USUAL_BLADE else "unknown",
                 "parent": f"{kind}:{up}" if up in fam.by_id and up != i else None,
                 "variant": _s(r.get("variantLabel")) or None}
            medal, problem = ARENA.clean_as(_MEDAL, r.get(ARENA.MEDAL))
            if up and medal is not None and not problem:
                p["medal"] = medal
            three = [x for x in ARENA.split_choices(_s(r.get(ARENA.ATTUNEMENTS))) if x in ARENA.ATTUNES]
            if three and not up:
                p["attunements"] = three[:ARENA.MAX_ATTUNEMENTS]
            parts.append(p)
        lines = [[kind, i, _s(fam.by_id[i].get("name")), len(looks),
                  "; ".join(_s(fam.by_id[v].get("variantLabel")) or v for v in looks)] for i, looks in fam.looks().items()]
        report += sorted(lines, key=lambda x: (-x[3], x[2].lower()))
    return {"parts": parts}, report


def write_arena_parts(sheets, folder):
    """Writes arena_parts.json and arena_parts_report.csv into folder. -> how many parts"""
    doc, report = arena_parts(sheets)
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "arena_parts.json").write_text(json.dumps(doc, ensure_ascii=False, indent=1), encoding="utf-8")
    text = io.StringIO()
    w = csv.writer(text)
    w.writerow(["kind", "dataID", "original", "variants", "which"])
    w.writerows(report)
    (folder / "arena_parts_report.csv").write_text(text.getvalue(), encoding="utf-8-sig", newline="")
    return len(doc["parts"])
