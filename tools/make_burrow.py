"""Writes data/maps/burrow.json. Run from the project folder:  python tools/make_burrow.py

The map is mirrored left to right, so the left half is described here and the
right half is generated. Heights of things that stand on the ground are hints;
the game drops them onto the terrain when the map loads.
"""
import json

W = 4400
TOP = 640         # top of the play area
H = 2180          # bottom of the play area
C = W // 2

FLOOR = 1980      # tunnel, bunker, hill foot and fort ledges
TERRACE = 1820
ROOM = 1664       # side rooms and their terraces
SUMMIT = 1470


def mx(x):
    return W - x


def mirror_pts(pts):
    return [[mx(x), y] for x, y in reversed(pts)]


def flat(pts, raw=False):
    out = ["raw"] if raw else []
    for x, y in pts:
        out += [x, y]
    return out


def box(x0, y0, x1, y1):
    return [[x0, y0], [x1, y0], [x1, y1], [x0, y1]]


def mirror_rect(r):
    x, y, w, h = r[:4]
    return [mx(x) - w, y, w, h] + r[4:]


# --- The hill: one rock mass, terraced, from pit to pit ---------------------------
# Two extra points close to the foot corner keep that corner square, so the
# ferry has a clean edge to dock against.
hill_left = [
    [640, H + 100], [640, 2030], [640, FLOOR], [680, FLOOR],
    [820, FLOOR], [1080, TERRACE], [1260, TERRACE],
    [1520, 1660], [1640, 1660], [1880, 1510], [2020, SUMMIT], [C, SUMMIT],
]
hill = hill_left + mirror_pts(hill_left[:-1])

# --- Hollows ----------------------------------------------------------------------
tunnel = box(780, 1860, mx(780), FLOOR)
bunker = box(1960, 1760, mx(1960), FLOOR)
shaft = box(C - 60, 1440, C + 60, 1800)
well = box(C - 52, FLOOR, C + 52, FLOOR + 24)      # the lift sinks flush with the floor
room_left = box(1600, 1540, C - 50, ROOM)
room_right = box(C + 50, 1540, mx(1600), ROOM)

polys = [flat(hill)]
caves = [flat(tunnel), flat(bunker, raw=True), flat(shaft, raw=True), flat(well, raw=True),
         flat(room_left), flat(room_right)]

# --- Built things (exact rectangles) --------------------------------------------------
left_rects = [
    [-40, FLOOR, 340, H - FLOOR + 120],          # fort ledge (rock)
    [40, 1740, 220, 24, "fort"],                  # fort roof
    [40, 1764, 24, 216, "fort"],                  # fort rear wall
]
solids = []
for r in left_rects:
    solids.append(r)
    solids.append(mirror_rect(r))
solids += [
    [C - 120, 1300, 240, 20, "fort"],             # tower deck
    [C - 140, 1150, 280, 20, "fort"],             # tower roof
    [C - 120, 1320, 16, 60, "fort"],              # tower side screens
    [C + 104, 1320, 16, 60, "fort"],
]

flags = [[150, 1740, "#ff7f1f"], [mx(150), 1740, "#2ed3c6"], [C, 1150, "#ffd93b"]]


def pair(items, make):
    """Adds an item and its mirror image."""
    for it in items:
        yield make(it, False)
        yield make(it, True)


# --- Toys -----------------------------------------------------------------------------
pads = []
for (x, y, vx, vy) in [(720, FLOOR, 520, -1280), (200, 1740, 820, -900)]:
    pads.append({"pos": [x, y], "vel": [vx, vy]})
    pads.append({"pos": [mx(x), y], "vel": [-vx, vy]})

rings = [{"pos": [C, 960]}]
for (x, y) in [(1500, 1240), (880, 1560)]:
    rings.append({"pos": [x, y]})
    rings.append({"pos": [mx(x), y]})

teleporters = [
    {"a": [110, FLOOR], "b": [2620, ROOM]},
    {"a": [mx(110), FLOOR], "b": [mx(2620), ROOM]},
]

hazards = [
    {"rect": [300, 2076, 340, 250], "kill": True, "kind": "lava"},
    {"rect": [mx(640), 2076, 340, 250], "kill": True, "kind": "lava"},
]

