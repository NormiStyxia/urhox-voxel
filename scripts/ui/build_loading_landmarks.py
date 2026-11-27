#!/usr/bin/env python3
"""
Generate polished, handcrafted 64x64 pixel landmarks for loading screen.
Strict pixel grid, zero anti-aliasing, rich layered palettes.
"""
from PIL import Image, ImageDraw

def create_tree_landmark():
    img = Image.new('RGBA', (64, 64), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    C_OUTLINE     = (18, 28, 34, 255)
    C_LEAF_SHADOW = (22, 38, 32, 255)
    C_LEAF_DEEP   = (34, 58, 46, 255)
    C_LEAF_MID    = (52, 88, 68, 255)
    C_LEAF_LIGHT  = (82, 130, 96, 255)
    C_LEAF_TOP    = (126, 174, 130, 255)

    C_BARK_DARK   = (38, 26, 18, 255)
    C_BARK_MID    = (68, 46, 32, 255)
    C_BARK_LIGHT  = (102, 72, 48, 255)

    C_ROOF_RED    = (138, 54, 40, 255)
    C_ROOF_DARK   = (92, 34, 26, 255)
    C_WOOD_PLANK  = (120, 86, 58, 255)
    C_LANTERN_RED = (224, 68, 48, 255)
    C_GOLD_BRIGHT = (255, 224, 110, 255)
    C_GOLD_GLOW1  = (245, 196, 80, 160)
    C_GOLD_GLOW2  = (245, 196, 80, 70)

    C_STONE_DARK  = (48, 62, 60, 255)
    C_STONE_MID   = (86, 104, 100, 255)
    C_STONE_LIGHT = (142, 160, 154, 255)
    C_MOSS        = (64, 94, 72, 255)
    C_CLOUD       = (218, 228, 226, 230)
    C_CLOUD_SHAD  = (154, 172, 176, 230)

    # 1. Base cliff & Stone Stairs (山脚青石台阶)
    for y in range(54, 63):
        w = 26 + (y - 54) * 2
        d.line([(32 - w, y), (32 + w, y)], fill=C_STONE_MID)
    d.line([(10, 56), (54, 56)], fill=C_STONE_LIGHT)
    d.line([(8, 59), (56, 59)], fill=C_STONE_LIGHT)
    d.line([(6, 62), (58, 62)], fill=C_STONE_DARK)
    d.point((14, 55), fill=C_MOSS)
    d.point((15, 55), fill=C_MOSS)
    d.point((48, 58), fill=C_MOSS)

    # 2. Gnarled Trunk (苍劲巨树树干)
    trunk_pts = [
        (26, 32, 34, 32),
        (25, 36, 35, 36),
        (24, 40, 36, 40),
        (23, 44, 37, 44),
        (22, 48, 38, 48),
        (20, 52, 39, 52),
        (18, 55, 40, 55),
    ]
    for x1, y1, x2, y2 in trunk_pts:
        d.line([(x1, y1), (x2, y2)], fill=C_BARK_MID)
        d.point((x1, y1), fill=C_OUTLINE)
        d.point((x2, y2), fill=C_OUTLINE)

    # Bark ridges
    d.line([(27, 34), (25, 54)], fill=C_BARK_DARK)
    d.line([(31, 33), (29, 53)], fill=C_BARK_LIGHT)
    d.line([(33, 35), (34, 51)], fill=C_BARK_DARK)

    # 3. Inn Pavilion on Right (客栈挑檐与暖红灯笼)
    # Support pillars
    d.line([(38, 44), (38, 56)], fill=C_BARK_DARK)
    d.line([(48, 46), (48, 56)], fill=C_BARK_DARK)
    # Deck
    d.rectangle([36, 43, 50, 44], fill=C_WOOD_PLANK)
    # Flying roof eaves (飞檐)
    d.polygon([(34, 42), (43, 36), (52, 42)], fill=C_ROOF_RED)
    d.line([(33, 42), (53, 42)], fill=C_ROOF_DARK)
    d.point((33, 41), fill=C_ROOF_RED) # upturned eave left
    d.point((53, 41), fill=C_ROOF_RED) # upturned eave right

    # Hanging Lantern (带暖黄光晕)
    d.line([(43, 44), (43, 45)], fill=C_OUTLINE)
    d.rectangle([42, 46, 44, 49], fill=C_LANTERN_RED)
    d.point((43, 47), fill=C_GOLD_BRIGHT)
    d.point((43, 48), fill=C_GOLD_BRIGHT)
    # Glow halos
    for gx, gy in [(41, 47), (45, 47), (43, 45), (43, 50)]:
        d.point((gx, gy), fill=C_GOLD_GLOW1)
    for gx, gy in [(40, 47), (46, 47), (43, 51), (42, 45), (44, 45), (42, 50), (44, 50)]:
        d.point((gx, gy), fill=C_GOLD_GLOW2)

    # 4. Sacred Tree Canopy (苍翠巨冠分块排布)
    clusters = [
        # (cx, cy, rx, ry)
        (28, 20, 19, 14),
        (18, 24, 13, 11),
        (38, 22, 14, 12),
        (28, 12, 14, 9),
        (13, 28, 9, 8),
        (42, 28, 10, 8),
    ]
    # Outline
    for cx, cy, rx, ry in clusters:
        d.ellipse([cx - rx - 1, cy - ry - 1, cx + rx + 1, cy + ry + 1], fill=C_OUTLINE)
    # Shadow
    for cx, cy, rx, ry in clusters:
        d.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=C_LEAF_SHADOW)
    # Deep Green
    for cx, cy, rx, ry in clusters:
        d.ellipse([cx - rx + 1, cy - ry + 1, cx + rx - 1, cy + ry - 1], fill=C_LEAF_DEEP)
    # Mid Green
    for cx, cy, rx, ry in clusters:
        d.ellipse([cx - rx + 3, cy - ry + 1, cx + rx - 2, cy + ry - 3], fill=C_LEAF_MID)
    # Light Green
    for cx, cy, rx, ry in clusters:
        d.ellipse([cx - rx + 5, cy - ry + 1, cx + rx - 4, cy + ry - 5], fill=C_LEAF_LIGHT)

    # Top sunlit flecks
    d.line([(24, 7), (32, 7)], fill=C_LEAF_TOP)
    d.line([(22, 8), (34, 8)], fill=C_LEAF_TOP)
    d.line([(14, 18), (22, 18)], fill=C_LEAF_TOP)
    d.line([(34, 16), (42, 16)], fill=C_LEAF_TOP)

    # 5. Little floating pixel cloud
    d.ellipse([4, 14, 13, 19], fill=C_CLOUD)
    d.ellipse([9, 12, 17, 18], fill=C_CLOUD)
    d.line([(5, 19), (16, 19)], fill=C_CLOUD_SHAD)

    return img

