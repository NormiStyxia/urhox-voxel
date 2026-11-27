# 神木夜景验收：对每张截图取「树冠上沿 / 叶团暗部 / 客栈木墙」三块区域的平均色，
# 与望舒客栈参考（docs/research/r22-offline/wangshu/4562887-1.jpg）对照色相 / 饱和度 / 明度。
#   python3 scripts/ruins/tests/tree_night_metrics.py <前缀>   例：tnS1_
import colorsys, sys
from PIL import Image

def hls(im, box):
    W, H = im.size
    a, b, c, d = box
    r = im.crop((int(a * W), int(b * H), int(c * W), int(d * H))).resize((1, 1), Image.BOX).getpixel((0, 0))
    h, l, s = colorsys.rgb_to_hls(*[x / 255 for x in r])
    return r, h * 360, s, l

REF = ('docs/research/r22-offline/wangshu/4562887-1.jpg', {
    'canopy_top': (0.40, 0.17, 0.62, 0.30), 'canopy_dark': (0.75, 0.35, 0.88, 0.48), 'wood_wall': (0.58, 0.66, 0.66, 0.74)})
OURS = ('screenshots/{}tree_n_wide.png', {
    'canopy_top': (0.30, 0.03, 0.55, 0.12), 'canopy_dark': (0.05, 0.22, 0.30, 0.32), 'wood_wall': (0.53, 0.40, 0.58, 0.55)})

def report(path, boxes):
    im = Image.open(path).convert('RGB')
    for k, box in boxes.items():
        r, h, s, l = hls(im, box)
        print('  %-12s rgb=%-16s hue=%3.0f sat=%.2f light=%.2f' % (k, r, h, s, l))

print('reference', REF[0]); report(*REF)
if len(sys.argv) > 1:
    p = OURS[0].format(sys.argv[1])
    print('ours', p); report(p, OURS[1])
