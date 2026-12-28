"""Mule: 45 m medium freighter. Truck logic: crew cab up front, lattice spine with container racks, engine block aft."""

from mathutils import Matrix, Vector

from .kit import (BLACK, DARK, GREY, METAL, MB, MIRROR, PAINT, STEEL, WHITE, Row, col, col_box, marker, rx, ry, rz)
from .ship_parts import (bent_pipe, container, crew_cab, dish, equipment, floodlight, handrail, ladder, nav_light,
                         nozzle, radiator, rcs, vent_block, whip)

BONE = col(0.80, 0.78, 0.70)
GREEN = col(0.19, 0.34, 0.29)
OCHRE = col(0.70, 0.47, 0.17)
HAZ = col(0.10, 0.10, 0.10)
RUST = col(0.46, 0.21, 0.13)
BLUE = col(0.16, 0.29, 0.42)
LGREY = col(0.55, 0.57, 0.58)

FRAMES = (12.2, 4.5, -3.2, -10.9)          # rack bulkheads
CL, CW, CH = 7.2, 3.3, 3.3
CX, CZ = 3.35, 1.85


def frame(m, y):
    """Rack bulkhead: painted H-frame with gussets and container twist-locks."""
    t = 0.34
    for z in (-3.75, 0.0, 3.75):
        m.box((0, y, z), (10.4, t, 0.42), 0.05, PAINT, GREEN)
    for x in (-5.15, -1.45, 1.45, 5.15):
        m.box((x, y, 0), (0.36, t * 0.96, 7.6), 0.05, PAINT, GREEN)
    for sx in (-1, 1):
        for sz in (-1, 1):
            m.prism([(sx * 1.3, sz * 0.15), (sx * 2.5, sz * 0.15), (sx * 1.3, sz * 1.35)], y - 0.10, y + 0.10, "Y", 0.02, PAINT, GREEN)
            m.prism([(sx * 5.0, sz * 3.6), (sx * 4.0, sz * 3.6), (sx * 5.0, sz * 2.6)], y - 0.10, y + 0.10, "Y", 0.02, PAINT, GREEN)
            m.box((sx * 5.1, y, sz * 3.72), (0.62, 0.62, 0.62), 0.08, METAL, DARK)
            for dy in (-1, 1):
                for x in (2.0, 4.7):
                    m.box((sx * x, y + dy * 0.24, sz * 3.35), (0.26, 0.22, 0.26), 0.04, METAL, OCHRE)
        m.stripes((sx * 5.335, y, 0.95), (0, sx, 0), (0, 0, 1), 0.28, 1.6, 1, OCHRE)
    m.stripes((0, y + t / 2, 3.75), (-1, 0, 0), (0, 0, 1), 4.0, 0.34, 9, OCHRE, off=0.012)


