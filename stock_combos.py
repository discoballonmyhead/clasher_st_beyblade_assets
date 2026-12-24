#!/usr/bin/env python3
"""
Stock combos out of what the workbooks already say.

Every part row names the release it came in: edition "3on3 Deck Set (HellsScythe 3-80B)", code "BX-08". So the
parts of one bey are the rows that share a release and a combo name. A product called "Starter DranSword 3-60F" is
one bey; a set is every combo its parts name. ProductContents helps where a part has no row for that release.

suggest() only proposes: nothing is written here. Each proposal says how sure it is and why.
"""
import re
from collections import OrderedDict

import beyblade_schema as S

COLUMN_OF = OrderedDict((sheet, col) for col, sheet in S.STOCK_COMBO_PART_COLUMNS.items())
SHEETS = tuple(COLUMN_OF)
LABELS = {"blades": "blade", "ratchets": "ratchet", "bits": "bit", "lockChips": "lock chip", "overBlades": "over blade",
          "metalBlades": "metal blade", "mainBlades": "main blade", "assistBlades": "assist blade"}
# 'B' + '6-80' + 'W', 'FE' + '4-55' + 'Y', '3-60' + 'F'
TAIL_RE = re.compile(r"^([A-Z][A-Za-z]?)?((?:\d{1,2}|[A-Z]{1,3}\d?)-\d{2,3})([A-Z][A-Za-z]{0,2})$")
WORDS_RE = re.compile(r"^(random booster|starter|booster|deluxe|launcher set)\s+", re.I)
_BLANK = (None, "")


def norm(s):
    return re.sub(r"[^a-z0-9]+", "", str(s or "").lower())


def _tokens(s):
    return {w for w in re.findall(r"[a-z0-9]+", str(s or "").lower()) if w not in ("ver", "version", "the", "coat")}


def _id(v):
    return str(int(v)) if isinstance(v, float) and v.is_integer() else str(v)


def spellings(name):
    """A name and, for two words, the other way round: Hasbro calls BisonValor 'Valor Bison'."""
    w = re.findall(r"[A-Z][a-z']+|[A-Z]+(?![a-z])|[a-z]+", str(name or ""))
    return {norm(name)} | ({norm(w[1] + w[0])} if len(w) == 2 else set())


def _from(edition, release):
    """The edition starts with this release's own name: 'Battle Entry Set (...', not 'Battle Entry Set U (...'."""
    e, n = str(edition or "").lower(), str(release or "").lower().strip()
    return len(n) > 5 and (e == n or e.startswith(n + " (") or e.startswith(n + " - "))


def generic(code):
    """BX-00, UX-00 ...: shared by every limited release, so it says nothing about which one."""
    return not code or bool(re.match(r"^[A-Z]+-0+\b", str(code)))


def split_combo(text):
    """'Booster ShinobiKnife 4-60LF (Metal Coat: Blue)' -> ('ShinobiKnife 4-60LF', 'Metal Coat: Blue')"""
    t = WORDS_RE.sub("", re.sub(r"^[A-Z]\d{4}(-\d+)?\s+", "", str(text or "").strip()))
    m = re.match(r"^([^()]*?)\s*(?:\((.*)\))?\s*$", t)
    return (m.group(1).strip(), (m.group(2) or "").strip()) if m else (t, "")


