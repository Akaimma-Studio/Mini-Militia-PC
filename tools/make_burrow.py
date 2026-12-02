"""Writes data/maps/burrow.json. Run from the project folder:  python tools/make_burrow.py

Burrow Hill, west to east: a fort behind a trench and ruins, the main hill
(tunnel, bunker, two cave rooms, lift shaft, summit tower), a ravine crossed
by a rope bridge, a smaller second hill with a stone keep, more ruins, a lava
pit with a ferry, and the east fort. Underneath runs a mine level with a lava
river; overhead float three rock islands and two airships.

Heights of things that stand on the ground are hints: the game drops them
onto the terrain when the map loads.
"""
import json
import math

W = 8000
TOP = 380         # top of the play area
H = 2640          # bottom of the play area
DEEP = H + 100    # rock shapes run down past the bottom edge

FLOOR = 1980      # surface floor: tunnels, hill feet, forts
TERRACE = 1820
ROOM = 1664       # main hill cave rooms
SUMMIT = 1470
MINE = 2460       # mine gallery floor
C1 = 3200         # centre of the main hill


def flat(pts, raw=False):
    out = ["raw"] if raw else []
    for x, y in pts:
        out += [x, y]
    return out


def box(x0, y0, x1, y1):
    return [[x0, y0], [x1, y0], [x1, y1], [x0, y1]]


def mirror(pts, cx):
    return [[2 * cx - x, y] for x, y in reversed(pts)]


# --- Rock ---------------------------------------------------------------------------
# Extra points close to a foot corner keep that corner square (bridge and
# ferry need a clean edge to meet).
west_flank = [[-100, FLOOR], [400, FLOOR], [500, 2070], [900, 2070], [1000, FLOOR], [1300, 1930],
              [1640, FLOOR], [1700, FLOOR], [1700, DEEP], [-100, DEEP]]

hill_left = [[1640, DEEP], [1640, 2030], [1640, FLOOR], [1680, FLOOR], [1820, FLOOR],
             [2080, TERRACE], [2260, TERRACE], [2520, 1660], [2640, 1660], [2880, 1510], [3020, SUMMIT], [C1, SUMMIT]]
main_hill = hill_left + mirror(hill_left[:-1], C1)

second_hill = [[5560, DEEP], [5560, 2030], [5560, FLOOR], [5600, FLOOR], [5700, FLOOR],
               [5940, 1830], [6040, 1830], [6260, 1690], [6320, 1690], [6460, 1600], [6740, 1600],
               [6880, 1690], [6960, 1690], [7100, 1960], [7140, FLOOR], [7200, FLOOR], [7200, DEEP]]

east_flank = [[7140, FLOOR], [8100, FLOOR], [8100, DEEP], [7140, DEEP]]

island_west = [[1700, 900], [1820, 860], [2060, 850], [2180, 900], [2100, 980], [1900, 1010], [1760, 970]]
island_high = [[4960, 760], [5080, 720], [5300, 720], [5400, 770], [5320, 850], [5140, 880], [5000, 830]]
island_east = [[6720, 950], [6840, 910], [7060, 900], [7160, 950], [7080, 1030], [6900, 1050], [6780, 1010]]

ledge_west = [[4740, MINE], [4900, MINE], [4880, 2520], [4740, 2540]]     # ravine, main hill side
ledge_east = [[5420, MINE], [5580, MINE], [5580, 2540], [5440, 2520]]     # ravine, second hill side

polys = [flat(west_flank), flat(main_hill), flat(second_hill), flat(east_flank),
         flat(island_west), flat(island_high), flat(island_east),
         flat(ledge_west, raw=True), flat(ledge_east, raw=True)]

