"""Paint the four companion portraits in display pixels; rebuild with Python/Pillow."""
from pathlib import Path
from PIL import Image, ImageColor, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
REFERENCE = ROOT / 'art/ui_mobile/raw/companion_bust_reference.png'
ATLAS = ROOT / 'assets/ui/touch/longnu_portrait.png'
INK, COAT, HAIR, LOCK, SHEEN = '#1B1714', '#261E1A', '#382A2F', '#4D393F', '#73545A'
WINE, RED, SCARLET = '#672638', '#962D40', '#CC2C3E'
JADE, SKIN, BLUSH, ROSE = '#FBF6EE', '#F7E6DC', '#EDBFB3', '#C98682'
GOLD, LIGHT_GOLD = '#A7764C', '#DFB47F'
# Source colour anchors keep the black haori, brown-black hair and ivory bodice
# in distinct value groups. Nearest solid colour per texel, without dithering.
SWATCHES = [
    ('100C0D', INK), ('261C1D', COAT), ('382C2E', HAIR), ('4A393B', LOCK),
    ('6D5054', SHEEN), ('631B23', WINE), ('99252C', RED), ('C63339', SCARLET),
    ('FAEAE7', JADE), ('FFE7DA', SKIN), ('F3C6BD', BLUSH), ('CD9088', ROSE),
    ('A97655', GOLD), ('E5B486', LIGHT_GOLD),
]
COLORS = [(ImageColor.getrgb('#'+key), value) for key, value in SWATCHES]
# Trace the outer edge once in the coordinates of the supplied illustration.
SILHOUETTE = [
    (173,26),(183,25),(206,46),(224,80),(232,112),(231,140),(237,148),
    (268,125),(297,116),(320,105),(349,101),(382,109),(413,126),(415,113),
    (406,87),(407,60),(417,35),(439,8),(447,8),(440,32),(439,64),
    (449,90),(464,116),(471,142),(466,166),(487,166),(503,177),(520,208),
    (494,212),(483,221),(499,267),(502,311),(510,309),(541,303),(546,307),
    (542,338),(530,355),(520,357),(535,371),(541,394),(522,395),(502,384),
    (509,411),(533,456),(548,488),(552,516),(544,539),(533,547),(549,566),
    (564,578),(568,614),(601,649),(628,670),(643,693),(652,700),(648,727),
    (625,747),(622,770),(607,795),(166,795),(131,753),(116,741),(112,727),
    (83,711),(93,682),(83,662),(75,644),(75,628),(87,606),(112,583),
    (128,572),(132,550),(158,519),(160,486),(173,455),(183,426),(156,432),
    (153,427),(157,409),(170,391),(157,386),(141,362),(138,342),(143,337),
    (159,337),(182,344),(178,318),(163,305),(162,283),(173,245),(150,242),
    (152,231),(167,205),(185,194),(191,194),(181,176),(178,156),(184,127),
    (192,103),(191,78),(186,51),
]
CROP = (60, 0, 660, 750)


def base_portrait():
    source = Image.open(REFERENCE).convert('RGB').filter(ImageFilter.MedianFilter(5))
    mask = Image.new('L', source.size)
    ImageDraw.Draw(mask).polygon(SILHOUETTE, fill=255)
    source = source.crop(CROP).resize((64, 80), Image.Resampling.BOX)
    mask = mask.crop(CROP).resize((64, 80), Image.Resampling.BOX).point(lambda a: 255 if a >= 128 else 0)
    image = Image.new('RGBA', (64, 80))
    for y in range(80):
        for x in range(64):
            if not mask.getpixel((x, y)):
                continue
            sample = source.getpixel((x, y))
            _, swatch = min(COLORS, key=lambda p: sum((v-w)**2 for v,w in zip(p[0],sample)))
            if any(not (0 <= x+dx < 64) or not mask.getpixel((x+dx, y+dy))
                   for dx,dy in ((-1,0),(1,0),(0,-1),(0,1)) if 0 <= y+dy < 80):
                swatch = INK
            image.putpixel((x,y), ImageColor.getrgb(swatch)+(255,))
    # Re-ink the embroidered spider lily at the smaller display scale. Slim
    # petals and filaments need a continuous pixel path to survive reduction.
    pen = ImageDraw.Draw(image)
    for points in [
        [(13,78),(16,73),(17,69)], [(16,73),(12,72),(10,70),(10,68)],
        [(16,73),(13,70),(13,66),(15,65)], [(16,73),(16,68),(18,66),(20,66)],
        [(16,73),(20,71),(22,68)], [(16,73),(20,74),(23,72)],
        [(16,73),(13,75),(10,75)], [(12,70),(10,67),(11,65)],
    ]:
        pen.line(points, fill=RED)
    for points in [[(13,69),(13,67),(14,66)],[(17,72),(19,70)],
                   [(13,73),(11,72)],[(16,74),(14,76)]]:
        pen.line(points, fill=SCARLET)
    pen.point((16,73), fill=LIGHT_GOLD)
    # Restore the small bright folded planes of each red hair bow.
    pen.line([(10,37),(11,38),(13,38)], fill=SCARLET)
    pen.line([(47,36),(49,35),(50,34)], fill=SCARLET)
    return image


