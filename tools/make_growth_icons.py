# Made module/images/growth_on*.png and growth_off*.png: the map editor's tree growth button, a drawn
# tree on parchment with arrows (green: on; black and crossed out: off). Only used while building.
import math
import os
from PIL import Image, ImageDraw

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'module', 'images')
SIZE, SS = 44, 8
S = SIZE * SS
INK = (52, 36, 20)


def disc(d, x, y, r, fill):
    d.ellipse([(x - r) * SS, (y - r) * SS, (x + r) * SS, (y + r) * SS], fill=fill)


def crown_mask(grow):
    mask = Image.new('L', (S, S), 0)
    d = ImageDraw.Draw(mask)
    for x, y, r in ((22, 15.5, 5.4), (16.2, 19.2, 4.8), (27.8, 19.2, 4.8), (18, 24, 4.6), (26, 24, 4.6), (22, 21, 6)):
        disc(d, x, y, r + grow, 255)
    return mask


def arrow(d, x, y, angle, length, colour, halo):
    dx, dy = math.cos(math.radians(angle)), -math.sin(math.radians(angle))
    tip = (x + dx * length, y + dy * length)
    for extra, ink in ((0.8, halo), (0, colour)):
        w = 1.7 + 2 * extra
        neck = (tip[0] - dx * 2.6, tip[1] - dy * 2.6)
        a = (x - dx * extra, y - dy * extra)
        d.line([(a[0] * SS, a[1] * SS), (neck[0] * SS, neck[1] * SS)], fill=ink, width=int(w * SS))
        point = (tip[0] + dx * extra * 1.4, tip[1] + dy * extra * 1.4)
        side = 2.6 + extra
        back = (neck[0] - dx * extra, neck[1] - dy * extra)
        d.polygon([(point[0] * SS, point[1] * SS), ((back[0] - dy * side) * SS, (back[1] + dx * side) * SS),
                   ((back[0] + dy * side) * SS, (back[1] - dx * side) * SS)], fill=ink)


def icon(on, hover):
    paper = (240, 218, 168) if hover else (222, 196, 142)
    img = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([0, 0, S - 1, S - 1], 4 * SS, fill=INK + (255,))
    d.rounded_rectangle([SS, SS, S - 1 - SS, S - 1 - SS], 3 * SS, fill=paper + (255,))
    # trunk with roots and a line of ground
    trunk = [(20.6, 26), (20.2, 34), (17.4, 37.4), (26.6, 37.4), (23.8, 34), (23.4, 26)]
    d.polygon([(x * SS, y * SS) for x, y in trunk], fill=INK + (255,))
    inner = [(21.7, 26), (21.5, 34.2), (20, 36.3), (24, 36.3), (22.5, 34.2), (22.3, 26)]
    d.polygon([(x * SS, y * SS) for x, y in inner], fill=paper + (255,))
    d.line([(11 * SS, 37.6 * SS), (33 * SS, 37.6 * SS)], fill=INK + (255,), width=int(1.2 * SS))
    img.paste(INK + (255,), (0, 0), crown_mask(1.2))
    img.paste(paper + (255,), (0, 0), crown_mask(0))
    d = ImageDraw.Draw(img)
    for x, y, r in ((18.5, 20, 2.6), (25, 17.5, 2.6), (23.5, 24.5, 2.4)):       # pen strokes in the crown
        d.arc([(x - r) * SS, (y - r) * SS, (x + r) * SS, (y + r) * SS], 20, 150, fill=INK + (255,), width=SS)
    colour = (28, 140, 32, 255) if on else (12, 10, 8, 255)
    for x, y, angle in ((22, 8.8, 90), (12.6, 13.6, 135), (31.4, 13.6, 45), (9.6, 24, 180), (34.4, 24, 0)):
        arrow(d, x, y, angle, 6.2, colour, paper + (255,))
    if not on:
        for a, b in (((13, 6), (31, 38)), ((31, 6), (13, 38))):
            d.line([(a[0] * SS, a[1] * SS), (b[0] * SS, b[1] * SS)], fill=(110, 8, 8, 255), width=int(3.4 * SS))
        for a, b in (((13.3, 6.5), (30.7, 37.5)), ((30.7, 6.5), (13.3, 37.5))):
            d.line([(a[0] * SS, a[1] * SS), (b[0] * SS, b[1] * SS)], fill=(212, 26, 22, 255), width=int(2 * SS))
    small = img.resize((SIZE, SIZE), Image.LANCZOS)
    px = small.load()
    for y in range(SIZE):
        for x in range(SIZE):
            r, g, b, a = px[x, y]
            px[x, y] = (r, g, b, 255 if a >= 110 else 0)       # the blit is all or nothing per pixel
    return small


for on in (True, False):
    for hover in (False, True):
        icon(on, hover).save(os.path.join(OUT, 'growth_%s%s.png' % ('on' if on else 'off', '_hover' if hover else '')))
print('ok')
