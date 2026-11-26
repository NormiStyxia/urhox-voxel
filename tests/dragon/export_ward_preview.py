"""Assemble four consecutive Maker Web captures from ward_preview.lua.

python3 tests/dragon/export_ward_preview.py .tmp/red-dragon/ward
"""
import argparse
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont


def export(frames, output):
    captions = ('Pixel lattice in orbit', 'Pixel wing and square motes', 'Impact  +12 ms', 'Impact debris  +167 ms')
    panel = 550
    sheet = Image.new('RGB', (2 * panel, 2 * (panel + 46)), '#232129')
    draw = ImageDraw.Draw(sheet)
    for family in ('DejaVuSans.ttf', '/System/Library/Fonts/Helvetica.ttc', 'arial.ttf'):
        try:
            font = ImageFont.truetype(family, 22)
            break
        except OSError:
            continue
    else:
        font = ImageFont.load_default()
    for index, label in enumerate(captions):
        x0, y0 = (index % 2) * panel, (index // 2) * (panel + 46)
        with Image.open(frames / f'full-{index + 1}.png') as frame:
            w, h = frame.size
            side = round(h * .92)
            x, y = (w - side) // 2, (h - side) // 2
            view = frame.crop((x, y, x + side, y + side))
            sheet.paste(view.resize((panel, panel), Image.Resampling.LANCZOS), (x0, y0))
        draw.text((x0 + 14, y0 + panel + 10), label, fill='#fff3df', font=font)
    output.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(output)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('frames', type=Path)
    parser.add_argument('--output', type=Path, default=Path('.tmp/red-dragon/ward_preview.png'))
    args = parser.parse_args()
    export(args.frames, args.output)
