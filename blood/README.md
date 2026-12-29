# The native game

In [Blood](https://github.com/anomalyco/blood) 0.0.26 (pinned in `workspace.blood`). What belongs where, the
conventions and the porting order: [docs/blood-port.md](../docs/blood-port.md).

```sh
eval "$(./toolchain.sh)"           # compiler and clang, below ~/.local/share/blood
blood check && blood test && blood lint
blood build soak.main --release -o build/soak && build/soak      # plays by itself for hours, see docs/blood-port.md
```

`blood guide` and `blood guide std` print the language and library reference for exactly this version.

## Start and play

From this folder, with the models and sounds of `../game/assets` and SDL 3.4:

```sh
blood build bake.main --release -o build/bake && build/bake ../game/assets fonts/OpenSans-SemiBold.ttf build/packs   # once, and after changes to the models
blood build game.main --release -o build/game
build/game                         # its options are at the top of game/main.blood
```

`./pack.sh` makes `build/space-pirate/`: the game with everything it needs in one folder, to be copied anywhere, with a
README for players, the licences and a script that puts it into the desktop's menu. What its program looks for and where: `game/files.blood`.

F1 shows all keys over the flight; Settings > Key bindings changes them. For a start: mouse, W and S fly, F asks to dock and launches,
P lets the autopilot fly to the destination, M opens the map, K the company, L the missions, Esc pauses, F5 saves.
Settings and saved games are in `~/.config/space-pirate`; `--data DIR` puts them elsewhere.

`build/game --script game/scripts/new_player.txt --data build/new_player --size 1600 900` plays the first quarter of an hour without
a window and leaves pictures in `build/`.
