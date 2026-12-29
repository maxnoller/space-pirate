#!/bin/sh
# The time GDScript takes for what the benchmarks measure (blood bench).
set -eu
cd "$(dirname "$0")/.."
"${GODOT:-godot-standard-4.6.2}" --headless --path "$(cd ../game && pwd)" -s "$PWD/parity/godot/speed.gd" 2>&1 | grep " us "