def cab_module(m, glass):
    # lower nose block: side profile extruded across, then stepped cheeks
    prof = [(12.6, -2.9), (12.6, 1.35), (20.9, 1.35), (22.2, 0.55), (22.55, -0.5), (22.3, -1.9), (20.7, -3.0)]
    m.prism(prof, -2.75, 2.75, "X", 0.14, PAINT, BONE)
    for s in (-1, 1):
        ck = [(12.7, -2.4), (12.7, 0.95), (19.6, 0.95), (21.3, 0.1), (21.5, -1.5), (20.0, -2.4)]
        with m.at((0, 0, 0), None if s > 0 else MIRROR):
            m.prism(ck, 2.6, 4.15, "X", 0.16, PAINT, BONE, inset=(1.0, 0.90), pivot=(16.6, -0.7))
            m.prism([(13.6, -0.55), (13.6, 0.25), (19.4, 0.25), (20.1, -0.55)], 4.0, 4.20, "X", 0.04, PAINT, GREEN)
            # side door with ladder, window strip and equipment
            m.box((4.12, 14.7, -1.35), (0.16, 1.1, 1.35), 0.05, METAL, GREY)
            m.quad((4.16, 15.7, 0.42), (4.16, 18.9, 0.42), (4.13, 18.8, 0.75), (4.13, 15.7, 0.75), row=Row("win_big", 0.42))
            m.box((4.07, 17.3, 0.38), (0.16, 3.5, 0.08), 0.02, METAL, DARK)
            m.box((4.05, 17.3, 0.79), (0.16, 3.4, 0.08), 0.02, METAL, DARK)
            vent_block(m, (3.98, 17.9, -1.55), (2.2, 0.95, 0.30), (1, 0, 0), 6)
            handrail(m, [(4.05, 13.9, -0.1 - 0.7), (4.05, 13.9, -1.4), (4.05, 13.9, -2.0)], (1, 0, 0))
            ladder(m, (3.0, 13.0, 1.4), (3.0, 13.0, 3.4), (1, 0, 0))
        rcs(m, (s * 4.0, 20.55, -0.7), (s, 0.25, 0), "RCS_Nose_" + ("R" if s > 0 else "L"), 0.6)
        m.text("FH-207", (s * 4.12, 16.75, -0.15), (0, s, 0), (0, 0, 1), 0.62, WHITE, off=0.10)
        floodlight(m, (s * 2.3, 22.25, -0.55), (s * 0.08, 1, -0.1), 0.62)
        floodlight(m, (s * 1.55, 22.35, -0.55), (s * 0.02, 1, -0.1), 0.62)
    # bumper / docking face
    m.box((0, 22.35, -1.55), (5.0, 0.7, 0.55), 0.14, METAL, DARK)
    m.stripes((0, 22.70, -1.55), (-1, 0, 0), (0, 0, 1), 4.4, 0.40, 9, OCHRE)
    m.lathe([(0, 0.85), (0.35, 0.80), (0.35, 0.60), (0.10, 0.55), (0.10, 0)], 16, (0, 18.0, -2.9), (0, 0, -1), METAL, STEEL)
    vent_block(m, (0, 22.56, -0.70), (2.0, 0.8, 0.3), (0, 1, -0.12), 5)
    m.box((0, 21.45, 1.06), (5.0, 1.0, 0.10), 0.02, PAINT, GREEN, rx(-32))
    for x in (-1.9, 1.9):
        m.box((x, 21.5, 1.02), (0.5, 0.9, 0.24), 0.05, METAL, DARK, rx(-32))
    rcs(m, (0, 21.45, 1.05), (0, 0.45, 1), "RCS_Nose_U", 0.6, {"": (0, 0, 1)})
    rcs(m, (0, 20.0, -2.98), (0, 0, -1), "RCS_Nose_D", 0.6)
    # crew cab on top, plinth behind it
    with m.at((0, 17.6, 1.42)):
        eye = crew_cab(m, glass, 4.0, 4.0, 2.4, BONE, DARK, 2, roof_tint=GREEN)
    marker("Cockpit_Eye", eye, (0, 1, 0), {"forward": "-Z (Godot)"})
    m.box((0, 14.2, 2.35), (4.6, 2.8, 2.1), 0.16, PAINT, BONE, top=(0.86, 0.90))
    equipment(m, (0, 14.2, 3.40), (3.4, 2.0, 0.55), (0, 0, 1), 4, GREY)
    dish(m, (-1.4, 13.1, 4.6), (-0.5, 0.5, 0.75), 0.75, BONE)
    m.beam((-1.4, 13.2, 3.3), (-1.4, 13.15, 4.5), 0.14)
    m.truss((1.3, 13.2, 3.3), (1.3, 13.2, 6.0), 0.36, 0.45, 0.05, tint=GREY)
    m.cyl((1.3, 13.2, 6.0), (1.3, 13.2, 6.12), 0.42, n=10, tint=DARK)
    nav_light(m, (1.3, 13.2, 6.12), (0, 0, 1), "white", "NavLight_Top", 0.18)
    whip(m, (1.55, 13.2, 6.0), (0.1, -0.15, 1), 2.0)
    whip(m, (0.4, 13.0, 3.4), (-0.1, -0.25, 1), 2.6)


