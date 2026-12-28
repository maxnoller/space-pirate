<img src="assets/icon.svg" width="64" height="64" alt="">

# space-pirate

A space game in the spirit of X4 / Star Citizen: you are a pilot in a galaxy, building a life,
a company, maybe an empire. This is the first prototype: a flyable ship in first and third person,
with wing guns, a plasma cannon and target drones to shoot at.

| Path | What |
|---|---|
| `game/` | Godot 4.6 project (GDScript, Forward+, Jolt). See [game/README.md](game/README.md) for controls, tests and capture mode. |
| `art/blender/` | Procedural Blender 5.2 pipeline for the player ship "Marlin" (`build_marlin.py` → `game/assets/ships/marlin/marlin.glb`). |
| `art/audio/` | Script that synthesises all weapon sounds (`uv run art/audio/make_weapon_sfx.py`). |
| `docs/asset-contract.md` | Contract between the ship model and the game (scale, axes, node names, materials). |
| `docs/ship-reference.md` | Design brief: Swordfish II–inspired, our own design. |

## Quick start
```sh
cd game
godot-standard-4.6.2 --headless --import   # first time only
godot-standard-4.6.2
```
Rebuild the ship (~17 min with texture bakes): `blender -b --factory-startup --python art/blender/build_marlin.py`
