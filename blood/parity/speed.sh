#!/bin/sh
# The time GDScript takes for what `blood bench` and `blood test sim -k "tick is fast" --release --show-output` measure.
set -eu
cd "$(dirname "$0")/.."
godot() { "${GODOT:-godot-standard-4.6.2}" --headless --path "$(cd ../game && pwd)" --fixed-fps 60 -s "$1" 2>&1; }
godot "$PWD/parity/godot/speed.gd" | grep " us "
godot res://tests/test_sim_perf.gd | grep " ticks: "
