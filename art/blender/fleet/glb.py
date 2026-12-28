"""Export + post-process: textures become external files shared by every glb, colours shrink to 8 bit."""

import json
import os
import struct

import bpy
import numpy as np

# material -> (base colour, orm, normal, emission) file stems relative to assets/
SHARED = {
    "Ship_Paint": "ships/shared/ship_paint", "Ship_Metal": "ships/shared/ship_metal",
    "Station_Hull": "stations/shared/station_hull", "Station_Metal": "stations/shared/station_metal",
    "Station_Solar": "stations/shared/station_solar",
}
LIGHT_STRENGTH = 3.0
CT = {5121: np.uint8, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}
NC = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}


def export(path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=path, export_format="GLB", export_image_format="NONE", export_apply=True, export_yup=True,
        export_extras=True, export_tangents=False, export_cameras=False, export_lights=False, use_selection=False,
        export_animations=False, export_vertex_color="ACTIVE", export_all_vertex_colors=False)
    optimise(path)


def read(path):
    raw = open(path, "rb").read()
    n = struct.unpack_from("<I", raw, 12)[0]
    doc = json.loads(raw[20:20 + n])
    return doc, raw[20 + n + 8:]


def optimise(path):
    doc, blob = read(path)
    depth = path.replace("\\", "/").split("/assets/")[1].count("/")
    up = "../" * depth
    arrays = []
    for a in doc["accessors"]:
        bv = doc["bufferViews"][a["bufferView"]]
        dt, nc = CT[a["componentType"]], NC[a["type"]]
        o = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
        assert "byteStride" not in bv or bv["byteStride"] == nc * dt().nbytes
        arrays.append(np.frombuffer(blob, dt, a["count"] * nc, o).reshape(a["count"], nc))
    for me in doc["meshes"]:
        for p in me["primitives"]:
            mat = doc["materials"][p["material"]]["name"] if "material" in p else ""
            at = p["attributes"]
            for k in list(at):
                if k.startswith("COLOR_"):
                    if mat in SHARED and k == "COLOR_0":
                        c = arrays[at[k]].astype(np.float64)
                        if arrays[at[k]].dtype != np.float32:
                            c /= np.iinfo(arrays[at[k]].dtype).max
                        arrays[at[k]] = np.clip(c * 255 + 0.5, 0, 255).astype(np.uint8)
                    else:
                        del at[k]
                elif k == "TEXCOORD_0" and mat in ("Canopy_Glass", "Engine_Glow", "Collision"):
                    del at[k]
    images, textures = [], []

    def tex(rel):
        uri = up + rel
        if uri not in images:
            images.append(uri)
            textures.append({"source": len(images) - 1, "sampler": 0})
        return {"index": images.index(uri)}
    for m in doc["materials"]:
        name = m["name"]
        if name in SHARED:
            s = SHARED[name]
            m["pbrMetallicRoughness"] = {"baseColorTexture": tex(s + "_basecolor.jpg"),
                                         "metallicRoughnessTexture": tex(s + "_orm.jpg")}
            m["occlusionTexture"] = tex(s + "_orm.jpg")
            m["normalTexture"] = tex(s + "_normal.png")
        elif name == "Lights":
            m["pbrMetallicRoughness"] = {"baseColorTexture": tex("ships/shared/lights_basecolor.png"),
                                         "metallicFactor": 0.0, "roughnessFactor": 0.3}
            m["emissiveTexture"] = tex("ships/shared/lights_emission.png")
            m["emissiveFactor"] = [1, 1, 1]
            m["extensions"] = {"KHR_materials_emissive_strength": {"emissiveStrength": LIGHT_STRENGTH}}
    if images:
        doc["images"] = [{"uri": u} for u in images]
        doc["textures"] = textures
        doc["samplers"] = [{"magFilter": 9729, "minFilter": 9987}]
    used = sorted({x for m in doc["materials"] for x in m.get("extensions", {})})
    doc["extensionsUsed"] = used
    if not used:
        doc.pop("extensionsUsed")
    # rebuild the buffer with only the accessors still in use
    remap, acc, views, out = {}, [], [], bytearray()

    def keep(i):
        if i in remap:
            return remap[i]
        a, arr = dict(doc["accessors"][i]), arrays[i]
        comp = {np.dtype(v): k for k, v in CT.items()}[arr.dtype]
        while len(out) % 4:
            out.append(0)
        v = {"buffer": 0, "byteOffset": len(out), "byteLength": arr.nbytes}
        target = 34963 if a["type"] == "SCALAR" else 34962
        v["target"] = target
        out.extend(arr.tobytes())
        views.append(v)
        a.update(bufferView=len(views) - 1, componentType=comp)
        a.pop("byteOffset", None)
        if arr.dtype == np.uint8 and a["type"] == "VEC4":
            a["normalized"] = True
        acc.append(a)
        remap[i] = len(acc) - 1
        return remap[i]
    for me in doc["meshes"]:
        for p in me["primitives"]:
            p["attributes"] = {k: keep(i) for k, i in p["attributes"].items()}
            if "indices" in p:
                p["indices"] = keep(p["indices"])
    while len(out) % 4:
        out.append(0)
    doc["accessors"], doc["bufferViews"] = acc, views
    doc["buffers"] = [{"byteLength": len(out)}]
    js = json.dumps(doc, separators=(",", ":")).encode()
    js += b" " * (-len(js) % 4)
    with open(path, "wb") as f:
        f.write(struct.pack("<4sII", b"glTF", 2, 12 + 8 + len(js) + 8 + len(out)))
        f.write(struct.pack("<I4s", len(js), b"JSON") + js)
        f.write(struct.pack("<I4s", len(out), b"BIN\0") + out)
