"""Eevee preview renders: overview shots, close-ups and the first-person cockpit view."""

import math
import os

import bpy
from mathutils import Vector


def look_at(obj, target):
    d = Vector(target) - obj.location
    obj.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()


def setup_render(res=(1600, 900), samples=64):
    scene = bpy.context.scene
    world = bpy.data.worlds.new("Space")
    scene.world = world
    try:
        world.use_nodes = True
    except AttributeError:
        pass
    nt = world.node_tree
    bg = next(n for n in nt.nodes if n.type == "BACKGROUND")
    tex = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.35
    ramp.color_ramp.elements[0].color = (0.010, 0.012, 0.020, 1)
    ramp.color_ramp.elements[1].position = 0.6
    ramp.color_ramp.elements[1].color = (0.07, 0.085, 0.12, 1)
    mr = nt.nodes.new("ShaderNodeMapRange")
    mr.inputs["From Min"].default_value = -1.0
    mr.inputs["From Max"].default_value = 1.0
    nt.links.new(tex.outputs["Generated"], sep.inputs[0])
    nt.links.new(sep.outputs["Z"], mr.inputs["Value"])
    nt.links.new(mr.outputs["Result"], ramp.inputs["Fac"])
    nt.links.new(ramp.outputs["Color"], bg.inputs["Color"])
    bg.inputs["Strength"].default_value = 1.0

    def sun(name, energy, rot, color=(1, 1, 1), angle=3):
        o = bpy.data.objects.new(name, bpy.data.lights.new(name, "SUN"))
        o.data.energy = energy
        o.data.color = color
        o.data.angle = math.radians(angle)
        o.rotation_euler = [math.radians(a) for a in rot]
        scene.collection.objects.link(o)

    sun("Key", 4.0, (50, -20, -35))
    sun("Rim", 2.0, (-60, 10, 160), (0.6, 0.75, 1.0))
    sun("Fill", 0.6, (120, 0, 30), (1.0, 0.85, 0.7))

    scene.render.resolution_x, scene.render.resolution_y = res
    scene.render.film_transparent = False
    try:
        scene.view_settings.view_transform = "AgX"
        scene.view_settings.look = "AgX - Medium High Contrast"
    except TypeError:
        pass
    for eng in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
        try:
            scene.render.engine = eng
            break
        except TypeError:
            continue
    try:
        scene.eevee.taa_render_samples = samples
        scene.eevee.use_raytracing = True
    except AttributeError:
        pass


def add_camera(name, loc, target=None, rot=None, lens=50, ortho=None):
    cam = bpy.data.objects.new(name, bpy.data.cameras.new(name))
    cam.location = loc
    if ortho:
        cam.data.type = "ORTHO"
        cam.data.ortho_scale = ortho
    else:
        cam.data.lens = lens
    cam.data.clip_start = 0.02
    cam.data.clip_end = 500
    bpy.context.scene.collection.objects.link(cam)
    if rot is not None:
        cam.rotation_euler = rot
    else:
        look_at(cam, target)
    return cam


def fp_camera(name, vfov_deg):
    eye = bpy.data.objects["Cockpit_Eye"]
    cam = add_camera(name, eye.matrix_world.translation.copy(), rot=(math.radians(90), 0, 0))
    cam.data.sensor_fit = "VERTICAL"
    cam.data.angle_y = math.radians(vfov_deg)
    cam.data.clip_start = 0.01
    return cam


def shots():
    c = Vector((0, 0.8, 0.0))
    r90 = math.radians(90)
    return [
        ("front_34", add_camera("Cam_Front34", (-11.5, 13.0, 5.5), c, lens=45)),
        ("rear_34", add_camera("Cam_Rear34", (10.5, -13.0, 4.5), c, lens=45)),
        ("side", add_camera("Cam_Side", (20, 0.9, 0.2), rot=(r90, 0, r90), ortho=12.5)),
        ("top", add_camera("Cam_Top", (0, 0.9, 20), rot=(0, 0, r90), ortho=17.0)),
        ("front", add_camera("Cam_Front", (0, 25, 0.3), rot=(r90, 0, math.radians(180)), ortho=11)),
        ("low_34", add_camera("Cam_Low34", (8.0, 9.0, -3.5), c, lens=40)),
        ("close_nose", add_camera("Cam_Nose", (-2.6, 7.6, 1.0), (0, 4.6, 0.0), lens=40)),
        ("close_engine", add_camera("Cam_Engine", (2.6, -7.6, 1.6), (0, -3.6, 0.1), lens=40)),
        ("close_wingroot", add_camera("Cam_WingRoot", (3.4, 3.6, 2.4), (0.9, 1.2, 0.2), lens=35)),
        ("close_cockpit", add_camera("Cam_CockpitTop", (1.1, -0.9, 2.3), (0, 0.8, 0.5), lens=28)),
        ("cockpit", fp_camera("Cam_FP76", 76)),
        ("cockpit_47v", fp_camera("Cam_FP47", 47)),
    ]


def render_previews(out_dir, only=None):
    os.makedirs(out_dir, exist_ok=True)
    setup_render()
    for o in bpy.data.objects:      # Eevee dithers shadows of blended glass; the game ignores this flag
        if o.type == "MESH" and o.name == "Canopy":
            o.visible_shadow = False
    scene = bpy.context.scene
    for label, cam in shots():
        if only and label not in only:
            continue
        scene.camera = cam
        scene.render.filepath = os.path.join(out_dir, f"marlin_{label}.png")
        try:
            bpy.ops.render.render(write_still=True)
        except RuntimeError as exc:
            print("Eevee render failed, falling back to Workbench:", exc)
            scene.render.engine = "BLENDER_WORKBENCH"
            bpy.ops.render.render(write_still=True)
        print("rendered", scene.render.filepath, flush=True)
