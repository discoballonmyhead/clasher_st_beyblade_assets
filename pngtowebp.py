
import tkinter as tk
from tkinter import filedialog, messagebox, ttk
from PIL import Image
import resvg_py
import io
import os


class ImageToWebPConverter:

    def __init__(self, root):
        self.root = root
        self.root.title("PNG / SVG to WebP Converter")
        self.root.geometry("560x560")
        self.root.resizable(False, False)

        self.image_path = None
        self.output_folder = None

        self.original_width = 0
        self.original_height = 0
        self.updating_dimensions = False

        self.create_ui()

    def create_ui(self):

        main = ttk.Frame(self.root, padding=20)
        main.pack(fill="both", expand=True)

        ttk.Label(
            main,
            text="Image to WebP Converter",
            font=("Arial", 19, "bold")
        ).pack(pady=(0, 20))

        # Source image
        file_frame = ttk.LabelFrame(
            main, text="Source Image", padding=12
        )
        file_frame.pack(fill="x", pady=5)

        self.file_label = ttk.Label(
            file_frame,
            text="No image selected",
            wraplength=360
        )
        self.file_label.pack(
            side="left", fill="x", expand=True
        )

        ttk.Button(
            file_frame,
            text="Browse",
            command=self.select_image
        ).pack(side="right")

        # Dimensions
        dimension_frame = ttk.LabelFrame(
            main,
            text="Output Dimensions (Pixels)",
            padding=12
        )
        dimension_frame.pack(fill="x", pady=10)

        row = ttk.Frame(dimension_frame)
        row.pack(fill="x")

        ttk.Label(row, text="Width:").pack(side="left")

        self.width_entry = ttk.Entry(row, width=12)
        self.width_entry.pack(side="left", padx=8)

        ttk.Label(row, text="Height:").pack(
            side="left", padx=(15, 0)
        )

        self.height_entry = ttk.Entry(row, width=12)
        self.height_entry.pack(side="left", padx=8)

        # Aspect ratio
        self.keep_ratio = tk.BooleanVar(value=True)

        ttk.Checkbutton(
            dimension_frame,
            text="Maintain aspect ratio",
            variable=self.keep_ratio,
            command=self.toggle_ratio
        ).pack(anchor="w", pady=10)

        self.width_entry.bind(
            "<KeyRelease>", self.on_width_changed
        )

        self.height_entry.bind(
            "<KeyRelease>", self.on_height_changed
        )

        self.info_label = ttk.Label(
            dimension_frame,
            text="Original size: -"
        )
        self.info_label.pack(anchor="w")

        # WebP quality
        quality_frame = ttk.LabelFrame(
            main, text="WebP Settings", padding=12
        )
        quality_frame.pack(fill="x", pady=5)

        row = ttk.Frame(quality_frame)
        row.pack(fill="x")

        ttk.Label(row, text="Quality:").pack(side="left")

        self.quality = tk.IntVar(value=90)

        self.quality_slider = ttk.Scale(
            row,
            from_=0,
            to=100,
            variable=self.quality,
            orient="horizontal",
            command=self.update_quality
        )

        self.quality_slider.pack(
            side="left",
            fill="x",
            expand=True,
            padx=12
        )

        self.quality_label = ttk.Label(
            row, text="90"
        )
        self.quality_label.pack(side="right")

        ttk.Label(
            quality_frame,
            text="Higher quality = larger file size",
            foreground="gray"
        ).pack(anchor="w", pady=(5, 0))

        # Output folder
        output_frame = ttk.LabelFrame(
            main, text="Output Folder", padding=12
        )
        output_frame.pack(fill="x", pady=10)

        self.output_label = ttk.Label(
            output_frame,
            text="Same folder as source image",
            wraplength=360
        )

        self.output_label.pack(
            side="left", fill="x", expand=True
        )

        ttk.Button(
            output_frame,
            text="Browse",
            command=self.select_output
        ).pack(side="right")

        # Convert button
        ttk.Button(
            main,
            text="Convert to WebP",
            command=self.convert
        ).pack(fill="x", pady=15, ipady=10)

        self.status_label = ttk.Label(
            main,
            text="Ready",
            foreground="gray"
        )
        self.status_label.pack()

    # -----------------------------------
    # Dimension helpers
    # -----------------------------------

    def set_entry(self, entry, value):

        self.updating_dimensions = True

        entry.delete(0, tk.END)
        entry.insert(0, str(value))

        self.updating_dimensions = False

    def on_width_changed(self, event=None):

        if self.updating_dimensions:
            return

        if not self.keep_ratio.get():
            return

        try:
            width = int(self.width_entry.get())

            if width <= 0:
                return

            height = round(
                width * self.original_height /
                self.original_width
            )

            self.set_entry(self.height_entry, height)

        except (ValueError, ZeroDivisionError):
            pass

    def on_height_changed(self, event=None):

        if self.updating_dimensions:
            return

        if not self.keep_ratio.get():
            return

        try:
            height = int(self.height_entry.get())

            if height <= 0:
                return

            width = round(
                height * self.original_width /
                self.original_height
            )

            self.set_entry(self.width_entry, width)

        except (ValueError, ZeroDivisionError):
            pass

    def toggle_ratio(self):

        if self.keep_ratio.get() and self.image_path:
            self.on_width_changed()

    # -----------------------------------
    # Quality
    # -----------------------------------

    def update_quality(self, value):

        self.quality_label.config(
            text=str(int(float(value)))
        )

    # -----------------------------------
    # Select image
    # -----------------------------------

    def select_image(self):

        path = filedialog.askopenfilename(
            title="Select PNG or SVG Image",
            filetypes=[
                ("Supported Images", "*.png *.svg"),
                ("PNG Images", "*.png"),
                ("SVG Images", "*.svg")
            ]
        )

        if not path:
            return

        try:

            extension = os.path.splitext(path)[1].lower()

            if extension == ".png":

                with Image.open(path) as img:
                    width, height = img.size

            elif extension == ".svg":

                # Render SVG at its intrinsic dimensions
                svg_bytes = resvg_py.svg_to_bytes(
                    svg_path=path
                )

                with Image.open(
                    io.BytesIO(svg_bytes)
                ) as img:
                    width, height = img.size

            else:
                raise ValueError("Unsupported image format.")

            if width <= 0 or height <= 0:
                raise ValueError("Invalid image dimensions.")

            self.image_path = path

            self.original_width = width
            self.original_height = height

            self.file_label.config(
                text=os.path.basename(path)
            )

            self.set_entry(self.width_entry, width)
            self.set_entry(self.height_entry, height)

            self.info_label.config(
                text=f"Original size: {width} x {height} px"
            )

            self.status_label.config(
                text="Image loaded successfully"
            )

        except Exception as e:

            messagebox.showerror(
                "Image Error",
                str(e)
            )

    # -----------------------------------
    # Output folder
    # -----------------------------------

    def select_output(self):

        folder = filedialog.askdirectory(
            title="Select Output Folder"
        )

        if folder:

            self.output_folder = folder

            self.output_label.config(
                text=folder
            )

    # -----------------------------------
    # Conversion
    # -----------------------------------

    def convert(self):

        if not self.image_path:

            messagebox.showwarning(
                "Missing Image",
                "Please select a PNG or SVG image first."
            )
            return

        try:

            width = int(self.width_entry.get())
            height = int(self.height_entry.get())

            if width <= 0 or height <= 0:

                raise ValueError(
                    "Width and height must be greater than zero."
                )

            if width > 20000 or height > 20000:

                raise ValueError(
                    "Maximum dimension is 20,000 pixels."
                )

            quality = int(self.quality.get())

            extension = os.path.splitext(
                self.image_path
            )[1].lower()

            output_folder = (
                self.output_folder
                or os.path.dirname(self.image_path)
            )

            filename = os.path.splitext(
                os.path.basename(self.image_path)
            )[0] + ".webp"

            output_path = os.path.join(
                output_folder,
                filename
            )

            self.status_label.config(
                text="Converting..."
            )

            self.root.update_idletasks()

            # PNG -> WebP
            if extension == ".png":

                with Image.open(self.image_path) as img:

                    img = img.convert("RGBA")

                    img = img.resize(
                        (width, height),
                        Image.Resampling.LANCZOS
                    )

                    img.save(
                        output_path,
                        format="WEBP",
                        quality=quality,
                        method=6
                    )

            # SVG -> WebP
            elif extension == ".svg":

                # Render SVG directly at target dimensions
                png_bytes = resvg_py.svg_to_bytes(
                    svg_path=self.image_path,
                    width=width,
                    height=height,
                    resources_dir=os.path.dirname(
                        self.image_path
                    )
                )

                with Image.open(
                    io.BytesIO(png_bytes)
                ) as img:

                    img = img.convert("RGBA")

                    img.save(
                        output_path,
                        format="WEBP",
                        quality=quality,
                        method=6
                    )

            else:

                raise ValueError(
                    "Only PNG and SVG files are supported."
                )

            self.status_label.config(
                text="Conversion completed!"
            )

            messagebox.showinfo(
                "Conversion Successful",
                f"WebP created successfully!\n\n"
                f"File: {output_path}\n\n"
                f"Dimensions: {width} x {height} px\n"
                f"Quality: {quality}"
            )

        except Exception as e:

            self.status_label.config(
                text="Conversion failed"
            )

            messagebox.showerror(
                "Conversion Error",
                str(e)
            )


# -----------------------------------
# Application entry point
# -----------------------------------

if __name__ == "__main__":

    root = tk.Tk()

    app = ImageToWebPConverter(root)

    root.mainloop()
