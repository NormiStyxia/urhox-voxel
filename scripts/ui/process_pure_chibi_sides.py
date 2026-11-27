#!/usr/bin/env python3
"""
Pixel-perfect extraction and grid-alignment for 2-head-tall side-view Nomi & Longnu:
- Nomi: from 30ad434ed04cc619789de4f2200cfe2e4bbbc3a04e98dc03f5166fc014935ef8.png
- Longnu: from 209fc8c2dd2954b812920534ff4d1aca58939ddc6a78098b579787d3521cdf22.png
- Unified pixel grid size, pure nearest-neighbor sampling, exact height match (~140px/144px).
"""
from PIL import Image
import os

nomi_path = '/Users/xd/Library/Application Support/Cindy/cindy-media/blobs/30/30ad434ed04cc619789de4f2200cfe2e4bbbc3a04e98dc03f5166fc014935ef8.png'
longnu_path = '/Users/xd/Library/Application Support/Cindy/cindy-media/blobs/20/209fc8c2dd2954b812920534ff4d1aca58939ddc6a78098b579787d3521cdf22.png'

def extract_alpha(img_path):
    img = Image.open(img_path).convert('RGBA')
    w, h = img.size
    pixels = img.load()
    visited = bytearray(w * h)
    queue = []

    for x in range(w):
        queue.append((x, 0))
        queue.append((x, h - 1))
        visited[0 * w + x] = 1
        visited[(h - 1) * w + x] = 1

    for y in range(h):
        queue.append((0, y))
        queue.append((w - 1, y))
        visited[y * w + 0] = 1
        visited[y * w + (w - 1)] = 1

    while queue:
        cx, cy = queue.pop(0)
        r, g, b, a = pixels[cx, cy]
        if r < 20 and g < 20 and b < 20:
            pixels[cx, cy] = (0, 0, 0, 0)
            for dx, dy in [(-1, 0), (1, 0), (0, -1), (0, 1)]:
                nx, ny = cx + dx, cy + dy
                if 0 <= nx < w and 0 <= ny < h:
                    idx = ny * w + nx
                    if visited[idx] == 0:
                        visited[idx] = 1
                        nr, ng, nb, _ = pixels[nx, ny]
                        if nr < 20 and ng < 20 and nb < 20:
                            queue.append((nx, ny))

    # Clean stray dark pixels
    for y in range(h):
        for x in range(w):
            r, g, b, a = pixels[x, y]
            if a > 0 and r < 12 and g < 12 and b < 12:
                trans_neighbors = 0
                for dx, dy in [(-1, 0), (1, 0), (0, -1), (0, 1)]:
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < w and 0 <= ny < h and pixels[nx, ny][3] == 0:
                        trans_neighbors += 1
                if trans_neighbors >= 1:
                    pixels[x, y] = (0, 0, 0, 0)

    bbox = img.getbbox()
    return img.crop(bbox)

nomi_crop = extract_alpha(nomi_path)
longnu_crop = extract_alpha(longnu_path)

print('Nomi cropped:', nomi_crop.size)
print('Longnu cropped:', longnu_crop.size)

# Quantize and scale to unified pixel grid
# Both characters should be ~140px tall in game UI, with identical head-to-body proportions
# Nomi: height 138px
nomi_h = 138
nomi_w = int(nomi_crop.width * (nomi_h / nomi_crop.height))
nomi_sprite = nomi_crop.resize((nomi_w, nomi_h), Image.NEAREST)

# Longnu: height 144px (horns add ~6px)
longnu_h = 144
longnu_w = int(longnu_crop.width * (longnu_h / longnu_crop.height))
longnu_sprite = longnu_crop.resize((longnu_w, longnu_h), Image.NEAREST)

os.makedirs('assets/ui/loading/actors', exist_ok=True)
nomi_sprite.save('assets/ui/loading/actors/nomi_side_right.png')
longnu_sprite.save('assets/ui/loading/actors/longnu_side_right.png')

# Animation step frames (-2px offset for stepping bob)
nomi_step = Image.new('RGBA', (nomi_w, nomi_h), (0, 0, 0, 0))
nomi_step.paste(nomi_sprite, (0, -2), nomi_sprite)
nomi_step.save('assets/ui/loading/actors/nomi_side_walk_1.png')
nomi_sprite.save('assets/ui/loading/actors/nomi_side_walk_0.png')

longnu_step = Image.new('RGBA', (longnu_w, longnu_h), (0, 0, 0, 0))
longnu_step.paste(longnu_sprite, (0, -2), longnu_sprite)
longnu_step.save('assets/ui/loading/actors/longnu_side_walk_1.png')
longnu_sprite.save('assets/ui/loading/actors/longnu_side_walk_0.png')

print(f'Successfully saved pixel-aligned 2-head chibi sprites: Nomi {nomi_sprite.size}, Longnu {longnu_sprite.size}')
