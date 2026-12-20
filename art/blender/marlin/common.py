"""Shared constants, materials, bmesh helpers and the part registry for the Marlin build.

Every mesh part is built as its own object first (so it can be baked separately), carries
the UV layers ["UVMap", "PanelUV", "PartInfo"], and is registered with:
  node  - the exported node it will be joined into (Hull, Wing_L, Wing_R, Cockpit, Canopy)
  tset  - texture set ("hull", "wings", "metal", "cockpit") or None for flat materials
  kind  - hint for the texture generator (panel layout, paint, metal ...)
  uv    - "param": PanelUV was written by the builder (metric loft/lathe parametrisation)
          "box":   PanelUV is computed after modifiers by per-face box projection
"""

import math

import bmesh
import bpy
from mathutils import Matrix, Vector

TAU = math.tau

# ---------------------------------------------------------------------------
# Layout (meters, Blender frame: nose +Y, top +Z)
# ---------------------------------------------------------------------------
NOSE_Y = 5.85
CANOPY_C = Vector((0.0, 0.50))
CANOPY_AX = 0.60
CANOPY_AY_F = 0.98
CANOPY_AY_B = 0.92
CANOPY_H = 0.64
EYE = Vector((0.0, 0.40, 1.08))
ENGINE_Z = 0.02
ENGINE_SHIFT = 0.45
NOZZLE_Y = -4.30 + ENGINE_SHIFT          # nozzle exit plane (world)
GUN_Z = -0.46
MUZZLE_Y = 6.60
WING_PIVOT = Vector((0.60, 1.62, 0.04))   # right wing hinge; left is mirrored
WING_SPAN = 3.85                          # local x of the wing tip

UV_LAYERS = ("UVMap", "PanelUV", "PartInfo")

# ---------------------------------------------------------------------------
# Materials
# ---------------------------------------------------------------------------
MATS = {}


def principled(mat):
    nt = mat.node_tree
    return next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")


def new_material(name):
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    try:
        mat.use_nodes = True
    except AttributeError:
        pass
    MATS[name] = mat
    return mat


def flat_material(name, color, metallic=0.0, roughness=0.5, emission=None, strength=0.0,
                  alpha=1.0, double_sided=False):
    mat = new_material(name)
    b = principled(mat)
    b.inputs["Base Color"].default_value = (*color, 1.0)
    b.inputs["Metallic"].default_value = metallic
    b.inputs["Roughness"].default_value = roughness
    if emission is not None:
        b.inputs["Emission Color"].default_value = (*emission, 1.0)
        b.inputs["Emission Strength"].default_value = strength
    if alpha < 1.0:
        b.inputs["Alpha"].default_value = alpha
        b.inputs["Specular IOR Level"].default_value = 0.3
        mat.surface_render_method = "BLENDED"
    mat.use_backface_culling = not double_sided
    mat.diffuse_color = (*color, alpha)
    return mat


def make_flat_materials():
    # textured sets get their final node trees in texturing.py; create placeholders now
    for name, col in (("Hull_Paint", (0.4, 0.02, 0.015)), ("Wing_Paint", (0.4, 0.02, 0.015)),
                      ("Metal_Parts", (0.05, 0.05, 0.055)), ("Cockpit_Interior", (0.08, 0.085, 0.09))):
        flat_material(name, col, roughness=0.5)
    MATS["Cockpit_Interior"].use_backface_culling = False
    flat_material("Canopy_Glass", (0.60, 0.52, 0.36), roughness=0.06, alpha=0.16, double_sided=True)
    flat_material("Engine_Glow", (0.2, 0.6, 1.0), emission=(0.15, 0.55, 1.0), strength=4.0, double_sided=True)
    flat_material("Screen_Glow", (0.0, 0.0, 0.0), emission=(0.1, 0.85, 0.55), strength=1.6, double_sided=True)
    flat_material("NavLight_Red", (1.0, 0.05, 0.03), roughness=0.2, emission=(1.0, 0.04, 0.02), strength=6.0)
    flat_material("NavLight_Green", (0.05, 1.0, 0.2), roughness=0.2, emission=(0.03, 1.0, 0.15), strength=6.0)
    flat_material("NavLight_White", (1.0, 1.0, 1.0), roughness=0.2, emission=(1.0, 0.95, 0.9), strength=6.0)


