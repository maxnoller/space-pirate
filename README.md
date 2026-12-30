<img src="assets/icon.svg" width="64" height="64" alt="">

# space-pirate

A space game in the spirit of X4 / Star Citizen: you are a pilot in a galaxy that runs without you. Fly, trade, fight, mine,
hire pilots, build stations, and grow a company into an empire. It is an early prototype, for Linux.

The game is a native program in [Blood](https://github.com/anomalyco/blood) with its own engine on SDL 3 and Vulkan.
Models, textures, sounds and the galaxy are all made by code in this repository.

## Quick start

It needs 64-bit Linux, a graphics card with Vulkan, SDL 3.4 or newer, and Clang 16 or newer (on Debian the script fetches one).

```sh
scripts/pack.sh                       # fetches the compiler, builds everything into build/space-pirate/
build/space-pirate/space-pirate
```

That folder has everything the game needs, runs from anywhere, and has a script that puts the game into the desktop's menu.

## Layout

| Path | What |
|---|---|
| `apps/` | The programs: `game`, `bake` (makes the game's files out of `assets/`), `soak` (plays by itself and looks for mistakes), `showcase` (shows and measures the engine). |
| `pkg/` | The packages they are made of, from `core` and `sim` to `engine` and `ui`. |
| `assets/` | Models and sounds as the art scripts leave them, and the font. |
| `art/` | Those scripts: Blender for ships, stations and the gate, Python for the sounds. |
| `packaging/` | What a player gets beside the program: README, menu entry, icon, licences. |
| `scripts/` | `toolchain.sh` fetches the compiler, `pack.sh` makes the game's folder. |
| `docs/` | [Rules and numbers of the game](docs/game-design.md), [how the code is built](docs/architecture.md), [engine](docs/engine.md), [menus and pages](docs/ui.md), [what the game expects of models](docs/asset-contract.md), [design of the player's ship](docs/ship-reference.md), [problems with Blood](docs/blood-issues.md). |

## Development

```sh
eval "$(scripts/toolchain.sh)"        # Blood 0.0.26 and Clang, below ~/.local/share/blood
blood check && blood test --release && blood lint

blood build bake.main --release -o build/bake         # once, and after changes to the models
build/bake assets assets/fonts/OpenSans-SemiBold.ttf build/packs

blood build game.main --release -o build/game
build/game                                            # its options are at the top of apps/game/main.blood
```

Settings and saved games are in `~/.config/space-pirate`; `--data DIR` puts them elsewhere.

`build/game --script apps/game/scripts/new_player.txt --data build/new_player --size 1600 900` plays the first quarter of an hour
without a window and leaves pictures in `build/`.

## Controls

F1 shows all keys while you fly; Settings > Key bindings changes them.

| Input | Action |
|---|---|
| Mouse | Turn. It moves a cursor away from the centre of the screen: the further out, the faster the ship turns |
| W, S | Throttle; the ship holds the speed that is set |
| A, D, Space, Ctrl | Sideways, up, down |
| Q, E | Roll |
| Shift | Boost |
| X | Full stop |
| Z | Flight assist on or off; without it the ship keeps drifting |
| J | Travel drive, up to 3 km/s |
| P | Autopilot to the destination |
| F | Ask to dock, again to land by itself, launch |
| Left, right mouse | Wing guns; hold for a charged plasma shot |
| T, G | Next target, aim assist level |
| V, C, mouse wheel | Cockpit or chase camera, look around, zoom |
| M, K, L | Map, company, missions |
| Esc, F5, F9 | Pause, quick save, quick load |
| F2, F3 | Performance display, graphics preset |

Gamepads work, too; F1 shows their buttons.

## Models and sounds

```sh
blender -b --factory-startup --python art/blender/build_marlin.py        # the player's ship, about 17 minutes with its textures
blender -b -t 4 --factory-startup --python art/blender/build_fleet.py    # all others, about 2 minutes
uv run art/audio/make_weapon_sfx.py                                      # also make_rock_sfx.py, make_ui_sfx.py
```