def spine(m):
    m.truss((0, 12.6, 0), (0, -11.0, 0), 2.35, 1.95, 0.17, tint=GREY)
    m.box((0, 0.6, 0), (1.15, 23.0, 0.85), 0.10, PAINT, BONE)                    # pressurised crew tunnel
    m.cyl((-0.65, 12.5, -0.82), (-0.65, -10.9, -0.82), 0.20, n=8, tint=OCHRE, mat=PAINT)
    m.cyl((0.65, 12.5, -0.82), (0.65, -10.9, -0.82), 0.20, n=8, tint=RUST, mat=PAINT)
    m.cyl((-0.7, 12.5, 0.80), (-0.7, -10.9, 0.80), 0.12, n=7, tint=STEEL)
    m.cyl((0.7, 12.5, 0.80), (0.7, -10.9, 0.80), 0.12, n=7, tint=STEEL)
    for y in FRAMES:
        frame(m, y)
    # crane rails and trolley on top, skids below
    for s in (-1, 1):
        m.beam((s * 1.45, 12.3, 4.15), (s * 1.45, -11.0, 4.15), 0.22, 0.30, mat=PAINT, tint=OCHRE, caps=True)
        m.beam((s * 5.2, 12.2, -3.95), (s * 5.2, -10.9, -3.95), 0.22, 0.26, tint=DARK, caps=True)
    m.box((0, -7.2, 4.62), (3.4, 1.5, 0.55), 0.08, PAINT, OCHRE)
    m.box((0, -7.2, 5.05), (1.3, 1.1, 0.5), 0.08, METAL, DARK)
    m.beam((0, -7.2, 5.25), (3.9, -3.6, 5.45), 0.42, 0.5, PAINT, OCHRE, caps=True)
    m.cyl((3.9, -3.6, 5.6), (3.9, -3.6, 4.6), 0.07, n=5)
    m.box((3.9, -3.6, 4.55), (0.7, 0.7, 0.25), 0.05, METAL, DARK)
    for y in FRAMES[::3]:
        for s in (-1, 1):
            m.box((s * 3.4, y, -4.15), (0.5, 0.5, 0.6), 0.06, METAL, DARK)
            m.box((s * 3.4, y, -4.55), (1.1, 2.4, 0.22), 0.09, METAL, STEEL, top=(0.8, 0.9))