SET_MATERIAL = {"hull": "Hull_Paint", "wings": "Wing_Paint", "metal": "Metal_Parts", "cockpit": "Cockpit_Interior"}

# ---------------------------------------------------------------------------
# Part registry
# ---------------------------------------------------------------------------
PARTS = []
_PART_ID = [0]


class Part:
    def __init__(self, obj, node, tset, kind, uv, material):
        self.obj = obj
        self.node = node
        self.tset = tset
        self.kind = kind
        self.uv = uv
        self.material = material
        _PART_ID[0] += 1
        self.pid = _PART_ID[0]


def register(obj, node, tset=None, kind="generic", uv="param", material=None):
    """Assign the part's single material slot and register it."""
    if material is None:
        material = SET_MATERIAL[tset]
    me = obj.data
    me.materials.clear()
    me.materials.append(MATS[material])
    for p in me.polygons:
        p.material_index = 0
    part = Part(obj, node, tset, kind, uv, material)
    PARTS.append(part)
    return part


def parts_of(node=None, tset=None):
    return [p for p in PARTS if (node is None or p.node == node) and (tset is None or p.tset == tset)]


# ---------------------------------------------------------------------------
# Object helpers
# ---------------------------------------------------------------------------
def clear_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    for coll in (bpy.data.meshes, bpy.data.materials, bpy.data.objects, bpy.data.curves,
                 bpy.data.cameras, bpy.data.lights, bpy.data.images, bpy.data.worlds):
        for block in list(coll):
            coll.remove(block)
    PARTS.clear()
    MATS.clear()
    _PART_ID[0] = 0


def bm_new():
    bm = bmesh.new()
    bm.loops.layers.uv.new("PanelUV")
    return bm


def uvl(bm):
    return bm.loops.layers.uv.get("PanelUV") or bm.loops.layers.uv.new("PanelUV")


def mesh_object(name, bm, smooth=True, location=(0, 0, 0)):
    me = bpy.data.meshes.new(name)
    if smooth:
        for f in bm.faces:
            f.smooth = True
    bm.to_mesh(me)
    bm.free()
    ensure_uv_layers(me)
    obj = bpy.data.objects.new(name, me)
    obj.location = location
    bpy.context.scene.collection.objects.link(obj)
    return obj


def ensure_uv_layers(me):
    """Exactly UV_LAYERS, in that order (join matches layers; order must agree)."""
    existing = {l.name: [tuple(d.uv) for d in l.data] for l in me.uv_layers}
    while me.uv_layers:
        me.uv_layers.remove(me.uv_layers[0])
    for name in UV_LAYERS:
        lay = me.uv_layers.new(name=name)
        if name in existing and len(existing[name]) == len(lay.data):
            lay.data.foreach_set("uv", [c for uv in existing[name] for c in uv])
    me.uv_layers.active = me.uv_layers["UVMap"]
    me.uv_layers["UVMap"].active_render = True


def add_subsurf(obj, levels=1):
    mod = obj.modifiers.new("Subsurf", "SUBSURF")
    mod.levels = levels
    mod.render_levels = levels
    mod.boundary_smooth = "PRESERVE_CORNERS"
    mod.uv_smooth = "PRESERVE_BOUNDARIES"
    return mod


def add_bevel(obj, width, segments=3, angle=40):
    mod = obj.modifiers.new("Bevel", "BEVEL")
    mod.width = width
    mod.segments = segments
    mod.limit_method = "ANGLE"
    mod.angle_limit = math.radians(angle)
    mod.miter_outer = "MITER_ARC"
    mod.harden_normals = False
    return mod


def apply_modifiers(obj):
    if not obj.modifiers:
        return
    dg = bpy.context.evaluated_depsgraph_get()
    ev = obj.evaluated_get(dg)
    me = bpy.data.meshes.new_from_object(ev, preserve_all_data_layers=True, depsgraph=dg)
    old = obj.data
    obj.modifiers.clear()
    obj.data = me
    me.name = obj.name
    bpy.data.meshes.remove(old)
    ensure_uv_layers(me)


def finalize(obj, subsurf=0, bevel=None, weighted=False, sharp=None):
    if subsurf:
        add_subsurf(obj, subsurf)
    if bevel:
        add_bevel(obj, *bevel)
    if weighted:
        mod = obj.modifiers.new("WeightedNormal", "WEIGHTED_NORMAL")
        mod.keep_sharp = True
        mod.weight = 50
    apply_modifiers(obj)
    if sharp is not None:
        obj.data.shade_smooth()
        obj.data.set_sharp_from_angle(angle=math.radians(sharp))
    return obj


