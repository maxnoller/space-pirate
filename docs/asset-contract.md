# Asset contract: ship model ↔ game

Both the Blender pipeline (`art/`) and the Godot project (`game/`) depend on this file.
Change it only deliberately, and update both sides.

## Ship: "Marlin" (working name)
An original single-seat interceptor/racer *inspired by* the Swordfish II from Cowboy Bebop
(lean red mono-plane, long nose, forward bubble canopy, underslung nose cannon, low swept wings,
compact rear engine block). Our own design and name: not a replica, and no logos or markings from the show.

| Item | Value |
|---|---|
| Export file | `game/assets/ships/marlin/marlin.glb` (glTF binary, +Y up) |
| Source | `art/blender/build_marlin.py` (procedural, reproducible) → `art/blender/marlin.blend` |
| Units | meters, real scale; overall length ≈ 9–11 m, wingspan ≈ 8–10 m |
| Orientation in Blender | nose points **+Y**, top is **+Z** (the glTF exporter makes that Godot **-Z forward, +Y up**) |
| Origin | roughly the center of mass (just behind the cockpit, on the centerline) |
| Budget | < 150k triangles total (v2 build: ~89k), apply all modifiers on export, meshes exported triangulated with tangents |
| Materials | Principled BSDF only (glTF-safe). Textured, opaque: `Hull_Paint`, `Wing_Paint`, `Metal_Parts`, `Cockpit_Interior` (double-sided). Flat: `Canopy_Glass` (alpha blend, also used by the HUD combiner), `Engine_Glow` (emissive, nozzle + pod discs), `Screen_Glow` (emissive, uses `Screen_Atlas`), `NavLight_Red`, `NavLight_Green`, `NavLight_White` (emissive) |
| Textures | Embedded in the glb (Godot extracts them next to it as `marlin_<Material>_<Map>.*`). Per textured material: `_BaseColor` (sRGB JPEG, AO multiplied in), `_ORM` (JPEG, R = AO, G = roughness, B = metallic; glTF metallicRoughness), `_Normal` (PNG, tangent space, OpenGL/+Y). Sizes: Hull_Paint 4096², the other three 2048², Screen_Atlas 512². Import them as VRAM compressed (normal maps with the normal-map flag). Sources are regenerated into `art/blender/textures/` by the build |

### Required named nodes (objects / empties; names are exact and case-sensitive)
| Node | Purpose |
|---|---|
| `Hull` | main fuselage mesh |
| `Canopy` | separate glass mesh (the game may fade it in first person) |
| `Cockpit` | interior: seat, dashboard with screens, flight stick. Must look decent from `Cockpit_Eye` |
| `Wing_L`, `Wing_R` | separate meshes, origin at the hinge/pivot (future wing animation) |
| `Cockpit_Eye` | empty at the pilot's eye position, looking toward +Y (forward) |
| `Thruster_Main` | empty at the main engine nozzle exit, pointing backward (−Y) |
| `Thruster_L`, `Thruster_R` | optional extra nozzle empties |
| `Gun_Muzzle` | empty at the tip of the nose cannon |
| `NavLight_L`, `NavLight_R` | empties at the red (left, −X) and green (right, +X) wingtip lights; children of `Wing_L` / `Wing_R` |
| `NavLight_Tail` | empty at the white tail light on top of the dorsal fin |
| `RCS_Nose_L`, `RCS_Nose_R`, `RCS_Nose_U`, `RCS_Nose_D` | reaction-control nozzle exits on the nose chines |
| `RCS_Tail_L`, `RCS_Tail_R`, `RCS_Tail_U`, `RCS_Tail_D` | RCS exits on the engine cowl / side pods |
| `RCS_Wing_L_U`, `RCS_Wing_L_D`, `RCS_Wing_R_U`, `RCS_Wing_R_D` | RCS exits on the wingtip fins; children of the wings |