def create_home_landmark():
    img = Image.new('RGBA', (64, 64), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    C_OUTLINE     = (18, 28, 34, 255)
    C_GRASS_DEEP  = (42, 64, 52, 255)
    C_GRASS_MID   = (64, 94, 74, 255)
    C_GRASS_LIGHT = (94, 134, 102, 255)

    C_STONE_DARK  = (68, 78, 80, 255)
    C_STONE_MID   = (124, 138, 138, 255)
    C_STONE_LIGHT = (182, 194, 192, 255)
    C_STONE_WHITE = (224, 234, 232, 255)

    C_WATER_DARK  = (36, 74, 98, 255)
    C_WATER_MID   = (62, 118, 148, 255)
    C_WATER_LIGHT = (118, 182, 208, 255)
    C_WATER_SHINE = (184, 228, 242, 255)

    C_WOOD_DARK   = (62, 42, 28, 255)
    C_WOOD_LIGHT  = (112, 78, 52, 255)

    C_GOLD_SPARK  = (242, 198, 92, 255)
    C_GOLD_SOFT   = (242, 198, 92, 130)

    # 1. Floating Island Under-crag (悬空浮岛岩层基底)
    for x in range(4, 60):
        top_y = 48 - int(abs(x - 32) * 0.08)
        bot_y = 57 + int((16 - abs(x - 32)) * 0.38)
        if bot_y >= top_y:
            d.line([(x, top_y), (x, bot_y)], fill=C_STONE_DARK)
            d.point((x, top_y), fill=C_GRASS_DEEP)
            d.point((x, top_y + 1), fill=C_GRASS_MID)
    # Island bottom stalactite teeth
    for px, py in [(20, 58), (26, 61), (32, 63), (38, 60), (44, 58)]:
        d.line([(px, 57), (px, py)], fill=C_OUTLINE)

    # Grass highlights
    d.line([(10, 47), (24, 47)], fill=C_GRASS_LIGHT)
    d.line([(34, 46), (52, 46)], fill=C_GRASS_LIGHT)

    # 2. Reflecting Pond on Left (倒影池塘与木栈桥)
    d.ellipse([8, 43, 27, 51], fill=C_WATER_DARK)
    d.ellipse([10, 44, 25, 50], fill=C_WATER_MID)
    d.line([(13, 46), (22, 46)], fill=C_WATER_LIGHT)
    d.line([(12, 48), (19, 48)], fill=C_WATER_SHINE)

    # Pier
    d.rectangle([23, 45, 30, 47], fill=C_WOOD_DARK)
    d.line([(23, 45), (30, 45)], fill=C_WOOD_LIGHT)
    d.line([(25, 47), (25, 51)], fill=C_WOOD_DARK)

    # 3. Ancient Doric Columns (多立克残柱与拱石)
    # Pillar A (Main tall intact column)
    d.rectangle([34, 22, 40, 46], fill=C_STONE_MID)
    # Fluting
    d.line([(35, 24), (35, 44)], fill=C_STONE_WHITE)
    d.line([(37, 24), (37, 44)], fill=C_STONE_LIGHT)
    d.line([(39, 24), (39, 44)], fill=C_STONE_DARK)
    # Capital and Base
    d.rectangle([33, 20, 41, 22], fill=C_STONE_WHITE)
    d.rectangle([33, 45, 41, 47], fill=C_STONE_LIGHT)
    d.line([(32, 20), (42, 20)], fill=C_OUTLINE)
    d.line([(32, 47), (42, 47)], fill=C_OUTLINE)
    # Moss patch
    d.point((34, 21), fill=C_GRASS_LIGHT)
    d.point((35, 21), fill=C_GRASS_MID)

    # Pillar B (Broken stub on right)
    d.rectangle([45, 33, 50, 46], fill=C_STONE_MID)
    d.line([(46, 35), (46, 44)], fill=C_STONE_WHITE)
    d.line([(49, 35), (49, 44)], fill=C_STONE_DARK)
    d.rectangle([44, 45, 51, 47], fill=C_STONE_LIGHT)
    # Jagged top
    d.point((45, 33), fill=C_STONE_WHITE)
    d.point((47, 32), fill=C_STONE_WHITE)
    d.point((49, 34), fill=C_GRASS_MID)

    # 4. Floating rewind motes & forge sparks (回溯水痕与锻造星火)
    d.point((18, 40), fill=C_GOLD_SPARK)
    d.point((19, 40), fill=C_GOLD_SOFT)
    d.point((37, 15), fill=C_GOLD_SPARK)
    d.point((38, 16), fill=C_GOLD_SOFT)
    d.point((42, 26), fill=C_GOLD_SPARK)
    d.point((48, 22), fill=C_GOLD_SOFT)

    return img

def create_ruins_landmark():
    img = Image.new('RGBA', (64, 64), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    C_OUTLINE     = (18, 28, 34, 255)
    C_GRASS       = (52, 78, 62, 255)
    C_STONE_DARK  = (58, 68, 70, 255)
    C_STONE_MID   = (112, 126, 126, 255)
    C_STONE_LIGHT = (174, 186, 184, 255)
    C_STONE_WHITE = (220, 230, 228, 255)

    C_GOLD_DEEP   = (154, 114, 42, 255)
    C_GOLD_MID    = (218, 168, 68, 255)
    C_GOLD_LIGHT  = (255, 218, 112, 255)

    C_CYAN_CORE   = (255, 255, 255, 255)
    C_CYAN_BRIGHT = (142, 224, 242, 255)
    C_CYAN_MID    = (82, 164, 194, 255)
    C_CYAN_GLOW   = (82, 164, 194, 90)

    # 1. Circular Step Plaza (圆形台阶遗迹基座)
    for y in range(48, 61):
        w = 24 + (y - 48) * 2
        d.line([(32 - w, y), (32 + w, y)], fill=C_STONE_MID)
    d.line([(6, 50), (58, 50)], fill=C_STONE_WHITE)
    d.line([(4, 54), (60, 54)], fill=C_STONE_LIGHT)
    d.line([(2, 58), (62, 58)], fill=C_STONE_DARK)

    # Grass in stone cracks
    d.point((14, 49), fill=C_GRASS)
    d.point((15, 48), fill=C_GRASS)
    d.point((48, 49), fill=C_GRASS)
    d.point((49, 48), fill=C_GRASS)

    # 2. Sundial Stone Arch (半埋地面的罗马时钟日晷石拱)
    d.arc([12, 12, 52, 48], start=180, end=360, fill=C_OUTLINE, width=5)
    d.arc([13, 13, 51, 47], start=180, end=360, fill=C_STONE_LIGHT, width=3)
    d.arc([15, 15, 49, 45], start=180, end=360, fill=C_STONE_MID, width=2)

    # Inner Gold Dial Ring (金色表盘与刻度)
    d.arc([18, 18, 46, 42], start=182, end=358, fill=C_GOLD_MID, width=2)
    # Roman Numerals
    d.point((32, 17), fill=C_GOLD_LIGHT) # XII
    d.point((23, 22), fill=C_GOLD_LIGHT) # X
    d.point((41, 22), fill=C_GOLD_LIGHT) # II
    d.point((18, 29), fill=C_GOLD_LIGHT) # IX
    d.point((46, 29), fill=C_GOLD_LIGHT) # III

    # Sundial Gnomon / Broken Clock Hands
    d.line([(32, 34), (32, 20)], fill=C_GOLD_LIGHT) # Vertical hand
    d.line([(32, 34), (43, 28)], fill=C_GOLD_DEEP)  # Tilted broken hand

    # 3. Glowing Time Catalyst Sphere (蓝白时间催化核心)
    for r in range(4, 0, -1):
        d.ellipse([32 - r, 34 - r, 32 + r, 34 + r], fill=C_CYAN_MID)
    d.ellipse([30, 32, 34, 36], fill=C_CYAN_BRIGHT)
    d.point((32, 34), fill=C_CYAN_CORE)
    d.point((31, 33), fill=C_CYAN_CORE)
    # Soft cyan aura
    for ax, ay in [(27, 34), (37, 34), (32, 29), (32, 39)]:
        d.point((ax, ay), fill=C_CYAN_GLOW)

    # 4. Floating Relic Shards (悬浮石块)
    d.rectangle([8, 20, 12, 25], fill=C_STONE_LIGHT)
    d.point((8, 20), fill=C_OUTLINE)
    d.point((10, 19), fill=C_CYAN_MID)

    d.rectangle([51, 15, 55, 19], fill=C_STONE_WHITE)
    d.point((53, 14), fill=C_CYAN_MID)

    return img

if __name__ == '__main__':
    tree = create_tree_landmark()
    tree.save('assets/ui/loading/landmark_tree.png')
    home = create_home_landmark()
    home.save('assets/ui/loading/landmark_home.png')
    ruins = create_ruins_landmark()
    ruins.save('assets/ui/loading/landmark_ruins.png')
    print('Refined 3 landmark icons.')
