"""Godot import settings for the shared textures: VRAM compression, mipmaps, normal-map flag.

Godot only applies these by itself in the editor (detect_3d), never in a headless --import, so write them once.
Existing .import files (with their uids) are kept.
"""

import os

TEMPLATE = """[remap]

importer="texture"
type="CompressedTexture2D"

[deps]

source_file="{src}"

[params]

compress/mode=2
compress/high_quality=false
compress/lossy_quality=0.7
compress/hdr_compression=1
compress/normal_map={normal}
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
roughness/mode=0
process/fix_alpha_border=true
detect_3d/compress_to=0
"""


def write(folder, res_folder):
    for f in sorted(os.listdir(folder)):
        path = os.path.join(folder, f + ".import")
        if f.endswith((".jpg", ".png")) and not os.path.exists(path):
            with open(path, "w") as out:
                out.write(TEMPLATE.format(src=res_folder + "/" + f, normal=1 if f.endswith("_normal.png") else 2))