# --- Hollows ------------------------------------------------------------------------
caves = [
    # main hill
    flat(box(1780, 1860, 4620, FLOOR)),                     # tunnel
    flat(box(2960, 1760, 3440, FLOOR), raw=True),           # bunker
    flat(box(C1 - 60, 1440, C1 + 60, 1800), raw=True),      # lift shaft, bunker to summit
    flat(box(C1 - 60, FLOOR, C1 + 60, 2360), raw=True),     # lift shaft, bunker to mine
    flat(box(2600, 1540, C1 - 50, ROOM)),                   # west room
    flat(box(C1 + 50, 1540, 3800, ROOM)),                   # east room
    flat(box(2250, 1960, 2350, 2360), raw=True),            # drop shaft, tunnel to mine
    # mine level
    flat(box(1840, 2340, 4820, MINE)),                      # gallery under the main hill
    flat(box(2700, 2440, 4700, H + 60), raw=True),          # lava channel
    # second hill
    flat(box(5640, 1880, 7160, FLOOR)),                     # tunnel
    flat(box(5980, 1740, 6700, 1832)),                      # room
    flat(box(6000, 1960, 6100, 2360), raw=True),            # drop shaft
    flat(box(5500, 2340, 6900, MINE)),                      # gallery
    # east flank
    flat(box(7420, 1900, 7700, 2140), raw=True),            # lava pit
]

# --- Built things (exact rectangles) ----------------------------------------------------
solids = [
    # west fort and watchtower
    [40, 1740, 220, 24, "fort"], [40, 1764, 24, 216, "fort"],
    [700, 1820, 180, 20, "fort"], [690, 1690, 200, 20, "fort"],
    # west ruins
    [1120, 1830, 30, 170, "stone"], [1380, 1880, 96, 110, "stone"], [1560, 1900, 30, 90, "stone"],
    # main hill tower
    [C1 - 120, 1300, 240, 20, "fort"], [C1 - 140, 1150, 280, 20, "fort"],
    [C1 - 120, 1320, 16, 60, "fort"], [C1 + 104, 1320, 16, 60, "fort"],
    # the lift's landing in the lava channel: an island either side of the lift
    [C1 - 160, MINE, 112, 220, "stone"], [C1 + 48, MINE, 112, 220, "stone"],
    # stepping stones in the ravine
    [4990, MINE, 80, 220, "stone"], [5300, MINE, 80, 220, "stone"],
    # second hill keep
    [6480, 1400, 240, 24, "stone"], [6480, 1424, 24, 100, "stone"], [6696, 1424, 24, 176, "stone"],
    # east ruins and fort
    [7250, 1850, 30, 150, "stone"], [7330, 1900, 70, 100, "stone"],
    [7740, 1740, 220, 24, "fort"], [7936, 1764, 24, 216, "fort"],
]

flags = [[150, 1740, "#ff7f1f"], [7850, 1740, "#2ed3c6"], [C1, 1150, "#ffd93b"], [6600, 1400, "#ff6b9d"]]

# --- Toys -----------------------------------------------------------------------------
pads = [{"pos": [x, y], "vel": [vx, vy]} for (x, y, vx, vy) in [
    (1720, FLOOR, 520, -1280), (4680, FLOOR, -520, -1280),      # feet of the main hill
    (2120, TERRACE, -260, -1500), (4280, TERRACE, 420, -1500),  # terraces, up toward the sky
    (6290, 1690, -520, -1450),                                  # second hill
    (200, 1740, 820, -900), (7800, 1740, -820, -900),           # fort roofs
    (4840, MINE, 160, -1500), (5500, MINE, -160, -1500),        # out of the ravine
]]

rings = [{"pos": [x, y]} for (x, y) in [
    (C1, 960), (2500, 1240), (2300, 1050), (3900, 1240), (4500, 1050), (4900, 880),
    (5160, 1500), (6600, 1300), (6850, 1120), (1300, 1600), (880, 1560),
]]

teleporters = [
    {"a": [110, FLOOR], "b": [6500, 1832]},      # west fort to the second hill's room
    {"a": [7890, FLOOR], "b": [2760, ROOM]},     # east fort to the main hill's west room
    {"a": [2000, MINE], "b": [1940, 870]},       # the mine to the west sky island
]

hazards = [
    {"rect": [2700, 2500, 2920, 240], "kill": True, "kind": "lava"},   # lava river and ravine
    {"rect": [7420, 2060, 280, 140], "kill": True, "kind": "lava"},    # east pit
]