def build(name, bm, node, tset=None, kind="generic", uv="param", material=None, subsurf=0, bevel=None,
          weighted=False, sharp=None, smooth=True, location=(0, 0, 0)):
    """mesh_object + modifiers + register, in one call."""
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    bmesh.ops.dissolve_degenerate(bm, dist=1e-7, edges=bm.edges)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    o = mesh_object(name, bm, smooth=smooth, location=location)
    finalize(o, subsurf=subsurf, bevel=bevel, weighted=weighted, sharp=sharp)
    return register(o, node, tset, kind, uv, material)


def join(objs, name):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1:
        bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    obj.name = name
    obj.data.name = name
    dedupe_slots(obj)
    return obj


def dedupe_slots(obj):
    me = obj.data
    names = [m.name for m in me.materials]
    uniq = []
    for n in names:
        if n not in uniq:
            uniq.append(n)
    remap = [uniq.index(n) for n in names]
    idx = [0] * len(me.polygons)
    me.polygons.foreach_get("material_index", idx)
    idx = [remap[i] for i in idx]
    me.materials.clear()
    for n in uniq:
        me.materials.append(bpy.data.materials[n])
    me.polygons.foreach_set("material_index", idx)
    me.update()


def empty(name, loc, rot=(0, 0, 0), size=0.3, props=None, parent=None):
    o = bpy.data.objects.new(name, None)
    o.empty_display_type = "ARROWS"
    o.empty_display_size = size
    o.location = loc
    o.rotation_euler = rot
    for k, v in (props or {}).items():
        o[k] = v
    bpy.context.scene.collection.objects.link(o)
    if parent is not None:
        o.parent = parent
        o.matrix_parent_inverse = parent.matrix_world.inverted()
    return o


def rot_to(direction):
    """Euler rotation that turns local +Y into `direction` (world)."""
    return Vector(direction).normalized().to_track_quat("Y", "Z").to_euler()


# ---------------------------------------------------------------------------
# Geometry helpers (all write metric PanelUVs)
# ---------------------------------------------------------------------------
def catmull(p0, p1, p2, p3, t):
    t2, t3 = t * t, t * t * t
    return [0.5 * ((2 * b) + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t2 + (-a + 3 * b - 3 * c + d) * t3)
            for a, b, c, d in zip(p0, p1, p2, p3)]


def resample(stations, per_seg):
    out = []
    n = len(stations)
    for i in range(n - 1):
        p0 = stations[max(i - 1, 0)]
        p1, p2 = stations[i], stations[i + 1]
        p3 = stations[min(i + 2, n - 1)]
        for k in range(per_seg):
            out.append(catmull(p0, p1, p2, p3, k / per_seg))
    out.append(list(stations[-1]))
    return out


def spow(v, e):
    return math.copysign(abs(v) ** e, v)


def section_ring(y, w, zt, zb, zc, n, N, ridge=0.0, keel=0.0):
    """Superellipse section; vertex 0 at the bottom, counter-clockwise seen from the front
    (bottom -> +X side -> top -> -X side). N must be even."""
    pts = []
    e = 2.0 / n
    for i in range(N):
        t = -math.pi / 2 + TAU * i / N
        c, s = math.cos(t), math.sin(t)
        x = w * spow(c, e)
        if s >= 0:
            z = zc + (zt - zc) * abs(s) ** e
            z += ridge * max(0.0, 1.0 - abs(x) / max(w, 1e-6)) ** 2
        else:
            z = zc - (zc - zb) * abs(s) ** e
            z -= keel * max(0.0, 1.0 - abs(x) / max(w, 1e-6)) ** 2
        pts.append(Vector((x, y, z)))
    return pts


def ring_arc_uvs(ring, v, top_index):
    """u = signed arc length from the top vertex (positive toward +X, seam at vertex 0),
    returned for indices 0..N (N = wrap duplicate of vertex 0)."""
    N = len(ring)
    s = [0.0]
    for i in range(1, N + 1):
        s.append(s[-1] + (ring[i % N] - ring[i - 1]).length)
    s_top = s[top_index]
    return [(s_top - s[i], v) for i in range(N + 1)]


