#!/bin/sh
# Puts Space Pirate into the desktop's menu, for this user only. Run it again after moving the folder;
# `./add-to-menu.sh --remove` takes it out.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
share="${XDG_DATA_HOME:-$HOME/.local/share}"
entry="$share/applications/space-pirate.desktop"
icon="$share/icons/hicolor/256x256/apps/space-pirate.png"
if [ "${1-}" = --remove ]; then
	rm -f "$entry" "$icon"
	echo "Space Pirate is no longer in the menu. The game itself and your saved games are still there."
	exit
fi
mkdir -p "$(dirname "$entry")" "$(dirname "$icon")"
cp "$here/space-pirate.png" "$icon"
escaped=$(printf %s "$here" | sed 's/[\\&|]/\\&/g')
sed "s|@FOLDER@|$escaped|" "$here/data/space-pirate.desktop" > "$entry"
echo "Space Pirate is in the menu now."