class Parts:
    """The part rows, ready to be asked who fits a combo."""

    def __init__(self, sheets):
        self.rows = {k: [x for x in sheets.get(k) or [] if x.get("dataID") not in _BLANK] for k in SHEETS}
        self.by_id = {k: {_id(x["dataID"]): x for x in v} for k, v in self.rows.items()}
        self.names = {k: {norm(x.get("name")) for x in v} for k, v in self.rows.items()}
        self.bit_codes = {str(x["baseName"]) for x in self.rows["bits"] if x.get("baseName")}
        self.whole = {norm(x.get("name")) for x in self.rows["blades"] if x.get("integratedRatchet")}
        self.bit_whole = {str(x.get("baseName")) for x in self.rows["bits"] if x.get("integratedRatchet")}
        self.edition = {id(x): norm(x.get("edition")) for v in self.rows.values() for x in v}
        self.by_code = {}
        for k, v in self.rows.items():
            for x in v:
                self.by_code.setdefault(str(x.get("code") or ""), []).append((k, x))

    def is_whole(self, top):
        """The blade has its own ratchet."""
        return bool(spellings(top) & self.whole)

    def read(self, combo):
        """A combo name -> {"top", "letters", "ratchet", "bit"}, or None when it isn't one."""
        words = combo.split()
        if len(words) < 2:
            return None
        if len(words) > 2 and re.match(r"^[A-Z]{1,2}$", words[-2]):   # Hasbro writes 'Fang Leon T 4-60U'
            words[-2:] = [words[-2] + words[-1]]
        top, tail = " ".join(words[:-1]), words[-1]
        m = TAIL_RE.match(tail)
        if m and norm(m.group(2)) in self.names["ratchets"]:
            return {"top": top, "letters": m.group(1) or "", "ratchet": m.group(2), "bit": m.group(3)}
        if m:   # 'M-85HN': the letter belongs to the ratchet, or the ratchet isn't in the workbook
            return {"top": top, "letters": m.group(1) or "", "ratchet": m.group(2), "bit": m.group(3)}
        # no ratchet in the name: the blade or the bit has its own
        if tail in self.bit_codes and (self.is_whole(top) or tail in self.bit_whole):
            return {"top": top, "letters": "", "ratchet": None, "bit": tail}
        for n in (1, 2):
            if tail[n:] in self.bit_whole:
                return {"top": top, "letters": tail[:n], "ratchet": None, "bit": tail[n:]}
        # 'PegasusBlast ATr' where the workbook has the assist blade's letter in the bit's code ('Atr')
        code = next((b for b in self.bit_whole if b.lower() == tail.lower() and len(b) > 2), None)
        return {"top": top, "letters": tail[0], "ratchet": None, "bit": code} if code else None

    def combos_in(self, edition):
        """The combo names an edition mentions, with the note behind each."""
        text = str(edition or "")
        out = []
        for piece in re.findall(r"\(([^()]*(?:\([^()]*\))?[^()]*)\)", text) + [text]:
            combo, note = split_combo(piece.strip().split(" - ")[-1])
            if self.read(combo):
                out.append((combo, note))
        return out


def _cx(parts, top):
    """'BahamutBlitz' -> [('lockChips', 'Bahamut', 'metalBlades', 'Blitz')]: the ways a name splits into chip + blade."""
    n, w = norm(top), [norm(x) for x in top.split()]
    splits = [(n[:i], n[i:]) for i in range(2, len(n) - 1)]
    if len(w) == 2:
        splits.append((w[1], w[0]))     # Hasbro: 'Fang Leon' is chip Leon + blade Fang
    return [(chip, core, name) for chip, name in splits if chip in parts.names["lockChips"]
            for core in ("mainBlades", "metalBlades") if name in parts.names[core]]


class _Pick:
    def __init__(self, sheet, row, sure, why=""):
        self.sheet, self.row, self.sure, self.why = sheet, row, sure, why


