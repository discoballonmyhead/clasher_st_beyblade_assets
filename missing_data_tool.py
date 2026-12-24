#!/usr/bin/env python3
"""
Missing data tool - see what's empty in the workbooks, field by field, and fill it.

Separate from the scraper (fandom_scraper.py) and the packager (beyblade_data.py).

What it does
  * Report: per tab, how many rows miss each field (type, spinDir, stats, mass, image, ...), which rows.
    Rows marked deleted are ignored.
  * Auto-fill (you see every change before it's applied):
      parent    a variant copies shared fields from its parent row (parentPartId / parentProductId /
                parentCardId): type, spin, stats, weight, system ... - never code / edition / manufacturer
      siblings  rows with the same name (and manufacturer) agree on a stable field (type, spin, stats ...)
                -> blanks get that value; skipped when they disagree
      derive    values that follow from the row itself: series from the tab name, ratchet "3-60" ->
                protrusions 3 / height 60, currency + region from the manufacturer, hobby name
  * Fill from wiki: re-reads the wiki page(s) of the chosen rows with the scraper (same polite client,
    rendered-infobox fallback, gallery images) and fills only blank cells.
  * Manual: type a value into a field, or put an image (file / URL / clipboard) on a row - it's trimmed,
    fitted inside 600 px, a 128 px minified copy is made, both WebP.
  * New rows: an empty row with the next id, a "variant" of a row (copies the shared fields, parent id set)
    or a full copy.
  * New columns: added after the last column of one or more tabs (purple header), listed in the _columns tab.
    Mark a column optional (not reported as missing) or inherited (variants copy it from their parent).
  * Change log: every change made with this tool goes into the _edit_log tab of the workbook (when, which
    tool, action, tab, row, field, old -> new). Undo removes the entry too. The packager exports it.
  Every save keeps a .bak of the workbook first.

GUI:  python missing_data_tool.py
CLI:  python missing_data_tool.py report --workbook beyblade_parts.xlsx [--sheet Parts_X_Blades] [--csv out.csv]
      python missing_data_tool.py fill   --workbook beyblade_parts.xlsx [--sheet ...] [--parent] [--siblings] [--derive] [--dry-run]
      python missing_data_tool.py set    --workbook beyblade_parts.xlsx --sheet Parts_X_Blades --id 65 --field mass --value 34.6
      python missing_data_tool.py image  --workbook beyblade_parts.xlsx --sheet Parts_X_Blades --id 65 --file found.png   (or --url)
      python missing_data_tool.py wiki   --workbook beyblade_parts.xlsx --sheet Parts_X_Blades [--ids 65 72] [--limit 20]
      python missing_data_tool.py add-column --workbook beyblade_parts.xlsx --sheet Parts_X_Bits --name tipShape [--optional] [--inherit] [--default x]
      python missing_data_tool.py add-row    --workbook beyblade_parts.xlsx --sheet Parts_X_Blades [--variant-of 65 | --copy-of 65] [--set name=Foo]
      python missing_data_tool.py points     --workbook beyblade_parts.xlsx [--sheet ...] [--fix label [--dry-run]]
      python missing_data_tool.py move-gear  --workbook beyblade_products.xlsx   (Accessories -> Launchers, Grips, Stadiums)
      python missing_data_tool.py combos     --workbook beyblade_products.xlsx [--dry-run] [--all]   (StockCombos rows from
                                             the parts' releases; --all: also the ones to check. Needs beyblade_parts.xlsx next to it)
      python missing_data_tool.py log        --workbook beyblade_parts.xlsx [--sheet ...] [--limit 50]
      python missing_data_tool.py inspect    --workbook beyblade_parts.xlsx [--from data]     (read-only)
      python missing_data_tool.py delete-row --workbook beyblade_parts.xlsx --sheet Parts_X_Blades --id 66 [72 ...]
      python missing_data_tool.py deleted    --workbook beyblade_parts.xlsx        (recently deleted)
      python missing_data_tool.py undelete   --workbook beyblade_parts.xlsx --key KEY [KEY ...]
      python missing_data_tool.py purge-deleted --workbook beyblade_parts.xlsx [--key KEY ...]
      python missing_data_tool.py ids        --workbook beyblade_parts.xlsx        (tabs whose ids aren't 1..N)
      python missing_data_tool.py renumber   --workbook beyblade_parts.xlsx --sheet Parts_X_Blades [--yes]
      python missing_data_tool.py restore    --workbook beyblade_parts.xlsx --from data [--dry-run] [--add-missing-rows] [--replace-pictures]
                                             [--out restored.xlsx]   (default: <name>-restored.xlsx, original untouched)
"""
import argparse
import base64
import csv
import io
import json
import os
import re
import secrets
import sys
from collections import OrderedDict
from datetime import datetime, timezone

from PIL import Image

import beyblade_arena as ARENA
import beyblade_gear as GEAR
import beyblade_schema as S
import part_family as FAMILY
import stock_combos as COMBOS
from beyblade_store import Book, norm_name

FULL_SIZE, MIN_SIZE, WEBP_QUALITY = 600, 128, 85

# Columns that are fine to leave empty (bookkeeping, optional links, game-specific extras)
OPTIONAL = {"parentPartId", "variantLabel", "updated_at", "deleted", "incompleteData", "integratedRatchet",
            "twoStat", "parentProductId", "parentCardId", "parentSetId", "linkedPartType", "linkedPartDataID",
            "illustrator", "legality", "description", "subType", "productID", "lastKnownCode",
            # optional extras: 3D models, who uses a part in the show, the parts a stock combo may not have
            S.MODEL_3D, S.BLADER_IDS, S.CREDITS, "bladeDataID", "ratchetDataID", "lockChipDataID", "overBladeDataID",
            "metalBladeDataID", "mainBladeDataID", "assistBladeDataID",
            *ARENA.ALL_COLUMNS}  # the arena has a usual value for a blank cell; see the "arena" view
# The six-stat columns every X stat part got later (height, plus dash / burstRes beyond bits) and the two-number
# flags: blank means 0 / no, so they're never counted as missing. Bits have always had dash and burstRes.
LATER_STATS = {"height", "dash", "burstRes", S.DYNAMIC_STAT}
STATS_ALWAYS = {"bits": {"dash", "burstRes"}}


def later_stats_optional(json_sheet):
    return LATER_STATS - STATS_ALWAYS.get(json_sheet or "", set())


def optional_columns(json_sheet):
    """Columns that may stay empty on this sheet, before the packaging profile has its say."""
    own = GEAR.fields(json_sheet)
    return ((OPTIONAL | later_stats_optional(json_sheet)) - {c for c, f in own.items() if f["essential"]}
            | GEAR.optional(json_sheet))


# Fields a variant shares with its parent
INHERIT = {"name", "type", "spinDir", "attack", "defense", "stamina", "height", "mass", "wbolegality", "system",
           S.DYNAMIC_STAT, S.DUAL_MODE,
           S.SIMPLE_RATCHET, S.REQUIRES_SIMPLE_RATCHET,
           "layerComponent", "discType", "movementStyle", "baseName", "protrusions", "heightMm", "dash",
           "burstRes", "hobbyName", "hobbyGeneration",
           # products: random-booster items / re-releases share these with the box
           "productType", "currency", "region", "releaseDate", "itemCost",
           # cards: parallels share these with the base card
           "setCode", "setName", "cardNumber", "subtitle", "cardType", "attribute", "cost", "power",
           "battleEdge", "spinStrength", "effectText", "loreText",
           # the arena: a recolor is shaped like its base part (split halves are other rows, so those stay)
           *(ARENA.ALL_COLUMNS - ARENA.OWN_COLUMNS)}
# Fields that don't change between releases of the same part
STABLE = {"type", "spinDir", "attack", "defense", "stamina", "height", "wbolegality", "system", "layerComponent",
          S.DYNAMIC_STAT, S.DUAL_MODE,
          S.SIMPLE_RATCHET, S.REQUIRES_SIMPLE_RATCHET,
          "movementStyle", "baseName", "protrusions", "heightMm", "dash", "burstRes", "discType",
          *(ARENA.ALL_COLUMNS - ARENA.OWN_COLUMNS)}


def shared_columns(json_sheet):
    """(what a variant copies from its original, what rows of one name agree on)"""
    if json_sheet in GEAR.JSON_SHEETS:
        return GEAR.SHARED | {"hobbyName", "hobbyGeneration", "name"}, GEAR.SHARED - {"mass"}
    return INHERIT, STABLE


PARENT_LINKS = {"parentPartId", "parentCardId", "parentProductId", "parentSetId", "variantLabel"}
PARENT_COL = {"dataID": ("parentPartId", "parentCardId"), "productID": ("parentProductId",),
              "setID": ("parentSetId",)}


def blank(v):
    return v is None or (isinstance(v, str) and not v.strip())


def is_deleted(row):
    return str(row.get("deleted") or "").strip().lower() == "true"


def kind_of_workbook(path):
    name = os.path.basename(path).lower()
    return "tcg" if "tcg" in name else "products" if "product" in name else "parts"


def sheet_info(sheet):
    """-> (id column, image column or None, minified image column or None) for a data tab, else None."""
    if S.parse_part_sheet(sheet):
        return ("dataID",) + tuple(S.PART_IMAGE_COLS)
    cfg = S.SHEETS.get(sheet)
    if cfg and cfg.get("id"):
        return (cfg["id"],) + (tuple(cfg["images"]) if cfg.get("images") else (None, None))
    return None


def all_image_cols(sheet):
    """Every picture column of a tab (main pair + extra pairs such as Bladers' full-body picture)."""
    return {c for pair in S.image_pairs(sheet) for c in pair}


def images_optional(sheet):
    """Tabs whose pictures are extras: a row without one isn't counted as missing (unless optional is on)."""
    return bool((S.SHEETS.get(sheet) or {}).get("images_optional"))


def image_pair(sheet, field=None):
    """(full, minified) picture columns for field (the full column's name); the main pair when field is None."""
    pairs = S.image_pairs(sheet)
    if not pairs:
        return None, None
    if field in (None, "", pairs[0][0]):
        return pairs[0]
    for full, mini in pairs:
        if field in (full, mini):
            return full, mini
    raise ValueError(f"{sheet} has no picture column {field!r}")


def data_sheets(book):
    return [n for n in book.wb.sheetnames if sheet_info(n)]


def custom_columns(book, sheet):
    """Columns added to this tab with the tool -> {name: {"optional", "inherit", ...}}"""
    return book.custom_columns().get(sheet, {}) if hasattr(book, "custom_columns") else {}


def expected_fields(book, sheet, include_optional=False):
    idc, img, mini = sheet_info(sheet)
    pics = all_image_cols(sheet)
    cols = [c for c in book.headers(book.wb[sheet]) if c not in (idc, img, mini) and c not in pics]
    optional = optional_columns(json_name(sheet)) | {c for c, m in custom_columns(book, sheet).items() if m["optional"]}
    # the packaging profile decides when it says something (Studio -> Publish -> Packaging)
    for c, rule in S.column_rules(json_name(sheet) or "").items():
        crit = rule.get("criticality")
        if crit == "optional" and c not in S.app_required(json_name(sheet) or ""):
            optional.add(c)
        elif crit in ("required", "recommended"):
            optional.discard(c)
    return cols if include_optional else [c for c in cols if c not in optional]


COLUMN_NAME = re.compile(r"^[A-Za-z][A-Za-z0-9_]{0,40}$")


def now_iso():
    """UTC, to the millisecond (the packager compares log entries with its own timestamp)."""
    return datetime.now(timezone.utc).isoformat(timespec="milliseconds")


def _short(v, n=200):
    if v is None:
        return None
    t = v if isinstance(v, (int, float)) else str(v)
    return t[:n] if isinstance(t, str) else t


FLAG_TRUE = {"1", "true", "yes", "y", "x"}
FLAG_FALSE = {"0", "false", "no", "n"}


def cell_value(field, v):
    """What a typed value is stored as: 0/1 for flag columns (simpleRatchet, requiresSimpleRatchet ...),
    numbers as numbers, blanks as None."""
    if isinstance(v, str):
        v = parse_value(v)
    if field in S.FLAG_COLUMNS and v is not None:
        t = str(v).strip().lower()
        if t in FLAG_TRUE:
            return 1
        if t in FLAG_FALSE:
            return 0
        raise ValueError(f"{field} takes 1 or 0 (yes/no, true/false), not {v!r}")
    return v


def stored_value(sheet, field, v):
    """What a typed value is stored as on this tab. ValueError says what the column takes."""
    info = S.typed_fields(json_name(sheet)).get(field)
    if info is None or info["kind"] == "id":
        return cell_value(field, v)
    v, problem = ARENA.clean_as(info, v)
    if problem:
        raise ValueError(problem)
    return parse_value(v) if info["kind"] == "text" and isinstance(v, str) else v


def arena_missing(sheet, row):
    """The arena columns a part should have and doesn't (never the ones only a few parts need)."""
    return [c for c in ARENA.essential(json_name(sheet)) if blank(row.get(c))]


def parse_value(text):
    t = str(text).strip()
    if t == "":
        return None
    if re.fullmatch(r"-?\d+", t):
        return int(t)
    if re.fullmatch(r"-?\d+\.\d+", t):
        return float(t)
    return t


# ── analysis ──────────────────────────────────────────────────────────────────

def image_rows(book, sheet):
    """(rows with full image, rows with minified image) as sets of row numbers."""
    idc, img, mini = sheet_info(sheet)
    ws = book.wb[sheet]
    hdr = book.headers(ws)
    idx = book.image_index(ws)
    full = {r for (r, c) in idx if img and c == hdr.get(img)}
    small = {r for (r, c) in idx if mini and c == hdr.get(mini)}
    return full, small


def analyze(book, sheet, include_optional=False):
    """-> {"rows": [(r, row)], "fields": OrderedDict(field -> [row ids missing it]), "total": n}"""
    idc, img, mini = sheet_info(sheet)
    rows = [(r, x) for r, x in book.rows(book.wb[sheet]) if not is_deleted(x)]
    fields = OrderedDict((f, []) for f in expected_fields(book, sheet, include_optional))
    for r, x in rows:
        for f in fields:
            if blank(x.get(f)):
                fields[f].append(x.get(idc))
    if img and (include_optional or not images_optional(sheet)):
        full, small = image_rows(book, sheet)
        fields[img] = [x.get(idc) for r, x in rows if r not in full]
        fields[mini] = [x.get(idc) for r, x in rows if r not in small]
    return {"rows": rows, "fields": fields, "total": len(rows)}


def row_missing(book, sheet, r, row, include_optional=False):
    idc, img, mini = sheet_info(sheet)
    miss = [f for f in expected_fields(book, sheet, include_optional) if blank(row.get(f))]
    if img and (include_optional or not images_optional(sheet)):
        full, _ = image_rows(book, sheet)
        if r not in full:
            miss.append(img)
    return miss


def report(book, sheets=None, include_optional=False, csv_path=None, out=print):
    lines = []
    for sh in sheets or data_sheets(book):
        a = analyze(book, sh, include_optional)
        if not a["total"]:
            continue
        miss = {f: ids for f, ids in a["fields"].items() if ids}
        out(f"\n{sh}: {a['total']} rows" + ("" if miss else " - nothing missing"))
        for f, ids in sorted(miss.items(), key=lambda kv: -len(kv[1])):
            never = " (never filled in this tab)" if len(ids) == a["total"] else ""
            shown = ", ".join(str(i) for i in ids[:12]) + (" ..." if len(ids) > 12 else "")
            out(f"  {f:18s} {len(ids):5d} missing ({100 * len(ids) / a['total']:5.1f}%){never}  ids: {shown}")
            lines.append([sh, f, len(ids), a["total"], " ".join(str(i) for i in ids)])
    if csv_path:
        with open(csv_path, "w", newline="", encoding="utf-8-sig") as fh:
            w = csv.writer(fh)
            w.writerow(["sheet", "field", "missing", "rows", "ids"])
            w.writerows(lines)
        out(f"\nReport written to {csv_path}")


# ── auto-fill ─────────────────────────────────────────────────────────────────

def _ratchet_from_name(name):
    m = re.search(r"\b(\d{1,2})-(\d{2,3})\b", str(name or ""))
    return (int(m.group(1)), int(m.group(2))) if m else (None, None)


def propose_fills(book, sheet, parent=True, siblings=True, derive=True, arena=False):
    """arena: also offer the Bey Arena's usual values (guesses to tune, so only when asked).
    -> [(row_number, row_id, field, new_value, source)] for blank cells only."""
    idc, _, _ = sheet_info(sheet)
    rows = [(r, x) for r, x in book.rows(book.wb[sheet]) if not is_deleted(x)]
    hdr = book.headers(book.wb[sheet])
    out, taken = [], set()

    def add(r, x, f, v, src):
        if f in hdr and blank(x.get(f)) and not blank(v) and (r, f) not in taken:
            taken.add((r, f))
            out.append((r, x.get(idc), f, v, src))

    if derive:
        part = S.parse_part_sheet(sheet)
        for r, x in rows:
            if part:
                add(r, x, "hobbyGeneration", part[0], "derive: series of this tab")
                add(r, x, "hobbyName", S.HOBBY_NAME, "derive")
                if part[1] == "ratchets":
                    p, h = _ratchet_from_name(x.get("name"))
                    add(r, x, "protrusions", p, "derive: from the name")
                    add(r, x, "heightMm", h, "derive: from the name")
            elif sheet in GEAR.TABS:
                add(r, x, "hobbyName", S.HOBBY_NAME, "derive")
                for f, v in GEAR.from_name(json_name(sheet), x.get("name")):
                    add(r, x, f, v, "derive: the name says so")
            elif sheet in ("Products", "Accessories"):
                add(r, x, "hobbyName", S.HOBBY_NAME, "derive")
                manu = x.get("manufacturer")
                add(r, x, "currency", {"Takara-Tomy": "JPY", "Hasbro": "USD"}.get(manu), "derive: manufacturer")
                add(r, x, "region", {"Takara-Tomy": "JP", "Hasbro": "US"}.get(manu), "derive: manufacturer")
            elif sheet.startswith("TCG_"):
                add(r, x, "hobbyName", S.TCG_HOBBY_NAME, "derive")

    if parent:
        by_id = {str(x.get(idc)): x for _, x in rows}
        for r, x in rows:
            pid = next((x.get(c) for c in PARENT_COL.get(idc, ()) if not blank(x.get(c))), None)
            p = by_id.get(str(pid)) if pid is not None else None
            if p is None:
                continue
            inherit = shared_columns(json_name(sheet))[0] | {c for c, m in custom_columns(book, sheet).items() if m["inherit"]}
            for f in sorted(inherit):
                if f == "name" and not blank(x.get("name")):
                    continue
                add(r, x, f, p.get(f), f"parent #{pid}")

    if siblings:
        groups = {}
        for r, x in rows:
            groups.setdefault((norm_name(x.get("name")), x.get("manufacturer")), []).append((r, x))
        for (name, _), members in groups.items():
            if not name or len(members) < 2:
                continue
            for f in sorted(shared_columns(json_name(sheet))[1]):
                have = [x.get(f) for _, x in members if not blank(x.get(f))]
                vals = {str(v).strip().lower(): v for v in have}
                if len(vals) == 1:
                    v = next(iter(vals.values()))
                    for r, x in members:
                        add(r, x, f, v, f"same name: {len(have)} other row(s) say so, none disagree")

    if arena:
        game = FAMILY.suggestions(json_name(sheet), [x for _, x in rows])
        for r, x in rows:
            for f, v, why in ARENA.suggestions(json_name(sheet), x) + game.get(FAMILY._s(x.get(idc)), []):
                add(r, x, f, v, why)
    return out


def apply_fills(book, sheet, fills):
    ws = book.wb[sheet]
    hdr = book.headers(ws)
    n = 0
    touched = set()
    for r, _, f, v, _ in fills:
        if f in hdr and blank(ws.cell(r, hdr[f]).value):
            ws.cell(r, hdr[f]).value = v
            touched.add(r)
            n += 1
    for r in touched:
        book.touch(ws, r)  # last edited
    return n


# ── inspect / restore from a packaged data folder ─────────────────────────────

PACKAGE_SKIP = {"imageUrl", "imageHash", "minifiedImageUrl", "minifiedImageHash", "updated_at"}
ID_LIKE = {"dataID", "parentPartId", "productID", "parentProductId", "partDataID", "setID", "parentSetId",
           "parentCardId", "linkedPartDataID", *ARENA.SPLIT_IDS}


def json_name(sheet):
    part = S.parse_part_sheet(sheet)
    return S.part_json_prefix(part[0], part[1]) if part else (S.SHEETS.get(sheet) or {}).get("json")


def load_package(data_dir, sheet):
    """{id: packaged row} for a tab, or None when the package has no file for it."""
    idc = sheet_info(sheet)[0]
    name = json_name(sheet)
    path = os.path.join(data_dir, f"{name}.json") if name and idc else None
    if not path or not os.path.exists(path):
        return None
    with open(path, encoding="utf-8") as f:
        return {str(r.get(idc)).strip(): r for r in json.load(f)
                if not blank(r.get(idc)) and not r.get(GEAR.COPY_MARK)}