def loft(bm, rings, ring_uvs=None, closed=True, cap_start=None, cap_end=None):
    """Quads between rings. ring_uvs[r] has N+1 (closed) or N entries of (u, v).
    cap_* : None, "fill" (ngon) or a Vector (fan tip). Caps get planar UVs."""
    uv = uvl(bm)
    vr = [[bm.verts.new(p) for p in ring] for ring in rings]
    N = len(rings[0])
    seg = N if closed else N - 1
    faces = []
    for r in range(len(vr) - 1):
        a, b = vr[r], vr[r + 1]
        for i in range(seg):
            j = (i + 1) % N
            f = bm.faces.new((a[i], a[j], b[j], b[i]))
            faces.append(f)
            if ring_uvs:
                ua, ub = ring_uvs[r], ring_uvs[r + 1]
                for loop, val in zip(f.loops, (ua[i], ua[i + 1], ub[i + 1], ub[i])):
                    loop[uv].uv = val
    for cap, ring, flip in ((cap_start, vr[0], True), (cap_end, vr[-1], False)):
        if cap is None:
            continue
        if isinstance(cap, str):
            f = bm.faces.new(list(reversed(ring)) if flip else ring)
            cap_faces = [f]
        else:
            tip = bm.verts.new(cap)
            cap_faces = []
            for i in range(seg):
                j = (i + 1) % N
                tri = (ring[j], ring[i], tip) if flip else (ring[i], ring[j], tip)
                cap_faces.append(bm.faces.new(tri))
        planar_uv(cap_faces, uv)
        faces += cap_faces
    return vr, faces


def planar_uv(faces, uv):
    """Project faces onto their average plane (metric)."""
    if not faces:
        return
    n = Vector()
    for f in faces:
        f.normal_update()
        n += f.normal * f.calc_area()
    n = n.normalized() if n.length > 1e-9 else Vector((0, 0, 1))
    t = n.orthogonal().normalized()
    b = n.cross(t)
    for f in faces:
        for loop in f.loops:
            p = loop.vert.co
            loop[uv].uv = (p.dot(t), p.dot(b))


def lathe(bm, profile, N, zc=0.0, x0=0.0, sx=1.0, sz=1.0, sweep=0.0, closed_profile=False,
          cap_start=None, cap_end=None):
    """Revolve profile [(axial y, radius), ...] around an axis parallel to Y through (x0, zc).
    Seam at the bottom. UV: u = arc around (metric, mean scale), v = arc length along profile."""
    rings = []
    for (ay, r) in profile:
        ring = []
        for i in range(N):
            t = -math.pi / 2 + TAU * i / N
            ring.append(Vector((x0 + r * sx * math.cos(t), ay + sweep * math.sin(t), zc + r * sz * math.sin(t))))
        rings.append(ring)
    # v along the profile
    vs = [0.0]
    for k in range(1, len(profile)):
        vs.append(vs[-1] + math.hypot(profile[k][0] - profile[k - 1][0], profile[k][1] - profile[k - 1][1]))
    if closed_profile:
        rings.append(rings[0])
        vs.append(vs[-1] + math.hypot(profile[0][0] - profile[-1][0], profile[0][1] - profile[-1][1]))
    scale = (sx + sz) / 2
    ring_uvs = []
    for (ay, r), v in zip(list(profile) + ([profile[0]] if closed_profile else []), vs):
        circ = TAU * max(r, 1e-4) * scale
        ring_uvs.append([(circ * (0.25 - i / N), v) for i in range(N + 1)])
    if closed_profile:
        # last ring reuses the first ring's verts: build manually
        uv = uvl(bm)
        vr = [[bm.verts.new(p) for p in ring] for ring in rings[:-1]]
        vr.append(vr[0])
        faces = []
        for r in range(len(vr) - 1):
            a, b = vr[r], vr[r + 1]
            for i in range(N):
                j = (i + 1) % N
                f = bm.faces.new((a[i], a[j], b[j], b[i]))
                faces.append(f)
                ua, ub = ring_uvs[r], ring_uvs[r + 1]
                for loop, val in zip(f.loops, (ua[i], ua[i + 1], ub[i + 1], ub[i])):
                    loop[uv].uv = val
        return faces
    _, faces = loft(bm, rings, ring_uvs, cap_start=cap_start, cap_end=cap_end)
    return faces


