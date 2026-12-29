#!/bin/sh
# Installs the pinned Blood compiler and, where there is no Clang 16+, Debian's clang 19, all below
# ~/.local/share/blood and without root. Safe to run again. Use it as: eval "$(./toolchain.sh)"
set -eu
version=0.0.26
sha256=48d8559540831112ae35d5699db990eec5176566eee8e3ac29505fd34e62c1e6
root="${XDG_DATA_HOME:-$HOME/.local/share}/blood"
mkdir -p "$root"
work=$(mktemp -d "$root/tmp.XXXXXX")
trap 'rm -rf "$work"' EXIT

if [ ! -x "$root/$version/blood" ]; then
	archive=blood-$version-linux-x86_64.tar.gz
	curl -fsSL "https://github.com/anomalyco/blood/releases/download/v$version/$archive" -o "$work/$archive"
	echo "$sha256  $work/$archive" | sha256sum -c - >&2
	mkdir "$work/blood"
	tar -xzf "$work/$archive" -C "$work/blood"
	mv "$work/blood" "$root/$version"
fi

clang="$root/clang-19/bin/clang"
if [ ! -x "$clang" ]; then
	mkdir "$work/debs" "$work/clang"
	(cd "$work/debs" && apt-get download clang-19 libclang-cpp19 libllvm19 libclang-common-19-dev \
		libclang1-19 lld-19 llvm-19-linker-tools >&2)
	for deb in "$work"/debs/*.deb; do dpkg-deb -x "$deb" "$work/clang"; done
	mkdir "$work/clang/bin"
	for tool in clang ld.lld; do
		cat > "$work/clang/bin/$tool" <<EOF
#!/bin/sh
# Runs the unpacked Debian clang 19 with its own LLVM libraries.
d=$root/clang-19
export LD_LIBRARY_PATH="\$d/usr/lib/x86_64-linux-gnu:\$d/usr/lib/llvm-19/lib\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}"
export PATH="\$d/bin:\$PATH"
exec "\$d/usr/lib/llvm-19/bin/$tool" "\$@"
EOF
		chmod +x "$work/clang/bin/$tool"
	done
	mv "$work/clang" "$root/clang-19"
fi

# The engine links against the SDL 3 library of the system; without its -dev package only the name is missing.
sdl=$(PATH="$PATH:/sbin:/usr/sbin" ldconfig -p | sed -n 's/.*libSDL3\.so\.0 .*x86-64.* => //p' | head -n 1)
paths=
if [ -n "$sdl" ]; then
	mkdir -p "$root/lib"
	ln -sfn "$sdl" "$root/lib/libSDL3.so"
	paths=" LIBRARY_PATH='$root/lib${LIBRARY_PATH:+:$LIBRARY_PATH}'"
else
	echo "SDL 3 is missing (Debian: libsdl3-0): the engine cannot be built, everything else can" >&2
fi

echo "export BLOOD_CC='$clang' PATH='$root/$version':\"\$PATH\"$paths"
