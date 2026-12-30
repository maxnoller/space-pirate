#!/bin/sh
# Compiles every shader to SPIR-V below ./spv (committed, so building the game needs no shader compiler).
# Needs glslangValidator and spirv-val (Debian: glslang-tools, spirv-tools).
set -eu
cd "$(dirname "$0")"
mkdir -p spv
for f in *.vert *.frag; do
	glslangValidator -V --quiet --target-env vulkan1.0 "$f" -o "spv/$f.spv"
	spirv-val --target-env vulkan1.0 "spv/$f.spv"
done
glslangValidator -V --quiet --target-env vulkan1.0 -DBLENDED mesh.frag -o spv/glass.frag.spv
