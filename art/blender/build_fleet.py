"""Build every ship, station and the gate, plus their shared textures.

    blender -b -t 4 --factory-startup --python art/blender/build_fleet.py [-- options]

Options (after "--"):
    --only=mule,refinery   build only these models (default: all)
    --fast                 skip the ambient-occlusion bake and keep the existing textures (seconds per model)
    --textures             only (re)generate the shared textures; --no-textures skips them
Models are small modules in `fleet/` (ship_<id>.py, station_<id>.py); see docs/asset-contract.md for node names.
"""

import importlib
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import bpy  # noqa: E402

from marlin import common  # noqa: E402
from fleet import glb, godot_import, kit, tiles  # noqa: E402

ASSETS = os.path.join(os.path.dirname(os.path.dirname(HERE)), "game", "assets")
SHIPS = ["mule", "jackal", "burrow", "warden"]
STATIONS = ["solar_plant", "refinery", "farm", "factory", "shipyard", "trade_hub", "gate"]
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def opt(name, default=None):
    for a in ARGS:
        if a == "--" + name:
            return True
        if a.startswith("--" + name + "="):
            return a.split("=", 1)[1]
    return default


def build(model):
    t0 = time.time()
    ship = model in SHIPS
    common.clear_scene()
    kit.reset(sum(map(ord, model)))
    kit.make_materials()
    mod = importlib.import_module("fleet." + ("ship_" if ship else "station_") + model)
    mod.build()
    ao = None if opt("fast") else kit.bake_ao(mod.META["ao"])
    kit.to_objects(ao)
    tris = 0
    for ob in bpy.context.scene.objects:
        if ob.type == "MESH" and not ob.name.startswith("Col_"):
            ob.data.calc_loop_triangles()
            tris += len(ob.data.loop_triangles)
    path = os.path.join(ASSETS, "ships", model, model + ".glb") if ship else os.path.join(ASSETS, "stations", model + ".glb")
    glb.export(path)
    print("[fleet] %-12s %6d tris (budget %d)  %5.2f MB  %.1f s" % (
        model, tris, mod.META["budget"], os.path.getsize(path) / 1e6, time.time() - t0), flush=True)
    if tris > mod.META["budget"]:
        print("[fleet] OVER BUDGET:", model, {n.name: sum(len(f) - 2 for f in n.f) for n in kit.NODES}, flush=True)


def main():
    common.clear_scene()
    only = opt("only")
    if opt("textures") or not (opt("fast") or opt("no-textures") or only):
        tiles.write_all(os.path.join(ASSETS, "ships", "shared"), os.path.join(ASSETS, "stations", "shared"))
    for d in ("ships", "stations"):
        godot_import.write(os.path.join(ASSETS, d, "shared"), "res://assets/%s/shared" % d)
    if opt("textures"):
        return
    for m in only.split(",") if only else SHIPS + STATIONS:
        build(m)


main()