def restore_value(field, v):
    """Packaged value -> cell value (the packager wrote ids as text; the workbooks hold numbers)."""
    if field in ID_LIKE and isinstance(v, str) and re.fullmatch(r"\d+", v.strip()):
        return int(v)
    return v


def numeric_id(v):
    """65, 65.0, "65" -> 65; anything else -> None."""
    if isinstance(v, bool) or v is None:
        return None
    if isinstance(v, int):
        return v
    if isinstance(v, float) and v.is_integer():
        return int(v)
    t = str(v).strip()
    return int(t) if re.fullmatch(r"\d+", t) else None


def id_ranges(nums, limit=30):
    """[3, 4, 5, 9] -> ["3-5", "9"]"""
    out, nums = [], sorted(nums)
    i = 0
    while i < len(nums) and len(out) < limit:
        j = i
        while j + 1 < len(nums) and nums[j + 1] == nums[j] + 1:
            j += 1
        out.append(str(nums[i]) if i == j else f"{nums[i]}-{nums[j]}")
        i = j + 1
    return out


def renumberable(sheet):
    """Tabs whose ids are plain numbers (parts, accessories, cards). Products (P1 ...) and sets (S1 ...) aren't."""
    info = sheet_info(sheet)
    if not info:
        return False
    return bool(S.parse_part_sheet(sheet)) or not (S.SHEETS.get(sheet, {}).get("id_prefix") or "")


def reference_targets(sheet):
    """Other tabs that point at this tab's ids: [(workbook kind, tab, type column, id column)]. Without a type
    column, the id column is for this tab alone."""
    if S.parse_part_sheet(sheet) or sheet == "Accessories":
        return [("products", "ProductContents", "partType", "partDataID"),
                ("tcg", "TCG_Cards", "linkedPartType", "linkedPartDataID"),
                *(("products", "StockCombos", None, c) for c, to in link_columns("StockCombos").items()
                  if to["sheet"] == sheet)]
    return []


def reference_types(sheet):
    """How ProductContents / TCG cards name this tab (the sheet name, or the app key the packager writes)."""
    return {sheet, json_name(sheet)} - {None}


def link_columns(sheet):
    """The columns of a tab that hold ids of rows on another tab: {column: {"sheet", "several", "label"}}."""
    if sheet == "StockCombos":
        return {"productID": {"sheet": "Products", "several": False, "label": "Product"},
                **{c: {"sheet": S.part_sheet("X", k), "several": False, "label": COMBOS.LABELS[k].capitalize()}
                   for c, k in S.STOCK_COMBO_PART_COLUMNS.items()}}
    if S.parse_part_sheet(sheet):
        return {S.BLADER_IDS: {"sheet": "Bladers", "several": True, "label": "Bladers"}}
    return {}


def split_ids(v):
    return [t for t in re.split(r"[,;\s]+", str(v if v is not None else "").strip()) if t]


def sibling_workbook(path, kind):
    p = os.path.join(os.path.dirname(os.path.abspath(path)), S.BOOK_FILES[kind])
    return p if os.path.exists(p) else None


def track_ids(book, since):
    """Follows the change log after `since` (a package time): which current id each packaged id became
    (None = deleted with the tool) and which rows got a picture set with the tool.
    -> ({sheet: {packaged id: current id or None}}, {(sheet, current id)})"""
    fwd, fixed = {}, set()
    if S.EDIT_LOG_SHEET not in book.wb.sheetnames:
        return fwd, fixed
    entries = []
    for _, x in book.rows(book.wb[S.EDIT_LOG_SHEET]):
        t = parse_time(x.get("at"))
        if since is None or (t is not None and t > since):
            entries.append(x)
    i = 0
    while i < len(entries):
        x = entries[i]
        act, sh = x.get("action"), x.get("sheet")
        f = fwd.setdefault(sh, {})
        if act == "renumber":
            group = [x]
            while i + 1 < len(entries) and entries[i + 1].get("action") == "renumber" \
                    and entries[i + 1].get("at") == x.get("at") and entries[i + 1].get("sheet") == sh:
                i += 1
                group.append(entries[i])
            m = {str(g.get("oldValue")).strip(): str(g.get("newValue")).strip() for g in group}
            held = {v for v in f.values() if v is not None}
            for p in list(f):
                if f[p] is not None and f[p] in m:
                    f[p] = m[f[p]]
            for old, new in m.items():
                if old not in f and old not in held:
                    f[old] = new
            fixed = {(s, m.get(r, r)) if s == sh else (s, r) for s, r in fixed}
        elif act == "delete_row" and not blank(x.get("rowId")):
            rid = str(x.get("rowId")).strip()
            hit = next((p for p, v in f.items() if v == rid), None)
            if hit is not None:
                f[hit] = None
            elif rid not in f:
                f[rid] = None
            fixed.discard((sh, rid))
        elif act == "undelete" and not blank(x.get("oldValue")):
            orig, new = str(x.get("oldValue")).strip(), str(x.get("rowId")).strip()
            if orig in f and f[orig] is None:
                f[orig] = new
        elif act == "image" and not blank(x.get("rowId")):
            fixed.add((sh, str(x.get("rowId")).strip()))
        i += 1
    return fwd, fixed


def same_picture(a, b, tolerance=14):
    """True when two pictures show the same thing (the packager re-encodes, so bytes differ)."""
    from PIL import Image
    try:
        sig = []
        for data in (a, b):
            im = Image.open(io.BytesIO(data)).convert("RGBA")
            bg = Image.new("RGBA", im.size, (255, 255, 255, 255))
            bg.alpha_composite(im)
            sig.append(bg.convert("RGB").resize((24, 24)).tobytes())
    except Exception:
        return False
    diff = sum(abs(x - y) for x, y in zip(*sig)) / (24 * 24 * 3)
    return diff <= tolerance


def package_time(data_dir):
    """When the package in data_dir was made (manifest packagedAt), or None."""
    try:
        with open(os.path.join(data_dir, "manifest.json"), encoding="utf-8") as f:
            return parse_time(json.load(f).get("packagedAt"))
    except (OSError, ValueError):
        return None


def parse_time(v):
    if isinstance(v, datetime):
        t = v
    elif isinstance(v, str) and v.strip():
        try:
            t = datetime.fromisoformat(v.strip().replace("Z", "+00:00"))
        except ValueError:
            return None
    else:
        return None
    return t if t.tzinfo else t.replace(tzinfo=timezone.utc)


def inspect_workbook(book, data_dir=None):
    """Read-only health report: rows, empty gaps, pictures, unkeepable content, and what the package has
    that the workbook doesn't."""
    from beyblade_store import picture_count
    out = {"path": book.path, "picturesInFile": picture_count(book.path) if os.path.exists(book.path) else 0,
           "picturesReadable": book.image_count(), "unsupported": list(book.unsupported), "sheets": []}
    for name in data_sheets(book):
        ws = book.wb[name]
        idc, img, _ = sheet_info(name)
        rows = book.rows(ws)
        full, _ = image_rows(book, name)
        live = [(r, x) for r, x in rows if not is_deleted(x)]
        e = {"sheet": name, "rows": len(live), "deleted": len(rows) - len(live), "gaps": book.gaps(ws)[:50],
             "withPicture": sum(1 for r, _ in live if r in full) if img else None}
        if img:
            cells = {}
            for i in ws._images:
                if hasattr(i.anchor, "_from"):
                    k = (i.anchor._from.row + 1, i.anchor._from.col + 1)
                    cells[k] = cells.get(k, 0) + 1
            used = {r for r, _ in rows}
            e["pictureAnchors"] = book.anchor_report(ws)
            e["stackedCells"] = sum(1 for n in cells.values() if n > 1)
            e["picturesOnEmptyRows"] = sum(n for (r, _), n in cells.items() if r not in used)
        pkg = load_package(data_dir, name) if data_dir else None
        if pkg is not None:
            ids_now = track_ids(book, package_time(data_dir))[0].get(name, {})
            cur = {str(x.get(idc)).strip(): (r, x) for r, x in live}
            pkg = {k: v for k, v in pkg.items() if ids_now.get(k, k) is not None}
            have = {k: cur[ids_now.get(k, k)] for k in pkg if ids_now.get(k, k) in cur}
            e["packageRows"] = len(pkg)
            e["inPackageNotInWorkbook"] = sorted((k for k in pkg if k not in have), key=lambda k: (len(k), k))
            blanks = 0
            for k, prow in pkg.items():
                if k in have:
                    x = have[k][1]
                    blanks += sum(1 for f, v in prow.items()
                                  if f not in PACKAGE_SKIP and f in x and blank(x[f]) and not blank(v))
            e["blankCellsThePackageCanFill"] = blanks
            if img:
                hdr = book.headers(ws)
                idx = book.image_index(ws)
                wrong = []
                for k, (r, _) in have.items():
                    f = os.path.join(data_dir, "images", f"{json_name(name)}-{k}.webp")
                    cur = idx.get((r, hdr.get(img)))
                    if cur is not None and k in pkg and os.path.exists(f):
                        with open(f, "rb") as fh:
                            if not same_picture(cur._data(), fh.read()):
                                wrong.append(k)
                e["picturesDifferentFromPackage"] = sorted(wrong, key=lambda k: (len(k), k))
                e["picturesThePackageCanAdd"] = sum(
                    1 for k in pkg if k in have and have[k][0] not in full
                    and os.path.exists(os.path.join(data_dir, "images", f"{json_name(name)}-{k}.webp")))
        out["sheets"].append(e)
    return out


def find_row(book, sheet, row_id):
    idc = sheet_info(sheet)[0]
    r, _ = book.find(book.wb[sheet], lambda x: str(x.get(idc)).strip() == str(row_id).strip())
    return r


def set_value(book, sheet, row_id, field, value):
    r = find_row(book, sheet, row_id)
    if r is None:
        raise ValueError(f"No row with {sheet_info(sheet)[0]} = {row_id} in {sheet}")
    ws = book.wb[sheet]
    hdr = book.headers(ws)
    if field not in hdr:
        raise ValueError(f"{sheet} has no column '{field}'")
    ws.cell(r, hdr[field]).value = stored_value(sheet, field, value)
    book.touch(ws, r)
    return r


# ── images ────────────────────────────────────────────────────────────────────

def normalize_image(data, full=FULL_SIZE, mini=MIN_SIZE):
    """Any image bytes -> (full_webp, min_webp): transparent borders trimmed, aspect kept, fitted inside
    full x full (never upscaled)."""
    im = Image.open(io.BytesIO(data))
    im.seek(0)
    im = im.convert("RGBA")
    bbox = im.getchannel("A").getbbox()
    if bbox and bbox != (0, 0, im.width, im.height):
        im = im.crop(bbox)

    def fit(img, size):
        img = img.copy()
        img.thumbnail((size, size), Image.LANCZOS)
        buf = io.BytesIO()
        img.save(buf, "WEBP", quality=WEBP_QUALITY, method=6)
        return buf.getvalue()
    return fit(im, full), fit(im, mini)


def set_row_image(book, sheet, row_id, data, field=None):
    idc = sheet_info(sheet)[0]
    img, mini = image_pair(sheet, field)
    if not img:
        raise ValueError(f"{sheet} has no image columns")
    r = find_row(book, sheet, row_id)
    if r is None:
        raise ValueError(f"No row with {idc} = {row_id} in {sheet}")
    full, small = normalize_image(data)
    ws = book.wb[sheet]
    book.set_image(ws, r, img, full, "full", replace=True)
    book.set_image(ws, r, mini, small, "min", replace=True)
    return r, full, small


def current_image(book, sheet, r, field=None):
    img, _ = image_pair(sheet, field)
    if not img:
        return None
    ws = book.wb[sheet]
    im = book.image_index(ws).get((r, book.headers(ws).get(img)))
    return im._data() if im is not None else None


def fetch_url(url):
    import requests
    r = requests.get(url, timeout=(10, 30), headers={"User-Agent": "ClasherMissingDataTool/1.0"})
    r.raise_for_status()
    return r.content


# ── fill from wiki (uses the scraper) ─────────────────────────────────────────

def wiki_pages_for(book, sheet, ids):
    """Wiki page titles (and scraper target) for rows: from the _scrape_log, else a guess from the name."""
    idc = sheet_info(sheet)[0]
    want = {str(i) for i in ids}
    titles, target = [], None
    if "_scrape_log" in book.wb.sheetnames:
        for row in book.wb["_scrape_log"].iter_rows(min_row=2, values_only=True):
            if row and row[1] == sheet and str(row[2]) in want and row[3] and "::" not in str(row[3]):
                titles.append(str(row[3]).split("#")[0])
                target = target or row[0]
    part = S.parse_part_sheet(sheet)
    if sheet == "Bladers":  # rows made by hand: the page is called like the blader
        known = {str(row[2]) for row in (book.wb["_scrape_log"].iter_rows(min_row=2, values_only=True)
                                         if "_scrape_log" in book.wb.sheetnames else []) if row and row[1] == sheet}
        for _, x in book.rows(book.wb[sheet]):
            if str(x.get(idc)) in want and str(x.get(idc)) not in known and x.get("name"):
                titles.append(str(x["name"]))
        return list(OrderedDict.fromkeys(titles)), target or "bladers:X"
    if part and not target:
        target = f"parts:{part[0]}:{part[1]}"
    found = {str(row[2]) for row in (book.wb["_scrape_log"].iter_rows(min_row=2, values_only=True)
                                     if "_scrape_log" in book.wb.sheetnames else []) if row and row[1] == sheet}
    if part and part[2]:
        label = part[2]["label"]
        for r, x in book.rows(book.wb[sheet]):
            if str(x.get(idc)) in want and str(x.get(idc)) not in found and x.get("name"):
                titles.append(f"{label} - {str(x['name']).replace(' ', '')}")  # wiki writes "DranSword"
    return list(OrderedDict.fromkeys(titles)), target


def wiki_fill(book_path, sheet, ids, limit=None, log=print, stop_event=None, cfg=None):
    """Re-scrape the rows' pages: fills blank cells (stats, images, variants) only. Saves the workbook."""
    import fandom_scraper as fs
    book = Book(book_path, kind_of_workbook(book_path))
    titles, target = wiki_pages_for(book, sheet, ids)
    if not titles or not target:
        log("No wiki page known for these rows (not in _scrape_log and no part name to guess from).")
        return 0
    if limit:
        titles = titles[:limit]
    cfg = cfg or fs.load_config()
    cfg["workbooks"][kind_of_workbook(book_path)] = os.path.abspath(book_path)
    sc = fs.Scraper(cfg, stop_event=stop_event, refresh_existing=True)
    log(f"Re-reading {len(titles)} wiki page(s) for {sheet} ({target}) - fills blank cells only ...")
    try:
        bs = max(1, int(cfg["politeness"]["batch_size"]))
        done = 0
        for i in range(0, len(titles), bs):
            done = sc.process_batch(target, titles[i:i + bs], done_n=done, total=len(titles))
    except fs.StopScrape as e:
        log(f"Stopped safely: {e}")
    finally:
        sc.save_all()
    return len(titles)


# ── recovery journal: unsaved edits survive a closed window, a crash or a power cut ──

JOURNALED = ("set_values", "set_many", "apply", "set_image", "add_column", "add_row", "undo", "restore", "delete_rows",
             "restore_deleted", "purge_deleted", "renumber", "move_gear", "add_combos")


def _jsonable(v):
    if isinstance(v, (bytes, bytearray)):
        return {"__b64__": base64.b64encode(bytes(v)).decode()}
    if isinstance(v, dict):
        return {k: _jsonable(x) for k, x in v.items()}
    if isinstance(v, (list, tuple)):
        return [_jsonable(x) for x in v]
    return v


def _unjson(v):
    if isinstance(v, dict):
        if set(v) == {"__b64__"}:
            return base64.b64decode(v["__b64__"])
        return {k: _unjson(x) for k, x in v.items()}
    if isinstance(v, list):
        return [_unjson(x) for x in v]
    return v


def journal_path(workbook):
    return workbook + ".unsaved.jsonl"


def pending_journals(workbook):
    """Journals of earlier sessions that never saved, oldest first."""
    import glob
    return sorted(glob.glob(glob.escape(workbook) + ".unsaved-pending-*.jsonl"))


def _journaled(fn):
    """Runs an engine edit, then appends it to the recovery journal (only when it succeeded)."""
    def wrapper(self, *args, **kwargs):
        result = fn(self, *args, **kwargs)
        self._journal(fn.__name__, args, kwargs)
        return result
    wrapper.__name__ = fn.__name__
    wrapper.__doc__ = fn.__doc__
    return wrapper


# ── engine (shared by the Tk GUI, the CLI "serve" mode and the Flutter app) ────

