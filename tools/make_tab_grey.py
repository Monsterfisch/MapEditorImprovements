"""Grey copies of the map editor's unit and ruin tab pictures (interface_buttons.gm1 81, 85, 104)
for module/images: shown in games while the player has no keep and granary, where the game
itself draws a hand. usage: python tools/make_tab_grey.py <game folder>"""
import os, sys
from PIL import Image
sys.path.insert(0, os.path.join(os.environ["TEMP"], "shcw", "autosave", "gm"))
import gm1

game = sys.argv[1] if len(sys.argv) > 1 else r"H:\steam\steamapps\common\reconquista_test"
out = os.path.join(os.path.dirname(__file__), "..", "module", "images")
d, typ, num, offs, sizes, heads, base = gm1.load(os.path.join(game, "gm", "interface_buttons.gm1"))
for name, picture in (("tab_ruins_grey", 81), ("tab_european_grey", 85), ("tab_arabian_grey", 104)):
    w, h, _, _ = heads[picture]
    img = gm1.decode(d, typ, offs[picture], sizes[picture], w, h, base)
    px = img.load()
    for y in range(h):
        for x in range(w):
            r, g, b, a = px[x, y]
            v = int((0.299 * r + 0.587 * g + 0.114 * b) * 0.85)
            px[x, y] = (v, v, v, a)
    img.save(os.path.join(out, name + ".png"))
    print(name, w, h)