All `RCS_*` empties are oriented so that their local +Y (Blender) points along the exhaust direction, the same
convention as the `Thruster_*` empties (in Godot that is the node's local **−Z**). Each RCS/nav-light empty also
carries a glTF extra (`points` or `color`). The nav-light meshes are already emissive; the empties are there for
optional light sources or blinking.

The game finds these by name (`find_child("Cockpit_Eye")` and so on). If the glb is missing,
the game falls back to a placeholder ship that provides the same node names.

## Fleet: other ships, stations and the gate

Built by `art/blender/build_fleet.py` from one module per model in `art/blender/fleet/`. Same units, orientation and
empty convention as the Marlin: **an empty's Godot local −Z is its direction** (exhaust, line of fire, out of the dock).

| Kind | File | Models |
|---|---|---|
| Ships | `game/assets/ships/<id>/<id>.glb`, `game/resources/ships/<id>_stats.tres` | `mule` freighter 45 m, `burrow` miner 40 m, `jackal` pirate fighter 11 m, `warden` corvette 38 m |
| Stations | `game/assets/stations/<type>.glb` | `solar_plant`, `refinery`, `farm`, `factory`, `shipyard`, `trade_hub` |
| Gate | `game/assets/stations/gate.glb` | ring in the XY plane around the origin, 250 m free opening |

### Ship nodes
Always present: `Hull`, `Canopy`, `Cockpit_Eye`, `Thruster_Main`, `Gun_Muzzle`, `NavLight_L/R/Tail`, `RCS_Nose_L/R/U/D`,
`RCS_Tail_L/R/U/D` (a trailing `2` is a second nozzle of the same direction). There are no `Wing_*` or `Cockpit` nodes.

| Node | Meaning |
|---|---|
| `Thruster_L`, `Thruster_R` | side engines (not on `jackal`). Every `Thruster_*` has the extra `radius` in metres |
| `Gun_Muzzle_2`, `_3`, … | further muzzles; all point forward at rest |
| `Turret_<n>` / `Barrel_<n>` (`warden`) | yaw about the turret's local +Y, pitch about the barrel's local X. Muzzles are children of the barrel, with the extra `turret`. Turret 3 hangs upside down under the hull |
| `Cargo_<nn>` (`mule`, `burrow`) | one container / one ore heap each; hide them to show the load |
| `Bin_<n>` (`burrow`) | ore bin, `Cargo_0<n>` is its content |
| `Cutter_L`, `Cutter_R` (`burrow`) | drill heads; spin about local +Y |

### Station and gate nodes
| Node | Meaning |
|---|---|
| `Core` / `Ring` | static mesh of a station / of the gate |
| `Dock_S_<n>`, `Dock_M_<n>` | parking position for the ship's origin, −Z out of the bay. Extras `size`, `clear_width`, `clear_height`. Guaranteed free box around it (left-right, up-down, behind, ahead): S ±13, ±7, 14, 250 m; M ±26, ±14, 30, 500 m |
| `Light_<nn>` | beacon or floodlight position, extra `color` (the lamp mesh is already emissive) |
| `Spin_<name>` | rotate about local +Y; its lights and collision are children and move along |
| `Gate_Portal` | centre of the ring, −Z through it, extra `radius` |

### Collision
`Col_*` meshes are convex. The game must hide them and make a `ConvexPolygonShape3D` from each. They may sit
below a `Spin_*` node. Dock bays and the gate opening stay free.

### Materials and textures
Allowed: `Ship_Paint`, `Ship_Metal`, `Station_Hull`, `Station_Metal`, `Station_Solar`, `Lights` (all emissive details, one atlas),
`Canopy_Glass` (the only transparent one), `Engine_Glow`, and `Collision` on `Col_*`. Textures are **external and shared**
(`game/assets/ships/shared/`, `game/assets/stations/shared/`); the glb files refer to them by relative path. Liveries and
ambient occlusion are vertex colours, so a model must be drawn with vertex colour as albedo (the glTF import sets this).
Budgets (triangles): small ship 25k, medium ship 40k, station 60k, gate 25k.

### Build, check, look
```
blender -b -t 4 --factory-startup --python art/blender/build_fleet.py              # everything, about 2 minutes
blender -b -t 4 --factory-startup --python art/blender/build_fleet.py -- --only=mule --fast
python3 art/blender/check_fleet.py [model ...]
godot --path game -s "$PWD/art/blender/tools/preview.gd" -- --model=ships/mule/mule --out=/tmp/out --with-marlin
```
Preview sheets are in `art/blender/previews/fleet/`.