class Engine:
    """Keeps one workbook open and answers questions about it. Edits stay in memory until save()
    (saving a big workbook with hundreds of images takes seconds, so it's never done per edit).
    Every edit stamps the row's updated_at and can be undone."""

    def __init__(self, log=print, source="missing_data_tool"):
        self.log = log
        self.source = source       # written into _edit_log ("missing_data_tool" / "missing_data_app" / "cli")
        self.book = None
        self.path = None
        self.cfg = None            # scraper config override (tests)
        self._cache = {}           # sheet -> {"rows": {r: row}, "missing": {r: [..]}, "opt": bool}
        self._other = {}           # tabs of the workbook next to this one, read when needed: {"key", tab: [row]}
        self._undo = []            # [(label, [(kind, sheet, r, col, old)])]
        self.last_saved = None
        self.pending_refs = []     # reference updates for the other workbooks, written when this one is saved
        self.journaling = True     # every edit is also appended to <workbook>.unsaved.jsonl until saved

    # ---- workbook ---------------------------------------------------------------
    # ---- recovery journal ---------------------------------------------------------
    def _journal(self, op, args, kwargs):
        if not self.journaling or not self.path:
            return
        jp = journal_path(self.path)
        try:
            with open(jp, "a", encoding="utf-8") as f:
                if f.tell() == 0:
                    f.write(json.dumps({"journal": 1, "workbook": os.path.basename(self.path),
                                        "started": now_iso()}) + "\n")
                f.write(json.dumps({"at": now_iso(), "op": op, "args": _jsonable(list(args)),
                                    "kwargs": _jsonable(kwargs)}, default=str) + "\n")
                f.flush()
                os.fsync(f.fileno())
        except OSError as e:  # never block an edit because the journal can't be written - but say so
            self.log(f"Warning: couldn't write the recovery file {jp}: {e}")

    def journal_info(self):
        """Unsaved edits left by earlier sessions (closed window, crash): count and time range."""
        entries, first, last = 0, None, None
        for jp in pending_journals(self.path) if self.path else []:
            with open(jp, encoding="utf-8") as f:
                for line in f:
                    try:
                        e = json.loads(line)
                    except ValueError:
                        continue
                    if "op" in e:
                        entries += 1
                        first = first or e.get("at")
                        last = e.get("at")
        return {"entries": entries, "first": first, "last": last}

    def recover(self, files=None):
        """Replays the unsaved edits of earlier sessions, in order (rows are found by id, so it still lands right
        if rows moved). The replayed edits go into this session's journal; the old files are removed after."""
        done, failed = 0, []
        files = pending_journals(self.path) if files is None else files
        for jp in files:
            with open(jp, encoding="utf-8") as f:
                for line in f:
                    try:
                        e = json.loads(line)
                    except ValueError:
                        continue
                    if e.get("op") not in JOURNALED:
                        continue
                    try:
                        getattr(self, e["op"])(*_unjson(e.get("args") or []), **_unjson(e.get("kwargs") or {}))
                        done += 1
                    except Exception as x:  # keep going: one bad entry must not lose the rest
                        failed.append(f"{e.get('op')} {str(e.get('args', ''))[:60]}: {x}")
        for jp in files:
            os.remove(jp)
        self._cache.clear()
        return {"recovered": done, "failed": failed}

    def discard_journal(self):
        """Drops the unsaved edits of earlier sessions (moved to backups/, not deleted)."""
        files = pending_journals(self.path)
        folder = os.path.join(os.path.dirname(os.path.abspath(self.path)), "backups")
        os.makedirs(folder, exist_ok=True)
        for jp in files:
            os.replace(jp, os.path.join(folder, "discarded-" + os.path.basename(jp)))
        return {"discarded": len(files)}

    def open(self, path):
        # A journal from a session that never saved: keep it aside, offer it (journal_info / recover).
        jp = journal_path(path)
        if os.path.exists(jp):
            stamp = datetime.now().strftime("%Y%m%d-%H%M%S-%f")
            os.replace(jp, f"{path}.unsaved-pending-{stamp}.jsonl")
        self.book = Book(path, kind_of_workbook(path))
        self.path = path
        self._cache.clear()
        self._undo.clear()
        self.last_saved = os.path.getmtime(path) if os.path.exists(path) else None
        # Columns a newer schema added (e.g. simpleRatchet) appear on existing tabs right away, empty,
        # instead of only after the next scrape. Logged; saved with the next save.
        self.added_on_open = self.book.ensure_schema_columns()
        if self.added_on_open:
            self.book.append_rows(S.EDIT_LOG_SHEET, S.EDIT_LOG_COLUMNS, [
                {"at": now_iso(), "source": self.source, "action": "add_column", "sheet": tab, "field": col,
                 "note": "new schema column, added when the workbook was opened"} for tab, col in self.added_on_open])
            self.log("Added new columns from the schema (save to keep): "
                     + ", ".join(f"{t}.{c}" for t, c in self.added_on_open))
        return self.summary()

    # ---- change log -------------------------------------------------------------
    def _logged(self, label, changes, entries):
        """Write entries to _edit_log and push one undo step that also removes them."""
        if not changes and not entries:
            return
        if entries:
            stamp = now_iso()
            rows = self.book.append_rows(S.EDIT_LOG_SHEET, S.EDIT_LOG_COLUMNS, [
                {"at": stamp, "source": self.source, **{k: _short(v) for k, v in e.items()}} for e in entries])
            changes = list(changes) + [("logrows", S.EDIT_LOG_SHEET, rows, None, None)]
        self._push(label, changes)

    def edit_log(self, limit=200, sheet=None, action=None, query=""):
        """Changes made with the tool, newest first."""
        if S.EDIT_LOG_SHEET not in self.book.wb.sheetnames:
            return {"total": 0, "entries": []}
        q = (query or "").strip().lower()
        out = []
        for _, x in self.book.rows(self.book.wb[S.EDIT_LOG_SHEET]):
            if sheet and x.get("sheet") != sheet or action and x.get("action") != action:
                continue
            e = {k: (v if isinstance(v, (int, float, str)) or v is None else str(v)) for k, v in x.items()}
            if q and q not in " ".join(str(v) for v in e.values() if v is not None).lower():
                continue
            out.append(e)
        out.reverse()
        return {"total": len(out), "entries": out[:limit] if limit else out}

    def columns(self, sheet):
        """Every column of a tab and whether it was added with the tool."""
        idc, img, mini = sheet_info(sheet)
        custom = custom_columns(self.book, sheet)
        return {"sheet": sheet, "idColumn": idc, "columns": [
            {"name": c, "custom": c in custom, "optional": c in OPTIONAL or custom.get(c, {}).get("optional", False),
             "inherit": c in INHERIT or custom.get(c, {}).get("inherit", False),
             "note": custom.get(c, {}).get("note", ""), "image": c in all_image_cols(sheet), "id": c == idc}
            for c in self.book.headers(self.book.wb[sheet])]}

    # ---- structure: new columns / rows -----------------------------------------
    @_journaled
    def add_column(self, sheets, name, optional=False, inherit=False, default=None, note=""):
        name = (name or "").strip()
        if not COLUMN_NAME.match(name):
            raise ValueError("Column names start with a letter and use letters, digits or _ (e.g. tipShape).")
        sheets = [sheets] if isinstance(sheets, str) else list(sheets)
        for sh in sheets:
            if not sheet_info(sh):
                raise ValueError(f"{sh} is not a data tab")
            if name in self.book.headers(self.book.wb[sh]):
                raise ValueError(f"{sh} already has a column '{name}'")
        default = parse_value(default) if isinstance(default, str) else default
        changes, entries, registry = [], [], []
        for sh in sheets:
            ws = self.book.wb[sh]
            col = self.book.add_column(ws, name)
            changes.append(("column", sh, None, col, None))
            filled = 0
            if not blank(default):
                for r, x in self.book.rows(ws):
                    if not is_deleted(x):
                        ws.cell(r, col).value = default
                        filled += 1
                self.book._rows_cache.pop(sh, None)
            registry.append({"sheet": sh, "column": name, "optional": 1 if optional else 0,
                             "inherit": 1 if inherit else 0, "note": note or None, "addedAt": now_iso(),
                             "source": self.source})
            entries.append({"action": "add_column", "sheet": sh, "field": name, "newValue": default,
                            "note": "; ".join(x for x in (
                                "optional" if optional else "", "variants inherit it" if inherit else "",
                                f"default set on {filled} rows" if filled else "", note or "") if x) or None})
            self._cache.pop(sh, None)
        reg_rows = self.book.append_rows(S.CUSTOM_COLUMNS_SHEET, S.CUSTOM_COLUMNS_COLUMNS, registry)
        changes.append(("registry", S.CUSTOM_COLUMNS_SHEET, reg_rows, None, None))
        self._logged(f"add column {name} ({len(sheets)} tab{'s' if len(sheets) != 1 else ''})", changes, entries)
        return {"added": sheets, "column": name}

    @_journaled
    def add_row(self, sheet, values=None, copy_from=None, mode="variant"):
        """New row with the next id. mode: "empty" (only values + what follows from the tab), "variant" (copies
        the fields a variant shares, parent id = copy_from's root) or "copy" (every field of copy_from)."""
        info = sheet_info(sheet)
        if not info:
            raise ValueError(f"{sheet} is not a data tab")
        idc, _, _ = info
        ws = self.book.wb[sheet]
        hdr = self.book.headers(ws)
        prefix = "" if S.parse_part_sheet(sheet) else (S.SHEETS.get(sheet, {}).get("id_prefix") or "")
        vals, note = {}, "new"
        part = S.parse_part_sheet(sheet)
        if part:
            vals.update({"hobbyGeneration": part[0], "hobbyName": S.HOBBY_NAME})
        elif sheet.startswith("TCG_"):
            vals["hobbyName"] = S.TCG_HOBBY_NAME
        if copy_from not in (None, "") and mode != "empty":
            sr = find_row(self.book, sheet, copy_from)
            if sr is None:
                raise ValueError(f"No row {copy_from} in {sheet}")
            src = dict(self.book.rows(ws))[sr]
            skip = {idc, "updated_at", "deleted", ARENA.MEDAL}
            if mode == "copy":
                vals.update({k: v for k, v in src.items() if k not in skip and not blank(v)})
                note = f"copy of #{copy_from}"
            else:
                share = shared_columns(json_name(sheet))[0] | {"manufacturer"} | {c for c, m in custom_columns(self.book, sheet).items()
                                                     if m["inherit"]}
                vals.update({k: v for k, v in src.items() if k in share and not blank(v)})
                pcol = next((c for c in PARENT_COL.get(idc, ()) if c in hdr), None)
                if pcol:  # always point at the base part, never at another variant
                    vals[pcol] = src.get(pcol) if not blank(src.get(pcol)) else src.get(idc)
                note = f"variant of #{vals.get(pcol, copy_from)}"
        for k, v in (values or {}).items():
            vals[k] = stored_value(sheet, k, v)
        if blank(vals.get(idc)):
            vals.pop(idc, None)  # next free id
        r, rid, _ = self.book.write(ws, vals, id_col=idc, id_prefix=prefix)
        self.book.touch(ws, r)
        self._refresh_row(sheet, r)
        self._logged(f"new row {sheet} #{rid}", [("row", sheet, r, None, None)],
                     [{"action": "add_row", "sheet": sheet, "rowId": rid, "note": note}])
        return {"row": r, "id": rid}

    # ---- delete rows, recently deleted ----------------------------------------
    def _deleted_ws(self):
        return self.book.sheet(S.DELETED_SHEET, S.DELETED_COLUMNS, S.DELETED_IMAGE_COLS)

    @_journaled
    def delete_rows(self, sheet, ids):
        """Removes rows from a tab; the rows below move up with their pictures (unlike deleting in Excel, nothing
        gets out of line). Each row goes to Recently deleted (_deleted tab, values + pictures) until restored or
        emptied. One undo step. -> {"deleted": [ids], "orphans": [variants whose parent was deleted]}"""
        info = sheet_info(sheet)
        if not info:
            raise ValueError(f"{sheet} is not a data tab")
        idc, img, mini = info
        ws = self.book.wb[sheet]
        hdr = self.book.headers(ws)
        names = {v: k for k, v in hdr.items()}
        values_of = dict(self.book.rows(ws))
        targets = []
        for rid in dict.fromkeys(str(i).strip() for i in ids):
            r = find_row(self.book, sheet, rid)
            if r is None:
                raise ValueError(f"No row {rid} in {sheet}")
            targets.append((r, rid))
        cache = self._deleted_ws()
        chdr = self.book.headers(cache)
        stamp = now_iso()
        changes, entries, done = [], [], []
        for r, rid in sorted(targets, reverse=True):
            row = values_of[r]
            snap = self.book.delete_row(ws, r)
            changes.append(("delrow", sheet, r, None, snap))
            label = row.get("name") or row.get("productName") or row.get("setName") or ""
            crow = self.book.append_rows(S.DELETED_SHEET, S.DELETED_COLUMNS, [{
                "key": secrets.token_hex(5), "deletedAt": stamp, "source": self.source, "sheet": sheet,
                "rowId": rid, "name": label,
                "values": json.dumps({k: v for k, v in row.items() if not blank(v)}, default=str)}])[0]
            # the tab's picture columns -> the cache's (main pair -> image/minifiedImage, a second kind -> *2)
            slots = {}
            for k, (full_c, mini_c) in enumerate(S.image_pairs(sheet)[:2]):
                slots[full_c] = (S.DELETED_IMAGE_COLS[2 * k], "full")
                slots[mini_c] = (S.DELETED_IMAGE_COLS[2 * k + 1], "min")
            for col, data in snap["pictures"].items():
                slot = slots.get(names.get(col))
                if slot and chdr.get(slot[0]):
                    self.book.put_picture(cache, crow, chdr[slot[0]], data, slot[1])
            changes.append(("cacherow", S.DELETED_SHEET, crow, None, None))
            entries.append({"action": "delete_row", "sheet": sheet, "rowId": rid, "note": str(label)[:80]})
            done.append(rid)
        pcol = next((c for c in PARENT_COL.get(idc, ()) if c in hdr), None)
        orphans = [str(x.get(idc)) for _, x in self.book.rows(ws)
                   if pcol and str(x.get(pcol)).strip() in done] if pcol else []
        self._cache.pop(sheet, None)
        self._logged(f"delete {len(done)} row(s) from {sheet}", changes, entries)
        return {"deleted": list(reversed(done)), "orphans": orphans}

    def deleted_rows(self, limit=500):
        """Recently deleted, newest first."""
        if S.DELETED_SHEET not in self.book.wb.sheetnames:
            return []
        ws = self.book.wb[S.DELETED_SHEET]
        hdr = self.book.headers(ws)
        idx = self.book.image_index(ws)
        out = []
        for r, x in self.book.rows(ws):
            if blank(x.get("key")):
                continue
            out.append({"key": x["key"], "deletedAt": str(x.get("deletedAt") or ""), "source": x.get("source") or "",
                        "sheet": x.get("sheet"), "rowId": str(x.get("rowId") or ""), "name": x.get("name") or "",
                        "hasImage": (r, hdr.get(S.DELETED_IMAGE_COLS[0])) in idx})
        return list(reversed(out))[:limit]

    def _cache_rows(self, keys):
        ws = self.book.wb[S.DELETED_SHEET] if S.DELETED_SHEET in self.book.wb.sheetnames else None
        if ws is None:
            return None, []
        want = None if keys is None else {str(k) for k in keys}
        rows = [(r, x) for r, x in self.book.rows(ws) if not blank(x.get("key"))
                and (want is None or str(x["key"]) in want)]
        return ws, sorted(rows, key=lambda t: -t[0])

    @_journaled
    def restore_deleted(self, keys):
        """Puts rows from Recently deleted back (at the end of their tab, with their pictures). A row keeps its
        old id when it's still free, else it gets the next id. -> [{"sheet", "id", "oldId"}]"""
        cache, rows = self._cache_rows(keys)
        if not rows:
            return []
        chdr = self.book.headers(cache)
        cidx = self.book.image_index(cache)
        changes, entries, out = [], [], []
        for cr, x in rows:
            sheet = x.get("sheet")
            if sheet not in self.book.wb.sheetnames or not sheet_info(sheet):
                raise ValueError(f"Tab {sheet} isn't in this workbook any more")
            idc, img, mini = sheet_info(sheet)
            ws = self.book.wb[sheet]
            vals = {k: v for k, v in json.loads(x.get("values") or "{}").items() if k != "updated_at"}
            old_id = str(x.get("rowId") or "").strip()
            taken = find_row(self.book, sheet, old_id) is not None if old_id else True
            if taken:
                vals.pop(idc, None)
            else:
                vals[idc] = numeric_id(old_id) if numeric_id(old_id) is not None else old_id
            r, rid, _ = self.book.write(ws, vals, id_col=idc)
            pics = {}
            for k, (full_c, mini_c) in enumerate(S.image_pairs(sheet)[:2]):
                for ccol, col, size in ((S.DELETED_IMAGE_COLS[2 * k], full_c, "full"),
                                        (S.DELETED_IMAGE_COLS[2 * k + 1], mini_c, "min")):
                    p = cidx.get((cr, chdr.get(ccol)))
                    if p is not None and col and col in self.book.headers(ws):
                        pics[col] = (p._data(), size)
            for col, (data, size) in pics.items():
                self.book.set_image(ws, r, col, data, size, replace=True)
            self.book.touch(ws, r)
            changes.append(("row", sheet, r, None, None))
            snap = self.book.delete_row(cache, cr)
            cidx = self.book.image_index(cache)
            changes.append(("cacherow_removed", S.DELETED_SHEET, cr, None, snap))
            entries.append({"action": "undelete", "sheet": sheet, "rowId": rid, "oldValue": old_id,
                            "note": f"restored as #{rid} (#{old_id} was taken)" if taken else "restored"})
            out.append({"sheet": sheet, "id": str(rid), "oldId": old_id})
            self._cache.pop(sheet, None)
        self._logged(f"restore {len(out)} deleted row(s)", changes, entries)
        return out

    @_journaled
    def purge_deleted(self, keys=None):
        """Removes entries from Recently deleted for good (all when keys is None). Undo still brings them back."""
        cache, rows = self._cache_rows(keys)
        if not rows:
            return {"purged": 0}
        changes = []
        for cr, _ in rows:
            changes.append(("cacherow_removed", S.DELETED_SHEET, cr, None, self.book.delete_row(cache, cr)))
        self._logged(f"empty {len(rows)} from recently deleted", changes,
                     [{"action": "purge_deleted", "note": f"{len(rows)} deleted row(s) removed for good"}])
        return {"purged": len(rows)}

    # ---- launchers, grips and stadiums out of the Accessories tab ----------------
    def movable_gear(self):
        """[(row, values, tab)] of Accessories rows that belong in the Launchers, Grips or Stadiums tab."""
        if "Accessories" not in self.book.wb.sheetnames:
            return []
        kinds = {k.lower(): tab for k, tab in GEAR.TAB_OF.items() if tab in self.book.wb.sheetnames}
        return [(r, x, kinds[str(x.get("accessoryType")).strip().lower()])
                for r, x in self.book.rows(self.book.wb["Accessories"])
                if str(x.get("accessoryType")).strip().lower() in kinds and not is_deleted(x)]

    @_journaled
    def move_gear(self):
        """Moves them there: same ids (so ProductContents still fits), same pictures, plus what the name says
        outright (winder, left ...). One undo step. -> {"moved": {tab: n}, "left": [what has no column there]}"""
        src = self.book.wb["Accessories"] if "Accessories" in self.book.wb.sheetnames else None
        rows = self.movable_gear()
        changes, entries, moved, left = [], [], OrderedDict(), []
        pics = self.book.image_index(src) if rows else {}
        hdr = self.book.headers(src) if rows else {}
        for r, x, tab in rows:
            ws, rid = self.book.wb[tab], x.get("dataID")
            if blank(rid) or any(find_row(self.book, t, rid) is not None for t in GEAR.TABS
                                 if t in self.book.wb.sheetnames):
                left.append(f"#{rid} {x.get('name') or ''}: no id, or the id is already used in a new tab, so not moved")
                continue
            own = self.book.headers(ws)
            vals = {k: v for k, v in x.items() if k in own and k != "updated_at" and not blank(v)}
            for k, v in GEAR.from_name(json_name(tab), f"{x.get('name') or ''} {x.get('subType') or ''}"):
                vals.setdefault(k, v)
            lost = {k: v for k, v in x.items() if k not in own and k not in ("accessoryType", "updated_at", "region",
                                                                             "currency") and not blank(v)}
            if lost:
                left.append(f"#{rid} {x.get('name') or ''}: " + ", ".join(f"{k} = {v}" for k, v in lost.items()))
            nr, _, _ = self.book.write(ws, vals, id_col="dataID")
            for a, b, size in zip(S.ACCESSORIES_IMAGE_COLS, S.PART_IMAGE_COLS, ("full", "min")):
                p = pics.get((r, hdr.get(a)))
                if p is not None:
                    self.book.set_image(ws, nr, b, p._data(), size, replace=True)
            self.book.touch(ws, nr)
            changes.append(("row", tab, nr, None, None))
            entries += [{"action": "delete_row", "sheet": "Accessories", "rowId": rid, "note": f"moved to {tab}"
                         + (f"; no column there for {lost}" if lost else "")},
                        {"action": "add_row", "sheet": tab, "rowId": rid, "note": "moved from Accessories"}]
            moved[tab] = moved.get(tab, 0) + 1
        gone = {e["rowId"] for e in entries if e["action"] == "delete_row"}
        for r, x, _ in sorted(rows, key=lambda t: -t[0]):
            if x.get("dataID") in gone:
                changes.append(("delrow", "Accessories", r, None, self.book.delete_row(src, r)))
        for tab in ("Accessories", *moved):
            self._cache.pop(tab, None)
        self._logged(f"move {len(gone)} rows out of Accessories", changes, entries)
        return {"moved": dict(moved), "left": left}

    # ---- rows of the other workbook, combos ----------------------------------------
    def other_rows(self, sheet):
        """[row] of a tab in this workbook or the one next to it (as saved on disk), without deleted rows. Without
        that workbook, the packaged data. None when there is neither."""
        if sheet in self.book.wb.sheetnames:
            return [x for _, x in self.book.rows(self.book.wb[sheet]) if not is_deleted(x)]
        cfg = S.SHEETS.get(sheet)
        path = sibling_workbook(self.path, cfg["book"] if cfg else "parts")
        if path is None:
            folder = os.path.join(os.path.dirname(os.path.abspath(self.path)), "data")
            rows = load_package(folder, sheet)
            return None if rows is None else [x for x in rows.values() if not is_deleted(x)]
        key = (path, os.path.getmtime(path))
        if self._other.get("key") != key:
            self._other = {"key": key}
        if sheet not in self._other:
            import openpyxl
            wb = openpyxl.load_workbook(path, read_only=True, data_only=True)
            try:
                rows = wb[sheet].iter_rows(values_only=True) if sheet in wb.sheetnames else iter(())
                head = next(rows, ())
                got = [{h: v for h, v in zip(head, vals) if h} for vals in rows]
            finally:
                wb.close()
            self._other[sheet] = [x for x in got if any(not blank(v) for v in x.values()) and not is_deleted(x)]
        return self._other[sheet]

    def lookup(self, sheet, query="", limit=200):
        """Rows of any tab, also of the other workbook, to pick an id from -> {"total", "rows": [{"id", "name",
        "code", "edition"}]}. Every word of the query has to be in one of them."""
        rows = self.other_rows(sheet)
        if rows is None:
            raise ValueError(f"{sheet} isn't in this workbook, and there is no {S.BOOK_FILES['parts']} or "
                             f"{S.BOOK_FILES['products']} next to it")
        idc, words, out = sheet_info(sheet)[0], (query or "").lower().split(), []
        for x in rows:
            if blank(x.get(idc)):
                continue
            hit = {"id": x[idc], "name": x.get("name") or x.get("productName") or "",
                   "code": x.get("code") or x.get("sku") or "", "edition": x.get("variantLabel") or x.get("edition") or ""}
            text = " ".join(str(v) for v in (*hit.values(), x.get("edition") or "")).lower()
            if all(w in text for w in words):
                out.append(hit)
        return {"total": len(out), "rows": out[:limit] if limit else out}

    def combo_proposals(self):
        """Stock combos this workbook could have: stock_combos.suggest() over both workbooks."""
        if "StockCombos" not in self.book.wb.sheetnames:
            raise ValueError("Stock combos are in the products workbook")
        parts = {k: self.other_rows(S.part_sheet("X", k)) for k in COMBOS.SHEETS}
        if not any(parts.values()):
            raise ValueError(f"The parts are needed too: put {S.BOOK_FILES['parts']} next to this workbook")

        def mine(tab):
            return self.other_rows(tab) if tab in self.book.wb.sheetnames else []
        return COMBOS.suggest(mine("Products"), mine("ProductContents"), mine("StockCombos"), parts)

    @_journaled
    def add_combos(self, items, contents=True):
        """Adds proposals of combo_proposals() as StockCombos rows, in one undo step. contents: also puts their
        parts into ProductContents where they are missing. -> {"added": n, "contents": n, "ids": [..]}"""
        ws, pc = self.book.wb["StockCombos"], self.book.wb["ProductContents"]
        hdr = self.book.headers(pc)
        inside = {(str(x.get("productID")), json_name(x.get("partType")) or x.get("partType"), str(x.get("partDataID"))): r
                  for r, x in self.book.rows(pc)}
        changes, entries, ids, links = [], [], [], 0
        for it in items:
            if it.get("missing"):
                continue    # not a whole bey: the release check would refuse it
            vals = {"productID": it["productID"], "name": it["name"], "hobbyName": it.get("hobbyName") or S.HOBBY_NAME,
                    "hobbyGeneration": it.get("hobbyGeneration") or "X",
                    **{c: parse_value(v) for c, v in it["parts"].items() if c in S.STOCK_COMBO_PART_COLUMNS}}
            r, rid, _ = self.book.write(ws, vals, id_col="stockComboID", id_prefix="SC")
            changes.append(("row", "StockCombos", r, None, None))
            entries.append({"action": "add_row", "sheet": "StockCombos", "rowId": rid, "note": f"combo {it['name']}"})
            ids.append(rid)
            for c in it.get("contents") or [] if contents else []:
                def key(i):
                    return (str(it["productID"]), json_name(c["partType"]), str(i))
                if key(c["partDataID"]) in inside:
                    continue
                new, old = parse_value(c["partDataID"]), c.get("old")
                at = inside.pop(key(old), None) if old else None
                if at is not None:
                    cell = pc.cell(at, hdr["partDataID"])
                    changes.append(("cell", "ProductContents", at, hdr["partDataID"], cell.value))
                    cell.value = new
                    self.book._refresh_cached_row(pc, at, False)
                    self.book.dirty = True
                else:
                    at, _, _ = self.book.write(pc, {"productID": it["productID"], "partType": c["partType"],
                                                    "partDataID": new, "quantity": 1})
                    changes.append(("row", "ProductContents", at, None, None))
                inside[key(new)] = at
                links += 1
                entries.append({"action": "set" if old else "add_row", "sheet": "ProductContents",
                                "rowId": it["productID"], "field": c["partType"], "oldValue": old, "newValue": new,
                                "note": f"in the box of {it['name']}"})
        self._cache.pop("StockCombos", None)
        self._logged(f"add {len(ids)} stock combos", changes, entries)
        return {"added": len(ids), "contents": links, "ids": ids}

    # ---- open points: originals and variants, the game's columns -----------------
    def _points(self, sheet):
        if json_name(sheet) not in FAMILY.SHEETS:
            return {}
        img, full = sheet_info(sheet)[1], image_rows(self.book, sheet)[0]
        live = [(r, x) for r, x in self.book.rows(self.book.wb[sheet]) if not is_deleted(x)]
        pictured = {id(x) for r, x in live if r in full}
        return FAMILY.open_points(json_name(sheet), [x for _, x in live], (lambda x: id(x) in pictured) if img else None)

    def points(self, sheet):
        """What to look at on a tab, most important first: [{"code", "title", "error", "rows", "fixes"}]"""
        found = self._points(sheet)
        out = FAMILY.summary(found)
        for e in out:
            e["fixes"] = len(self._game_extras(sheet)) if e["code"] == "gameExtras" else \
                sum(1 for ps in found.values() for p in ps if p["code"] == e["code"] and p["fix"])
        return out

    def _game_extras(self, sheet):
        """What the game does by itself for rows without attunements or a medal, as proposals."""
        ws = self.book.wb[sheet]
        idc, hdr = sheet_info(sheet)[0], self.book.headers(ws)
        rows = [(r, x) for r, x in self.book.rows(ws) if not is_deleted(x)]
        picks = FAMILY.suggestions(json_name(sheet), [x for _, x in rows])
        return [{"row": r, "id": x.get(idc), "name": x.get("name"), "field": f, "value": v, "source": why}
                for r, x in rows for f, v, why in picks.get(FAMILY._s(x.get(idc)), []) if f in hdr and blank(x.get(f))]

    def point_fixes(self, sheet, code):
        """The suggested fixes for one kind of point, in the shape of proposals() with the old value."""
        if code == "gameExtras":
            return self._game_extras(sheet)
        ws = self.book.wb[sheet]
        idc, hdr = sheet_info(sheet)[0], self.book.headers(ws)
        rows = {FAMILY._s(x.get(idc)): (r, x) for r, x in reversed(self.book.rows(ws))}
        return [{"row": rows[i][0], "id": rows[i][1].get(idc), "name": rows[i][1].get("name"), "field": f, "value": v, "old": rows[i][1].get(f),
                 "replace": True, "source": p["message"]}
                for i, ps in self._points(sheet).items() for p in ps if p["code"] == code and p["fix"]
                for f, v in p["fix"].items() if f in hdr]

    # ---- ids: serial check and renumber -----------------------------------------
    def _renumberable(self, sheet):
        """Accessories share their ids with the launchers, grips and stadiums, so with rows there they stay put."""
        if sheet == "Accessories" and any(self.book.rows(self.book.wb[t]) for t in GEAR.TABS
                                          if t in self.book.wb.sheetnames):
            return False
        return renumberable(sheet)

    def _renumber_plan(self, sheet):
        """-> (rows [(row, old id)] in new order, {old: new} for references, non-numeric ids)"""
        idc = sheet_info(sheet)[0]
        ws = self.book.wb[sheet]
        rows, bad = [], []
        for r, x in self.book.rows(ws):
            n = numeric_id(x.get(idc))
            (rows.append((n, r)) if n is not None else bad.append(x.get(idc)))
        rows.sort()
        mapping = {}
        for new, (old, _) in enumerate(rows, 1):
            mapping.setdefault(old, new)  # a duplicated id: references keep pointing at the first one
        return [(r, old) for old, r in rows], mapping, bad

    def id_check(self, data_dir=None):
        """Tabs whose ids don't run 1..N (gaps, duplicates). -> [{"sheet", "rows", "max", "gaps", "gapCount",
        "duplicates", "nonNumeric", "released", "fingerprint"}]"""
        if data_dir is None and self.path:
            d = os.path.join(os.path.dirname(os.path.abspath(self.path)), "data")
            data_dir = d if os.path.isdir(d) else None
        out = []
        for name in data_sheets(self.book):
            if not self._renumberable(name):
                continue
            idc = sheet_info(name)[0]
            ids = [x.get(idc) for _, x in self.book.rows(self.book.wb[name])]
            nums = [n for n in (numeric_id(v) for v in ids) if n is not None]
            if not ids:
                continue
            counts = {}
            for n in nums:
                counts[n] = counts.get(n, 0) + 1
            top = max(nums) if nums else 0
            gaps = sorted(set(range(1, top + 1)) - set(nums))
            dups = sorted(n for n, c in counts.items() if c > 1)
            bad = len(ids) - len(nums)
            if not (gaps or dups or bad):
                continue
            released = 0
            if data_dir and not bad:
                pkg = load_package(data_dir, name) or {}
                _, mapping, _ = self._renumber_plan(name)
                released = sum(1 for o, n in mapping.items() if o != n and str(o) in pkg)
            fp = f"{len(ids)}:{top}:{sum(nums)}:{len(dups)}:{bad}"
            out.append({"sheet": name, "rows": len(ids), "max": top, "gaps": id_ranges(gaps),
                        "gapCount": len(gaps), "duplicates": dups[:30], "nonNumeric": bad,
                        "released": released, "fingerprint": fp})
        return out

    @_journaled
    def renumber(self, sheet):
        """Shifts a tab's ids to 1..N, keeping their order, and updates everything that points at them: parent ids
        in the tab, ProductContents, StockCombos and TCG card links (in this workbook now; in the other workbooks next to it when
        this one is saved). One undo step; every changed id is in the change log."""
        if not self._renumberable(sheet):
            raise ValueError(f"{sheet} ids aren't plain numbers")
        order, mapping, bad = self._renumber_plan(sheet)
        if bad:
            raise ValueError(f"{len(bad)} row(s) in {sheet} have an id that isn't a number "
                             f"({', '.join(map(str, bad[:5]))}) - fix those first")
        idc = sheet_info(sheet)[0]
        ws = self.book.wb[sheet]
        hdr = self.book.headers(ws)
        upd = hdr.get("updated_at")
        changes, entries = [], []
        new_of_row = {r: n for n, (r, _) in enumerate(order, 1)}
        moved = {}
        for r, old in order:
            new = new_of_row[r]
            if new == old and not isinstance(ws.cell(r, hdr[idc]).value, str):
                continue
            changes.append(("cell", sheet, r, hdr[idc], ws.cell(r, hdr[idc]).value))
            if upd:
                changes.append(("cell", sheet, r, upd, ws.cell(r, upd).value))
            ws.cell(r, hdr[idc]).value = new
            self.book.touch(ws, r)
            moved[r] = (old, new)
            entries.append({"action": "renumber", "sheet": sheet, "rowId": new, "field": idc,
                            "oldValue": old, "newValue": new})
        refs, dangling = {}, {}
        own_links = [c for c in PARENT_COL.get(idc, ()) if c in hdr][:1] + [
            c for c in ARENA.SPLIT_IDS if c in hdr and c in ARENA.fields(json_name(sheet))]
        for pcol in own_links:
            for r, x in self.book.rows(ws):
                raw = x.get(pcol)
                o = numeric_id(raw)
                if blank(raw):
                    continue
                if o is None or o not in mapping:
                    # its parent was deleted: after renumbering that number belongs to another row
                    changes.append(("cell", sheet, r, hdr[pcol], raw))
                    ws.cell(r, hdr[pcol]).value = None
                    self.book._refresh_cached_row(ws, r, False)
                    dangling.setdefault(f"{sheet}.{pcol}", []).append(str(new_of_row.get(r, x.get(idc))))
                elif mapping[o] != o:
                    changes.append(("cell", sheet, r, hdr[pcol], raw))
                    ws.cell(r, hdr[pcol]).value = mapping[o]
                    self.book._refresh_cached_row(ws, r, False)
                    refs[f"{sheet}.{pcol}"] = refs.get(f"{sheet}.{pcol}", 0) + 1
        pending = []
        for kind, tab, tcol, icol in reference_targets(sheet):
            if kind == self.book.kind:
                if tab in self.book.wb.sheetnames:
                    n, gone = self._remap_refs(self.book, tab, tcol, icol, reference_types(sheet), mapping, changes)
                    if n:
                        refs[f"{tab}.{icol}"] = n
                    if gone:
                        dangling[f"{tab}.{icol}"] = gone
            elif self.path and sibling_workbook(self.path, kind):
                token = secrets.token_hex(4)
                self.pending_refs.append({"token": token, "kind": kind, "path": sibling_workbook(self.path, kind),
                                          "tab": tab, "typeCol": tcol, "idCol": icol, "sheet": sheet,
                                          "types": sorted(reference_types(sheet)),
                                          "map": {str(o): n for o, n in mapping.items()}})
                changes.append(("pendingrefs", sheet, None, None, token))
                pending.append(os.path.basename(self.pending_refs[-1]["path"]))
        if refs:
            entries.append({"action": "renumber_refs", "sheet": sheet,
                            "note": ", ".join(f"{k}: {v}" for k, v in refs.items())})
        for k, rows in dangling.items():
            entries.append({"action": "renumber_refs", "sheet": k.split(".")[0], "field": k.split(".")[1],
                            "note": f"cleared {len(rows)} link(s) to deleted rows of {sheet} "
                                    f"(rows {', '.join(rows[:20])})"})
        self._cache.clear()
        self._logged(f"renumber {sheet}", changes, entries)
        return {"sheet": sheet, "changed": len(moved), "references": refs,
                "cleared": {k: v for k, v in dangling.items()}, "pendingFiles": sorted(set(pending))}

    @staticmethod
    def _remap_refs(book, tab, tcol, icol, types, mapping, changes=None):
        ws = book.wb[tab]
        hdr = book.headers(ws)
        if (tcol and tcol not in hdr) or icol not in hdr:
            return 0, []
        n, gone = 0, []
        for r, x in book.rows(ws):
            if (tcol and str(x.get(tcol) or "").strip() not in types) or blank(x.get(icol)):
                continue
            o = numeric_id(x.get(icol))
            new = mapping.get(o) if o is not None else None
            if new is None:
                # points at a row that no longer exists: after renumbering it would hit another one
                if changes is not None:
                    changes.append(("cell", tab, r, hdr[icol], ws.cell(r, hdr[icol]).value))
                ws.cell(r, hdr[icol]).value = None
                gone.append(str(r))
            elif new != o:
                if changes is not None:
                    changes.append(("cell", tab, r, hdr[icol], ws.cell(r, hdr[icol]).value))
                ws.cell(r, hdr[icol]).value = new
                n += 1
        if n or gone:
            book._forget(ws)
        return n, gone

    def _write_pending_refs(self):
        """Applies queued reference updates to the other workbooks (before this one is saved)."""
        done = []
        for p in self.pending_refs:
            other = Book(p["path"], p["kind"])
            if p["tab"] not in other.wb.sheetnames:
                continue
            mapping = {int(k): v for k, v in p["map"].items()}
            n, gone = self._remap_refs(other, p["tab"], p["typeCol"], p["idCol"], set(p["types"]), mapping)
            if n or gone:
                other.append_rows(S.EDIT_LOG_SHEET, S.EDIT_LOG_COLUMNS, [{
                    "at": now_iso(), "source": self.source, "action": "renumber_refs", "sheet": p["tab"],
                    "field": p["idCol"],
                    "note": f"{n} updated, {len(gone)} cleared (pointed at deleted rows, sheet rows "
                            f"{', '.join(gone[:20])}): {p['sheet']} was renumbered in {os.path.basename(self.path)}"}])
                other.save()
                self.log(f"Updated {n} {p['tab']}.{p['idCol']} in {os.path.basename(p['path'])}"
                         + (f"; cleared {len(gone)} that pointed at deleted rows (sheet rows {', '.join(gone[:10])})"
                            if gone else ""))
            done.append(p)
        self.pending_refs = [p for p in self.pending_refs if p not in done]

    @_journaled
    def restore(self, data_dir, add_missing_rows=False, dry_run=False, sheets=None, replace_pictures=False):
        """Fills what's missing from a packaged data folder (data/*.json + data/images): blank cells get the
        packaged value, rows without a picture get the packaged picture, and (add_missing_rows) packaged rows the
        workbook no longer has are added back. Never overwrites a filled cell or an existing picture.
        replace_pictures: also puts the packaged picture on every row whose picture differs from it (pictures
        that moved to the wrong row), removes extra pictures stacked in the same cell and pictures on empty rows -
        except rows whose picture was set with the tool after the package was made (you fixed those).
        One undo step; one change-log line per tab."""
        report, changes, entries = [], [], []
        moved, fixed = track_ids(self.book, package_time(data_dir))
        for name in sheets or data_sheets(self.book):
            pkg = load_package(data_dir, name)
            if pkg is None:
                continue
            idc, img, mini = sheet_info(name)
            ws = self.book.wb[name]
            hdr = self.book.headers(ws)
            now = {str(x.get(idc)).strip(): r for r, x in self.book.rows(ws)}
            ids_now = moved.get(name, {})
            # packaged id -> row, following ids the tool renumbered or deleted since the package
            have = {}
            for rid in pkg:
                cur = ids_now.get(rid, rid)
                if cur is None:
                    continue  # deleted with the tool after the package: not missing
                if cur in now:
                    have[rid] = now[cur]
            pkg = {k: v for k, v in pkg.items() if ids_now.get(k, k) is not None}
            full, small = image_rows(self.book, name)
            rep = {"sheet": name, "cells": 0, "pictures": 0, "rowsAdded": [], "missingRows": []}
            if replace_pictures and img:
                rep.update(picturesReplaced=[], picturesAlreadyRight=0, keptYouFixedThem=[], strayRemoved=0)
                used = {r for r, _ in self.book.rows(ws)}
                stray = [i for i in ws._images if hasattr(i.anchor, "_from") and i.anchor._from.row + 1 not in used
                         and i.anchor._from.col + 1 in (hdr.get(img), hdr.get(mini))]
                rep["strayRemoved"] = len(stray)
                if stray and not dry_run:
                    for i in stray:
                        changes.append(("image", name, i.anchor._from.row + 1, i.anchor._from.col + 1, i._data()))
                    self.book.remove_pictures(ws, stray)
                for rid, prow in pkg.items():
                    r = have.get(rid)
                    f = os.path.join(data_dir, "images", f"{json_name(name)}-{rid}.webp")
                    if r is None or not os.path.exists(f):
                        continue
                    if (name, ids_now.get(rid, rid)) in fixed:
                        rep["keptYouFixedThem"].append(rid)
                        continue
                    cur = self.book.pictures_at(ws, r, hdr[img])
                    with open(f, "rb") as fh:
                        packaged = fh.read()
                    small = self.book.pictures_at(ws, r, hdr[mini]) if mini else []
                    if len(cur) == 1 and len(small) <= 1 and same_picture(cur[0]._data(), packaged):
                        rep["picturesAlreadyRight"] += 1
                        continue
                    if not cur:
                        continue  # nothing there: the fill below adds it
                    rep["picturesReplaced"].append(rid)
                    if dry_run:
                        continue
                    for col, pics in ((hdr[img], cur), (hdr.get(mini), small)):
                        if col and pics:
                            changes.append(("image", name, r, col, pics[-1]._data()))
                            self.book.remove_pictures(ws, pics)
                full, small = image_rows(self.book, name)
            for rid, prow in pkg.items():
                r = have.get(rid)
                if r is None:
                    rep["missingRows"].append(rid)
                    if not add_missing_rows:
                        continue
                    if dry_run:
                        rep["rowsAdded"].append(rid)
                        continue
                    vals = {k: restore_value(k, v) for k, v in prow.items()
                            if k in hdr and k not in PACKAGE_SKIP and not blank(v)}
                    if str(vals.get(idc)).strip() in now:
                        vals.pop(idc, None)  # that id belongs to another row now: next free id
                    r, _, _ = self.book.write(ws, vals, id_col=idc)
                    changes.append(("row", name, r, None, None))
                    rep["rowsAdded"].append(rid)
                    filled_row = True
                else:
                    filled_row = False
                    for k, v in prow.items():
                        if k in PACKAGE_SKIP or k not in hdr or blank(v):
                            continue
                        cell = ws.cell(r, hdr[k])
                        if blank(cell.value):
                            rep["cells"] += 1
                            if not dry_run:
                                changes.append(("cell", name, r, hdr[k], cell.value))
                                cell.value = restore_value(k, v)
                                filled_row = True
                for col, rows_with, suffix, size in ((img, full, "", "full"), (mini, small, "-min", "min")):
                    if not col or r in rows_with:
                        continue
                    f = os.path.join(data_dir, "images", f"{json_name(name)}-{rid}{suffix}.webp")
                    if os.path.exists(f):
                        rep["pictures"] += 1 if size == "full" else 0
                        if not dry_run:
                            with open(f, "rb") as fh:
                                if self.book.set_image(ws, r, col, fh.read(), size):
                                    changes.append(("image", name, r, hdr[col], None))
                                    filled_row = True
                if filled_row and not dry_run:
                    self.book.touch(ws, r)
            if rep["cells"] or rep["pictures"] or rep["rowsAdded"] or rep.get("strayRemoved"):
                entries.append({"action": "restore", "sheet": name,
                                "note": f"from {os.path.basename(os.path.abspath(data_dir))}: {rep['cells']} cells, "
                                        f"{rep['pictures']} pictures, {len(rep['rowsAdded'])} rows added"
                                        + (f", {len(rep['picturesReplaced'])} wrong pictures replaced, "
                                           f"{rep['strayRemoved']} stray removed" if "picturesReplaced" in rep else "")})
            report.append(rep)
        if not dry_run:
            self._cache.clear()
            self._logged(f"restore from {data_dir}", changes, entries)
        return {"dryRun": dry_run, "sheets": report}

    def summary(self):
        sheets = []
        for name in data_sheets(self.book):
            rows = [x for _, x in self.book.rows(self.book.wb[name]) if not is_deleted(x)]
            part = S.parse_part_sheet(name)
            # empty part tabs are left out (the scraper fills them); an empty named tab such as Bladers or
            # StockCombos is listed, so its first rows can be added by hand
            if not rows and part:
                continue
            idx = self._index(name)
            gens = sorted({str(x.get("hobbyGeneration")) for x in rows if not blank(x.get("hobbyGeneration"))})
            sheets.append({"name": name, "rows": len(rows),
                           "rowsWithMissing": sum(1 for m in idx["missing"].values() if m),
                           "hasImages": bool(sheet_info(name)[1]),
                           # rows without everything the Bey Arena wants (None: the arena doesn't use this tab)
                           "arenaMissing": (sum(1 for x in rows if arena_missing(name, x))
                                            if ARENA.fields(json_name(name)) else None),
                           # open points that need a fix (not the nice-to-have ones)
                           "points": sum(1 for ps in self._points(name).values()
                                         if any(FAMILY.POINTS[p["code"]][1] for p in ps)),
                           # its rows can be put together from the parts and the products (combo_proposals)
                           "combos": name == "StockCombos",
                           "movable": len(self.movable_gear()) if name == "Accessories" else 0,
                           # a part tab belongs to one generation; Products/Accessories/TCG hold several
                           "generation": part[0] if part else None,
                           "generations": [part[0]] if part else gens,
                           "hobby": S.TCG_HOBBY_NAME if name.startswith("TCG_") else S.HOBBY_NAME,
                           # the catalog key the app uses for this tab (blades, products, bladers ...)
                           "json": json_name(name)})
        log_rows = (len(self.book.rows(self.book.wb[S.EDIT_LOG_SHEET]))
                    if S.EDIT_LOG_SHEET in self.book.wb.sheetnames else 0)
        return {"path": self.path, "kind": kind_of_workbook(self.path), "sheets": sheets,
                "dirty": bool(self.book.dirty), "undo": len(self._undo), "lastSaved": self.last_saved,
                "logEntries": log_rows,
                "addedColumns": [f"{t}.{c}" for t, c in getattr(self, "added_on_open", [])],
                "unsavedFromLastTime": self.journal_info(),
                "customColumns": sum(len(v) for v in self.book.custom_columns().values())}

    def _merge_disk_changes(self):
        """The file changed after it was opened (a scrape ran, Excel saved it): saving now would drop that. Reads it
        again and replays this session's edits on top, from the journal."""
        if not (self.last_saved and os.path.exists(self.path)) or os.path.getmtime(self.path) == self.last_saved:
            return
        name, jp, ops = os.path.basename(self.path), journal_path(self.path), []
        if os.path.exists(jp):
            with open(jp, encoding="utf-8") as f:
                ops = [e["op"] for e in map(json.loads, filter(str.strip, f)) if "op" in e]
        # rows added or removed on both sides can carry the same id, so those edits could land on the wrong row
        if set(ops) - {"set_values", "set_many", "apply", "set_image"} or (self._undo and not ops):
            self.last_saved = os.path.getmtime(self.path)  # saving again goes ahead
            raise RuntimeError(f"Not saved: {name} was changed outside this window since you opened it (by the scraper or "
                               "Excel?), and your unsaved changes include more than cell and picture edits, so they "
                               "can't be combined safely. Save again to keep your version instead; the file as it is "
                               "now goes to backups/ first.")
        earlier = set(pending_journals(self.path))
        self.open(self.path)
        res = self.recover([p for p in pending_journals(self.path) if p not in earlier])
        self.log(f"{name} was changed outside this window since you opened it: read again, with your "
                 f"{res['recovered']} unsaved edit(s) on top")
        for f in res["failed"]:
            self.log(f"Warning: couldn't redo an edit: {f}")

    def save(self):
        if self.book.dirty:
            self._merge_disk_changes()
            self.book.save()
            self.last_saved = os.path.getmtime(self.path)
        if self.pending_refs:
            try:
                self._write_pending_refs()
            except Exception as e:  # kept queued: the next save tries again
                raise RuntimeError(f"{os.path.basename(self.path)} is saved, but the ids it points at in "
                                   f"{', '.join(sorted({os.path.basename(p['path']) for p in self.pending_refs}))} "
                                   f"aren't updated yet ({e}). Close that workbook in Excel / other tools and "
                                   "save again.") from e
        if os.path.exists(journal_path(self.path)):
            os.remove(journal_path(self.path))  # everything in it is in the workbook now
        return {"saved": True, "lastSaved": self.last_saved}

    # ---- analysis (cached per sheet, rows refreshed one by one after edits) -----
    def _index(self, sheet, include_optional=False):
        """include_optional: False, True (optional columns count too) or "arena" (only what the Bey Arena needs)."""
        c = self._cache.get(sheet)
        if c is None or c["opt"] != include_optional:
            ws = self.book.wb[sheet]
            exp = ([f for f in ARENA.essential(json_name(sheet)) if f in self.book.headers(ws)]
                   if include_optional == "arena" else expected_fields(self.book, sheet, include_optional))
            img = self._counted_image(sheet, include_optional)
            full, _ = image_rows(self.book, sheet)
            rows, missing = {}, {}
            for r, x in self.book.rows(ws):
                if is_deleted(x):
                    continue
                rows[r] = x
                missing[r] = [f for f in exp if blank(x.get(f))] + ([img] if img and r not in full else [])
            c = self._cache[sheet] = {"rows": rows, "missing": missing, "opt": include_optional, "exp": exp}
        return c

    def _refresh_row(self, sheet, r):
        c = self._cache.get(sheet)
        if not c:
            return
        x = dict(self.book.rows(self.book.wb[sheet])).get(r)
        if x is None or is_deleted(x):
            c["rows"].pop(r, None)
            c["missing"].pop(r, None)
            return
        img = self._counted_image(sheet, c["opt"])
        has = img and self.book.has_image(self.book.wb[sheet], r, img)
        c["rows"][r] = x
        c["missing"][r] = [f for f in c["exp"] if blank(x.get(f))] + ([img] if img and not has else [])

    @staticmethod
    def _counted_image(sheet, include_optional):
        """The picture column that counts as missing when empty (none for tabs whose pictures are extras)."""
        if include_optional == "arena":
            return None
        img = sheet_info(sheet)[1]
        return img if img and (include_optional or not images_optional(sheet)) else None

    def analyze(self, sheet, include_optional=False):
        c = self._index(sheet, include_optional)
        idc = sheet_info(sheet)[0]
        counts = OrderedDict()
        counted = self._counted_image(sheet, include_optional)
        for f in c["exp"] + ([counted, sheet_info(sheet)[2]] if counted else []):
            counts[f] = [c["rows"][r].get(idc) for r, m in c["missing"].items() if f in m]
        if counted and sheet_info(sheet)[2]:  # minified image
            _, small = image_rows(self.book, sheet)
            counts[sheet_info(sheet)[2]] = [x.get(idc) for r, x in c["rows"].items() if r not in small]
        total = len(c["rows"])
        custom = custom_columns(self.book, sheet)
        return {"sheet": sheet, "total": total,
                "fields": [{"field": f, "missing": len(ids), "ids": ids[:500],
                            "never": total > 0 and len(ids) == total, "custom": f in custom}
                           for f, ids in counts.items()]}

    def _row_summary(self, sheet, r):
        c = self._cache[sheet]
        x = c["rows"][r]
        idc, img, _ = sheet_info(sheet)
        return {"row": r, "id": x.get(idc), "name": x.get("name") or x.get("productName") or x.get("setName") or "",
                "code": x.get("code") or x.get("sku") or x.get("cardNumber") or x.get("setCode") or "",
                "edition": x.get("variantLabel") or x.get("edition") or "",
                "updatedAt": str(x.get("updated_at") or ""), "missing": c["missing"][r],
                "hasImage": bool(img) and (img not in c["missing"][r] if self._counted_image(sheet, c["opt"])
                                           else self.book.has_image(self.book.wb[sheet], r, img))}

    def rows(self, sheet, field=None, query="", sort="sheet", include_optional=False, offset=0, limit=None,
             generation=None, point=None):
        """point: only the rows with this open point (part_family.POINTS)."""
        c = self._index(sheet, include_optional)
        if point:
            wanted = {i for i, ps in self._points(sheet).items() if any(p["code"] == point for p in ps)}
            idc = sheet_info(sheet)[0]
        q = (query or "").strip().lower()
        out = []
        for r in c["rows"]:
            if field and field not in c["missing"][r]:
                continue
            if point and FAMILY._s(c["rows"][r].get(idc)) not in wanted:
                continue
            if generation and str(c["rows"][r].get("hobbyGeneration") or "") != generation \
                    and not S.parse_part_sheet(sheet):
                continue
            s = self._row_summary(sheet, r)
            if q and q not in f"{s['id']} {s['name']} {s['code']} {s['edition']}".lower():
                continue
            out.append(s)
        if sort == "updated":
            out.sort(key=lambda s: s["updatedAt"], reverse=True)
        elif sort == "missing":
            out.sort(key=lambda s: -len(s["missing"]))
        total = len(out)
        return {"total": total, "rows": out[offset:offset + limit] if limit else out[offset:]}

    def _home(self, sheet, row_id):
        """The tab a row is on now: something sent for an accessory may since have moved to Launchers, Grips or
        Stadiums."""
        if sheet == "Accessories" and find_row(self.book, sheet, row_id) is None:
            for t in GEAR.TABS:
                if t in self.book.wb.sheetnames and find_row(self.book, t, row_id) is not None:
                    return t
        return sheet

    def row(self, sheet, row_id, with_image=True):
        sheet = self._home(sheet, row_id)
        r = find_row(self.book, sheet, row_id)
        if r is None:
            raise ValueError(f"No row {row_id} in {sheet}")
        x = dict(self.book.rows(self.book.wb[sheet])).get(r, {})
        idc = sheet_info(sheet)[0]
        pid = next((x.get(cn) for cn in PARENT_COL.get(idc, ()) if not blank(x.get(cn))), None)
        data = current_image(self.book, sheet, r) if with_image else None
        return {"row": r, "id": x.get(idc), "parentId": pid, "updatedAt": str(x.get("updated_at") or ""),
                "fields": expected_fields(self.book, sheet, True),
                "customFields": sorted(custom_columns(self.book, sheet)),
                "values": {k: (v if isinstance(v, (int, float, str, bool)) or v is None else str(v)) for k, v in x.items()},
                "missing": row_missing(self.book, sheet, r, x),
                "arenaMissing": arena_missing(sheet, x),
                "arenaPick": ARENA.arena_pick(json_name(sheet), x.get("name")),
                "linkNames": self._link_names(sheet, x),
                "points": [dict(p, error=FAMILY.POINTS[p["code"]][1])
                           for p in self._points(sheet).get(FAMILY._s(x.get(idc)), [])],
                "gamePicks": {f: v for f, v, _ in FAMILY.suggestions(json_name(sheet), [
                    y for _, y in self.book.rows(self.book.wb[sheet]) if not is_deleted(y)]).get(
                        FAMILY._s(x.get(idc)), [])},
                "image": base64.b64encode(data).decode() if data else None,
                # more pictures of this row (Bladers' full-body picture): [{field, image}]
                "extraImages": [{"field": full, "image": (lambda b: base64.b64encode(b).decode() if b else None)(
                    current_image(self.book, sheet, r, full) if with_image else None)}
                    for full, _ in S.image_pairs(sheet)[1:]]}

    def _link_names(self, sheet, x):
        """Names of the rows of this tab that x points at (parent, split halves) -> {column: name}."""
        idc = sheet_info(sheet)[0]
        away = {}
        for c, to in link_columns(sheet).items():
            ids = split_ids(x.get(c))
            if not ids:
                continue
            toc = sheet_info(to["sheet"])[0]
            names = {str(y.get(toc)): y.get("name") or y.get("productName") or "" for y in self.other_rows(to["sheet"]) or []}
            if any(i in names for i in ids):
                away[c] = ", ".join(str(names.get(i, f"{i}?")) for i in ids)
        cols = [c for c in (*PARENT_COL.get(idc, ()), *ARENA.SPLIT_IDS) if not blank(x.get(c)) and c not in away]
        if not cols:
            return away
        names = {str(y.get(idc)): y.get("name") or y.get("productName") or y.get("setName") or ""
                 for _, y in self.book.rows(self.book.wb[sheet])}
        return {**away, **{c: names[str(x[c])] for c in cols if str(x[c]) in names}}

    def field_info(self, sheet):
        """How each column of a tab is edited: {column: {"kind", "choices", "hint", "group", ...}}."""
        js, lists, out = json_name(sheet), S.lists(), {}
        typed, group = S.typed_fields(js), "arena" if ARENA.fields(js) else "details"
        required, links = set(S.app_required(js or "")), link_columns(sheet)
        for c in self.book.headers(self.book.wb[sheet]):
            if c in links:
                info = {"kind": "ref", "sheet": links[c]["sheet"], "several": links[c]["several"],
                        "label": links[c]["label"], "group": "refs" if sheet == "StockCombos" else "details"}
            elif c in typed and typed[c]["kind"] not in ("id", "text"):
                info = dict(typed[c], group=group)
            elif c in S.FLAG_COLUMNS or S.DROPDOWNS.get(c) == "yesNo":
                info = {"kind": "flag", "group": "flags"}
            elif c in S.SIX_STATS:
                info = {"kind": "stat", "group": "stats"}
            elif c in S.DROPDOWNS:
                info = {"kind": "choice", "choices": [str(v) for v in lists[S.DROPDOWNS[c]]], "group": "details"}
            elif c in ("description", "effectText", "loreText"):
                info = {"kind": "long", "group": "details"}
            else:
                info = {"kind": "text", "group": "links" if c in PARENT_LINKS else "details"}
            if c in typed:
                info.setdefault("hint", typed[c]["hint"])
            out[c] = dict(info, required=c in required)
        return {"sheet": sheet, "json": js, "fields": out}

    def arena_info(self):
        """Every arena column and ability, and how far each tab of this workbook is."""
        info = ARENA.describe()
        info["coverage"] = []
        for name in data_sheets(self.book) if self.book else []:
            js = json_name(name)
            if not ARENA.fields(js):
                continue
            rows = [x for _, x in self.book.rows(self.book.wb[name]) if not is_deleted(x)]
            info["coverage"].append({"sheet": name, "rows": len(rows), "filled": ARENA.coverage(js, rows),
                                     "complete": sum(1 for x in rows if not arena_missing(name, x))})
        return info

    # ---- edits (in memory, undoable) ------------------------------------------
    def _push(self, label, changes):
        if changes:
            self._undo.append((label, changes))
            del self._undo[:-50]

    @_journaled
    def set_values(self, sheet, row_id, values):
        sheet = self._home(sheet, row_id)
        r = find_row(self.book, sheet, row_id)
        if r is None:
            raise ValueError(f"No row {row_id} in {sheet}")
        ws = self.book.wb[sheet]
        hdr = self.book.headers(ws)
        changes, entries = [], []
        for f, v in values.items():
            if f not in hdr:
                continue
            new = stored_value(sheet, f, v)
            cell = ws.cell(r, hdr[f])
            if str(cell.value if cell.value is not None else "") != str(new if new is not None else ""):
                changes.append(("cell", sheet, r, hdr[f], cell.value))
                entries.append({"action": "set", "sheet": sheet, "rowId": row_id, "field": f,
                                "oldValue": cell.value, "newValue": new})
                cell.value = new
        if changes:
            changes.append(("cell", sheet, r, hdr.get("updated_at"), ws.cell(r, hdr["updated_at"]).value)
                           if hdr.get("updated_at") else ("noop", sheet, r, None, None))
            self.book.touch(ws, r)
            self._logged(f"edit {sheet} #{row_id}", changes, entries)
            self._refresh_row(sheet, r)
        return {"changed": len([c for c in changes if c[0] == "cell" and c[3] != hdr.get("updated_at")])}

    @_journaled
    def set_many(self, sheet, ids, values, only_empty=False):
        """The same values on several rows, as one undo step. only_empty: cells that hold something stay.
        -> {"changed": cells, "rows": rows}. Nothing is written when a value isn't allowed."""
        ws = self.book.wb[sheet]
        hdr = self.book.headers(ws)
        new = {f: stored_value(sheet, f, v) for f, v in values.items()
               if f in hdr and f != sheet_info(sheet)[0]}
        changes, entries, rows = [], [], set()
        for rid in ids:
            r = find_row(self.book, sheet, rid)
            if r is None:
                continue
            for f, v in new.items():
                cell = ws.cell(r, hdr[f])
                if (only_empty and not blank(cell.value)) or str(cell.value if cell.value is not None else "") == \
                        str(v if v is not None else ""):
                    continue
                changes.append(("cell", sheet, r, hdr[f], cell.value))
                entries.append({"action": "set", "sheet": sheet, "rowId": rid, "field": f, "oldValue": cell.value,
                                "newValue": v, "note": f"set on {len(ids)} rows"})
                cell.value = v
                rows.add(r)
        cells = len(changes)
        for r in rows:
            if hdr.get("updated_at"):
                changes.append(("cell", sheet, r, hdr["updated_at"], ws.cell(r, hdr["updated_at"]).value))
            self.book.touch(ws, r)
            self._refresh_row(sheet, r)
        if changes:
            self._logged(f"set {', '.join(new)} on {len(rows)} rows of {sheet}", changes, entries)
        return {"changed": cells, "rows": len(rows)}

    def proposals(self, sheet, parent=True, siblings=True, derive=True, arena=False):
        return [{"row": r, "id": rid, "field": f, "value": v, "source": src}
                for r, rid, f, v, src in propose_fills(self.book, sheet, parent, siblings, derive, arena)]

    @_journaled
    def apply(self, sheet, items):
        ws = self.book.wb[sheet]
        hdr = self.book.headers(ws)
        changes, rows, entries = [], set(), []
        idc = sheet_info(sheet)[0]
        for it in items:
            f = it["field"]
            r = find_row(self.book, sheet, it["id"]) if not blank(it.get("id")) else None
            r = r or int(it["row"])
            old = ws.cell(r, hdr[f]).value if f in hdr else None
            # a fix may replace what it was made for; anything else only goes into an empty cell
            if f in hdr and (str(old or "") == str(it.get("old") or "") if it.get("replace") else blank(old)):
                changes.append(("cell", sheet, r, hdr[f], old))
                ws.cell(r, hdr[f]).value = it["value"]
                rows.add(r)
                entries.append({"action": "set" if it.get("replace") else "auto-fill", "sheet": sheet, "oldValue": old,
                                "rowId": it.get("id", ws.cell(r, hdr[idc]).value), "field": f,
                                "newValue": it["value"], "note": it.get("source")})
        for r in rows:
            if hdr.get("updated_at"):
                changes.append(("cell", sheet, r, hdr["updated_at"], ws.cell(r, hdr["updated_at"]).value))
            self.book.touch(ws, r)
            self._refresh_row(sheet, r)
        self._logged(f"auto-fill {sheet} ({len(rows)} rows)", changes, entries)
        return {"filled": len([c for c in changes if c[3] != hdr.get("updated_at")]), "rows": len(rows)}

    @_journaled
    def set_image(self, sheet, row_id, data, field=None):
        sheet = self._home(sheet, row_id)
        idc = sheet_info(sheet)[0]
        img, mini = image_pair(sheet, field)
        r = find_row(self.book, sheet, row_id)
        ws = self.book.wb[sheet]
        hdr = self.book.headers(ws)
        idx = self.book.image_index(ws)
        old = [("image", sheet, r, hdr[c], idx[(r, hdr[c])]._data() if (r, hdr[c]) in idx else None) for c in (img, mini)]
        if hdr.get("updated_at"):
            old.append(("cell", sheet, r, hdr["updated_at"], ws.cell(r, hdr["updated_at"]).value))
        had = any(o[4] for o in old if o[0] == "image")
        set_row_image(self.book, sheet, row_id, data, img)
        self._logged(f"image {sheet} #{row_id}", old, [{"action": "image", "sheet": sheet, "rowId": row_id,
                                                         "field": img, "oldValue": "image" if had else None,
                                                         "newValue": f"image ({len(data) // 1024} KB source)"}])
        self._refresh_row(sheet, r)
        return {"row": r}

    def parent_image(self, sheet, row_id):
        info = self.row(sheet, row_id, with_image=False)
        if info["parentId"] is None:
            return None
        pr = find_row(self.book, sheet, info["parentId"])
        data = current_image(self.book, sheet, pr) if pr else None
        return base64.b64encode(data).decode() if data else None

    @_journaled
    def undo(self):
        if not self._undo:
            return {"undone": None, "undo": 0}
        label, changes = self._undo.pop()
        for kind, sheet, r, col, old in reversed(changes):
            if kind in ("logrows", "registry"):
                self.book.remove_appended(sheet, r)
                continue
            if kind == "pendingrefs":
                self.pending_refs = [p for p in self.pending_refs if p["token"] != old]
                continue
            ws = self.book.wb[sheet]
            if kind == "delrow":
                self.book.insert_row(ws, r, old)
                self._cache.pop(sheet, None)
                continue
            if kind == "cacherow":
                self.book.delete_row(ws, r)
                continue
            if kind == "cacherow_removed":
                self.book.insert_row(ws, r, old)
                continue
            if kind == "column":
                self.book.remove_column(ws, col)
                self._cache.pop(sheet, None)
                continue
            if kind == "row":
                self.book.clear_row(ws, r)
                self._cache.pop(sheet, None)
                continue
            if kind == "cell" and col:
                ws.cell(r, col).value = old
            elif kind == "image":
                idx = self.book.image_index(ws)
                cur = idx.pop((r, col), None)
                if cur is not None:
                    ws._images = [i for i in ws._images if i is not cur]
                if old:
                    name = [k for k, v in self.book.headers(ws).items() if v == col][0]
                    self.book.set_image(ws, r, name, old, "min" if "min" in name.lower() else "full")
            self.book.dirty = True
            self.book._refresh_cached_row(ws, r, False)
            self._refresh_row(sheet, r)
        return {"undone": label, "undo": len(self._undo)}

    def recent_edits(self, limit=30):
        out = []
        for name in data_sheets(self.book):
            idc = sheet_info(name)[0]
            for r, x in self.book.rows(self.book.wb[name]):
                if x.get("updated_at"):
                    out.append({"sheet": name, "id": x.get(idc), "updatedAt": str(x["updated_at"]),
                                "name": x.get("name") or x.get("productName") or x.get("setName") or ""})
        return sorted(out, key=lambda e: e["updatedAt"], reverse=True)[:limit]

    def wiki(self, sheet, ids, limit=None, stop_event=None):
        """Re-scrape rows' pages (saves first, reloads after - the scraper writes the file)."""
        self.save()
        n = wiki_fill(self.path, sheet, ids, limit, log=self.log, stop_event=stop_event, cfg=self.cfg)
        self.open(self.path)
        if n:  # the scraper wrote the cells; record that it ran, and keep the record
            self.book.append_rows(S.EDIT_LOG_SHEET, S.EDIT_LOG_COLUMNS, [{
                "at": now_iso(), "source": self.source, "action": "wiki", "sheet": sheet,
                "rowId": ", ".join(str(i) for i in ids[:20]) + (" ..." if len(ids) > 20 else ""),
                "note": f"re-read {n} wiki page(s); only blank cells were filled"}])
            self.save()
        return {"pages": n}


