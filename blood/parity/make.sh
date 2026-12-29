#!/bin/sh
# Writes the reference files from the GDScript game: parity/make.sh [cases] [folder] [scripts]
# Without arguments: the small files that are in the repository. A thorough run, checked in the same way:
#   parity/make.sh 20000 build/parity && PARITY_DIR=build/parity blood test
set -eu
cd "$(dirname "$0")/.."
export PARITY_CASES="${1:-200}"
mkdir -p "${2:-parity/data}"
PARITY_DIR=$(cd "${2:-parity/data}" && pwd)
export PARITY_DIR
godot=${GODOT:-godot-standard-4.6.2}
project=$(cd ../game && pwd)
[ -d "$project/.godot/imported" ] || "$godot" --headless --path "$project" --import > /dev/null 2>&1
for script in ${3:-core data flight ship sim shapes collide combat fight pilot rock belt}; do
	"$godot" --headless --path "$project" --fixed-fps 60 -s "$PWD/parity/godot/$script.gd" 2>&1 | grep -v "^Godot Engine\|^$"
done
