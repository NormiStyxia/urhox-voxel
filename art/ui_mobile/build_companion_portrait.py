"""Slice the two supplied 1568 px reference sheets. Usage: python3 build_companion_portrait.py portraits.png stickers.png"""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image, ImageColor
from scipy import ndimage

ATLAS = Path(__file__).resolve().parents[2] / 'assets/ui/touch/longnu_portrait.png'
# All four crops use the same scale and horn/eye line. Stop above the printed captions.
BUSTS = [(166, 48), (876, 48), (163, 797), (880, 797)]
STICKERS = [(68, 100, 878, 745), (988, 86, 1495, 762),
            (25, 855, 554, 1446), (554, 855, 1040, 1446)]
COLORS = ['#1b1714','#261e1a','#392d31','#514046','#725357','#974749',
          '#672638','#962d40','#cc2c3e','#e0766f','#dca29e','#f0c8c1',
          '#f7e6dc','#fbf6ee','#aa7647','#dfad71','#ffe8a2',
          '#3255a4','#4ca3de','#8ee3fa','#ffffff']


def cut(sheet, rectangle, size, sticker=False):
    crop = sheet.crop(rectangle)
    rgb = np.asarray(crop)
    # The illustrated shapes have a closed ink outline. Keep the interior
    # (including fair skin and jade), discarding the surrounding paper and type.
    outline = rgb.min(axis=2) < (180 if sticker else 150)
    labels, count = ndimage.label(outline, structure=np.ones((3, 3)))
    areas = np.bincount(labels.ravel())
    mask = np.zeros_like(outline)
    for i in range(1, count+1):
        if areas[i] >= (350 if sticker else areas[1:].max()):
            mask |= ndimage.binary_fill_holes(labels == i)
    if not sticker:
        # The waist exits the crop. Seal its open bottom before flood filling.
        edge = np.where(mask[-1])[0]
        mask[-1, edge[0]:edge[-1]+1] = True
        mask = ndimage.binary_fill_holes(mask)
    crop.putalpha(Image.fromarray(mask.astype('uint8')*255))
    if sticker:
        crop = crop.crop(crop.getbbox())
    crop.thumbnail(size, Image.Resampling.BOX)
    alpha = crop.getchannel('A').point(lambda a: 255 if a >= 120 else 0)
    palette = np.array([ImageColor.getrgb(c) for c in COLORS], dtype='int32')
    samples = np.asarray(crop.convert('RGB'), dtype='int32')
    match = ((samples[:,:,None,:]-palette)**2).sum(axis=3).argmin(axis=2)
    reduced = Image.fromarray(palette[match].astype('uint8'))
    reduced.putalpha(alpha)
    cell = Image.new('RGBA', size)
    cell.alpha_composite(reduced, ((size[0]-crop.width)//2,size[1]-crop.height))
    return cell


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('portraits', type=Path)
    parser.add_argument('stickers', type=Path)
    args = parser.parse_args()
    portraits = Image.open(args.portraits).convert('RGB')
    stickers = Image.open(args.stickers).convert('RGB')
    if portraits.size != (1568,1568) or stickers.size != portraits.size:
        parser.error('Expected the original 1568 x 1568 sheets')
    atlas = Image.new('RGBA', (256,136))
    for i, (x,y) in enumerate(BUSTS):
        atlas.paste(cut(portraits,(x,y,x+512,y+634),(64,80)),(64*i,0))
    for i, rect in enumerate(STICKERS):
        atlas.paste(cut(stickers,rect,(32,32),True),(32*i,80))
        if i >= 2:
            atlas.paste(cut(stickers,rect,(24,24),True),(32*i,112))
    atlas.save(ATLAS,optimize=True)


if __name__ == '__main__':
    main()