def _find(parts, sheet, product, combo, note, fits, contents):
    """The row of [sheet] that came in this release: _Pick or None. fits(row): it is the part the name says."""
    sku, text = str(product.get("sku") or ""), norm(combo)
    want, linked = _tokens(note), contents.get(sheet, set())
    scored = []
    for x in parts.rows[sheet]:
        ed, right = parts.edition[id(x)], fits(x)
        names_it = text in ed
        same_code = not generic(sku) and str(x.get("code") or "") == sku
        in_box = _from(x.get("edition"), product.get("productName"))
        if not right and not (names_it and (same_code or in_box) and sheet == "blades"):
            continue
        if names_it and (same_code or in_box or generic(sku)):
            score = 8 if same_code else 7 if in_box else 6
            score += 0.75 if generic(sku) and str(x.get("code") or "") == sku else 0
        elif same_code and right:
            score = 5
        elif names_it:
            score = 4
        else:
            score = 0
        if score:
            said = _tokens(f"{x.get('edition')} {x.get('variantLabel') or ''}")
            if want:
                score += 1 if want <= said else -2
            elif generic(sku) and "(" in str(x.get("edition") or "")[len(combo):]:
                score -= 1
        if _id(x["dataID"]) in linked:
            score += 0.5 if score else 3
        elif not score and not x.get("parentPartId") and right:
            score = 1
        if score > 0:
            scored.append((score, x))
    if not scored:
        return None
    best = max(s for s, _ in scored)
    top = [x for s, x in scored if s == best]
    top.sort(key=lambda x: (bool(x.get("variantLabel")) and norm(x["variantLabel"]) != text, bool(x.get("parentPartId"))))
    if best >= 5 and len(top) == 1:
        return _Pick(sheet, top[0], True)
    label = LABELS[sheet]
    if best >= 5:
        return _Pick(sheet, top[0], False, f"{label}: {', '.join('#' + _id(x['dataID']) for x in top[:4])} all fit")
    if best >= 3:
        return _Pick(sheet, top[0], False, f"{label}: from the box contents" if best < 4 else
                     f"{label}: taken from another release of this combo")
    return _Pick(sheet, top[0], False, f"{label}: no row for this release, so the original")


def _build(parts, product, combo, note, contents):
    """One bey -> {"parts": {sheet: _Pick}, "missing": [labels]}"""
    c = parts.read(combo)

    def find(sheet, fits):
        return _find(parts, sheet, product, combo, note, fits, contents)

    def named(n):
        return lambda x: norm(x.get("name")) == n

    letters, out, missing = c["letters"], {}, []
    tail = {}
    if c["ratchet"]:
        # 'M-85' may have been read as assist 'M'? names decide
        tail["ratchets"] = find("ratchets", named(norm(c["ratchet"])))
    tail["bits"] = find("bits", lambda x: str(x.get("baseName") or "") == c["bit"])

    custom = []
    for chip, core, name in _cx(parts, c["top"]):
        got = {"lockChips": find("lockChips", named(chip)), core: find(core, named(name))}
        over, assist = (letters[0], letters[1:]) if core == "metalBlades" and len(letters) == 2 else ("", letters)
        if core == "metalBlades":
            got["overBlades"] = find("overBlades", lambda x: over and str(x.get("name") or "")[:1] == over)
        got["assistBlades"] = find("assistBlades", lambda x: assist and norm(x.get("name")).startswith(norm(assist)))
        custom.append(got)
    custom.sort(key=lambda g: (sum(1 for p in g.values() if p is None), -sum(1 for p in g.values() if p and p.sure)))
    blade = find("blades", lambda x: norm(x.get("name")) in spellings(c["top"]))
    if custom and (letters or not blade):
        out.update(custom[0])
    elif blade or not custom:
        out["blades"] = blade
    out.update(tail)
    if not c["ratchet"]:
        whole = parts.is_whole(c["top"]) or any(p and (p.row.get("integratedRatchet") or parts.is_whole(str(p.row.get("name") or "")))
                    for k, p in out.items() if k in ("blades", "bits"))
        if not whole:
            missing.append("ratchet")
    missing += [LABELS[k] for k, p in out.items() if p is None]
    return {"parts": OrderedDict((k, out[k]) for k in SHEETS if out.get(k)), "missing": missing}


