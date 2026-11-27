#!/usr/bin/env python3
"""
Master pixel artist pass for 2-head-tall full-body Chibi Nomi and Chibi Longnu.
Each frame is 40x48 px, pixel-perfect, crisp ink outlines, zero mixels.
"""
from PIL import Image, ImageDraw

def render_nomi_chibi(walk_frame=0):
    # Canvas 40x48
    img = Image.new('RGBA', (40, 48), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    # Base palette
    C_OUTLINE = (22, 28, 38, 255)
    C_HAIR_WHITE = (246, 248, 250, 255)
    C_HAIR_SHADOW = (194, 206, 218, 255)
    C_HAIR_DEEP = (148, 162, 178, 255)
    C_SKIN = (254, 238, 226, 255)
    C_SKIN_SHADOW = (236, 204, 192, 255)
    C_BLUSH = (248, 178, 172, 255)
    C_EYE_BLUE = (64, 102, 142, 255)
    C_EYE_DARK = (32, 54, 82, 255)
    C_EYE_WHITE = (255, 255, 255, 255)
    C_GOLD = (234, 186, 78, 255)
    C_COAT_NAVY = (42, 58, 82, 255)
    C_COAT_DARK = (28, 38, 56, 255)
    C_COAT_LIGHT = (68, 88, 118, 255)
    C_SHIRT_WHITE = (232, 238, 242, 255)
    C_LEATHER = (136, 96, 62, 255)
    C_LEATHER_DARK = (92, 62, 38, 255)
    C_BOOTS = (44, 38, 42, 255)

    bob = -1 if walk_frame > 0 else 0

    # 1. Hair Back / Shadow
    d.ellipse([5, 5 + bob, 35, 27 + bob], fill=C_HAIR_SHADOW)
    d.ellipse([6, 4 + bob, 34, 25 + bob], fill=C_HAIR_WHITE)

    # 2. Face & Cheeks
    d.rectangle([11, 12 + bob, 29, 23 + bob], fill=C_SKIN)
    d.rectangle([13, 24 + bob, 27, 24 + bob], fill=C_SKIN) # chin
    d.line([(11, 19 + bob), (13, 19 + bob)], fill=C_BLUSH)
    d.line([(27, 19 + bob), (29, 19 + bob)], fill=C_BLUSH)

    # 3. Eyes (Classic Nomi calm blue eyes)
    # Left eye: x=14..17, y=15..19
    d.rectangle([14, 15 + bob, 17, 19 + bob], fill=C_EYE_BLUE)
    d.line([(14, 15 + bob), (17, 15 + bob)], fill=C_EYE_DARK)
    d.point((14, 16 + bob), fill=C_EYE_WHITE)
    # Right eye: x=23..26, y=15..19
    d.rectangle([23, 15 + bob, 26, 19 + bob], fill=C_EYE_BLUE)
    d.line([(23, 15 + bob), (26, 15 + bob)], fill=C_EYE_DARK)
    d.point((23, 16 + bob), fill=C_EYE_WHITE)

    # Tiny neutral mouth
    d.point((20, 22 + bob), fill=(218, 142, 138, 255))

    # 4. Bangs & Ahoge (呆毛与碎刘海)
    # Bangs
    d.polygon([(11, 10 + bob), (15, 15 + bob), (16, 10 + bob)], fill=C_HAIR_WHITE)
    d.polygon([(16, 10 + bob), (20, 16 + bob), (22, 10 + bob)], fill=C_HAIR_WHITE)
    d.polygon([(22, 10 + bob), (25, 14 + bob), (29, 10 + bob)], fill=C_HAIR_WHITE)
    # Ahoge
    d.line([(20, 5 + bob), (22, 1 + bob)], fill=C_HAIR_WHITE)
    d.point((23, 0 + bob), fill=C_HAIR_WHITE)
    d.point((24, 1 + bob), fill=C_HAIR_WHITE)
    d.point((24, 2 + bob), fill=C_HAIR_SHADOW)

    # 5. Twin Curled Locks (两侧标志性卷发束与金铃铛)
    # Left curl
    d.rectangle([5, 18 + bob, 10, 24 + bob], fill=C_HAIR_WHITE)
    d.rectangle([7, 23 + bob, 11, 26 + bob], fill=C_HAIR_WHITE)
    d.point((7, 21 + bob), fill=C_HAIR_DEEP)
    d.rectangle([8, 26 + bob, 10, 28 + bob], fill=C_GOLD) # Gold tie

    # Right curl
    d.rectangle([30, 18 + bob, 35, 24 + bob], fill=C_HAIR_WHITE)
    d.rectangle([29, 23 + bob, 33, 26 + bob], fill=C_HAIR_WHITE)
    d.point((33, 21 + bob), fill=C_HAIR_DEEP)
    d.rectangle([30, 26 + bob, 32, 28 + bob], fill=C_GOLD) # Gold tie

    # Head outlines
    d.arc([6, 4 + bob, 34, 25 + bob], start=180, end=360, fill=C_OUTLINE)
    d.line([(10, 14 + bob), (10, 22 + bob)], fill=C_OUTLINE)
    d.line([(30, 14 + bob), (30, 22 + bob)], fill=C_OUTLINE)

    # 6. Ragged Traveler Coat & Body (破边风衣与旅行斜挎包)
    # Neck & Collar
    d.rectangle([17, 25 + bob, 23, 27 + bob], fill=C_SHIRT_WHITE)
    d.line([(16, 25 + bob), (16, 28 + bob)], fill=C_COAT_DARK)
    d.line([(24, 25 + bob), (24, 28 + bob)], fill=C_COAT_DARK)

    # Torso coat
    d.rectangle([14, 28 + bob, 26, 36 + bob], fill=C_COAT_NAVY)
    d.line([(14, 36 + bob), (26, 36 + bob)], fill=C_COAT_DARK)
    # Coat ragged edge (破边撕裂下摆)
    d.point((15, 37 + bob), fill=C_COAT_NAVY)
    d.point((18, 37 + bob), fill=C_COAT_NAVY)
    d.point((21, 37 + bob), fill=C_COAT_NAVY)
    d.point((24, 37 + bob), fill=C_COAT_NAVY)

    # Leather shoulder strap & pouch
    d.line([(16, 27 + bob), (24, 35 + bob)], fill=C_LEATHER)
    d.point((24, 34 + bob), fill=C_LEATHER_DARK)
    d.point((25, 35 + bob), fill=C_LEATHER)

    # Arms (Hands resting or swinging)
    l_hand_y = 32 + bob
    r_hand_y = 32 + bob
    if walk_frame == 1:
        l_hand_y = 31 + bob
        r_hand_y = 33 + bob
    elif walk_frame == 2:
        l_hand_y = 33 + bob
        r_hand_y = 31 + bob

    d.rectangle([11, 28 + bob, 13, 31 + bob], fill=C_COAT_NAVY)
    d.point((12, l_hand_y), fill=C_SKIN)
    d.rectangle([27, 28 + bob, 29, 31 + bob], fill=C_COAT_NAVY)
    d.point((28, r_hand_y), fill=C_SKIN)

    # 7. Legs & Boots (小短腿小短靴迈步)
    l_foot_y = 42
    r_foot_y = 42
    l_x = 17
    r_x = 23
    if walk_frame == 1:
        l_foot_y = 40
        r_foot_y = 43
        l_x = 16
        r_x = 24
    elif walk_frame == 2:
        l_foot_y = 43
        r_foot_y = 40
        l_x = 18
        r_x = 22

    # Left leg
    d.line([(17, 37 + bob), (l_x, l_foot_y)], fill=C_SHIRT_WHITE)
    d.rectangle([l_x - 1, l_foot_y + 1, l_x + 1, l_foot_y + 3], fill=C_BOOTS)

    # Right leg
    d.line([(23, 37 + bob), (r_x, r_foot_y)], fill=C_SHIRT_WHITE)
    d.rectangle([r_x - 1, r_foot_y + 1, r_x + 1, r_foot_y + 3], fill=C_BOOTS)

    return img

def render_longnu_chibi(walk_frame=0):
    img = Image.new('RGBA', (40, 48), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)

    C_OUTLINE = (22, 24, 32, 255)
    C_HAIR_BLACK = (36, 28, 34, 255)
    C_HAIR_DARK = (24, 18, 22, 255)
    C_HAIR_HILIGHT = (68, 52, 62, 255)
    C_SKIN = (254, 238, 226, 255)
    C_BLUSH = (248, 178, 172, 255)
    C_EYE_RED = (212, 52, 58, 255)
    C_EYE_DARK = (124, 28, 34, 255)
    C_EYE_WHITE = (255, 255, 255, 255)
    C_HORN_PINK = (246, 218, 214, 255)
    C_HORN_RED = (208, 72, 74, 255)
    C_RIBBON = (188, 42, 48, 255)
    C_ROBE_DARK = (30, 26, 34, 255)
    C_ROBE_RED = (156, 38, 44, 255)
    C_BOOTS = (38, 32, 36, 255)
    C_ORB_CYAN = (122, 218, 242, 255)
    C_ORB_WHITE = (255, 255, 255, 255)

    bob = -1 if walk_frame > 0 else 0

    # 1. Cute Dragon Tail on right back (萌萌小龙尾巴)
    d.line([(28, 33 + bob), (34, 30 + bob)], fill=C_HORN_RED, width=2)
    d.point((35, 29 + bob), fill=C_HORN_PINK)

    # 2. Black Hair Base & Cape
    d.ellipse([6, 5 + bob, 34, 27 + bob], fill=C_HAIR_BLACK)
    # Long twin tails behind
    d.rectangle([6, 17 + bob, 10, 31 + bob], fill=C_HAIR_BLACK)
    d.rectangle([30, 17 + bob, 34, 31 + bob], fill=C_HAIR_BLACK)
    # Red hair ribbons
    d.rectangle([6, 17 + bob, 8, 18 + bob], fill=C_RIBBON)
    d.rectangle([32, 17 + bob, 34, 18 + bob], fill=C_RIBBON)

    # 3. Face & Skin
    d.rectangle([11, 12 + bob, 29, 23 + bob], fill=C_SKIN)
    d.rectangle([13, 24 + bob, 27, 24 + bob], fill=C_SKIN)
    d.line([(11, 19 + bob), (13, 19 + bob)], fill=C_BLUSH)
    d.line([(27, 19 + bob), (29, 19 + bob)], fill=C_BLUSH)

    # 4. Eyes (Ruby red cheerful eyes)
    d.rectangle([14, 15 + bob, 17, 19 + bob], fill=C_EYE_RED)
    d.line([(14, 15 + bob), (17, 15 + bob)], fill=C_EYE_DARK)
    d.point((14, 16 + bob), fill=C_EYE_WHITE)

    d.rectangle([23, 15 + bob, 26, 19 + bob], fill=C_EYE_RED)
    d.line([(23, 15 + bob), (26, 15 + bob)], fill=C_EYE_DARK)
    d.point((23, 16 + bob), fill=C_EYE_WHITE)

    # Cute smile
    d.point((19, 22 + bob), fill=(218, 82, 88, 255))
    d.point((20, 22 + bob), fill=(218, 82, 88, 255))

    # 5. Bangs & Dragon Horns (刘海与呆萌粉白渐红龙角)
    d.line([(11, 10 + bob), (14, 14 + bob)], fill=C_HAIR_BLACK)
    d.line([(18, 10 + bob), (20, 15 + bob)], fill=C_HAIR_BLACK)
    d.line([(25, 10 + bob), (28, 14 + bob)], fill=C_HAIR_BLACK)

    # Left horn
    d.line([(11, 6 + bob), (8, 1 + bob)], fill=C_HORN_PINK, width=2)
    d.point((8, 1 + bob), fill=C_HORN_RED)
    d.point((7, 0 + bob), fill=C_HORN_RED)

    # Right horn
    d.line([(29, 6 + bob), (32, 1 + bob)], fill=C_HORN_PINK, width=2)
    d.point((32, 1 + bob), fill=C_HORN_RED)
    d.point((33, 0 + bob), fill=C_HORN_RED)

    # 6. Dark Robe & Glowing Time Crystal Orb (黑斗篷与捧着的发光时之晶石球)
    d.rectangle([14, 26 + bob, 26, 35 + bob], fill=C_ROBE_DARK)
    d.line([(14, 35 + bob), (26, 35 + bob)], fill=C_ROBE_RED) # Red hem trim
    d.point((20, 27 + bob), fill=C_RIBBON) # Chest knot

    # Glowing Time Orb held in both tiny hands
    orb_y = 29 + bob
    d.ellipse([17, orb_y - 2, 23, orb_y + 4], fill=C_ORB_CYAN)
    d.point((20, orb_y), fill=C_ORB_WHITE)
    d.point((21, orb_y + 1), fill=C_ORB_WHITE)
    # Hands on orb sides
    d.point((16, orb_y + 1), fill=C_SKIN)
    d.point((24, orb_y + 1), fill=C_SKIN)

    # 7. Legs & Boots (小短腿小黑靴)
    l_foot_y = 41
    r_foot_y = 41
    l_x = 17
    r_x = 23
    if walk_frame == 1:
        l_foot_y = 39
        r_foot_y = 42
        l_x = 16
        r_x = 24
    elif walk_frame == 2:
        l_foot_y = 42
        r_foot_y = 39
        l_x = 18
        r_x = 22

    d.line([(17, 36 + bob), (l_x, l_foot_y)], fill=C_ROBE_DARK)
    d.rectangle([l_x - 1, l_foot_y + 1, l_x + 1, l_foot_y + 3], fill=C_BOOTS)

    d.line([(23, 36 + bob), (r_x, r_foot_y)], fill=C_ROBE_DARK)
    d.rectangle([r_x - 1, r_foot_y + 1, r_x + 1, r_foot_y + 3], fill=C_BOOTS)

    return img

if __name__ == '__main__':
    for f in range(3):
        n = render_nomi_chibi(f)
        n.save(f'assets/ui/loading/nomi_walk_{f}.png')
        l = render_longnu_chibi(f)
        l.save(f'assets/ui/loading/longnu_walk_{f}.png')
    print('Generated master 2-head chibi sprites for Nomi and Longnu.')
