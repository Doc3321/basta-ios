#!/usr/bin/env python3
"""Frame raw simulator screenshots for the App Store: brand background, a caption on top, the
screenshot with rounded corners below, at the exact sizes App Store Connect asks for.

Called by scripts/app-store-screenshots.sh; runs anywhere with Pillow + python-bidi:

    python3 scripts/frame-screenshots.py --raw screenshots/raw --out screenshots/appstore \
        --captions screenshots/captions.tsv --fonts ../api/app/assets/fonts \
        --tokens ../../packages/ui/tokens/tokens.json [--lang he|en]

Raw folders are `iphone/` and `ipad/`; outputs are 1320 × 2868 (iPhone 6.9") and 2064 × 2752
(iPad 13"), PNG without transparency (App Store Connect rejects alpha). Colours come from the
brand tokens (meadow / on-meadow / hay), never literals.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont, features

# With libraqm Pillow lays out right-to-left text itself; without it, reorder with python-bidi.
if features.check("raqm"):

    def get_display(text: str) -> str:
        return text

else:
    try:
        from bidi.algorithm import get_display
    except ImportError:  # python-bidi >= 0.5 also exposes it at the top level
        from bidi import get_display  # type: ignore[no-redef]

SIZES = {"iphone": (1320, 2868), "ipad": (2064, 2752)}


def token(tokens: dict, name: str, theme: str = "light") -> tuple[int, int, int]:
    for t in tokens["color"]["tokens"]:
        if t["name"] == name:
            value = t["value"][theme].lstrip("#")
            return tuple(int(value[i : i + 2], 16) for i in (0, 2, 4))  # type: ignore[return-value]
    raise KeyError(name)


def wrap(draw: ImageDraw.ImageDraw, text: str, font: ImageFont.FreeTypeFont, width: int) -> list[str]:
    lines: list[str] = []
    line = ""
    for word in text.split():
        trial = f"{line} {word}".strip()
        if draw.textlength(get_display(trial), font=font) <= width or not line:
            line = trial
        else:
            lines.append(line)
            line = word
    if line:
        lines.append(line)
    return lines


def frame(shot: Path, caption: str, kind: str, fonts: Path, tokens: dict) -> Image.Image:
    width, height = SIZES[kind]
    bg, ink, accent = token(tokens, "meadow"), token(tokens, "on-meadow"), token(tokens, "hay")
    canvas = Image.new("RGB", (width, height), bg)
    draw = ImageDraw.Draw(canvas)

    # Caption: up to two lines, centred, the brand's bold sans.
    size = int(width * (0.072 if kind == "iphone" else 0.05))
    font = ImageFont.truetype(str(fonts / "Assistant-700.ttf"), size)
    top = int(height * 0.045)
    lines = wrap(draw, caption, font, int(width * 0.86))[:2]
    y = top
    for line in lines:
        shown = get_display(line)
        w = draw.textlength(shown, font=font)
        draw.text(((width - w) / 2, y), shown, font=font, fill=ink)
        y += int(size * 1.18)
    # A short hay bar under the caption (the mane-pill motif).
    bar_w, bar_h = int(width * 0.09), max(8, int(size * 0.14))
    y += int(size * 0.25)
    draw.rounded_rectangle(
        ((width - bar_w) / 2, y, (width + bar_w) / 2, y + bar_h), radius=bar_h // 2, fill=accent
    )
    y += bar_h + int(height * 0.035)

    # The screenshot, scaled to fit what's left, with rounded corners and a hairline edge.
    raw = Image.open(shot).convert("RGB")
    room_h = height - y - int(height * 0.03)
    room_w = int(width * 0.86)
    scale = min(room_w / raw.width, room_h / raw.height)
    sw, sh = int(raw.width * scale), int(raw.height * scale)
    raw = raw.resize((sw, sh), Image.LANCZOS)
    radius = int(sw * (0.085 if kind == "iphone" else 0.035))
    mask = Image.new("L", (sw, sh), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, sw - 1, sh - 1), radius=radius, fill=255)
    x = (width - sw) // 2
    edge = max(4, sw // 160)
    draw.rounded_rectangle(
        (x - edge, y - edge, x + sw + edge, y + sh + edge), radius=radius + edge, fill=accent
    )
    canvas.paste(raw, (x, y), mask)
    return canvas


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--raw", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--captions", type=Path, required=True)
    parser.add_argument("--fonts", type=Path, required=True)
    parser.add_argument("--tokens", type=Path, required=True)
    parser.add_argument("--lang", choices=["he", "en"], default="he")
    args = parser.parse_args()

    tokens = json.loads(args.tokens.read_text(encoding="utf-8"))
    captions: dict[str, str] = {}
    for row in args.captions.read_text(encoding="utf-8").splitlines():
        if row.strip():
            name, he, en = row.split("\t")
            captions[name] = he if args.lang == "he" else en

    made = 0
    for kind in SIZES:
        folder = args.raw / kind
        if not folder.is_dir():
            continue
        target = args.out / kind
        target.mkdir(parents=True, exist_ok=True)
        for shot in sorted(folder.glob("*.png")):
            image = frame(shot, captions.get(shot.stem, ""), kind, args.fonts, tokens)
            image.save(target / shot.name, "PNG", optimize=True)
            made += 1
            print(f"  ✓ {kind}/{shot.name} {image.size[0]}×{image.size[1]}")
    if not made:
        raise SystemExit(f"No screenshots in {args.raw}/iphone or {args.raw}/ipad")


if __name__ == "__main__":
    main()
