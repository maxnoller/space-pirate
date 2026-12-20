"""Build the Marlin (v2): geometry, baked PBR textures, glb export, previews.

    blender -b --factory-startup --python art/blender/build_marlin.py [-- options]

Options (after "--"):
    --no-render         skip the preview renders
    --tex-scale=<f>     scale all texture resolutions (e.g. 0.25 for a quick test run)
    --only=a,b          render only these preview labels

The geometry/texturing code lives in the `marlin` package next to this file:
    common.py    constants, materials, mesh + UV helpers, part registry
    hull.py      fuselage, canopy, gun, engine, tail, details (node Hull / Canopy)
    wings.py     Wing_L / Wing_R
    cockpit.py   cockpit interior (node Cockpit)
    texturing.py UV packing, Cycles bakes, numpy texture synthesis
    livery.py    stencils/decals and soot sources
    render.py    preview renders
"""

import math
import os
import sys
import time

import bpy
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)

for mod in [m for m in sys.modules if m == "marlin" or m.startswith("marlin.")]:
    del sys.modules[mod]

from marlin import cockpit, common, hull, livery, render, texturing, wings  # noqa: E402
from marlin.common import EYE, ENGINE_Z, GUN_Z, MUZZLE_Y, PARTS, empty, join, rot_to  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(HERE))
GLB_PATH = os.path.join(ROOT, "game", "assets", "ships", "marlin", "marlin.glb")
BLEND_PATH = os.path.join(HERE, "marlin.blend")
PREVIEW_DIR = os.path.join(HERE, "previews")
TEX_DIR = os.path.join(HERE, "textures")
TRI_BUDGET = 150_000

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
DO_RENDER = "--no-render" not in ARGS
TEX_SCALE = 1.0
ONLY = None
for a in ARGS:
    if a.startswith("--tex-scale="):
        TEX_SCALE = float(a.split("=", 1)[1])
    if a.startswith("--only="):
        ONLY = a.split("=", 1)[1].split(",")

T0 = time.time()


def log(*a):
    print(f"[{time.time() - T0:7.1f}s]", *a, flush=True)


def join_nodes():
    """Join registered parts into the exported nodes; drop the helper UV layers."""
    order = ["Hull", "Canopy", "Cockpit", "Wing_L", "Wing_R"]
    out = {}
    for node in order:
        objs = [p.obj for p in PARTS if p.node == node]
        assert objs, f"no parts for {node}"
        obj = join(objs, node)
        tri = obj.modifiers.new("Triangulate", "TRIANGULATE")   # stable MikkTSpace tangents in the glb
        tri.quad_method = "BEAUTY"
        tri.keep_custom_normals = True
        common.apply_modifiers(obj)
        me = obj.data
        for name in ("PanelUV", "PartInfo"):
            lay = me.uv_layers.get(name)
            if lay:
                me.uv_layers.remove(lay)
        me.uv_layers.active = me.uv_layers["UVMap"]
        obj["marlin_part"] = node
        out[node] = obj
    return out


def make_markers(nodes):
    empty("Cockpit_Eye", EYE, props={"forward": "+Y (Blender) / -Z (Godot)"})
    back = (0, 0, math.pi)       # local +Y (Godot -Z) points backward
    empty("Thruster_Main", (0, -4.02, ENGINE_Z), rot=back, size=0.5, props={"points": "-Y (backward)"})
    empty("Thruster_L", (-1.30, -3.90, ENGINE_Z), rot=back, props={"points": "-Y (backward)"})
    empty("Thruster_R", (1.30, -3.90, ENGINE_Z), rot=back, props={"points": "-Y (backward)"})
    empty("Gun_Muzzle", (0, MUZZLE_Y, GUN_Z), props={"points": "+Y (forward)"})
    for name, (p, d) in sorted(hull.CTX["rcs"].items()):
        empty(name, p, rot=rot_to(d), size=0.12, props={"points": "local +Y = exhaust direction"})
    empty("NavLight_Tail", hull.CTX["nav_tail"], size=0.1, props={"color": "white"})
    for name, (p, d) in sorted(hull.CTX["wing_markers"].items()):
        parent = nodes["Wing_R"] if "_R" in name else nodes["Wing_L"]
        props = {"points": "local +Y = exhaust direction"} if name.startswith("RCS") else \
            {"color": "green" if name.endswith("R") else "red"}
        empty(name, p, rot=rot_to(d), size=0.12, props=props, parent=parent)


def tri_count():
    total, per = 0, {}
    for o in bpy.context.scene.objects:
        if o.type == "MESH":
            o.data.calc_loop_triangles()
            per[o.name] = len(o.data.loop_triangles)
            total += per[o.name]
    return total, per


def bounds():
    lo = Vector((1e9,) * 3)
    hi = Vector((-1e9,) * 3)
    for o in bpy.context.scene.objects:
        if o.type != "MESH":
            continue
        mw = o.matrix_world
        for v in o.data.vertices:
            w = mw @ v.co
            lo = Vector(map(min, lo, w))
            hi = Vector(map(max, hi, w))
    return lo, hi


def export_glb():
    os.makedirs(os.path.dirname(GLB_PATH), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    bpy.ops.export_scene.gltf(
        filepath=GLB_PATH,
        export_format="GLB",
        export_image_format="AUTO",
        export_apply=True,
        export_yup=True,
        export_extras=True,
        export_tangents=True,
        export_cameras=False,
        export_lights=False,
        use_selection=False,
    )


def main():
    common.clear_scene()
    common.make_flat_materials()
    hull.build_all()
    log("hull built")
    hull.CTX["wing_markers"] = wings.build_all()
    log("wings built")
    cockpit.build_all()
    log("cockpit built", len(PARTS), "parts")
    ctx = livery.make_ctx(hull.CTX)
    stats = texturing.run(TEX_DIR, ctx, TEX_SCALE)
    log("textures", stats)
    nodes = join_nodes()
    make_markers(nodes)
    total, per = tri_count()
    lo, hi = bounds()
    print("=" * 60)
    print("MARLIN tri count:", total, per)
    print("MARLIN bounds min", tuple(round(v, 3) for v in lo), "max", tuple(round(v, 3) for v in hi))
    print("MARLIN size (x=span, y=length, z=height):", tuple(round(v, 3) for v in hi - lo))
    print("=" * 60, flush=True)
    assert total < TRI_BUDGET, "over triangle budget"
    export_glb()
    log("exported", GLB_PATH)
    if DO_RENDER:
        render.render_previews(PREVIEW_DIR, ONLY)
    bpy.ops.wm.save_as_mainfile(filepath=BLEND_PATH)
    log("saved", BLEND_PATH)


main()