def box(bm, center, size, matrix=None):
    """Axis box (optionally rotated); UVs are set later by box projection."""
    res = bmesh.ops.create_cube(bm, size=1.0)
    verts = res["verts"]
    sx, sy, sz = size
    m = Matrix.Translation(center) @ (matrix or Matrix.Identity(4)) @ Matrix.Diagonal((sx, sy, sz, 1.0))
    bmesh.ops.transform(bm, matrix=m, verts=verts)
    return verts


def cylinder(bm, p0, p1, r0, r1=None, N=16, cap=True):
    r1 = r0 if r1 is None else r1
    p0, p1 = Vector(p0), Vector(p1)
    q = (p1 - p0).to_track_quat("Z", "Y")
    rings = []
    for p, r in ((p0, r0), (p1, r1)):
        rings.append([p + q @ Vector((r * math.cos(TAU * i / N), r * math.sin(TAU * i / N), 0)) for i in range(N)])
    L = (p1 - p0).length
    ring_uvs = [[(TAU * r0 * i / N, 0.0) for i in range(N + 1)], [(TAU * r0 * i / N, L) for i in range(N + 1)]]
    _, faces = loft(bm, rings, ring_uvs, cap_start="fill" if cap else None, cap_end="fill" if cap else None)
    return faces


def tube_along(bm, pts, r, N=8, sx=1.0, cap=True):
    """Tube following a polyline (UV: around x along)."""
    rings = []
    acc = [0.0]
    for i in range(1, len(pts)):
        acc.append(acc[-1] + (pts[i] - pts[i - 1]).length)
    for i, p in enumerate(pts):
        a = pts[max(i - 1, 0)]
        b = pts[min(i + 1, len(pts) - 1)]
        q = (b - a).normalized().to_track_quat("Z", "Y")
        rings.append([p + q @ Vector((r * sx * math.cos(TAU * j / N), r * math.sin(TAU * j / N), 0)) for j in range(N)])
    ring_uvs = [[(TAU * r * j / N, acc[i]) for j in range(N + 1)] for i in range(len(pts))]
    loft(bm, rings, ring_uvs, cap_start="fill" if cap else None, cap_end="fill" if cap else None)


def airfoil(chord, thick, M=10):
    pts = []
    for k in range(M + 1):
        u = (1 - math.cos(math.pi * k / M)) / 2
        pts.append((u, thick_at(u, thick)))
    for k in range(M - 1, 0, -1):
        u = (1 - math.cos(math.pi * k / M)) / 2
        pts.append((u, -thick_at(u, thick)))
    return [(u * chord, v * chord) for u, v in pts]


def thick_at(u, t):
    return 5 * t * (0.2969 * math.sqrt(u) - 0.1260 * u - 0.3516 * u ** 2 + 0.2843 * u ** 3 - 0.1036 * u ** 4)


def plate(bm, outline, thickness, origin, axis_u, axis_v, normal):
    """Extruded flat plate from a 2D outline (u, v) in the plane origin + u*axis_u + v*axis_v."""
    vs = [bm.verts.new(origin + axis_u * u + axis_v * v) for (u, v) in outline]
    face = bm.faces.new(vs)
    res = bmesh.ops.extrude_face_region(bm, geom=[face])
    ext = [e for e in res["geom"] if isinstance(e, bmesh.types.BMVert)]
    bmesh.ops.translate(bm, vec=normal * thickness, verts=ext)


def egg_norm(x, y):
    dx = x - CANOPY_C.x
    dy = y - CANOPY_C.y
    ay = CANOPY_AY_F if dy > 0 else CANOPY_AY_B
    return math.sqrt((dx / CANOPY_AX) ** 2 + (dy / ay) ** 2)


def egg_point(t, grow=0.0):
    ay = (CANOPY_AY_F if math.sin(t) > 0 else CANOPY_AY_B) + grow
    return Vector((CANOPY_C.x + (CANOPY_AX + grow) * math.cos(t), CANOPY_C.y + ay * math.sin(t)))


def surface_z(bvh, x, y, default=0.6):
    hit = bvh.ray_cast(Vector((x, y, 4.0)), Vector((0, 0, -1)))
    return hit[0].z if hit[0] is not None else default


def surface_hit(bvh, origin, direction):
    hit = bvh.ray_cast(Vector(origin), Vector(direction).normalized())
    return (hit[0], hit[1]) if hit[0] is not None else (None, None)
