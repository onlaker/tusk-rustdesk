#!/usr/bin/env python3
"""Render the future Tuskdesk icon: letter T plus a lower-left monitor.

Does not write into client/overlay/brand/ or the Tauri installer icons.
"""

from __future__ import annotations

import argparse
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

NAVY = (3, 57, 136, 255)
WHITE = (255, 255, 255, 255)
CLEAR = (0, 0, 0, 0)
SURFACE = (244, 246, 249, 255)
INK = (15, 26, 42, 255)

CANVAS = 256
RX = 48

# Original T path M4 7H28V11.2H20.5V27H15V11.2H8.2L5.5 9.5Z scaled 8x.
T_POLY = [
    (32, 56),
    (224, 56),
    (224, 89.6),
    (164, 89.6),
    (164, 216),
    (120, 216),
    (120, 89.6),
    (65.6, 89.6),
    (44, 76),
]

# Monitor geometry on the 256 canvas. Screen width 90; stem starts at x=120,
# so the screen overlaps the T by 22 px (~24% of monitor width).
SCREEN = (52, 136, 142, 200)
SCREEN_R = 10
BEZEL = 8
INNER_R = 5
NECK = (86, 200, 108, 214)
BASE = (70, 212, 124, 223)
BASE_R = 5
HALO = 5


def _xy(box, s):
    return tuple(v * s for v in box)


def draw_master(scale: int = 8) -> Image.Image:
    s = scale
    size = CANVAS * s
    img = Image.new("RGBA", (size, size), CLEAR)
    draw = ImageDraw.Draw(img)

    draw.rounded_rectangle((0, 0, size - 1, size - 1), radius=RX * s, fill=NAVY)
    draw.polygon([(x * s, y * s) for x, y in T_POLY], fill=WHITE)

    halo_screen = (
        SCREEN[0] - HALO,
        SCREEN[1] - HALO,
        SCREEN[2] + HALO,
        SCREEN[3] + HALO,
    )
    halo_neck = (NECK[0] - HALO, NECK[1] - 1, NECK[2] + HALO, NECK[3] + 1)
    halo_base = (BASE[0] - HALO, BASE[1] - HALO, BASE[2] + HALO, BASE[3] + HALO)
    draw.rounded_rectangle(_xy(halo_screen, s), radius=(SCREEN_R + HALO) * s, fill=NAVY)
    draw.rectangle(_xy(halo_neck, s), fill=NAVY)
    draw.rounded_rectangle(_xy(halo_base, s), radius=(BASE_R + 2) * s, fill=NAVY)

    inner = (
        SCREEN[0] + BEZEL,
        SCREEN[1] + BEZEL,
        SCREEN[2] - BEZEL,
        SCREEN[3] - BEZEL,
    )
    draw.rounded_rectangle(_xy(SCREEN, s), radius=SCREEN_R * s, fill=WHITE)
    draw.rounded_rectangle(_xy(inner, s), radius=INNER_R * s, fill=NAVY)
    draw.rectangle(_xy(NECK, s), fill=WHITE)
    draw.rounded_rectangle(_xy(BASE, s), radius=BASE_R * s, fill=WHITE)
    return img


def rounded_mask(size: int, radius: int) -> Image.Image:
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, size - 1, size - 1), radius=radius, fill=255)
    return mask


def paint_map(rows: list[str], palette: dict[str, tuple[int, int, int, int]]) -> Image.Image:
    h = len(rows)
    w = len(rows[0])
    img = Image.new("RGBA", (w, h), CLEAR)
    px = img.load()
    for y, row in enumerate(rows):
        if len(row) != w:
            raise ValueError(f"ragged row {y}")
        for x, ch in enumerate(row):
            px[x, y] = palette[ch]
    return img


# Pixel-hinted small sizes. '.' = transparent, '+' = navy, '#' = white.
# Monitor sits lower-left and covers about one quarter of its width over the T stem.
ICON_16 = [
    "................",
    ".++++++++++++++.",
    "++++++++++++++++",
    "++############++",
    "++############++",
    "+++##########+++",
    "+++++++###++++++",
    "+++++++###++++++",
    "++#####+##++++++",
    "++#+++#+##++++++",
    "++#+++#+##++++++",
    "++#####+##++++++",
    "++++#++###++++++",
    "+++###++++++++++",
    "++++++++++++++++",
    ".++++++++++++++.",
]

ICON_24 = [
    "........................",
    "..++++++++++++++++++++..",
    ".++++++++++++++++++++++.",
    "++++++++++++++++++++++++",
    "+++##################+++",
    "+++##################+++",
    "++++#################+++",
    "+++++++++#####++++++++++",
    "+++++++++#####++++++++++",
    "+++++++++#####++++++++++",
    "+++#######+###++++++++++",
    "+++#+++++#+###++++++++++",
    "+++#+++++#+###++++++++++",
    "+++#+++++#+###++++++++++",
    "+++#+++++#+###++++++++++",
    "+++#######+###++++++++++",
    "+++++###++####++++++++++",
    "++++#######+++++++++++++",
    "++++++++++++++++++++++++",
    "++++++++++++++++++++++++",
    "++++++++++++++++++++++++",
    ".++++++++++++++++++++++.",
    "..++++++++++++++++++++..",
    "........................",
]