barrels = [{"pos": [x, y]} for (x, y) in [
    (2440, FLOOR), (2482, FLOOR), (4080, FLOOR), (4038, FLOOR), (3350, SUMMIT),
    (C1 - 110, ROOM), (C1 + 110, ROOM), (6700, FLOOR), (6742, FLOOR),
    (2520, MINE), (2562, MINE), (6600, MINE), (620, 2070), (7215, FLOOR), (6680, 1600), (5330, 720),
]]

# A second crate at the same spot lands on top of the first.
crates = [{"pos": [x, y]} for (x, y) in [
    (2130, FLOOR), (2130, FLOOR), (4270, FLOOR), (4270, FLOOR), (3040, FLOOR), (3360, FLOOR),
    (2690, ROOM), (3710, ROOM), (560, 2070), (860, 2070), (5760, FLOOR), (5760, FLOOR),
    (2420, MINE), (6200, MINE), (760, 1820), (6800, 910),
]]
# The rope bridge: ten planks hanging in a shallow curve. They can be shot out.
for i in range(10):
    sag = round(36 * math.sin(math.pi * (i + 0.5) / 10))
    crates.append({"rect": [4770 + 78 * i, FLOOR + sag, 78, 16], "style": "plank", "health": 28, "respawn": 14})

platforms = [
    {"from": [C1 - 48, MINE], "to": [C1 - 48, 1464], "size": [96, 20], "speed": 220, "pause": 1.5},              # main lift
    {"from": [7430, FLOOR], "to": [7574, FLOOR], "size": [116, 20], "speed": 110, "pause": 1.2},                # ferry
    {"from": [2710, MINE], "to": [2920, MINE], "size": [120, 20], "speed": 120, "pause": 1.0, "style": "cart"},
    {"from": [3370, MINE], "to": [4570, MINE], "size": [120, 20], "speed": 170, "pause": 1.2, "style": "cart"},
    {"from": [5105, MINE - 20], "to": [5105, 2110], "size": [110, 20], "speed": 200, "pause": 1.2},             # ravine lift
    {"from": [2400, 820], "to": [4300, 820], "size": [300, 22], "speed": 90, "pause": 2.5, "style": "airship"},
    {"from": [5500, 840], "to": [6350, 900], "size": [300, 22], "speed": 80, "pause": 2.5, "style": "airship"},
]

# Where bots can change level when they cannot see who they are after.
hints = ([{"kind": "down", "pos": [x, FLOOR]} for x in (C1, 2300, 6050, 4790, 5530)]
         + [{"kind": "up", "pos": [x, MINE]} for x in (C1, 2300, 6050, 4830, 5500)])

# --- Spawns and pickups -------------------------------------------------------------------
# The first one must have open sky above it and flat ground either side: the input
# self-test starts there. The tower roof qualifies; the summit below does not (the lift
# carries a runner down the shaft).
spawns = [[C1 - 80, 1150], [3060, SUMMIT], [170, FLOOR], [700, 2070], [1300, 1930], [1790, FLOOR], [2230, TERRACE],
          [2580, 1660], [2400, FLOOR], [4000, FLOOR], [4180, TERRACE], [3340, SUMMIT],
          [3110, 1300], [3290, 1300], [3000, ROOM], [3400, ROOM],
          [5650, FLOOR], [5990, 1830], [6600, 1600], [6500, FLOOR],
          [2100, MINE], [6300, MINE], [7300, FLOOR], [7830, FLOOR], [2040, 850], [6940, 910]]