barrels = []
for (x, y) in [(1320, FLOOR), (1362, FLOOR), (2050, SUMMIT), (C - 110, ROOM)]:
    barrels.append({"pos": [x, y]})
    barrels.append({"pos": [mx(x), y]})

# A second crate at the same spot lands on top of the first: each one is dropped
# onto whatever is already there.
crates = []
for (x, y) in [(1130, FLOOR), (1130, FLOOR), (2040, FLOOR), (1690, ROOM)]:
    for px in (x, mx(x)):
        crates.append({"pos": [px, y]})

platforms = [
    {"from": [310, FLOOR], "to": [514, FLOOR], "size": [116, 20], "speed": 110, "pause": 1.2},
    {"from": [mx(310) - 116, FLOOR], "to": [mx(514) - 116, FLOOR], "size": [116, 20], "speed": 110, "pause": 1.2},
    {"from": [C - 48, FLOOR], "to": [C - 48, 1464], "size": [96, 20], "speed": 190, "pause": 1.5},
]

# --- Spawns and pickups -------------------------------------------------------------------
spawns = []
for (x, y) in [(170, FLOOR), (790, FLOOR), (1170, TERRACE), (1580, 1660), (1400, FLOOR),
               (2000, ROOM), (2060, SUMMIT), (C - 90, 1300)]:
    spawns.append([x, y])
    spawns.append([mx(x), y])

pickups = [
    {"kind": "weapon", "item": "sniper", "pos": [C, 1150], "respawn": 30},
    {"kind": "boost", "pos": [C, 1300], "respawn": 35},
    {"kind": "weapon", "item": "rocket", "pos": [1990, FLOOR], "respawn": 30},
    {"kind": "armor", "pos": [mx(1990), FLOOR], "respawn": 25},
]
for (kind, item, x, y, respawn) in [
        ("weapon", "shotgun", 1500, FLOOR, 20), ("weapon", "rifle", 1200, TERRACE, 20),
        ("health", None, 1960, ROOM, 15), ("health", None, 100, 1740, 15), ("grenades", None, 660, FLOOR, 20)]:
    for px in (x, mx(x)):
        d = {"kind": kind, "pos": [px, y], "respawn": respawn}
        if item:
            d["item"] = item
        pickups.append(d)

# --- Scenery ----------------------------------------------------------------------------
props = []
for (x, y) in [(1250, 1866), (1750, 1866), (2060, 1766), (1900, 1546)]:
    for px in (x, mx(x)):
        props.append({"kind": "lantern", "pos": [px, y], "ground": False})
for (x, y, h) in [(C - 110, 1300, 130), (250, FLOOR, 216)]:
    for px in (x, mx(x)):
        props.append({"kind": "post", "pos": [px, y], "h": h})

m = {
    "id": "burrow",
    "name": "Burrow Hill",
    "theme": "highlands",
    "_comment": ("Generated by tools/make_burrow.py; edit that and rerun it, or edit this file directly. "
                 "polys are solid rock, caves are cut out of them, solids are exact rectangles."),
    "bounds": [0, TOP, W, H - TOP],
    "horizon": FLOOR + 20,
}

lines = ["{"]
for k, v in m.items():
    lines.append('  %s: %s,' % (json.dumps(k), json.dumps(v)))
blocks = [("polys", polys), ("caves", caves), ("solids", solids), ("flags", flags), ("props", props),
          ("pads", pads), ("rings", rings), ("teleporters", teleporters), ("hazards", hazards),
          ("barrels", barrels), ("crates", crates), ("platforms", platforms),
          ("spawns", spawns), ("pickups", pickups)]
for n, (name, items) in enumerate(blocks):
    lines.append('  %s: [' % json.dumps(name))
    for i, it in enumerate(items):
        lines.append('    %s%s' % (json.dumps(it), ',' if i < len(items) - 1 else ''))
    lines.append('  ]' + (',' if n < len(blocks) - 1 else ''))
lines.append("}")
open('data/maps/burrow.json', 'w', encoding='utf-8', newline='\n').write("\n".join(lines) + "\n")
print("wrote burrow.json:", ", ".join("%d %s" % (len(items), name) for name, items in blocks))
