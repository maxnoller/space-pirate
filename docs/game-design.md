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
`{type = &"patrol", sector}`, `{type = &"escort", ship}`, `{type = &"attack", ship}`, `{type = &"raid"}` (pirates),
`{type = &"supply", station, max_jumps}` (only runs to or from that station: construction sites, company factories).

Optional fields: `auto_trade`/`supply`: `home` (sector the jumps are counted from, default where the ship is), `wares` (array),
`min_profit`, `contraband` (bool). `trade`: `from = -1` sells what is aboard, `to = -1` only buys. `mine`: `ware = &""` takes the richest
field, `station` delivers to that station while it has room, `max_jumps`. Internal: `{type = &"wait_for", ship}` (escort missions).
`hold`, `patrol`, `escort`, `auto_trade`, `supply`, `mine` and `raid` run until replaced; the others are dropped from the list when done.
Company ships other than the player's need a pilot (`hire_pilot`), else `set_orders` refuses. `GalaxySim.order_text(order)` and
`ship_status(id)` give one line for lists, `eta(id)` the seconds to the current destination.

### Tasks
`{kind, target_id, pos}`: `idle`; `goto` pos; `dock` at station target_id; `gate` to sector target_id at pos;
`attack` ship target_id; `flee` to pos; `mine` at pos.

- `ship_task_changed(ship)` fires on every new task. The task dictionary is replaced, not edited; only `attack` updates its `pos`.
- `goto` with `follow = true`: escorting ship `target_id`; a new `pos` comes about every second, do not brake for it.
- `flee` with `target_id >= 0` leads to a station: dock there and `report_docked`. With -1 it is a gate or an open place: `report_task_done`.
- `mine`: stay near `pos` (within 6 km counts); the simulation fills the hold and ends the task.
- `attack` ends by itself when the target is dead, docked or gone. Report hits with `report_damage(..., attacker_id)`: the reaction
  (fight back, flee, patrols, reputation) comes from there. Report kills with `report_destroyed(id, killer_id)`.
- Docked ships are always run by the simulation, `in_world` or not. It undocks them (`ship_undocked`) when loading is finished.
  The player ship is never moved or undocked without orders. If `can_dock()` refuses, `report_docked()` does nothing.
- When the player ship is destroyed, `player_ship()` is already the replacement, docked at `last_station_id`, once `report_destroyed()`
  returns; `player_ship_changed` fires.

### The simulation inside
All state is in `GalaxySim` and the four state classes; the rules are static functions in `sim_economy`, `sim_trade`, `sim_ships`,
`sim_combat`, `sim_factions`, `sim_company`, `sim_missions`. Other packages call only `GalaxySim` methods. Every ship has its own clock
(`ShipState.clock`) and is worked forward twice a second, spread over the ticks, in as many steps as things happen to it, so results
hardly depend on tick size. Read positions of far ships as `pos + vel * (sim.time - clock)` for smooth motion on a map.

### Missions
`{id, type, title, text, reward, state, faction, expires, deadline, progress, goal, station, sector, ship, ware}`; ids that do not apply are -1.
Types: `deliver` and `supply` (sell `goal` units of `ware` at `station`), `courier` (dock at `station`), `bounty` (destroy `ship`),
`escort` (meet `ship`, share its sector until it docks at `station`), `patrol` (stay `goal` seconds in `sector`), `story` (opening chain,
`step`: dock, trade, fight, freighter, automate). `expires` counts for offers, `deadline` for active ones, both in `sim.time`.
`mission_target(id)` tells where to point the HUD marker, `tracked_mission_id` which mission the player follows.

### Prices, costs and numbers behind the economy
- `StationState.price(ware)` is the price of the next unit. A load is charged `bulk_price(ware, amount, ship_buys)` per unit, the average along
  the curve, so nobody can buy a shelf empty and sell it back. Show that value when the player picks an amount.
- 19 wares in four tiers, one of them contraband (`illegal`). 18 station types. Factions keep their stations at a budget of 1.5 M Cr
  (hubs 6 M); taxes and upkeep pull treasuries towards 20 M. Consumption rises with full shelves and production slows with a full store, so
  stocks settle between the extremes.
- Lost faction ships become orders for shipyards, which take about 30 % of the ship's price in materials from their own shelves.
- Company stations: `station_cost(type)` gives fee, materials, deposit and the working capital to transfer once they run. They pay for themselves in
  roughly 5 to 12 hours, sooner with own miners and freighters. What exceeds `budget` is sent home every minute.
- Pirates hunt in packs around the gates of weakly policed sectors, run from warships and rest at their den. They leave a new player alone
  for 20 minutes. About 25 to 35 of 414 ships are lost and replaced per hour.
- `price_history(ware)`: average price every five minutes, 24 hours at most, saved.
- `Sorrow's Span` is the border sector (`core = false`): `control` falls while enemy fleets are stronger there and at 0 it changes hands.
- Death: the insurance takes 10 % of the ship's price for a new one of the same class, or hands out a free Skiff and up to 2,000 Cr.

### Sector looks
`look = {seed, sun_color: Color, planet: bool, planet_palette, nebula, belt_density: 0..1}`.
Planet palettes: `ocean ringed_gas gas terran ice desert lava` (`&""` = none). Nebulae: `ember jade rust gold amber pearl violet cobalt teal
void azure aurora crimson iron ash magenta`. Unknown names fall back to the default look.

## Numbers
- 1 unit = 1 m. A sector is about 30 km in radius around its own origin. Neighbouring stations are 5–15 km apart.
- Speeds: flight 220 m/s, boost 400, travel drive 2–3 km/s (`travel_speed`). Crossing a sector takes 10–30 s.
- Simulated time equals real time. A freighter round trip should take 3–8 minutes and earn a player freighter
  about 3,000–8,000 Cr. A new player earns their first 100,000 Cr in roughly an hour.
- Scale target: 12+ sectors, 60+ stations and 400+ ships; `GalaxySim.advance(1/60)` averages below 0.5 ms and never
  spikes above 2 ms (`tests/test_sim_perf.gd`; spread the thinking of ships over many ticks). At most about 40 ships are bodies at once.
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
  `Settings.get_value(key: StringName)`, `set_value(key, value)`, and `Settings.value_changed.connect(func(key, value): ...)`.
  `SettingsBinder` (a child of the game scene) feeds camera, input, HUD, sky and asteroids; after replacing one of them (sector change)
  set the new object on it and call `refresh()`.
- **Models** follow `docs/asset-contract.md`: `-Z` forward in Godot, `Thruster_*`, `RCS_*`, `Gun_Muzzle*` empties; stations have
  `Dock_*` empties whose local −Z points out of the bay. A missing model falls back to a placeholder.
- **Asteroids** (group `asteroids`) have no `Health`: `ProjectileSystem` calls `on_projectile_hit(...)` on bodies that have it.
  `AsteroidField` (group `asteroid_field`) emits `rock_yield(ware, units, position, shooter)` when rock breaks off and
  `ore_collected(ware, units, ship)` when a ship picks up a floating chunk (group `ore_chunks`). Same ore: `SectorView` credits only the second, through `GalaxySim.report_collected`.
  What does not fit into the hold is lost. `SectorView` sets `ore_wares` from the
  sector's resources (ore, ice, silicates).

## Conventions
- Typed GDScript, tabs, short `##` class comments that explain why. Match the surrounding code. No plugins, no third-party assets:
  everything is made by code in this repo. No em dashes in player-facing text.
- Never put lights or per-frame allocations in things that exist by the dozen. New materials must be added to `ShaderWarmup`.
- `art/reference/` is third-party material: never commit or ship it.