pickups = [
    {"kind": "weapon", "item": "sniper", "pos": [5180, 720], "respawn": 30},
    {"kind": "weapon", "item": "rocket", "pos": [C1 - 110, MINE], "respawn": 30},
    {"kind": "boost", "pos": [C1, 1300], "respawn": 35},
]
for (kind, item, x, y, respawn) in [
        ("weapon", "shotgun", 2560, FLOOR, 20), ("weapon", "shotgun", 3900, FLOOR, 20), ("weapon", "shotgun", 6300, FLOOR, 20),
        ("weapon", "rifle", 2200, TERRACE, 20), ("weapon", "rifle", 5980, 1830, 20), ("weapon", "rifle", 840, 1820, 20),
        ("health", None, 2960, ROOM, 15), ("health", None, 3440, ROOM, 15), ("health", None, 6600, 1832, 15),
        ("health", None, 100, 1740, 15), ("health", None, 7900, 1740, 15), ("health", None, 6500, MINE, 15),
        ("health", None, 6960, 910, 15),
        ("armor", None, 3390, FLOOR, 25), ("armor", None, 6610, 1600, 25), ("armor", None, 1960, 860, 25),
        ("grenades", None, 1660, FLOOR, 20), ("grenades", None, 7230, FLOOR, 20), ("grenades", None, 800, 2070, 20),
        ("grenades", None, 2200, MINE, 20)]:
    d = {"kind": kind, "pos": [x, y], "respawn": respawn}
    if item:
        d["item"] = item
    pickups.append(d)

# --- Scenery ----------------------------------------------------------------------------
props = []
for (x, y) in [(2100, 1866), (2750, 1866), (3650, 1866), (4300, 1866), (3060, 1766), (3340, 1766),
               (2900, 1546), (3500, 1546), (2100, 2346), (2500, 2346), (3700, 2346), (4400, 2346),
               (5900, 1886), (6500, 1886), (6900, 1886), (6400, 1746), (5800, 2346), (6500, 2346)]:
    props.append({"kind": "lantern", "pos": [x, y], "ground": False})
for (x, y, h) in [(C1 - 110, 1300, 130), (C1 + 110, 1300, 130), (250, FLOOR, 216), (7750, FLOOR, 216),
                  (710, 2070, 250), (870, 2070, 250)]:
    props.append({"kind": "post", "pos": [x, y], "h": h})
for (x, y, h) in [(340, FLOOR, 200), (1220, 1945, 230), (1500, 1960, 180), (7210, FLOOR, 200)]:
    props.append({"kind": "tree", "pos": [x, y], "h": h})
props.append({"kind": "rope", "a": [4760, 1900], "b": [5560, 1900], "sag": 52, "ground": False, "pos": [4760, 1900]})
props.append({"kind": "rail", "a": [2710, MINE], "b": [3040, MINE], "ground": False, "pos": [2710, MINE]})
props.append({"kind": "rail", "a": [3360, MINE], "b": [4690, MINE], "ground": False, "pos": [3360, MINE]})

m = {
    "id": "burrow",
    "name": "Burrow Hill",
    "theme": "highlands",
    "_comment": ("Generated by tools/make_burrow.py; edit that and rerun it, or edit this file directly. "
                 "polys are solid rock, caves are cut out of them, solids are exact rectangles."),
    "bounds": [0, TOP, W, H - TOP],
    "horizon": FLOOR + 20,
    "bots": 5,
}

lines = ["{"]
for k, v in m.items():
    lines.append('  %s: %s,' % (json.dumps(k), json.dumps(v)))
blocks = [("polys", polys), ("caves", caves), ("solids", solids), ("flags", flags), ("props", props),
          ("pads", pads), ("rings", rings), ("teleporters", teleporters), ("hazards", hazards),
          ("barrels", barrels), ("crates", crates), ("platforms", platforms), ("hints", hints),
          ("spawns", spawns), ("pickups", pickups)]
for n, (name, items) in enumerate(blocks):
    lines.append('  %s: [' % json.dumps(name))
    for i, it in enumerate(items):
        lines.append('    %s%s' % (json.dumps(it), ',' if i < len(items) - 1 else ''))
    lines.append('  ]' + (',' if n < len(blocks) - 1 else ''))
lines.append("}")
open('data/maps/burrow.json', 'w', encoding='utf-8', newline='\n').write("\n".join(lines) + "\n")
print("wrote burrow.json:", ", ".join("%d %s" % (len(items), name) for name, items in blocks))
