# Game design and architecture

Goal: an X4-like. You are one pilot in a galaxy that runs without you. Fly, trade, fight, mine, hire
pilots, build stations, and grow a company into an empire. Original names, factions, ships and look.

## The three layers

| Layer | Folder | Rule |
|---|---|---|
| **Simulation** | `game/scripts/sim/` | The whole galaxy as plain data (`GalaxySim`). No nodes. Runs headless, saves to a dictionary. The single source of truth. |
| **World** | `game/scripts/world/`, `game/scripts/ai/` | Shows the *player's* sector in 3D: spawns bodies for the ships/stations the simulation says are there, flies them, reports back. |
| **UI** | `game/scripts/ui/` | Reads the simulation, changes it only through `GalaxySim` commands. |

`Game.sim` (`scripts/core/game.gd`) is the running galaxy. Menus call `Game.new_game()` / `Game.load_game()` and
then switch to `scenes/main.tscn`. If `Game.sim` is null when `main.tscn` starts (tests, capture mode, F6 in the
editor), it creates a default new game itself. There are no autoloads: scripts run with `-s` cannot name them.

### Who moves a ship
`ShipState.orders` is what the owner wants ("auto trade"). The simulation turns the first order into
`ShipState.task`, one concrete step ("dock at station 7"). The task is executed by
- the simulation itself, cheaply, when the ship is not in the loaded sector (`in_world == false`), or
- an `AiPilot` flying a real `ShipController`, when it is (`in_world == true`).

The world layer reports with `report_motion / report_damage / report_destroyed / report_docked / report_gate_jump /
report_task_done`; the simulation then picks the next task. Trade logic, prices and order logic therefore exist only
once, in the simulation. The player ship is always `in_world`, and has no task unless an autopilot is engaged.

### Orders
`{type = &"hold"}`, `{type = &"move", sector, pos}`, `{type = &"dock", station}`,
`{type = &"trade", ware, amount, from, to}` (station ids), `{type = &"auto_trade", max_jumps}`, `{type = &"mine", sector, ware}`,
`{type = &"patrol", sector}`, `{type = &"escort", ship}`, `{type = &"attack", ship}`, `{type = &"raid"}` (pirates).

### Tasks
`{kind, target_id, pos}`: `idle`; `goto` pos; `dock` at station target_id; `gate` to sector target_id at pos;
`attack` ship target_id; `flee` to pos; `mine` at pos.

## Numbers
- 1 unit = 1 m. A sector is about 30 km in radius around its own origin. Neighbouring stations are 5–15 km apart.
- Speeds: flight 220 m/s, boost 400, travel drive 2–3 km/s (`travel_speed`). Crossing a sector takes 10–30 s.
- Simulated time equals real time. A freighter round trip should take 3–8 minutes and earn a player freighter
  about 3,000–8,000 Cr. A new player earns their first 100,000 Cr in roughly an hour.
- Scale target: 12+ sectors, 60+ stations and 400+ ships; `GalaxySim.advance(1/60)` averages below 0.5 ms and never
  spikes above 2 ms (spread the thinking of ships over many ticks). At most about 40 ships are bodies at once.
- Rendering target: 165 Hz (6 ms) on a GTX 1080 at 1600x900 High.

## Ownership of files (first wave)
Agents work in parallel in separate worktrees. Edit only what your package owns. If you need a change elsewhere, make the
smallest additive one and list it in your report. Public names and signatures in `scripts/sim/*.gd` and `scripts/core/game.gd` are a
contract: extend, do not rename or change meaning.

| Package | Owns |
|---|---|
| Simulation | `scripts/sim/`, `tests/test_sim*.gd` |
| World and pilots | `scripts/world/`, `scripts/ai/`, `scripts/main.gd`, `scenes/main.tscn`, `scripts/ship/`, `scripts/combat/`, `scripts/ui/hud*.gd`, `tests/run_tests.gd`, `tests/test_world.gd` |
| Menus and settings | `scripts/ui/menus/`, `scripts/ui/ui_theme.gd`, `scripts/core/settings.gd`, `scripts/core/graphics_settings.gd`, `scripts/core/game_input.gd`, `scenes/ui/menus/`, `project.godot`, `tests/test_menus.gd` |
| Game screens | `scripts/ui/screens/`, `scenes/ui/screens/`, `tests/test_screens.gd` |
| Models | `art/blender/` (not `marlin/`), `assets/ships/<new>/`, `assets/stations/`, `resources/ships/<new>_stats.tres` |
| Asteroids | `scripts/environment/asteroid_field.gd`, `rock_mesh_generator.gd`, new `scripts/environment/asteroid_*.gd`, `tests/test_asteroids.gd` |
| Background | sky/nebula/dust shaders and scripts |

### Seams between packages
- **Screens** are full-screen Controls opened by `ScreenManager` (`scripts/ui/screens/screen_manager.gd`, a CanvasLayer with
  `open(name: StringName, args := {})`, `close()`, `is_open()`, `signal opened(name)`, `signal closed`). `open` returns false for unknown names.
  The world package adds one to `main.tscn` once merged; until then it looks it up with `get_node_or_null("Screens")`.
  While a screen is open the galaxy keeps running, the mouse is free and flight input is neutral.
  Names: `&"map"`, `&"station"` (args `{station}`), `&"company"`, `&"missions"`.
- **Pause menu**: `PauseMenu` (`scripts/ui/menus/pause_menu.gd`), a CanvasLayer in `main.tscn` that pauses the tree. Esc: close the
  open screen, else open the pause menu.
- **Settings**: `Settings` (`scripts/core/settings.gd`), static, saved to `user://settings.cfg`:
  `Settings.get_value(key: StringName)`, `set_value(key, value)`, and signal-like `Settings.changed` (via a static instance).
- **Models** follow `docs/asset-contract.md`: `-Z` forward in Godot, `Thruster_*`, `RCS_*`, `Gun_Muzzle*` empties; stations have
  `Dock_*` empties whose local −Z points out of the bay. A missing model falls back to a placeholder.
- **Asteroids** (group `asteroids`) have no `Health`: `ProjectileSystem` calls `on_projectile_hit(...)` on bodies that have it.
  `AsteroidField` (group `asteroid_field`) emits `rock_yield(ware, units, position, shooter)` when rock breaks off and
  `ore_collected(ware, units, ship)` when a ship picks up a floating chunk (group `ore_chunks`). Same ore: credit one of them.

## Conventions
- Typed GDScript, tabs, short `##` class comments that explain why. Match the surrounding code. No plugins, no third-party assets:
  everything is made by code in this repo. No em dashes in player-facing text.
- Never put lights or per-frame allocations in things that exist by the dozen. New materials must be added to `ShaderWarmup`.
- `art/reference/` is third-party material: never commit or ship it.