def _scope(a):
    """What counts as missing in a request: ordinary columns, optional ones too, or only the arena's."""
    return "arena" if a.get("scope") == "arena" else bool(a.get("includeOptional", False))


def serve(stdin=None, stdout=None):
    """JSON lines over stdin/stdout - the bridge the Flutter app uses.
    Request: {"id": 1, "cmd": "rows", "args": {...}}   Response: {"id": 1, "ok": true, "result": ...}
    Events (no id): {"event": "log", "message": "..."}"""
    import json
    import threading
    stdin = stdin or sys.stdin
    stdout = stdout or sys.stdout
    lock = threading.Lock()

    def send(obj):
        with lock:
            stdout.write(json.dumps(obj, default=str) + "\n")
            stdout.flush()

    eng = Engine(log=lambda m: send({"event": "log", "message": str(m)}), source="missing_data_app")
    try:
        import fandom_scraper as fs
        fs._LOG_SINK = lambda m: send({"event": "log", "message": str(m)})
    except Exception:
        pass
    stop = threading.Event()
    commands = {
        "ping": lambda a: {"pong": True, "version": 2},
        "open": lambda a: eng.open(a["path"]),
        "summary": lambda a: eng.summary(),
        "analyze": lambda a: eng.analyze(a["sheet"], _scope(a)),
        "fieldInfo": lambda a: eng.field_info(a["sheet"]),
        "arena": lambda a: eng.arena_info(),
        "rows": lambda a: eng.rows(a["sheet"], a.get("field"), a.get("query", ""), a.get("sort", "sheet"),
                                   _scope(a), a.get("offset", 0), a.get("limit"),
                                   a.get("generation"), a.get("point")),
        "points": lambda a: eng.points(a["sheet"]),
        "pointFixes": lambda a: eng.point_fixes(a["sheet"], a["code"]),
        "moveGear": lambda a: eng.move_gear(),
        "lookup": lambda a: eng.lookup(a["sheet"], a.get("query", ""), a.get("limit", 200)),
        "comboProposals": lambda a: eng.combo_proposals(),
        "addCombos": lambda a: eng.add_combos(a["items"], a.get("contents", True)),
        "row": lambda a: eng.row(a["sheet"], a["id"]),
        "set": lambda a: eng.set_values(a["sheet"], a["id"], a["values"]),
        "setMany": lambda a: eng.set_many(a["sheet"], a["ids"], a["values"], a.get("onlyEmpty", False)),
        "proposals": lambda a: eng.proposals(a["sheet"], a.get("parent", True), a.get("siblings", True),
                                             a.get("derive", True), a.get("arena", False)),
        "apply": lambda a: eng.apply(a["sheet"], a["items"]),
        "image": lambda a: eng.set_image(a["sheet"], a["id"], base64.b64decode(a["base64"]) if a.get("base64")
                                         else fetch_url(a["url"]) if a.get("url") else open(a["path"], "rb").read(),
                                         a.get("field")),
        "parentImage": lambda a: {"image": eng.parent_image(a["sheet"], a["id"])},
        "undo": lambda a: eng.undo(),
        "save": lambda a: eng.save(),
        "recent": lambda a: eng.recent_edits(a.get("limit", 30)),
        "recover": lambda a: eng.recover(),
        "discardUnsaved": lambda a: eng.discard_journal(),
        "deleteRows": lambda a: eng.delete_rows(a["sheet"], a["ids"]),
        "deleted": lambda a: eng.deleted_rows(a.get("limit", 500)),
        "undelete": lambda a: eng.restore_deleted(a["keys"]),
        "purgeDeleted": lambda a: eng.purge_deleted(a.get("keys")),
        "idCheck": lambda a: eng.id_check(),
        "renumber": lambda a: eng.renumber(a["sheet"]),
        "log": lambda a: eng.edit_log(a.get("limit", 200), a.get("sheet"), a.get("action"), a.get("query", "")),
        "columns": lambda a: eng.columns(a["sheet"]),
        "addColumn": lambda a: eng.add_column(a.get("sheets") or [a["sheet"]], a["name"], a.get("optional", False),
                                              a.get("inherit", False), a.get("default"), a.get("note", "")),
        "addRow": lambda a: eng.add_row(a["sheet"], a.get("values"), a.get("copyFrom"), a.get("mode", "variant")),
        "wiki": lambda a: eng.wiki(a["sheet"], a["ids"], a.get("limit"), stop),
        "stop": lambda a: (stop.set(), {"stopping": True})[1],
    }
    send({"event": "ready", "version": 2})
    for line in stdin:
        line = line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
        except ValueError:
            send({"event": "error", "message": "bad JSON"})
            continue
        rid, cmd, args = req.get("id"), req.get("cmd"), req.get("args") or {}
        if cmd == "quit":
            send({"id": rid, "ok": True, "result": {"bye": True}})
            break

        def run(rid=rid, cmd=cmd, args=args):
            try:
                if cmd not in commands:
                    raise ValueError(f"unknown command {cmd}")
                if cmd == "wiki":
                    stop.clear()
                send({"id": rid, "ok": True, "result": commands[cmd](args)})
            except Exception as e:
                send({"id": rid, "ok": False, "error": f"{type(e).__name__}: {e}"})
        if cmd in ("wiki", "stop"):
            threading.Thread(target=run, daemon=True).start()  # long-running; other requests keep flowing
        else:
            run()