def face(base, mood):
    image = base.copy()
    pen = ImageDraw.Draw(image)
    # Clear the source eyelashes, irises and mouth while keeping the original
    # bangs, cheek contour and slight asymmetric turn of the head.
    for x, y in ((26,35), (37,34)):
        pen.polygon([(x-3,y-1),(x-2,y-2),(x+2,y-2),(x+2,y+2),(x-2,y+2)], fill=SKIN)
        if mood in ('gentle', 'alert'):
            pen.rectangle((x-2,y,x+2,y+1), fill=JADE)
            pen.rectangle((x-1,y-1,x+1,y+1), fill=RED)
            pen.point((x,y), fill=WINE)
            pen.point((x,y+1), fill=SCARLET)
            pen.point((x-1,y), fill=JADE)
            if mood == 'gentle':
                pen.line([(x-3,y),(x-2,y-1),(x-1,y-2),(x+2,y-2)], fill=INK)
            else:
                outer, inner = (x-3, x+2) if x == 26 else (x+2, x-3)
                pen.line([(outer,y-2),(x,y-2),(inner,y-1)], fill=INK)
        elif mood == 'happy':
            pen.line([(x-3,y),(x-1,y-2),(x,y-2),(x+2,y)], fill=INK)
            pen.line((x-3,y+2,x-1,y+2), fill=ROSE)
        else:
            pen.line([(x-3,y-1),(x-2,y),(x,y+1),(x+2,y)], fill=HAIR)
    pen.rectangle((31,40,34,41), fill=SKIN)
    if mood == 'gentle':
        pen.line([(31,40),(32,41),(34,41)], fill=ROSE)
    elif mood == 'alert':
        pen.line((32,40,34,40), fill=WINE)
    elif mood == 'happy':
        pen.rectangle((31,40,34,41), fill=WINE)
        pen.line((32,42,33,42), fill=ROSE)
    else:
        pen.line((32,41,33,41), fill=ROSE)
    return image


def chibi(mood):
    # The little face is redrawn at card resolution so the horns, bows and
    # eye poses remain distinct rather than losing half their pixels to scaling.
    image = Image.new('RGBA', (32,32))
    p = ImageDraw.Draw(image)
    def shape(points, fill):
        p.polygon(points, fill=fill, outline=INK)
    shape([(3,12),(2,9),(4,4),(3,1),(6,3),(8,8),(8,12)], JADE)
    shape([(22,9),(24,6),(26,2),(26,6),(25,9),(27,12),(23,13)], JADE)
    shape([(10,25),(20,24),(24,26),(27,30),(24,31),(6,31),(5,30)], COAT)
    p.polygon([(13,25),(19,25),(18,31),(14,31)], fill=JADE)
    shape([(2,22),(3,15),(5,10),(9,7),(15,5),(21,6),(26,10),
           (28,15),(28,22),(30,26),(25,27),(22,25),(7,26),(2,27)], HAIR)
    shape([(6,16),(11,12),(21,12),(25,15),(24,21),(21,24),
           (17,26),(12,25),(8,23)], SKIN)
    p.polygon([(5,17),(6,12),(11,8),(18,7),(23,10),(25,14),
               (20,13),(20,12),(18,15),(13,16),(14,12),(10,16),(8,18)],fill=HAIR)
    p.line([(9,11),(12,9),(15,9)],fill=SHEEN)
    for x,y in [(2,20),(28,19)]:
        p.polygon([(x-2,y-2),(x,y-2),(x+2,y),(x+2,y+3),(x,y+1),(x-2,y+2)],fill=RED)
        p.point((x,y),fill=SCARLET)
    for x,y in [(11,19),(20,18)]:
        if mood in ('gentle','alert'):
            p.line((x-1,y-1,x+2,y-1),fill=INK)
            p.rectangle((x,y,x+1,y+1),fill=RED)
            p.point((x,y),fill=JADE)
            if mood=='alert':
                p.point((x+2 if x==11 else x-1,y),fill=INK)
        elif mood=='happy':
            p.line([(x-1,y),(x,y-1),(x+1,y-1),(x+2,y)],fill=INK)
        else:
            p.line([(x-1,y),(x,y+1),(x+2,y)],fill=HAIR)
        p.line((x-2,y+2,x-1,y+2),fill=BLUSH)
    p.line((15,22,17,22),fill=WINE if mood=='happy' else ROSE)
    if mood=='happy':
        p.point((16,23),fill=RED)
    p.line([(10,27),(15,29),(22,26)],fill=GOLD)
    p.rectangle((14,28,17,29),fill=RED)
    return image


def main():
    import argparse
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--sheet', type=Path, help='Optional 4x nearest-neighbour expression proof')
    args = parser.parse_args()
    atlas = Image.new('RGBA', (256,112))
    sheet = Image.new('RGB', atlas.size, '#EAE7D8') if args.sheet else None
    base = base_portrait()
    for i, mood in enumerate(('gentle','alert','happy','sleep')):
        portrait = face(base, mood)
        atlas.paste(portrait,(64*i,0))
        icon = chibi(mood)
        atlas.paste(icon,(64*i,80))
        if sheet:
            sheet.paste(portrait,(64*i,0),portrait)
            sheet.paste(icon,(64*i+16,80),icon)
    atlas.save(ATLAS, optimize=True)
    if sheet:
        sheet.resize((1024,448), Image.Resampling.NEAREST).save(args.sheet)


if __name__ == '__main__':
    main()
