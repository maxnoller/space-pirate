#!/bin/sh
# Makes build/space-pirate/, the game as a player gets it: one folder that runs from anywhere, with its own SDL.
#     scripts/pack.sh
# SDL 3.4 or newer has to be installed. SDL3_LIBRARY=/path/to/libSDL3.so.0 takes another one.
set -eu
cd "$(dirname "$0")/.."
assets=assets
font=$assets/fonts/OpenSans-SemiBold.ttf
packs=build/packs
out=build/space-pirate

eval "$(scripts/toolchain.sh)"
sdl=${SDL3_LIBRARY:-$(PATH="$PATH:/sbin:/usr/sbin" ldconfig -p | sed -n 's/.*libSDL3\.so\.0 .*x86-64.* => //p' | head -n 1)}
if [ ! -f "$sdl" ]; then
	echo "pack.sh: no SDL 3 here. Install it, or say where it is with SDL3_LIBRARY=/path/to/libSDL3.so.0" >&2
	exit 1
fi

# Models, rocks and the font, if they or what makes them have changed.
if [ ! -f "$packs/font.sdf" ] || [ -n "$(find "$assets" apps/bake pkg/engine/model.blood pkg/shapes pkg/rock -newer "$packs/font.sdf" -type f ! -name '*_tests.blood' | head -n 1)" ]; then
	blood build bake.main --release -o build/bake
	build/bake "$assets" "$font" "$packs"
fi

# The program looks for SDL beside itself. Blood does not take $ORIGIN, so the linker gets it from here.
# -v first is Blood asking for the version: with linker flags it would try to link.
tools=build/pack-tools
mkdir -p "$tools"
ln -sfn "$(realpath "$sdl")" "$tools/libSDL3.so"
compiler=$BLOOD_CC
# Not the one that remembers where toolchain.sh put its SDL, but the one behind it.
case $compiler in */sdl-clang) compiler=$(sed -n 's/^exec "\([^"]*\)".*/\1/p' "$compiler") ;; esac
cat > "$tools/clang" <<EOF
#!/bin/sh
[ "\$1" = -v ] && exec "$compiler" "\$@"
exec "$compiler" -L"$PWD/$tools" -Wl,-rpath,'\$ORIGIN' "\$@"
EOF
chmod +x "$tools/clang"
BLOOD_CC="$PWD/$tools/clang" blood build game.main --release -o "$tools/space-pirate"

rm -rf "$out"
mkdir -p "$out/data/packs" "$out/data/shaders" "$out/data/sounds" "$out/licences"
cp "$tools/space-pirate" "$out/"
cp -L "$sdl" "$out/libSDL3.so.0"
for file in marlin.pack models.pack rocks.pack shapes.bin font.sdf; do cp "$packs/$file" "$out/data/packs/"; done
cp pkg/engine/shaders/spv/*.spv "$out/data/shaders/"
(cd "$assets/audio" && find . -name '*.wav' | while read -r file; do echo "$file"; done | tar -cf - -T -) | tar -xf - -C "$out/data/sounds"
cp packaging/space-pirate.png packaging/README.txt packaging/add-to-menu.sh "$out/"
cp packaging/space-pirate.desktop "$out/data/"
cp "$assets/fonts/OFL.txt" "$out/licences/Open Sans.txt"
cp packaging/licences/SDL3.txt "$out/licences/SDL 3.txt"
toolchain=$(dirname "$(command -v blood)")
cp "$toolchain/LICENSE" "$out/licences/Blood.txt"
cp "$toolchain/THIRD-PARTY-NOTICES.md" "$out/licences/Blood, parts by others.md"
chmod -R u=rwX,go=rX "$out"

# Started from somewhere else it has to find its own SDL, and that has to be new enough.
version=$(cd / && "$OLDPWD/$out/space-pirate" --version)
case $version in
	*"SDL 3."[0-3].*) echo "pack.sh: the game needs SDL 3.4, but $sdl is older: $version" >&2; exit 1 ;;
esac
echo "$version, $(du -sh "$out" | cut -f1): $PWD/$out"
