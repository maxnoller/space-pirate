#!/bin/sh
# Installs the pinned Blood compiler and, where there is no Clang 16+, Debian's clang 19, all below
# ~/.local/share/blood and without root. Safe to run again. Use it as: eval "$(scripts/toolchain.sh)"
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

# The newest Clang of the system, if it is new enough.
clang=
for name in clang $(seq -f 'clang-%.0f' 30 -1 16); do
	found=$(command -v "$name") || continue
	major=$("$found" -dumpversion | cut -d. -f1)
	if [ "$major" -ge 16 ]; then clang=$found; break; fi
done
[ -n "$clang" ] || clang="$root/clang-19/bin/clang"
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

# The engine links against the SDL 3 library of the system (without its -dev package only the name is
# missing), or against Debian's, unpacked here.
sdl=$(PATH="$PATH:/sbin:/usr/sbin" ldconfig -p | sed -n 's/.*libSDL3\.so\.0 .*x86-64.* => //p' | head -n 1)
paths=
if [ -n "$sdl" ]; then
	mkdir -p "$root/lib"
	ln -sfn "$sdl" "$root/lib/libSDL3.so"
	paths=" LIBRARY_PATH='$root/lib${LIBRARY_PATH:+:$LIBRARY_PATH}'"
else
	# Debian 13 has 3.2, the engine wants 3.4: enough for the tests, not for a program that draws.
	if [ ! -e "$root/lib/libSDL3.so.0" ]; then
		mkdir "$work/sdl" "$work/sdl-files"
		(cd "$work/sdl" && apt-get download libsdl3-0 libsndio7.0 libpipewire-0.3-0t64 >&2)
		for deb in "$work"/sdl/*.deb; do dpkg-deb -x "$deb" "$work/sdl-files"; done
		mkdir -p "$root/lib"
		cp -a "$work"/sdl-files/usr/lib/x86_64-linux-gnu/lib*.so.* "$root/lib/"
	fi
	ln -sfn libSDL3.so.0 "$root/lib/libSDL3.so"
	# Blood's test runner drops LD_LIBRARY_PATH, so programs have to remember where the libraries
	# are (the old kind of path, which also holds for what SDL itself needs).
	# -v first is Blood asking for the version: with linker flags it would try to link.
	cat > "$work/sdl-clang" <<EOF
#!/bin/sh
[ "\$1" = -v ] && exec "$clang" "\$@"
exec "$clang" -L"$root/lib" -Wl,--disable-new-dtags,-rpath,"$root/lib" "\$@"
EOF
	chmod +x "$work/sdl-clang"
	clang="$root/sdl-clang"
	mv "$work/sdl-clang" "$clang"
fi

echo "export BLOOD_CC='$clang' PATH='$root/$version':\"\$PATH\"$paths"
