"""
Reading a blader's (character's) wiki page for fandom_scraper.py: which pictures it has, which beys are theirs, and
sorting a picture into a full-body drawing and / or a head-and-shoulders portrait. No network and no workbook here.
"""
import io
import re

import mwparserfromhell
from PIL import Image, ImageChops, ImageFilter

FILE_RE = re.compile(r"(?:(?:File|Image):)?\s*([^\[\]|{}\n<>=#]+?\.(?:png|jpe?g|gif|webp))\b", re.I)
IMAGE_KEY_RE = re.compile(r"(?i)^image\s*(\d*)$")
NOT_THEIRS_RE = re.compile(r"(?i)generic|borrow|replica|\bfake\b|given to|stolen|temporar")


def _infobox(wikitext):
    """{field: raw wikitext} of the character infobox."""
    code = mwparserfromhell.parse(re.sub(r"<!--.*?-->", "", wikitext or "", flags=re.S))
    for t in code.filter_templates(recursive=False):
        if re.search(r"character.*infobox|infobox.*character", str(t.name), re.I):
            return {str(p.name).strip(): str(p.value).strip() for p in t.params if p.showkey}
    return {}


def is_blader_page(wikitext):
    return bool(_infobox(wikitext))


def pictures(wikitext):
    """[(file, label)] of the infobox, anime / game pictures first and manga ones last. Both layouts are read:
    Image1 + Image1Label, and a <gallery> with 'file|caption' lines."""
    box = {k.lower().replace(" ", ""): v for k, v in _infobox(wikitext).items()}
    out = []
    for key, value in box.items():
        m = IMAGE_KEY_RE.match(key)
        if not m:
            continue
        label = box.get(f"image{m.group(1)}label") or box.get(f"imagelabel{m.group(1)}") or ""
        for line in value.splitlines():
            f = FILE_RE.search(line)
            if f:
                cap = line.split("|", 1)[1].strip() if "|" in line and "[[" not in line else label
                out.append((f.group(1).strip(), cap))
    return sorted(out, key=lambda p: "manga" in f"{p[0]} {p[1]}".lower())  # stable: page order otherwise


def own_beys(wikitext):
    """[(wiki page, shown name)] of the beys that are the blader's own: 'DranSword 3-60F' / 'Sword Dran 3-60F'.
    Generic, replica and borrowed beys are left out (a heading or a note after the bey says so)."""
    raw = next((v for k, v in _infobox(wikitext).items() if k.strip().lower() in ("beyblade", "beyblades")), "")
    raw = re.sub(r"<ref[^>]*/>|<ref.*?</ref>", "", raw, flags=re.S)
    out, theirs = [], True
    for piece in re.split(r"<br\s*/?>|\n", raw):
        link = re.search(r"\[\[([^\]|#]+)[^\]|]*(?:\|([^\]]*))?\]\]", piece)
        before = piece[:link.start()] if link else piece
        if re.search(r"'''[^']+", before):  # a heading: "Primary Beys:", "Generic/Borrowed Beys:"
            theirs = not NOT_THEIRS_RE.search(before)
        if link and theirs and not NOT_THEIRS_RE.search(piece[link.end():]):
            page = link.group(1).strip()
            out.append((page, re.sub(r"'{2,}", "", link.group(2) or page).strip()))
    return list(dict.fromkeys(out))


def bey_name_candidates(page, shown):
    """Blade names a bey link can mean, longest first: 'Savage Bear 5-60F' -> 'Savage Bear 5-60F', 'Savage Bear',
    'Savage'. The page name comes first (the Takara Tomy name the catalog mostly uses)."""
    out = []
    for text in (page, shown):
        words = text.split()
        out += [" ".join(words[:n]) for n in range(len(words), 0, -1)]
    return list(dict.fromkeys(out))


# ── pictures ──────────────────────────────────────────────────────────────────

def _figure_mask(im):
    """White where the character is, for a cut-out drawing (transparent, or plain white around it). None for a
    screenshot or a manga panel."""
    w, h = im.size
    alpha = im.getchannel("A")
    if sum(alpha.histogram()[:10]) > w * h * 0.12:
        return alpha.point(lambda v: 255 if v > 40 else 0)
    r, g, b = im.convert("RGB").split()
    dark = ImageChops.darker(ImageChops.darker(r, g), b)
    edge = [dark.getpixel((x, y)) for x in range(0, w, max(1, w // 40)) for y in (0, h - 1)]
    edge += [dark.getpixel((x, y)) for y in range(0, h, max(1, h // 40)) for x in (0, w - 1)]
    if sum(v >= 245 for v in edge) < len(edge) * 0.85:
        return None
    return dark.point(lambda v: 0 if v >= 245 else 255).filter(ImageFilter.MaxFilter(5)).filter(ImageFilter.MinFilter(5))


def _head_square(mask):
    """(left, top, right, bottom) around the head: the first solid blob from the top of the figure that's big
    enough. Raised arms, horns and hair spikes are thinner than that, so they're passed over."""
    left, top, right, bottom = mask.getbbox()
    k = 200 / (bottom - top)
    fig = mask.crop((left, top, right, bottom)).resize((max(1, round((right - left) * k)), 200))
    fig = fig.point(lambda v: 255 if v > 127 else 0)
    pad = Image.new("L", (fig.width + 60, 260))
    pad.paste(fig, (30, 30))
    for r in (16, 14, 12, 10, 8):
        solid = pad.filter(ImageFilter.BoxBlur(r))
        for y in range(30 + r // 2, 110):
            row = solid.crop((0, y, solid.width, y + 1)).tobytes()
            best = max(row)
            if best >= 219:
                xs = [i for i, v in enumerate(row) if v >= best - 4]
                cx, cy, half = left + (sum(xs) / len(xs) - 30) / k, top + (y - 24) / k, max(38, r * 2.6) / k
                return cx - half, cy - half, cx + half, cy + half
    return None


def split_picture(data, crop=None):
    """One wiki picture -> (full-body picture or None, portrait), as PIL images.
    A cut-out drawing of the whole character is the full-body picture and its head becomes the portrait. A
    screenshot, a manga panel or a waist-up drawing is only a portrait, as it is.
    crop: [centre x, centre y, size] as fractions of the width, height and width, for a head the crop misses."""
    im = Image.open(io.BytesIO(data))
    im.seek(0)
    im = im.convert("RGBA")
    mask = _figure_mask(im)
    box = mask.getbbox() if mask else None
    if not box or box[3] - box[1] < 60:
        return None, im
    if box[3] >= im.height - 2:  # reaches the bottom edge: feet do so narrowly, a cut-off body over a wide line
        line = mask.crop((box[0], im.height - 3, box[2], im.height - 2)).tobytes()
        if sum(v > 127 for v in line) > 0.42 * (box[2] - box[0]):
            return None, im
    if crop:
        cx, cy, half = crop[0] * im.width, crop[1] * im.height, crop[2] * im.width / 2
        square = cx - half, cy - half, cx + half, cy + half
    else:
        square = _head_square(mask)
    if not square:
        return im, im
    x0, y0, x1, y1 = (round(v) for v in square)
    clear = im.getchannel("A").getextrema()[0] < 255
    head = Image.new("RGBA", (x1 - x0, y1 - y0), (255, 255, 255, 0 if clear else 255))
    head.paste(im, (-x0, -y0))
    return im, head
