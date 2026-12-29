<img src="assets/icon.svg" width="64" height="64" alt="">

# space-pirate

A space game in the spirit of X4 / Star Citizen: you are a pilot in a galaxy that runs without you. Fly, trade, fight, mine,
hire pilots, build stations, and grow a company into an empire. It is an early prototype, for Linux.

The game is a native program in [Blood](https://github.com/anomalyco/blood) with its own engine on SDL 3 and Vulkan.
Models, textures, sounds and the galaxy are all made by code in this repository.

| Path | What |
|---|---|
| `blood/` | The game. [blood/README.md](blood/README.md) says how to build, start and pack it. |
| `assets/` | Models and sounds as the art scripts leave them. |
| `art/blender/` | Procedural Blender 5.2 pipeline for the ships, stations and the gate. |
| `art/audio/` | Scripts that synthesise all sounds (`uv run art/audio/make_weapon_sfx.py`, `make_rock_sfx.py`, `make_ui_sfx.py`). |
| `docs/game-design.md` | The rules and numbers of the game. |
| `docs/blood-port.md`, `blood-engine.md`, `blood-ui.md` | How the code is built: game logic, engine, menus and screens. |
| `docs/asset-contract.md` | What the game expects of the models: scale, axes, node names, materials. |
| `docs/ship-reference.md` | Design brief of the player's ship: inspired by the Swordfish II, our own design. |

## Quick start

It needs 64-bit Linux, a graphics card with Vulkan, SDL 3.4 or newer, and Clang 16 or newer (on Debian the script fetches one).

```sh
cd blood
./pack.sh                             # fetches the compiler, builds everything into build/space-pirate/
build/space-pirate/space-pirate
```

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

## Models

```sh
blender -b --factory-startup --python art/blender/build_marlin.py        # the player's ship, about 17 minutes with its textures
blender -b -t 4 --factory-startup --python art/blender/build_fleet.py    # all others, about 2 minutes
```

Until December 2026 the game was a Godot project. Its last version is commit `9beb0aa`.