def suggest(products, contents, combos, part_sheets, generation="X"):
    """-> [{"productID", "product", "name", "parts": {column: dataID}, "partNames": {column: text}, "sure", "why": [..],
           "missing": [..], "contents": [{"partType", "partDataID", "old"}]}] in the products' order.
    Combos a product already has are left out. missing: the parts nobody could find; such a combo can't be made yet."""
    parts = Parts(part_sheets)
    box, have, children = {}, {}, set()
    key_of = {S.part_sheet(generation, k): k for k in SHEETS}
    for r in contents:
        k = key_of.get(r.get("partType"), r.get("partType"))
        if k in SHEETS:
            box.setdefault(_id(r["productID"]), {}).setdefault(k, set()).add(_id(r["partDataID"]))
    for r in combos:
        have.setdefault(_id(r.get("productID")), []).append(r)
    for p in products:
        if p.get("parentProductId") not in _BLANK:
            children.add(_id(p["parentProductId"]))
    out = []
    for p in products:
        if str(p.get("hobbyGeneration") or "") != generation:
            continue
        pid = _id(p["productID"])
        inside = box.get(pid, {})
        combo, note = split_combo(p.get("productName"))
        if parts.read(combo):
            found = OrderedDict({norm(combo): (combo, note)})
        elif pid in children and not re.search(r"\bset\b", str(p.get("productName")), re.I):
            continue    # a random booster: its numbered items hold the beys
        else:
            found = OrderedDict()
            code = str(p.get("sku") or "")
            for x in (x for v in parts.rows.values() for x in v):
                if (not generic(code) and str(x.get("code") or "") == code) or \
                        _from(x.get("edition"), p.get("productName")):
                    for t, n in parts.combos_in(x.get("edition")):
                        found.setdefault(norm(t), (t, ""))
        first = len(out)
        for text, extra in found.values():
            got = _build(parts, p, text, extra, inside if len(found) == 1 else {})
            if not got["parts"]:
                continue
            ids = {COLUMN_OF[k]: _id(v.row["dataID"]) for k, v in got["parts"].items()}
            tops = [c for c in ("bladeDataID", "mainBladeDataID", "metalBladeDataID") if c in ids]
            if any(norm(r.get("name")) == norm(text) or tops and all(_id(r.get(c)) == ids[c] for c in tops)
                   or len(ids) > 1 and all(_id(r.get(c)) == i for c, i in ids.items()) for r in have.get(pid, [])):
                continue
            links = []
            for k, v in got["parts"].items():
                i = _id(v.row["dataID"])
                now = inside.get(k, set())
                if i in now:
                    continue
                # a link to the same part's original, made when this release had no row of its own
                old = next((o for o in sorted(now) if v.sure and o in parts.by_id[k]
                            and norm(parts.by_id[k][o].get("name")) == norm(v.row.get("name"))
                            and norm(text) not in parts.edition[id(parts.by_id[k][o])]), None)
                links.append({"partType": S.part_sheet(generation, k), "partDataID": i, "old": old})
            out.append({
                "productID": pid, "product": p.get("productName"), "name": f"{text} ({extra})" if extra else text,
                "hobbyName": p.get("hobbyName"), "hobbyGeneration": generation, "parts": ids,
                "partNames": {COLUMN_OF[k]: describe(v.row) for k, v in got["parts"].items()},
                "sure": not got["missing"] and all(v.sure for v in got["parts"].values()),
                "why": [v.why for v in got["parts"].values() if v.why], "missing": got["missing"], "contents": links})
        # one bey named twice ('AFC 6-70H' and 'AFC Courage S 6-70H'): the fuller one stays
        for x in sorted(out[first:], key=lambda x: (len(x["parts"]), len(x["name"]))):
            if any(y is not x and x["parts"].items() <= y["parts"].items() for y in out[first:]):
                out.remove(x)
        # in a set, a part that belongs to one bey isn't replaced for another
        taken = {(COLUMN_OF[k], i) for x in out[first:] for k in SHEETS for i in [x["parts"].get(COLUMN_OF[k])] if i}
        for x in out[first:]:
            for c in x["contents"]:
                k = COLUMN_OF[key_of[c["partType"]]]
                if c["old"] and (k, c["old"]) in taken:
                    c["old"] = None
                elif c["old"]:
                    taken.add((k, c["old"]))
    return out


def describe(row):
    """'DranSword #70 (Metal Coat: Blue)'"""
    label = row.get("variantLabel")
    return f"{row.get('name')} #{_id(row['dataID'])}" + (f" ({label})" if label else "")