# ── CLI ───────────────────────────────────────────────────────────────────────

def run_cli(argv):
    if argv and argv[0] == "serve":  # JSON bridge for the Flutter app
        return serve()
    ap = argparse.ArgumentParser(description="Find and fill missing data in the workbooks")
    sub = ap.add_subparsers(dest="cmd", required=True)
    for name in ("report", "fill", "set", "image", "wiki", "add-column", "add-row", "log", "inspect", "restore",
                 "delete-row", "deleted", "undelete", "purge-deleted", "ids", "renumber", "points", "move-gear", "combos"):
        p = sub.add_parser(name)
        p.add_argument("--workbook", required=True)
        p.add_argument("--sheet", required=name in ("set", "image", "add-row", "delete-row", "renumber"),
                       action="append" if name == "add-column" else "store",
                       help="add-column: repeat for several tabs, or --all-tabs")
        if name == "add-column":
            p.add_argument("--name", required=True)
            p.add_argument("--all-tabs", action="store_true", help="every data tab of the workbook")
            p.add_argument("--optional", action="store_true", help="don't report it as missing")
            p.add_argument("--inherit", action="store_true", help="variants copy it from their parent")
            p.add_argument("--default", help="value for every existing row")
            p.add_argument("--note", default="")
        if name == "add-row":
            g = p.add_mutually_exclusive_group()
            g.add_argument("--variant-of", help="copy the shared fields of this id, parent id set")
            g.add_argument("--copy-of", help="copy every field of this id")
            p.add_argument("--set", nargs="*", default=[], metavar="FIELD=VALUE")
        if name == "log":
            p.add_argument("--limit", type=int, default=50)
        if name == "points":
            p.add_argument("--fix", metavar="CODE", choices=list(FAMILY.POINTS), help="apply the suggested fixes of one "
                           f"kind of point ({', '.join(FAMILY.POINTS)})")
            p.add_argument("--dry-run", action="store_true", help="with --fix: only show them")
        if name == "combos":
            p.add_argument("--dry-run", action="store_true", help="only show them")
            p.add_argument("--all", action="store_true", help="also add the ones that need a check")
        if name == "delete-row":
            p.add_argument("--id", nargs="+", required=True, help="one or more row ids")
        if name in ("undelete", "purge-deleted"):
            p.add_argument("--key", nargs="+", required=name == "undelete",
                           help="keys from `deleted` (purge-deleted without --key empties everything)")
        if name == "renumber":
            p.add_argument("--yes", action="store_true", help="don't ask")
        if name in ("inspect", "restore"):
            p.add_argument("--from", dest="data_dir", required=name == "restore",
                           help="a packaged data folder (data/ of this repo, or one checked out from git history)")
        if name == "restore":
            p.add_argument("--dry-run", action="store_true", help="only report what would be filled")
            p.add_argument("--add-missing-rows", action="store_true",
                           help="also add back packaged rows the workbook no longer has")
            p.add_argument("--replace-pictures", action="store_true",
                           help="also replace pictures that differ from the package (moved to the wrong row), "
                                "stacked and stray ones - except rows whose picture you set with the tool after "
                                "the package was made")
            p.add_argument("--out", help="file to write (default: <workbook>-restored.xlsx; the original is untouched)")
        if name == "report":
            p.add_argument("--csv")
            p.add_argument("--all-columns", action="store_true", help="also count optional columns")
            p.add_argument("--arena", action="store_true", help="only what the Bey Arena needs, per tab")
        if name == "fill":
            for f in ("parent", "siblings", "derive"):
                p.add_argument(f"--{f}", action="store_true")
            p.add_argument("--arena", action="store_true",
                           help="also fill blank Bey Arena columns with the arena's usual values")
            p.add_argument("--dry-run", action="store_true")
        if name in ("set", "image"):
            p.add_argument("--id", required=True)
        if name == "set":
            p.add_argument("--field", required=True)
            p.add_argument("--value", required=True)
        if name == "image":
            p.add_argument("--file")
            p.add_argument("--url")
        if name == "wiki":
            p.add_argument("--ids", nargs="*", help="row ids (default: every row with something missing)")
            p.add_argument("--limit", type=int)
    a = ap.parse_args(argv)
    if a.cmd == "inspect":  # strictly read-only: never saves
        rep = inspect_workbook(Book(a.workbook, kind_of_workbook(a.workbook)), a.data_dir)
        print(f"{rep['path']}: {rep['picturesInFile']} pictures in the file, {rep['picturesReadable']} readable")
        for u in rep["unsupported"]:
            print(f"  ! can't be kept by the tools: {u}")
        for e in rep["sheets"]:
            line = f"  {e['sheet']:<28} {e['rows']:>4} rows"
            if e["withPicture"] is not None:
                line += f", {e['withPicture']:>4} with picture"
            if e["deleted"]:
                line += f", {e['deleted']} marked deleted"
            if e["gaps"]:
                line += f", empty rows at {', '.join(map(str, e['gaps'][:8]))}{' ...' if len(e['gaps']) > 8 else ''}"
            if "packageRows" in e:
                miss = e["inPackageNotInWorkbook"]
                line += (f" | package: {e['packageRows']} rows; restore can fill {e['blankCellsThePackageCanFill']} "
                         f"cells, {e.get('picturesThePackageCanAdd', 0)} pictures; {len(miss)} packaged rows missing"
                         + (f" ({', '.join(miss[:10])}{' ...' if len(miss) > 10 else ''})" if miss else ""))
            print(line)
            if e.get("pictureAnchors"):
                an = e["pictureAnchors"]
                extra = []
                if an["twoCell"] or an["absolute"]:
                    extra.append(f"{an['twoCell'] + an['absolute']} sized by their cells (the next save gives them "
                                 "their own size)")
                if an["tiny"]:
                    extra.append(f"{an['tiny']} squashed to almost nothing (invisible in Excel)")
                if e["stackedCells"]:
                    extra.append(f"{e['stackedCells']} cells with several pictures stacked")
                if e["picturesOnEmptyRows"]:
                    extra.append(f"{e['picturesOnEmptyRows']} on empty rows")
                wrong = e.get("picturesDifferentFromPackage") or []
                if wrong:
                    extra.append(f"{len(wrong)} differ from the package ({', '.join(wrong[:12])}"
                                 f"{' ...' if len(wrong) > 12 else ''})")
                if extra:
                    print("      pictures: " + "; ".join(extra))
        return
    if a.cmd == "restore":
        eng = Engine(source="restore")
        eng.journaling = False  # writes a separate file; nothing to recover for the original
        eng.open(a.workbook)
        if eng.book.unsupported and not a.dry_run:
            sys.exit("Can't write a restored copy - it would lose: " + "; ".join(eng.book.unsupported))
        res = eng.restore(a.data_dir, a.add_missing_rows, a.dry_run, [a.sheet] if a.sheet else None,
                          replace_pictures=a.replace_pictures)
        for r in res["sheets"]:
            if r.get("picturesReplaced") or r.get("keptYouFixedThem") or r.get("strayRemoved"):
                rp, kept = r["picturesReplaced"], r["keptYouFixedThem"]
                print(f"  {r['sheet']:<28} pictures: {len(rp)} wrong -> packaged one"
                      + (f" ({', '.join(rp[:12])}{' ...' if len(rp) > 12 else ''})" if rp else "")
                      + f", {r['picturesAlreadyRight']} already right"
                      + (f", {len(kept)} kept because you fixed them after the package "
                         f"({', '.join(kept[:12])}{' ...' if len(kept) > 12 else ''})" if kept else "")
                      + (f", {r['strayRemoved']} stray removed" if r["strayRemoved"] else ""))
            if r["cells"] or r["pictures"] or r["rowsAdded"] or r["missingRows"]:
                print(f"  {r['sheet']:<28} {r['cells']:>5} cells, {r['pictures']:>4} pictures"
                      + (f", {len(r['rowsAdded'])} rows added" if r["rowsAdded"] else "")
                      + (f", {len(r['missingRows'])} packaged rows not in the workbook"
                         + ("" if a.add_missing_rows else " (add them with --add-missing-rows)")
                         if r["missingRows"] else ""))
        if a.dry_run:
            print("(dry run - nothing written)")
            return
        out = a.out or os.path.splitext(a.workbook)[0] + "-restored.xlsx"
        eng.book.path, eng.path = out, out
        eng.save()
        print(f"Written to {out} - check it, then replace your workbook with it. {a.workbook} is unchanged.")
        return
    if a.cmd == "points":
        eng = Engine(source="cli")
        eng.journaling = bool(a.fix) and not a.dry_run
        eng.open(a.workbook)
        changed = 0
        for sh in [a.sheet] if a.sheet else data_sheets(eng.book):
            if a.fix:
                fixes = eng.point_fixes(sh, a.fix)
                for f in fixes:
                    print(f"  {sh} #{f['id']}: {f['field']} {f.get('old')!r} -> {f['value']!r}   ({f['source']})")
                changed += eng.apply(sh, fixes)["filled"] if fixes and not a.dry_run else 0
                continue
            for e in eng.points(sh):
                rows = eng.rows(sh, point=e["code"])["rows"]
                print(f"  {sh:<18} {'!' if e['error'] else ' '} {e['title']} ({e['code']}): {e['rows']} rows, "
                      f"{e['fixes']} with a suggested fix  ids: {', '.join(str(r['id']) for r in rows[:12])}"
                      + (" ..." if len(rows) > 12 else ""))
        if changed:
            eng.save()
            print(f"{changed} cells changed, {a.workbook} saved (.bak kept)")
        return
    if a.cmd == "combos":
        eng = Engine(source="cli")
        eng.journaling = False
        eng.open(a.workbook)
        found = eng.combo_proposals()
        for x in found:
            say = f"can't: no {', '.join(x['missing'])}" if x["missing"] else "" if x["sure"] else f"check {'; '.join(x['why'])}"
            print(f"  {x['productID']:<6} {x['name']}: {', '.join(x['partNames'].values())}" + (f"   <- {say}" if say else ""))
        take = [x for x in found if not x["missing"] and (x["sure"] or a.all)]
        print(f"{len(found)} combos found, {sum(x['sure'] for x in found)} certain, "
              f"{sum(bool(x['missing']) for x in found)} without all their parts")
        if take and not a.dry_run:
            res = eng.add_combos(take)
            eng.save()
            print(f"{res['added']} added to StockCombos, {res['contents']} parts to ProductContents, {a.workbook} saved "
                  "(.bak kept)")
        return
    if a.cmd in ("deleted", "ids"):  # read-only
        eng = Engine(source="cli")
        eng.journaling = False
        eng.open(a.workbook)
        if a.cmd == "deleted":
            rows = eng.deleted_rows()
            for d in rows:
                print(f"{d['key']}  {d['deletedAt'][:16].replace('T', ' ')}  {d['sheet']} #{d['rowId']} {d['name']}"
                      f"{'  [picture]' if d['hasImage'] else ''}  ({d['source']})")
            print(f"{len(rows)} in recently deleted" + (" - restore with: undelete --key KEY" if rows else ""))
        else:
            issues = eng.id_check()
            for i in issues:
                print(f"  {i['sheet']:<28} {i['rows']} rows, ids up to {i['max']}"
                      + (f"; gaps: {', '.join(i['gaps'][:10])}{' ...' if len(i['gaps']) > 10 else ''}"
                         if i["gapCount"] else "")
                      + (f"; duplicates: {', '.join(map(str, i['duplicates']))}" if i["duplicates"] else "")
                      + (f"; {i['nonNumeric']} not a number" if i["nonNumeric"] else "")
                      + (f"; {i['released']} already in data/ (released)" if i["released"] else ""))
            print("ids run 1..N in every tab" if not issues else
                  "Shift them with: renumber --sheet TAB (updates parent ids, ProductContents, TCG links)")
        return
    if a.cmd in ("add-column", "add-row", "log", "delete-row", "undelete", "purge-deleted", "renumber", "move-gear"):
        eng = Engine(source="cli")
        eng.open(a.workbook)
        try:
            if a.cmd == "delete-row":
                res = eng.delete_rows(a.sheet, a.id)
                print(f"{a.sheet}: deleted {', '.join(res['deleted'])} (kept in recently deleted)"
                      + (f"; these variants now point at a deleted parent: {', '.join(res['orphans'])}"
                         if res["orphans"] else ""))
            elif a.cmd == "undelete":
                for x in eng.restore_deleted(a.key):
                    print(f"{x['sheet']}: restored #{x['id']}" + ("" if x["id"] == x["oldId"] else
                                                                    f" (#{x['oldId']} was taken)"))
            elif a.cmd == "move-gear":
                res = eng.move_gear()
                print(", ".join(f"{n} to {t}" for t, n in res["moved"].items()) or "Nothing to move")
                for line in res["left"]:
                    print(f"  ! {line}")
                if not res["moved"]:
                    return
            elif a.cmd == "purge-deleted":
                print(f"{eng.purge_deleted(a.key)['purged']} removed from recently deleted for good")
            elif a.cmd == "renumber":
                issue = next((i for i in eng.id_check() if i["sheet"] == a.sheet), None)
                if issue is None:
                    print(f"{a.sheet}: ids already run 1..N")
                    return
                if issue["released"] and not a.yes:
                    ans = input(f"{issue['released']} of the ids that change are in data/ (released to the app); "
                                "saved builds there would point at other parts. Continue? [y/N] ")
                    if ans.strip().lower() not in ("y", "yes"):
                        return
                res = eng.renumber(a.sheet)
                print(f"{a.sheet}: {res['changed']} id(s) changed"
                      + (f"; references: {', '.join(f'{k} {v}' for k, v in res['references'].items())}"
                         if res["references"] else "")
                      + (f"; updating {', '.join(res['pendingFiles'])} on save" if res["pendingFiles"] else ""))
                for k, rows in res["cleared"].items():
                    print(f"  {k}: cleared {len(rows)} link(s) to deleted rows ({', '.join(rows[:12])})")
            elif a.cmd == "add-column":
                tabs = data_sheets(eng.book) if a.all_tabs else (a.sheet or [])
                if not tabs:
                    sys.exit("Give --sheet (repeatable) or --all-tabs.")
                res = eng.add_column(tabs, a.name, a.optional, a.inherit, a.default, a.note)
                print(f"Column {res['column']} added to {', '.join(res['added'])}")
            elif a.cmd == "add-row":
                values = dict(kv.split("=", 1) for kv in a.set)
                src = a.variant_of or a.copy_of
                res = eng.add_row(a.sheet, values, src, "copy" if a.copy_of else "variant" if src else "empty")
                print(f"{a.sheet}: new row {res['id']} (sheet row {res['row']})")
            else:
                for e in eng.edit_log(a.limit, a.sheet)["entries"]:
                    what = (f"{e['field']}: {e.get('oldValue')!r} -> {e.get('newValue')!r}"
                            if e.get("action") in ("set", "auto-fill", "image", "renumber") else e.get("field") or "")
                    print(f"{e.get('at')}  {e.get('source'):<17} {e.get('action'):<10} {e.get('sheet') or ''} "
                          f"#{e.get('rowId') or ''} {what} {e.get('note') or ''}".rstrip())
                return
        except ValueError as e:
            sys.exit(str(e))
        eng.save()
        print(f"{a.workbook} saved (.bak kept); the change is in its _edit_log tab")
        return
    book = Book(a.workbook, kind_of_workbook(a.workbook))
    sheets = [a.sheet] if a.sheet else data_sheets(book)
    for sh in sheets:
        if sh not in book.wb.sheetnames or not sheet_info(sh):
            sys.exit(f"'{sh}' isn't a data tab of {a.workbook}. Tabs: {', '.join(data_sheets(book))}")

    if a.cmd == "report" and a.arena:
        for sh in sheets:
            rows = [x for _, x in book.rows(book.wb[sh]) if not is_deleted(x)]
            if rows and ARENA.fields(json_name(sh)):
                done = sum(1 for x in rows if not arena_missing(sh, x))
                print(f"\n{sh}: {done} of {len(rows)} parts have everything the arena needs")
                for c, n in ARENA.coverage(json_name(sh), rows).items():
                    print(f"  {c:18s} {n:5d} filled, {len(rows) - n:5d} to go")
    elif a.cmd == "report":
        report(book, sheets, a.all_columns, a.csv)
    elif a.cmd == "fill":
        use = {k: getattr(a, k) for k in ("parent", "siblings", "derive")}
        if not any(use.values()) and not a.arena:
            use = dict.fromkeys(use, True)
        use["arena"] = a.arena
        total = 0
        for sh in sheets:
            fills = propose_fills(book, sh, **use)
            for r, rid, f, v, src in fills:
                print(f"  {sh} #{rid}: {f} = {v!r}   ({src})")
            if not a.dry_run:
                total += apply_fills(book, sh, fills)
        if a.dry_run:
            print("\n(dry run - nothing written)")
        elif total:
            book.save()
            print(f"\n{total} cells filled, {a.workbook} saved (.bak kept)")
        else:
            print("\nNothing to fill.")
    elif a.cmd == "set":
        try:
            r = set_value(book, a.sheet, a.id, a.field, a.value)
        except ValueError as e:
            sys.exit(str(e))
        book.save()
        print(f"{a.sheet} row {r} (id {a.id}): {a.field} = {a.value}")
    elif a.cmd == "image":
        if not (a.file or a.url):
            sys.exit("Give --file or --url.")
        data = fetch_url(a.url) if a.url else open(a.file, "rb").read()
        try:
            r, full, small = set_row_image(book, a.sheet, a.id, data)
        except ValueError as e:
            sys.exit(str(e))
        book.save()
        print(f"{a.sheet} row {r} (id {a.id}): image {len(full) // 1024} KB + minified {len(small) // 1024} KB saved")
    elif a.cmd == "wiki":
        for sh in sheets:
            ids = a.ids or sorted({i for f, lst in analyze(book, sh)["fields"].items() for i in lst}, key=str)
            if ids:
                wiki_fill(a.workbook, sh, ids, a.limit)


