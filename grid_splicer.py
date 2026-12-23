#!/usr/bin/env python3
"""
Grid Splicer - split a sprite sheet laid out on an even grid into separate PNGs.

Requirements:  pip install pillow
Run:           python grid_splicer.py  [optional: path/to/sheet.png]

How it works
  1. Open a sheet (PNG with transparency is preserved; JPG/white also works).
  2. Set Rows / Columns (the sheets made for you use 1 row x 2 columns).
  3. The red lines on the preview show where the cuts will be.
  4. Optional: "Trim empty space" crops each cell to its visible pixels
     (transparent or pure-white margins are removed).
  5. Click "Export cells..." and pick a folder. Files are named
     <sheet>_r1c1.png, <sheet>_r1c2.png, ... or with your own names if you
     type them in the "Names" box (comma separated, left-to-right, top-to-bottom).
"""
import os
import sys
import tkinter as tk
from tkinter import filedialog, messagebox

from PIL import Image, ImageTk, ImageChops

PREVIEW_MAX = 760  # longest side of the preview, in pixels


def checkerboard(w, h, size=12):
    """Checkerboard so transparency is visible in the preview."""
    bg = Image.new("RGB", (w, h), (235, 235, 235))
    tile = Image.new("RGB", (size, size), (205, 205, 205))
    for y in range(0, h, size):
        for x in range((y // size) % 2 * size, w, size * 2):
            bg.paste(tile, (x, y))
    return bg


def trim(img):
    """Crop to visible content: uses alpha if present, otherwise non-white pixels."""
    if img.mode == "RGBA":
        box = img.getchannel("A").point(lambda v: 255 if v > 8 else 0).getbbox()
    else:
        rgb = img.convert("RGB")
        diff = ImageChops.difference(rgb, Image.new("RGB", rgb.size, (255, 255, 255)))
        box = diff.convert("L").point(lambda v: 255 if v > 10 else 0).getbbox()
    return img.crop(box) if box else img


class Splicer(tk.Tk):
    def __init__(self, path=None):
        super().__init__()
        self.title("Grid Splicer")
        self.img = None
        self.path = None
        self.scale = 1.0

        bar = tk.Frame(self, padx=8, pady=6)
        bar.pack(fill="x")
        tk.Button(bar, text="Open sheet...", command=self.open).pack(side="left")

        self.rows = tk.IntVar(value=1)
        self.cols = tk.IntVar(value=2)
        self.margin = tk.IntVar(value=0)
        self.trim = tk.BooleanVar(value=False)
        for label, var, lo, hi in (("Rows", self.rows, 1, 50),
                                   ("Columns", self.cols, 1, 50),
                                   ("Inset px", self.margin, 0, 500)):
            tk.Label(bar, text="  " + label).pack(side="left")
            tk.Spinbox(bar, from_=lo, to=hi, width=4, textvariable=var,
                       command=self.redraw).pack(side="left")
        tk.Checkbutton(bar, text="Trim empty space", variable=self.trim).pack(side="left", padx=8)
        tk.Button(bar, text="Export cells...", command=self.export).pack(side="right")

        nbar = tk.Frame(self, padx=8)
        nbar.pack(fill="x")
        tk.Label(nbar, text="Names (optional, comma separated):").pack(side="left")
        self.names = tk.Entry(nbar)
        self.names.pack(side="left", fill="x", expand=True, padx=4)

        self.canvas = tk.Canvas(self, width=PREVIEW_MAX, height=420, bg="#888")
        self.canvas.pack(padx=8, pady=8)
        self.status = tk.Label(self, text="Open a sprite sheet to begin.", anchor="w", padx=8)
        self.status.pack(fill="x", pady=(0, 6))

        for v in (self.rows, self.cols, self.margin):
            v.trace_add("write", lambda *_: self.redraw())
        if path:
            self.load(path)

    # ---------- loading / preview ----------
    def open(self):
        p = filedialog.askopenfilename(filetypes=[("Images", "*.png *.webp *.jpg *.jpeg *.bmp"),
                                                  ("All files", "*.*")])
        if p:
            self.load(p)

    def load(self, p):
        try:
            img = Image.open(p)
            img.load()
        except Exception as e:
            messagebox.showerror("Could not open", str(e))
            return
        self.img = img.convert("RGBA") if "A" in img.getbands() or img.mode == "P" else img.convert("RGB")
        self.path = p
        self.redraw()

    def cells(self):
        """Yield (row, col, box) for every grid cell in full-resolution pixels."""
        W, H = self.img.size
        try:
            r, c, m = max(1, self.rows.get()), max(1, self.cols.get()), max(0, self.margin.get())
        except tk.TclError:
            return
        for i in range(r):
            for j in range(c):
                x0, x1 = round(j * W / c), round((j + 1) * W / c)
                y0, y1 = round(i * H / r), round((i + 1) * H / r)
                yield i, j, (x0 + m, y0 + m, max(x0 + m + 1, x1 - m), max(y0 + m + 1, y1 - m))

    def redraw(self):
        if self.img is None:
            return
        W, H = self.img.size
        self.scale = min(1.0, PREVIEW_MAX / max(W, H))
        pw, ph = max(1, int(W * self.scale)), max(1, int(H * self.scale))
        prev = checkerboard(pw, ph)
        small = self.img.resize((pw, ph), Image.LANCZOS)
        if small.mode == "RGBA":
            prev.paste(small, (0, 0), small)
        else:
            prev.paste(small, (0, 0))
        self.tkimg = ImageTk.PhotoImage(prev)
        self.canvas.config(width=pw, height=ph)
        self.canvas.delete("all")
        self.canvas.create_image(0, 0, anchor="nw", image=self.tkimg)
        n = 0
        for i, j, (x0, y0, x1, y1) in self.cells():
            s = self.scale
            self.canvas.create_rectangle(x0 * s, y0 * s, x1 * s, y1 * s, outline="red", width=2)
            self.canvas.create_text(x0 * s + 6, y0 * s + 6, anchor="nw", fill="red",
                                    text=f"r{i+1}c{j+1}", font=("TkDefaultFont", 10, "bold"))
            n += 1
        self.status.config(text=f"{os.path.basename(self.path)}  -  {W}x{H}px  -  {n} cells")

    # ---------- export ----------
    def export(self):
        if self.img is None:
            messagebox.showinfo("Nothing to export", "Open a sprite sheet first.")
            return
        out = filedialog.askdirectory(title="Choose output folder")
        if not out:
            return
        names = [s.strip() for s in self.names.get().split(",") if s.strip()]
        base = os.path.splitext(os.path.basename(self.path))[0]
        written = []
        for k, (i, j, box) in enumerate(self.cells()):
            cell = self.img.crop(box)
            if self.trim.get():
                cell = trim(cell)
            name = names[k] if k < len(names) else f"{base}_r{i+1}c{j+1}"
            safe = "".join(ch for ch in name if ch.isalnum() or ch in " ._-").strip() or f"cell{k+1}"
            fp = os.path.join(out, safe + ".png")
            cell.save(fp)
            written.append(os.path.basename(fp))
        messagebox.showinfo("Done", f"Saved {len(written)} file(s) to:\n{out}\n\n" + "\n".join(written))


if __name__ == "__main__":
    Splicer(sys.argv[1] if len(sys.argv) > 1 else None).mainloop()