ICON_32 = [
    "................................",
    "..++++++++++++++++++++++++++++..",
    ".++++++++++++++++++++++++++++++.",
    "++++++++++++++++++++++++++++++++",
    "++++++++++++++++++++++++++++++++",
    "++++++++++++++++++++++++++++++++",
    "+++##########################+++",
    "+++##########################+++",
    "++++########################++++",
    "+++++#######################++++",
    "++++++######################++++",
    "+++++++++++++######+++++++++++++",
    "+++++++++++++######+++++++++++++",
    "+++++++++++++######+++++++++++++",
    "+++++++++++++######+++++++++++++",
    "+++++++++++++######+++++++++++++",
    "+++##########+#####+++++++++++++",
    "+++#++++++++#+#####+++++++++++++",
    "+++#++++++++#+#####+++++++++++++",
    "+++#++++++++#+#####+++++++++++++",
    "+++#++++++++#+#####+++++++++++++",
    "+++#++++++++#+#####+++++++++++++",
    "+++##########+#####+++++++++++++",
    "+++++++###+++######+++++++++++++",
    "+++++++###+++######+++++++++++++",
    "++++++######++++++++++++++++++++",
    "++++++++++++++++++++++++++++++++",
    "++++++++++++++++++++++++++++++++",
    "++++++++++++++++++++++++++++++++",
    ".++++++++++++++++++++++++++++++.",
    "..++++++++++++++++++++++++++++..",
    "................................",
]

PALETTE = {".": CLEAR, "+": NAVY, "#": WHITE}


def hinted(size: int) -> Image.Image | None:
    table = {16: ICON_16, 24: ICON_24, 32: ICON_32}
    rows = table.get(size)
    if not rows:
        return None
    return paint_map(rows, PALETTE)


def export_sizes(hi: Image.Image, dest: Path) -> dict[int, Path]:
    dest.mkdir(parents=True, exist_ok=True)
    written: dict[int, Path] = {}
    master = hi.resize((1024, 1024), Image.Resampling.LANCZOS)
    master_path = dest / "icon-1024.png"
    master.save(master_path)
    written[1024] = master_path

    source_png = dest / "icon-master.png"
    master.save(source_png)

    for px in (16, 24, 32, 48, 64, 128, 256, 512):
        hint = hinted(px)
        img = hint if hint is not None else hi.resize((px, px), Image.Resampling.LANCZOS)
        path = dest / f"icon-{px}.png"
        img.save(path)
        written[px] = path

    # Common Windows names used by the current brand pack.
    hi.resize((256, 256), Image.Resampling.LANCZOS).save(dest / "icon.png")
    hinted(32).save(dest / "tray-32.png")
    return written


def load_font(size: int) -> ImageFont.ImageFont:
    for candidate in (
        "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
        "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
    ):
        if Path(candidate).exists():
            return ImageFont.truetype(candidate, size)
    return ImageFont.load_default()


def icon_for(sizes_dir: Path, px: int, current: Image.Image | None) -> Image.Image:
    if current is not None:
        return current.resize((px, px), Image.Resampling.LANCZOS)
    return Image.open(sizes_dir / f"icon-{px}.png").convert("RGBA")