# ── GUI ───────────────────────────────────────────────────────────────────────

def run_gui(workbook=""):
    import threading
    import time
    import tkinter as tk
    from tkinter import ttk, filedialog, messagebox
    import tk_ui

    root = tk.Tk()
    root.title("Missing data tool")
    root.geometry("1400x820")
    tk_ui.apply_theme(root)
    prefs = tk_ui.Prefs("missing_data_tool")
    eng = Engine(log=lambda m: runner.call_ui(add_log, m))
    st = {"sheet": None, "field": None, "rows": [], "row": None, "new_img": None, "editors": {},
          "sort": prefs.get("sort", "sheet"), "stop": threading.Event()}

    # ── layout ──
    tb = ttk.Frame(root, padding=(8, 6))
    tb.pack(fill=tk.X)
    ttk.Button(tb, text="Open...", command=lambda: choose_workbook()).pack(side=tk.LEFT)
    recent_btn = ttk.Menubutton(tb, text="Recent")
    recent_menu = tk.Menu(recent_btn, tearoff=False)
    recent_btn["menu"] = recent_menu
    recent_btn.pack(side=tk.LEFT, padx=4)
    save_btn = ttk.Button(tb, text="Save  (Ctrl+S)", command=lambda: do_save(), style="Accent.TButton")
    save_btn.pack(side=tk.LEFT, padx=(12, 4))
    undo_btn = ttk.Button(tb, text="Undo  (Ctrl+Z)", command=lambda: do_undo())
    undo_btn.pack(side=tk.LEFT)
    ttk.Separator(tb, orient=tk.VERTICAL).pack(side=tk.LEFT, fill=tk.Y, padx=10)
    ttk.Button(tb, text="Auto-fill...", command=lambda: autofill()).pack(side=tk.LEFT)
    ttk.Button(tb, text="Wiki: selected rows", command=lambda: wiki(True)).pack(side=tk.LEFT, padx=4)
    ttk.Button(tb, text="Wiki: all listed rows", command=lambda: wiki(False)).pack(side=tk.LEFT)
    stop_btn = ttk.Button(tb, text="Stop", command=lambda: st["stop"].set(), state="disabled")
    stop_btn.pack(side=tk.LEFT, padx=4)
    tb2 = ttk.Frame(root, padding=(8, 0, 8, 6))  # second row: structure, history, options
    tb2.pack(fill=tk.X)
    ttk.Button(tb2, text="Add column...", command=lambda: add_column_dialog()).pack(side=tk.LEFT)
    ttk.Button(tb2, text="Change log", command=lambda: log_dialog()).pack(side=tk.LEFT, padx=4)
    ttk.Button(tb2, text="Recently edited", command=lambda: recent_dialog()).pack(side=tk.LEFT)
    ttk.Button(tb2, text="Recently deleted", command=lambda: deleted_dialog()).pack(side=tk.LEFT, padx=(4, 0))
    ttk.Button(tb2, text="Export CSV...", command=lambda: export()).pack(side=tk.LEFT, padx=4)
    # Off by default (new pref key, so an old "on" doesn't carry over). Even when on, it only saves after edits
    # you made - never just because the workbook was opened.
    autosave = tk.BooleanVar(value=prefs.get("autosave_v2", False))
    ttk.Checkbutton(tb2, text="Autosave my edits every 2 min", variable=autosave,
                    command=lambda: prefs.set("autosave_v2", autosave.get())).pack(side=tk.RIGHT)
    all_cols = tk.BooleanVar(value=False)
    ttk.Checkbutton(tb2, text="Count optional columns", variable=all_cols,
                    command=lambda: reload_sheet()).pack(side=tk.RIGHT, padx=8)

    panes = ttk.PanedWindow(root, orient=tk.HORIZONTAL)
    panes.pack(fill=tk.BOTH, expand=True, padx=8)

    left = ttk.Frame(panes)
    ttk.Label(left, text="Tabs", style="Title.TLabel").pack(anchor="w")
    stree = ttk.Treeview(left, columns=("rows", "gaps"), height=9, selectmode="browse")
    for c, w, t in (("#0", 170, "tab"), ("rows", 50, "rows"), ("gaps", 60, "w/ gaps")):
        stree.heading(c, text=t)
        stree.column(c, width=w, anchor="w" if c == "#0" else "e")
    stree.pack(fill=tk.X)
    ttk.Label(left, text="Missing per field", style="Title.TLabel").pack(anchor="w", pady=(10, 0))
    ftree = ttk.Treeview(left, columns=("missing", "pct"), selectmode="browse")
    for c, w, t in (("#0", 150, "field"), ("missing", 60, "missing"), ("pct", 50, "%")):
        ftree.heading(c, text=t)
        ftree.column(c, width=w, anchor="w" if c == "#0" else "e")
    ftree.pack(fill=tk.BOTH, expand=True)
    panes.add(left, weight=1)

    mid = ttk.Frame(panes)
    bar = ttk.Frame(mid)
    bar.pack(fill=tk.X)
    filt_var = tk.StringVar()
    ttk.Label(bar, text="Search (Ctrl+F):").pack(side=tk.LEFT)
    filt = ttk.Entry(bar, textvariable=filt_var, width=28)
    filt.pack(side=tk.LEFT, padx=4)
    rows_lbl = ttk.Label(bar, text="", style="Muted.TLabel")
    rows_lbl.pack(side=tk.LEFT, padx=6)
    rowbar = ttk.Frame(mid)  # row actions on their own line: always visible, whatever the width
    rowbar.pack(fill=tk.X, pady=(4, 4))
    ttk.Button(rowbar, text="New row", command=lambda: new_row("empty")).pack(side=tk.LEFT)
    ttk.Button(rowbar, text="Duplicate as variant", command=lambda: new_row("variant")).pack(side=tk.LEFT, padx=4)
    ttk.Button(rowbar, text="Copy row", command=lambda: new_row("copy")).pack(side=tk.LEFT)
    ttk.Button(rowbar, text="Delete row(s)", command=lambda: delete_selected()).pack(side=tk.LEFT, padx=4)
    ttk.Label(rowbar, text="variant = shared fields + parent id; copy = every field", style="Muted.TLabel").pack(
        side=tk.LEFT, padx=8)
    rtree = ttk.Treeview(mid, columns=("name", "code", "edition", "n", "updated", "missing"), selectmode="extended")
    for c, w, t in (("#0", 60, "id"), ("name", 150, "name"), ("code", 80, "code"), ("edition", 170, "edition / label"),
                    ("n", 40, "gaps"), ("updated", 140, "last edited"), ("missing", 280, "missing")):
        rtree.heading(c, text=t, command=lambda c=c: sort_by(c))
        rtree.column(c, width=w, anchor="e" if c == "n" else "w")
    rsb = ttk.Scrollbar(mid, command=rtree.yview)
    rtree.configure(yscrollcommand=rsb.set)
    rsb.pack(side=tk.RIGHT, fill=tk.Y)
    rtree.pack(fill=tk.BOTH, expand=True)
    panes.add(mid, weight=4)

    right = ttk.Frame(panes, padding=(8, 0))
    sel_lbl = ttk.Label(right, text="Pick a row", style="Title.TLabel", wraplength=360)
    sel_lbl.pack(anchor="w")
    meta_lbl = ttk.Label(right, text="", style="Muted.TLabel")
    meta_lbl.pack(anchor="w")
    canvas = tk.Canvas(right, width=360, height=360, highlightthickness=0, bg=tk_ui.COLORS["bg"])
    csb = ttk.Scrollbar(right, command=canvas.yview)
    canvas.configure(yscrollcommand=csb.set)
    form = ttk.Frame(canvas)
    canvas.create_window((0, 0), window=form, anchor="nw")
    form.bind("<Configure>", lambda e: canvas.configure(scrollregion=canvas.bbox("all")))
    canvas.pack(fill=tk.X)
    eb = ttk.Frame(right)
    eb.pack(fill=tk.X, pady=4)
    ttk.Button(eb, text="Apply (Enter)", command=lambda: apply_fields(), style="Accent.TButton").pack(side=tk.LEFT)
    ttk.Button(eb, text="Next gap (Ctrl+Enter)", command=lambda: next_missing()).pack(side=tk.LEFT, padx=4)
    imgf = ttk.Frame(right)
    imgf.pack(fill=tk.X, pady=(6, 0))
    ttk.Label(imgf, text="current", style="Muted.TLabel").grid(row=0, column=0)
    ttk.Label(imgf, text="new", style="Muted.TLabel").grid(row=0, column=1)
    cur_img, new_img = ttk.Label(imgf, text="(no image)"), ttk.Label(imgf, text="")
    cur_img.grid(row=1, column=0, padx=4)
    new_img.grid(row=1, column=1, padx=4)
    ib = ttk.Frame(right)
    ib.pack(fill=tk.X, pady=4)
    for txt, how in (("File...", "file"), ("Paste", "clipboard"), ("Parent image", "parent")):
        ttk.Button(ib, text=txt, command=lambda h=how: load_img(h)).pack(side=tk.LEFT, padx=(0, 3), expand=True, fill=tk.X)
    url_var = tk.StringVar()
    ub = ttk.Frame(right)
    ub.pack(fill=tk.X)
    ttk.Entry(ub, textvariable=url_var).pack(side=tk.LEFT, fill=tk.X, expand=True)
    ttk.Button(ub, text="URL", command=lambda: load_img("url")).pack(side=tk.LEFT)
    img_btn = ttk.Button(right, text="Put image on this row", state="disabled", command=lambda: save_img())
    img_btn.pack(fill=tk.X, pady=4)
    panes.add(right, weight=2)

    logbox = tk.Text(root, height=6, state="disabled", bg="#151922", fg="#d7dce5", font=("Consolas", 9), relief="flat")
    logbox.pack(fill=tk.X, padx=8, pady=(4, 0))
    sbar, set_status = tk_ui.status_bar(root)
    sbar.pack(fill=tk.X)

    def on_busy(busy, label):
        set_status(label or None, busy)
        stop_btn.config(state="normal" if busy and "wiki" in (label or "").lower() else "disabled")
    runner = tk_ui.BackgroundRunner(root, on_busy)

    # ── helpers ──
    def add_log(msg):
        logbox.configure(state="normal")
        logbox.insert("end", str(msg) + "\n")
        logbox.see("end")
        logbox.configure(state="disabled")

    def err(e):
        add_log(f"Error: {e}")
        messagebox.showerror("Missing data tool", str(e))

    def refresh_title():
        if not eng.book:
            return
        dirty = eng.book.dirty
        root.title(f"{'* ' if dirty else ''}{os.path.basename(eng.path)} - Missing data tool")
        undo_btn.config(state="normal" if eng._undo else "disabled")
        saved = time.strftime("%H:%M:%S", time.localtime(eng.last_saved)) if eng.last_saved else "-"
        set_status(f"{'Unsaved changes' if dirty else 'All changes saved'} - last saved {saved} - "
                   f"{len(eng._undo)} undo step(s)")

    def thumb(widget, data, size=160):
        if not data:
            widget.config(image="", text="(no image)")
            widget.image = None
            return
        im = Image.open(io.BytesIO(data)).convert("RGBA")
        im.thumbnail((size, size))
        buf = io.BytesIO()
        im.save(buf, "PNG")
        ph = tk.PhotoImage(data=base64.b64encode(buf.getvalue()))
        widget.config(image=ph, text="")
        widget.image = ph

    def build_recent():
        recent_menu.delete(0, tk.END)
        for pth in prefs.get("recent", []):
            recent_menu.add_command(label=pth, command=lambda p=pth: open_workbook(p))

    # ── workbook / sheets ──
    def choose_workbook():
        pth = filedialog.askopenfilename(filetypes=[("Excel", "*.xlsx")])
        if pth:
            open_workbook(pth)

    def open_workbook(pth):
        if eng.book and eng.book.dirty and not messagebox.askyesno("Unsaved changes", "Discard unsaved changes?"):
            return
        if not os.path.exists(pth):
            err(f"{pth} not found")
            return

        def done(summary):
            prefs.add_recent(pth)
            prefs.set("last", pth)
            build_recent()
            stree.delete(*stree.get_children())
            for sh in summary["sheets"]:
                stree.insert("", "end", iid=sh["name"], text=sh["name"], values=(sh["rows"], sh["rowsWithMissing"]))
            tk_ui.stripe(stree)
            last = prefs.get("last_sheet")
            pick = last if last in stree.get_children() else (stree.get_children() or [None])[0]
            if pick:
                stree.selection_set(pick)
            add_log(f"Opened {pth}")
            refresh_title()
            if not offer_recovery(summary.get("unsavedFromLastTime") or {}):
                root.after(500, check_ids)  # after a recovery, check_ids runs once it's done
        runner.run(lambda: eng.open(pth), done, err, f"Opening {os.path.basename(pth)} ...")

    def offer_recovery(info):
        n = info.get("entries") or 0
        if not n:
            return False
        last = f" (last one {info['last'][:16].replace('T', ' ')})" if info.get("last") else ""
        ans = messagebox.askyesnocancel(
            "Recover unsaved changes?",
            f"{n} change(s) made in this workbook were never saved{last}. They are kept in a recovery file next "
            "to the workbook.\n\nYes: recover them\nNo: discard them (moved to backups/)\nCancel: ask me next time")
        if ans is None:
            return False
        if ans:
            def recovered(r):
                add_log(f"Recovered {r.get('recovered', 0)} unsaved change(s) - save to keep them")
                for f in r.get("failed") or []:
                    add_log(f"  could not replay: {f}")
                reload_sheet()
                refresh_title()
                root.after(300, check_ids)
            runner.run(eng.recover, recovered, err, "Recovering unsaved changes ...")
            return True
        eng.discard_journal()
        add_log("Discarded the unsaved changes (copy in backups/)")
        return False

    def on_sheet(_=None):
        sel = stree.selection()
        if sel:
            st["sheet"], st["field"] = sel[0], None
            prefs.set("last_sheet", sel[0])
            reload_sheet()

    def reload_sheet():
        sh = st["sheet"]
        if not (eng.book and sh):
            return

        def done(a):
            ftree.delete(*ftree.get_children())
            ftree.insert("", "end", iid="__all__", text="(all rows)", values=(a["total"], ""))
            for f in sorted(a["fields"], key=lambda f: -f["missing"]):
                if f["missing"]:
                    ftree.insert("", "end", iid=f["field"], text=f["field"] + (" *" if f["never"] else ""),
                                 values=(f["missing"], f"{100 * f['missing'] / max(1, a['total']):.0f}"))
            tk_ui.stripe(ftree)
            fill_rows()
            refresh_title()
        opt = all_cols.get()  # Tk variables are read on the UI thread, never in the worker
        runner.run(lambda: eng.analyze(sh, opt), done, err, f"Analysing {sh} ...")

    def on_field(_=None):
        sel = ftree.selection()
        st["field"] = None if not sel or sel[0] == "__all__" else sel[0]
        fill_rows()

    _debounce = {"job": None}

    def fill_rows_later(*_):
        if _debounce["job"]:
            root.after_cancel(_debounce["job"])
        _debounce["job"] = root.after(200, fill_rows)

    def fill_rows(keep=None):
        sh = st["sheet"]
        if not sh:
            return
        res = eng.rows(sh, st["field"], filt_var.get(), st["sort"], all_cols.get())
        sel_ids = keep if keep is not None else [rtree.item(i, "text") for i in rtree.selection()]
        rtree.delete(*rtree.get_children())
        st["rows"] = res["rows"]
        for i, rw in enumerate(res["rows"]):
            rtree.insert("", "end", iid=str(rw["row"]), text=str(rw["id"]),
                         values=(rw["name"], rw["code"], rw["edition"], len(rw["missing"]),
                                 rw["updatedAt"][:19].replace("T", " "), ", ".join(rw["missing"])))
        tk_ui.stripe(rtree)
        again = [i for i in rtree.get_children() if rtree.item(i, "text") in [str(x) for x in sel_ids]]
        if again:
            rtree.selection_set(again)
        rows_lbl.config(text=f"{res['total']} rows" + (f" missing {st['field']}" if st["field"] else "")
                        + f" - sorted by {st['sort']}")

    def sort_by(col):
        st["sort"] = {"updated": "updated", "n": "missing", "missing": "missing"}.get(col, "sheet")
        prefs.set("sort", st["sort"])
        fill_rows()

    # ── row editor ──
    def on_row(_=None):
        sel = rtree.selection()
        if not sel or not st["sheet"]:
            return
        rw = next((x for x in st["rows"] if str(x["row"]) == sel[0]), None)
        if not rw:
            return
        info = eng.row(st["sheet"], rw["id"])
        st["row"] = info
        sel_lbl.config(text=f"#{info['id']}  {rw['name']}")
        meta_lbl.config(text=f"{st['sheet']} - last edited: {info['updatedAt'][:19].replace('T', ' ') or 'never'}"
                             + (f" - parent #{info['parentId']}" if info["parentId"] is not None else ""))
        for w in form.winfo_children():
            w.destroy()
        st["editors"] = {}
        missing = set(info["missing"])
        custom = set(info.get("customFields", []))
        for i, f in enumerate(info["fields"]):
            v = info["values"].get(f)
            optional = f in OPTIONAL
            lbl = ttk.Label(form, text=f + ("  +" if f in custom else ""),
                            style="Muted.TLabel" if optional else "TLabel")
            if f in custom:  # added with this tool (purple header in the workbook)
                lbl.configure(foreground="#7030A0")
            lbl.grid(row=i, column=0, sticky="w", padx=(0, 6))
            var = tk.StringVar(value="" if blank(v) else str(v))
            e = tk.Entry(form, textvariable=var, width=30, relief="solid", bd=1,
                         bg=tk_ui.COLORS["warn_bg"] if f in missing else "white")
            e.grid(row=i, column=1, sticky="we", pady=1)
            e.bind("<Return>", lambda ev: apply_fields())
            e.bind("<Control-Return>", lambda ev: (apply_fields(), next_missing()))
            st["editors"][f] = (var, v)
        thumb(cur_img, base64.b64decode(info["image"]) if info["image"] else None)
        img_btn.config(state="normal" if st["new_img"] else "disabled")

    def clear_editor():
        """The open row is gone or got another id (delete, renumber, undo): never edit it under a stale id."""
        st["row"] = None
        st["editors"] = {}
        rtree.selection_remove(rtree.selection())
        sel_lbl.config(text="")
        meta_lbl.config(text="")
        for w in form.winfo_children():
            w.destroy()
        thumb(cur_img, None)

    def apply_fields():
        info = st["row"]
        if not info:
            return
        changed = {f: var.get() for f, (var, old) in st["editors"].items()
                   if var.get().strip() != ("" if blank(old) else str(old))}
        if not changed:
            return
        res = eng.set_values(st["sheet"], info["id"], changed)
        add_log(f"{st['sheet']} #{info['id']}: {res['changed']} field(s) changed")
        fill_rows(keep=[info["id"]])
        update_counts()
        on_row()
        refresh_title()

    def next_missing():
        rows = rtree.get_children()
        if not rows:
            return
        sel = rtree.selection()
        start = rows.index(sel[0]) + 1 if sel else 0
        for iid in list(rows[start:]) + list(rows[:start]):
            if int(rtree.set(iid, "n") or 0) > 0:
                rtree.selection_set(iid)
                rtree.see(iid)
                return

    def update_counts():
        a = eng.analyze(st["sheet"], all_cols.get())
        for f in a["fields"]:
            if ftree.exists(f["field"]):
                ftree.set(f["field"], "missing", f["missing"])
        if stree.exists(st["sheet"]):
            stree.set(st["sheet"], "gaps", sum(1 for x in eng._cache[st["sheet"]]["missing"].values() if x))

    # ── images ──
    def load_img(how):
        try:
            if how == "file":
                pth = filedialog.askopenfilename(filetypes=[("Images", "*.png *.jpg *.jpeg *.webp *.gif *.bmp")])
                if not pth:
                    return
                data = open(pth, "rb").read()
            elif how == "url":
                data = fetch_url(url_var.get().strip())
            elif how == "parent":
                b64 = eng.parent_image(st["sheet"], st["row"]["id"]) if st["row"] else None
                if not b64:
                    add_log("This row has no parent with an image.")
                    return
                data = base64.b64decode(b64)
            else:
                from PIL import ImageGrab
                clip = ImageGrab.grabclipboard()
                if clip is None:
                    add_log("No image on the clipboard (copy the image itself).")
                    return
                if isinstance(clip, list):
                    data = open(clip[0], "rb").read()
                else:
                    buf = io.BytesIO()
                    clip.save(buf, "PNG")
                    data = buf.getvalue()
            full, _ = normalize_image(data)
        except Exception as e:
            err(f"Couldn't load that image: {e}")
            return
        st["new_img"] = data
        thumb(new_img, full)
        img_btn.config(state="normal" if st["row"] else "disabled")

    def save_img():
        if not (st["row"] and st["new_img"]):
            return
        eng.set_image(st["sheet"], st["row"]["id"], st["new_img"])
        add_log(f"Image put on {st['sheet']} #{st['row']['id']} (save to keep it)")
        st["new_img"] = None
        thumb(new_img, None)
        fill_rows(keep=[st["row"]["id"]])
        update_counts()
        on_row()
        refresh_title()

    # ── actions ──
    def do_save():
        if eng.book and eng.book.dirty:
            runner.run(eng.save, lambda r: (add_log("Saved (.bak kept)."), refresh_title()), err, "Saving ...")

    def do_undo():
        if not eng.book:
            return
        res = eng.undo()
        if res["undone"]:
            add_log(f"Undid: {res['undone']}")
            clear_editor()
            refresh_tabs()
            reload_sheet()
        refresh_title()

    # ── delete rows, recently deleted, id check ──
    def delete_selected():
        sh = st["sheet"]
        ids = [rtree.item(i, "text") for i in rtree.selection()]
        if not (sh and ids):
            add_log("Select the row(s) to delete first.")
            return
        names = ", ".join(f"#{i}" for i in ids[:8]) + (" ..." if len(ids) > 8 else "")
        if not messagebox.askyesno("Delete rows", f"Delete {len(ids)} row(s) from {sh} ({names})?\n\n"
                                   "The rows below move up together with their pictures. Deleted rows stay in "
                                   "Recently deleted until you empty it, and Undo brings them back."):
            return
        try:
            res = eng.delete_rows(sh, ids)
        except ValueError as e:
            err(e)
            return
        add_log(f"{sh}: deleted {', '.join('#' + i for i in res['deleted'])} (in Recently deleted) - save to keep")
        if res["orphans"]:
            add_log(f"  these variants now point at a deleted parent: {', '.join(res['orphans'])}")
        clear_editor()
        refresh_tabs()
        reload_sheet()
        check_ids()

    def deleted_dialog():
        if not eng.book:
            return
        win = tk.Toplevel(root)
        win.title("Recently deleted")
        win.geometry("760x420")
        tv = ttk.Treeview(win, columns=("sheet", "name", "when", "pic"), selectmode="extended")
        for c, w, t in (("#0", 70, "id"), ("sheet", 180, "tab"), ("name", 200, "name"), ("when", 150, "deleted"),
                        ("pic", 60, "picture")):
            tv.heading(c, text=t)
            tv.column(c, width=w)
        tv.pack(fill=tk.BOTH, expand=True)

        def fill():
            tv.delete(*tv.get_children())
            for d in eng.deleted_rows():
                tv.insert("", "end", iid=d["key"], text=d["rowId"],
                          values=(d["sheet"], d["name"], d["deletedAt"][:16].replace("T", " "),
                                  "yes" if d["hasImage"] else ""))
            tk_ui.stripe(tv)

        def after():
            fill()
            clear_editor()
            refresh_tabs()
            reload_sheet()
            refresh_title()

        def restore():
            keys = list(tv.selection())
            if not keys:
                return
            try:
                for x in eng.restore_deleted(keys):
                    add_log(f"{x['sheet']}: restored #{x['id']}" + ("" if x["id"] == x["oldId"]
                                                                    else f" (#{x['oldId']} was taken)"))
            except ValueError as e:
                err(e)
            after()
            check_ids()

        def purge(all_rows=False):
            keys = None if all_rows else list(tv.selection())
            if not all_rows and not keys:
                return
            n = len(tv.get_children()) if all_rows else len(keys)
            if messagebox.askyesno("Recently deleted", f"Remove {n} row(s) for good (with their pictures)?",
                                   parent=win):
                add_log(f"{eng.purge_deleted(keys)['purged']} removed from Recently deleted - save to keep")
                after()

        b = ttk.Frame(win)
        b.pack(fill=tk.X, padx=6, pady=6)
        ttk.Button(b, text="Restore selected", command=restore, style="Accent.TButton").pack(side=tk.LEFT)
        ttk.Button(b, text="Delete selected for good", command=lambda: purge(False)).pack(side=tk.LEFT, padx=6)
        ttk.Button(b, text="Empty", command=lambda: purge(True)).pack(side=tk.LEFT)
        ttk.Label(b, text="Restored rows go to the end of their tab, with their old id when it's free.",
                  style="Muted.TLabel").pack(side=tk.RIGHT)
        fill()

    def check_ids():
        """Asks once per tab (until its ids change again) when ids don't run 1..N."""
        if not eng.book:
            return
        snoozed = st.setdefault("id_snooze", set())
        for i in eng.id_check():
            if (i["sheet"], i["fingerprint"]) in snoozed:
                continue
            if i["nonNumeric"]:
                add_log(f"{i['sheet']}: {i['nonNumeric']} id(s) aren't numbers - fix them to renumber this tab")
                snoozed.add((i["sheet"], i["fingerprint"]))
                continue
            what = []
            if i["gapCount"]:
                what.append(f"missing {i['gapCount']} id(s): {', '.join(i['gaps'][:8])}"
                            f"{' ...' if len(i['gaps']) > 8 else ''}")
            if i["duplicates"]:
                what.append(f"duplicated: {', '.join(map(str, i['duplicates'][:8]))}")
            warn = (f"\n\n{i['released']} of the ids that would change are already in data/ (released to the "
                    "app): saved builds there would point at other parts." if i["released"] else "")
            if messagebox.askyesno(
                    "Ids aren't serial",
                    f"{i['sheet']}: {i['rows']} rows, ids up to {i['max']} ({'; '.join(what)}).\n\n"
                    f"Shift them to 1..{i['rows']}? Their order stays the same; parent ids, ProductContents and "
                    f"TCG card links are updated too (other workbooks when you save).{warn}"):
                try:
                    res = eng.renumber(i["sheet"])
                except ValueError as e:
                    err(e)
                    continue
                add_log(f"{i['sheet']}: {res['changed']} id(s) shifted"
                        + (f"; {', '.join(f'{k} {v}' for k, v in res['references'].items())}"
                           if res["references"] else "")
                        + (f"; {', '.join(res['pendingFiles'])} updated on save" if res["pendingFiles"] else "")
                        + " - save to keep")
                for k, rows in res["cleared"].items():
                    add_log(f"  {k}: cleared {len(rows)} link(s) to deleted rows ({', '.join(rows[:12])})")
                clear_editor()
                reload_sheet()
                refresh_title()
            else:
                snoozed.add((i["sheet"], i["fingerprint"]))

    def autofill():
        sh = st["sheet"]
        if not sh:
            return
        props = eng.proposals(sh)
        if not props:
            messagebox.showinfo("Auto-fill", "Nothing can be filled automatically in this tab.")
            return
        win = tk.Toplevel(root)
        win.title(f"Auto-fill {sh}: {len(props)} proposed values")
        win.geometry("900x520")
        flt = ttk.Frame(win, padding=6)
        flt.pack(fill=tk.X)
        srcs = sorted({p["source"].split(":")[0].split(" #")[0] for p in props})
        use = {s: tk.BooleanVar(value=True) for s in srcs}
        tv = ttk.Treeview(win, columns=("field", "value", "source"), selectmode="extended")
        for c, w, t in (("#0", 70, "id"), ("field", 130, "field"), ("value", 220, "new value"), ("source", 380, "from")):
            tv.heading(c, text=t)
            tv.column(c, width=w)

        def fill_tv():
            tv.delete(*tv.get_children())
            for i, p in enumerate(props):
                if use[p["source"].split(":")[0].split(" #")[0]].get():
                    tv.insert("", "end", iid=str(i), text=str(p["id"]), values=(p["field"], p["value"], p["source"]))
            tk_ui.stripe(tv)
            tv.selection_set(tv.get_children())
        for s_ in srcs:
            ttk.Checkbutton(flt, text=s_, variable=use[s_], command=fill_tv).pack(side=tk.LEFT, padx=4)
        tv.pack(fill=tk.BOTH, expand=True)
        fill_tv()

        def apply():
            res = eng.apply(sh, [props[int(i)] for i in tv.selection()])
            add_log(f"Auto-fill: {res['filled']} cells in {res['rows']} rows (undo with Ctrl+Z; save to keep)")
            win.destroy()
            reload_sheet()
            refresh_title()
        b = ttk.Frame(win, padding=6)
        b.pack(fill=tk.X)
        ttk.Label(b, text="Everything listed is selected - Ctrl/Shift-click to deselect.", style="Muted.TLabel").pack(side=tk.LEFT)
        ttk.Button(b, text="Apply selected", command=apply, style="Accent.TButton").pack(side=tk.RIGHT)

    def wiki(selected_only):
        sh = st["sheet"]
        if not sh:
            return
        if selected_only:
            ids = [rtree.item(i, "text") for i in rtree.selection()]
        else:
            ids = [str(r["id"]) for r in st["rows"]]
        if not ids:
            add_log("Select rows first.")
            return
        if not selected_only and not messagebox.askyesno(
                "Fill from wiki", f"Re-read the wiki pages of {len(ids)} rows? Requests stay one at a time "
                                  "(safe for your IP), so this can take a while."):
            return
        st["stop"].clear()
        runner.run(lambda: eng.wiki(sh, ids, stop_event=st["stop"]),
                   lambda r: (add_log(f"Wiki fill done ({r['pages']} pages)."), open_workbook_after_wiki()),
                   err, f"Wiki fill: {len(ids)} rows ...")

    def open_workbook_after_wiki():
        on_sheet()
        refresh_title()

    def recent_dialog():
        if not eng.book:
            return
        win = tk.Toplevel(root)
        win.title("Recently edited")
        win.geometry("640x420")
        tv = ttk.Treeview(win, columns=("sheet", "name", "when"))
        for c, w, t in (("#0", 60, "id"), ("sheet", 180, "tab"), ("name", 180, "name"), ("when", 170, "last edited")):
            tv.heading(c, text=t)
            tv.column(c, width=w)
        for i, e in enumerate(eng.recent_edits(100)):
            tv.insert("", "end", iid=str(i), text=str(e["id"]), values=(e["sheet"], e["name"], e["updatedAt"][:19].replace("T", " ")))
        tk_ui.stripe(tv)
        tv.pack(fill=tk.BOTH, expand=True)

        def go(_=None):
            sel = tv.selection()
            if not sel:
                return
            sheet, rid = tv.set(sel[0], "sheet"), tv.item(sel[0], "text")
            stree.selection_set(sheet)
            root.after(300, lambda: [rtree.selection_set(i) or rtree.see(i)
                                     for i in rtree.get_children() if rtree.item(i, "text") == rid])
            win.destroy()
        tv.bind("<Double-1>", go)
        ttk.Label(win, text="Double-click to jump to the row.", style="Muted.TLabel").pack(anchor="w", padx=6, pady=4)

    # ── structure: rows / columns, and the change log ──
    def refresh_tabs():
        summary = eng.summary()
        for sh in summary["sheets"]:
            if stree.exists(sh["name"]):
                stree.item(sh["name"], values=(sh["rows"], sh["rowsWithMissing"]))

    def new_row(mode):
        sh = st["sheet"]
        if not sh:
            return
        src = None
        if mode != "empty":
            if not st["row"]:
                add_log("Pick the row to copy first.")
                return
            src = st["row"]["id"]
        values = None
        if mode == "empty":
            from tkinter import simpledialog
            name = simpledialog.askstring("New row", f"Name of the new row in {sh} (you can fill the rest after):",
                                          parent=root)
            if name is None:
                return
            values = {"name": name} if name.strip() and "name" in eng.book.headers(eng.book.wb[sh]) else None
        try:
            res = eng.add_row(sh, values, src, mode)
        except ValueError as e:
            err(e)
            return
        add_log(f"{sh}: new row #{res['id']} ({mode}{f' of #{src}' if src is not None else ''}) - save to keep")
        root.after(600, check_ids)
        refresh_tabs()
        reload_sheet()
        root.after(400, lambda: [rtree.selection_set(i) or rtree.see(i)
                                 for i in rtree.get_children() if rtree.item(i, "text") == str(res["id"])])

    def add_column_dialog():
        if not eng.book or not st["sheet"]:
            return
        win = tk.Toplevel(root)
        win.title("Add a column")
        win.transient(root)
        f = ttk.Frame(win, padding=12)
        f.pack(fill=tk.BOTH, expand=True)
        name_v, default_v, note_v = tk.StringVar(), tk.StringVar(), tk.StringVar()
        scope_v = tk.StringVar(value="this")
        opt_v, inh_v = tk.BooleanVar(value=False), tk.BooleanVar(value=True)
        ttk.Label(f, text="Column name (letters, digits, _), e.g. tipShape").grid(row=0, column=0, columnspan=2, sticky="w")
        ent = ttk.Entry(f, textvariable=name_v, width=34)
        ent.grid(row=1, column=0, columnspan=2, sticky="we", pady=(0, 8))
        ttk.Radiobutton(f, text=f"This tab ({st['sheet']})", variable=scope_v, value="this").grid(row=2, column=0, columnspan=2, sticky="w")
        ttk.Radiobutton(f, text="Every data tab in this workbook", variable=scope_v, value="all").grid(row=3, column=0, columnspan=2, sticky="w")
        ttk.Checkbutton(f, text="Variants copy it from their parent (auto-fill)", variable=inh_v).grid(row=4, column=0, columnspan=2, sticky="w", pady=(8, 0))
        ttk.Checkbutton(f, text="Optional (don't report it as missing)", variable=opt_v).grid(row=5, column=0, columnspan=2, sticky="w")
        ttk.Label(f, text="Value for every existing row (optional)").grid(row=6, column=0, sticky="w", pady=(8, 0))
        ttk.Entry(f, textvariable=default_v).grid(row=7, column=0, columnspan=2, sticky="we")
        ttk.Label(f, text="Note (what it's for)").grid(row=8, column=0, sticky="w", pady=(8, 0))
        ttk.Entry(f, textvariable=note_v).grid(row=9, column=0, columnspan=2, sticky="we")
        ttk.Label(f, text="Added after the last column (purple header), listed in the _columns tab.\n"
                          "The packager puts it into the JSON; the app ignores fields it doesn't know.",
                  style="Muted.TLabel").grid(row=10, column=0, columnspan=2, sticky="w", pady=(8, 0))

        def ok():
            tabs = data_sheets(eng.book) if scope_v.get() == "all" else [st["sheet"]]
            try:
                res = eng.add_column(tabs, name_v.get(), opt_v.get(), inh_v.get(), default_v.get() or None,
                                     note_v.get())
            except ValueError as e:
                messagebox.showerror("Add a column", str(e), parent=win)
                return
            add_log(f"Column {res['column']} added to {len(res['added'])} tab(s) - save to keep (Ctrl+Z undoes)")
            win.destroy()
            reload_sheet()
            refresh_title()
        b = ttk.Frame(f)
        b.grid(row=11, column=0, columnspan=2, sticky="e", pady=(12, 0))
        ttk.Button(b, text="Cancel", command=win.destroy).pack(side=tk.RIGHT)
        ttk.Button(b, text="Add column", command=ok, style="Accent.TButton").pack(side=tk.RIGHT, padx=6)
        ent.focus_set()
        win.bind("<Return>", lambda e: ok())

    def log_dialog():
        if not eng.book:
            return
        win = tk.Toplevel(root)
        win.title("Change log - everything changed with the missing data tool")
        win.geometry("1100x520")
        top = ttk.Frame(win, padding=6)
        top.pack(fill=tk.X)
        q_v, this_v = tk.StringVar(), tk.BooleanVar(value=False)
        ttk.Label(top, text="Search:").pack(side=tk.LEFT)
        ttk.Entry(top, textvariable=q_v, width=30).pack(side=tk.LEFT, padx=4)
        ttk.Checkbutton(top, text="This tab only", variable=this_v, command=lambda: fill()).pack(side=tk.LEFT, padx=8)
        count = ttk.Label(top, text="", style="Muted.TLabel")
        count.pack(side=tk.RIGHT)
        cols = ("source", "action", "sheet", "rowId", "field", "oldValue", "newValue", "note")
        tv = ttk.Treeview(win, columns=cols)
        for c, w, t in (("#0", 150, "when"), ("source", 110, "tool"), ("action", 80, "action"), ("sheet", 140, "tab"),
                        ("rowId", 55, "id"), ("field", 110, "field"), ("oldValue", 120, "old"),
                        ("newValue", 120, "new"), ("note", 200, "note")):
            tv.heading(c, text=t)
            tv.column(c, width=w)
        sb = ttk.Scrollbar(win, command=tv.yview)
        tv.configure(yscrollcommand=sb.set)
        sb.pack(side=tk.RIGHT, fill=tk.Y)
        tv.pack(fill=tk.BOTH, expand=True)

        def fill(*_):
            res = eng.edit_log(1000, st["sheet"] if this_v.get() else None, None, q_v.get())
            tv.delete(*tv.get_children())
            for i, e in enumerate(res["entries"]):
                tv.insert("", "end", iid=str(i), text=str(e.get("at") or "")[:19].replace("T", " "),
                          values=tuple("" if e.get(c) is None else e.get(c) for c in cols))
            tk_ui.stripe(tv)
            count.config(text=f"{res['total']} change(s)" + (" - showing the newest 1000" if res["total"] > 1000 else ""))
        q_v.trace_add("write", fill)

        def go(_=None):
            sel = tv.selection()
            if not sel:
                return
            sheet, rid = tv.set(sel[0], "sheet"), tv.set(sel[0], "rowId")
            if not stree.exists(sheet):
                return
            stree.selection_set(sheet)
            root.after(300, lambda: [rtree.selection_set(i) or rtree.see(i)
                                     for i in rtree.get_children() if rtree.item(i, "text") == rid])
        tv.bind("<Double-1>", go)
        ttk.Label(win, text="Kept in the workbook's _edit_log tab; the packager exports it to data/_edit_log.json. "
                            "Double-click to jump to the row.", style="Muted.TLabel").pack(anchor="w", padx=6, pady=4)
        fill()

    def export():
        if not eng.book:
            return
        pth = filedialog.asksaveasfilename(defaultextension=".csv", filetypes=[("CSV", "*.csv")])
        if pth:
            report(eng.book, None, all_cols.get(), pth, out=add_log)

    def tick_autosave():
        if autosave.get() and eng.book and eng.book.dirty and eng._undo and not runner.busy:
            runner.run(eng.save, lambda r: (add_log("Autosaved."), refresh_title()), err, "Autosaving ...")
        root.after(120000, tick_autosave)

    def on_close():
        if eng.book and eng.book.dirty:
            ans = messagebox.askyesnocancel("Unsaved changes", "Save changes before closing?")
            if ans is None:
                return
            if ans:
                eng.save()
        root.destroy()

    stree.bind("<<TreeviewSelect>>", on_sheet)
    ftree.bind("<<TreeviewSelect>>", on_field)
    rtree.bind("<<TreeviewSelect>>", on_row)
    filt_var.trace_add("write", fill_rows_later)
    root.bind("<Control-s>", lambda e: do_save())
    root.bind("<Control-z>", lambda e: do_undo())
    root.bind("<Control-f>", lambda e: filt.focus_set())
    root.protocol("WM_DELETE_WINDOW", on_close)
    build_recent()
    root.after(120000, tick_autosave)
    start = workbook or prefs.get("last")
    if start and os.path.exists(start):
        root.after(150, lambda: open_workbook(start))
    root.mainloop()


if __name__ == "__main__":
    if len(sys.argv) > 1:
        run_cli(sys.argv[1:])
    else:
        try:
            run_gui()
        except ImportError:
            print("tkinter not available - use the command line: python missing_data_tool.py --help")
            sys.exit(1)