def engine_block(m):
    # transition collar, main block, tail cowl: chamfered octagon sections
    def octa(w, h, c):
        return [(w, -h + c), (w, h - c), (w - c, h), (-w + c, h), (-w, h - c), (-w, -h + c), (-w + c, -h), (w - c, -h)]
    m.prism(octa(3.1, 2.7, 0.9), -11.0, -12.4, "Y", 0.08, METAL, GREY)
    m.prism(octa(4.6, 3.3, 1.2), -12.2, -18.2, "Y", 0.14, PAINT, BONE)
    m.prism(octa(4.62, 3.32, 1.2), -13.1, -13.9, "Y", 0.0, PAINT, GREEN, drop=lambda n, c: abs(n.y) > 0.9)
    m.prism(octa(4.75, 3.45, 1.25), -15.55, -15.95, "Y", 0.06, METAL, DARK)
    m.prism(octa(4.3, 3.0, 1.1), -18.1, -19.4, "Y", 0.10, METAL, GREY, inset=(1.0, 0.84))
    m.prism(octa(3.4, 2.3, 0.8), -19.3, -19.7, "Y", 0.06, METAL, DARK)
    nozzle(m, (0, -22.4, 0), 1.45, 2.9, "Thruster_Main", 24)
    for s in (-1, 1):
        nozzle(m, (s * 2.95, -21.6, 0), 1.05, 2.2, "Thruster_" + ("R" if s > 0 else "L"), 20)
        with m.at((0, 0, 0), None if s > 0 else MIRROR):
            # side fuel tanks in cradles
            for z in (-1.35, 1.35):
                m.capsule((5.55, -12.6, z), (5.55, -18.0, z), 1.12, 18, 4, PAINT, BONE if z > 0 else OCHRE)
                for y in (-13.9, -16.7):
                    m.lathe([(-0.14, 1.12), (-0.14, 1.2), (0.14, 1.2), (0.14, 1.12)], 18, (5.55, y, z), (0, 1, 0), METAL, DARK)
                    m.box((4.75, y, z), (0.7, 0.4, 0.6), 0.05, METAL, DARK)
            bent_pipe(m, [(5.55, -18.0, 1.35), (5.55, -18.7, 1.35), (4.0, -18.9, 1.0)], 0.13, STEEL)
            bent_pipe(m, [(5.55, -18.0, -1.35), (5.55, -18.7, -1.35), (4.0, -18.9, -1.0)], 0.13, STEEL)
            # X-shaped radiators
            for sz in (-1, 1):
                radiator(m, (2.6, -15.6, sz * 3.25), (0.55, -0.10, sz), (0, 1, 0), 4.6, 4.2, WHITE, 7, 0.14)
            vent_block(m, (2.0, -14.7, 3.28), (1.5, 1.3, 0.32), (0, 0, 1), 5)
            m.box((4.62, -15.0, 0.0), (0.24, 1.8, 0.7), 0.05, METAL, DARK)
        side = "R" if s > 0 else "L"
        rcs(m, (s * 4.35, -18.75, 2.1), (s, 0, 0.4), "RCS_Tail_" + side, 0.62, {"": (s, 0, 0)})
        rcs(m, (s * 4.35, -18.75, -2.1), (s, 0, -0.4), "RCS_Tail_" + side + "2", 0.62, {"": (s, 0, 0)})
        tip = Vector((s * 2.6, -15.6 - 0.42, 3.25)) + Vector((s * 0.55, -0.10, 1)).normalized() * 4.25
        nav_light(m, tip, (s * 0.55, 0, 1), "green" if s > 0 else "red", "NavLight_" + side, 0.16)
    rcs(m, (0, -17.4, 3.3), (0, 0, 1), "RCS_Tail_U", 0.7)
    rcs(m, (0, -17.4, -3.3), (0, 0, -1), "RCS_Tail_D", 0.7)
    equipment(m, (0, -14.8, 3.32), (2.0, 2.0, 0.6), (0, 0, 1), 9, OCHRE)
    equipment(m, (0, -14.8, -3.32), (4.2, 3.0, 0.6), (0, 0, -1), 13, GREY, 6)
    m.box((0, -11.9, 2.95), (2.2, 0.9, 0.7), 0.08, METAL, DARK)
    nav_light(m, (0, -18.6, 2.95), (0, 0, 1), "white", "NavLight_Tail", 0.18)


def build():
    hull = MB("Hull")
    glass = MB("Canopy")
    cab_module(hull, glass)
    spine(hull)
    engine_block(hull)
    tints = [RUST, OCHRE, BLUE, LGREY, GREEN, RUST, BONE, BLUE, OCHRE, LGREY, RUST, GREEN]
    labels = ["RW 114", "MCO 7", "HALDEN", "C-4 90", "GREENS", "METALS", "FH 33", "COLD 2", "PARTS", "MCO 12", "ORE 5", "FH 08"]
    i = 0
    for a, b in zip(FRAMES, FRAMES[1:]):
        for sz in (1, -1):
            for sx in (-1, 1):
                i += 1
                c = MB("Cargo_%02d" % i, (sx * CX, (a + b) / 2, sz * CZ))
                dark = tints[i - 1] in (OCHRE, BONE, LGREY)
                container(c, CL, CW, CH, tints[i - 1], labels[i - 1], HAZ if dark else None)
    marker("Gun_Muzzle", (0, 22.9, -2.3), (0, 1, 0), {"points": "forward"})
    hull.cyl((0, 21.4, -2.3), (0, 22.9, -2.3), 0.10, n=8, tint=DARK)
    hull.box((0, 21.6, -2.35), (0.7, 1.4, 0.6), 0.08, METAL, DARK)
    col_box("Col_Cab", (0, 17.4, -0.7), (8.3, 10.0, 4.6))
    col_box("Col_Cab_Top", (0, 16.1, 2.7), (4.4, 7.0, 2.8))
    col_box("Col_Cargo", (0, 0.6, 0), (10.6, 24.0, 8.4))
    col_box("Col_Engine", (0, -15.2, 0), (13.4, 7.2, 6.6))
    col_box("Col_Nozzles", (0, -20.4, 0), (8.0, 4.0, 3.2))
    _ = (Matrix, BLACK, rx, ry, rz)


META = {"ao": 3.0, "budget": 40000}