def paste_native_row(sheet, draw, sizes_dir, sizes, y, label_font, current=None):
    pad = 32
    x = pad
    row_h = 96
    for px in sizes:
        src = icon_for(sizes_dir, px, current)
        tile_w = max(px + 24, 64)
        tile = Image.new("RGBA", (tile_w, row_h), (255, 255, 255, 255))
        sheet.paste(tile, (x, y))
        sheet.paste(src, (x + (tile_w - px) // 2, y + (72 - px) // 2), src)
        caption = f"{px}px"
        tw = draw.textlength(caption, font=label_font)
        draw.text((x + (tile_w - tw) / 2, y + 76), caption, fill=INK, font=label_font)
        x += tile_w + 12
    return x


def build_preview(dest: Path, sizes_dir: Path) -> Path:
    """Comparison sheet: current T vs future T+monitor at taskbar/installer sizes."""
    current_master = Path("/tmp/tusk-t-src/icon-1024.png")
    current = Image.open(current_master).convert("RGBA") if current_master.exists() else None

    width, height = 1120, 980
    sheet = Image.new("RGBA", (width, height), SURFACE)
    draw = ImageDraw.Draw(sheet)
    title = load_font(28)
    label = load_font(16)
    small = load_font(13)
    pad = 32

    draw.text((pad, 22), "Tuskdesk future icon  ·  letter T + monitor", fill=INK, font=title)
    draw.text(
        (pad, 60),
        "Navy #033988   ·   monitor overlaps the T by about one quarter   ·   not applied to the installed app",
        fill=NAVY,
        font=small,
    )

    hero = Image.open(sizes_dir / "icon-256.png").convert("RGBA")
    sheet.paste(hero, (pad, 100), hero)
    draw.text((pad + 276, 128), "Preview 256 px", fill=INK, font=label)
    draw.text((pad + 276, 156), "Source: icon.svg  /  icon-1024.png", fill=NAVY, font=small)
    draw.text((pad + 276, 180), "Sizes 16 / 24 / 32 are pixel-hinted for taskbar use", fill=NAVY, font=small)
    draw.text((pad + 276, 204), "Product: Tuskdesk     Company mark TuskRobots stays separate", fill=NAVY, font=small)

    zoom_x = 760
    draw.text((zoom_x, 108), "Small-size zoom", fill=INK, font=label)
    zx = zoom_x
    for px, scale in ((16, 6), (24, 4), (32, 3)):
        icon = Image.open(sizes_dir / f"icon-{px}.png").convert("RGBA")
        zoom = icon.resize((px * scale, px * scale), Image.Resampling.NEAREST)
        sheet.paste(zoom, (zx, 140), zoom)
        draw.text((zx, 140 + px * scale + 8), f"{px}px ×{scale}", fill=NAVY, font=small)
        zx += px * scale + 24

    y0 = 392
    draw.text((pad, y0 - 26), "Future icon, native taskbar sizes", fill=INK, font=label)
    paste_native_row(sheet, draw, sizes_dir, [16, 24, 32, 48, 64], y0, small)

    y1 = 524
    draw.text((pad, y1 - 26), "Current letter T, native taskbar sizes", fill=INK, font=label)
    if current is not None:
        paste_native_row(sheet, draw, sizes_dir, [16, 24, 32, 48, 64], y1, small, current=current)

    y2 = 656
    draw.text((pad, y2 - 26), "Installer / desktop sizes", fill=INK, font=label)
    future_128 = Image.open(sizes_dir / "icon-128.png").convert("RGBA")
    future_256 = Image.open(sizes_dir / "icon-256.png").convert("RGBA").resize((160, 160), Image.Resampling.LANCZOS)
    sheet.paste(Image.new("RGBA", (148, 168), (255, 255, 255, 255)), (pad, y2))
    sheet.paste(future_128, (pad + 10, y2 + 10), future_128)
    draw.text((pad + 40, y2 + 146), "future 128", fill=INK, font=small)

    sheet.paste(Image.new("RGBA", (180, 188), (255, 255, 255, 255)), (pad + 168, y2))
    sheet.paste(future_256, (pad + 178, y2 + 8), future_256)
    draw.text((pad + 214, y2 + 172), "future 256", fill=INK, font=small)

    if current is not None:
        cur_128 = current.resize((128, 128), Image.Resampling.LANCZOS)
        cur_256 = current.resize((160, 160), Image.Resampling.LANCZOS)
        sheet.paste(Image.new("RGBA", (148, 168), (255, 255, 255, 255)), (pad + 372, y2))
        sheet.paste(cur_128, (pad + 382, y2 + 10), cur_128)
        draw.text((pad + 400, y2 + 146), "current 128", fill=INK, font=small)
        sheet.paste(Image.new("RGBA", (180, 188), (255, 255, 255, 255)), (pad + 540, y2))
        sheet.paste(cur_256, (pad + 550, y2 + 8), cur_256)
        draw.text((pad + 586, y2 + 172), "current 256", fill=INK, font=small)

    draw.text((pad, 930), "Pack: 16, 24, 32, 48, 64, 128, 256, 512, 1024 PNG   ·   tray-32.png   ·   icon.svg", fill=NAVY, font=small)
    draw.text((pad, 952), "Live overlay brand/ and Tauri installer icons are unchanged.", fill=NAVY, font=small)

    out = dest / "preview.png"
    sheet.convert("RGB").save(out)
    return out


SVG = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" role="img" aria-label="Tuskdesk">
  <rect width="256" height="256" rx="48" fill="#033988"/>
  <path fill="#FFFFFF" d="M32 56H224V89.6H164V216H120V89.6H65.6L44 76Z"/>
  <!-- Navy knockout keeps the monitor readable where it overlaps the T. -->
  <rect x="47" y="131" width="100" height="74" rx="15" fill="#033988"/>
  <rect x="81" y="199" width="32" height="16" fill="#033988"/>
  <rect x="65" y="207" width="64" height="21" rx="7" fill="#033988"/>
  <rect x="52" y="136" width="90" height="64" rx="10" fill="#FFFFFF"/>
  <rect x="60" y="144" width="74" height="48" rx="5" fill="#033988"/>
  <rect x="86" y="200" width="22" height="14" fill="#FFFFFF"/>
  <rect x="70" y="212" width="54" height="11" rx="5" fill="#FFFFFF"/>
</svg>
"""


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--out",
        default=str(Path(__file__).resolve().parent),
        help="Output directory for source and PNG pack",
    )
    args = parser.parse_args()
    dest = Path(args.out)
    dest.mkdir(parents=True, exist_ok=True)

    (dest / "icon.svg").write_text(SVG, encoding="utf-8")
    hi = draw_master(scale=8)
    export_sizes(hi, dest)
    preview = build_preview(dest, dest)
    print(f"wrote {dest}")
    print(f"preview {preview}")


if __name__ == "__main__":
    main()
