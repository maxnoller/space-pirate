# The Blood port

The game becomes a native [Blood](https://github.com/anomalyco/blood) program with its own engine, in `blood/`.
Until it can replace the Godot project, the GDScript in `game/` says how things must behave, and headless Godot
writes the reference data the Blood tests compare with.

## Packages

| Package | What | From |
|---|---|---|
| `core` | Godot's random numbers, vector functions that round like Godot's, `Saved` (values as JSON) | engine |
| `data` | tables: ship classes and their stats, wares, station types, factions | `*.tres`, `game_data.gd`, `ship_factory.gd` |
| `flight` | one ship under its pilot's command | `flight_model.gd`, `ship_controller.gd` |
| `sim` | the galaxy: ships and orders, economy, trade, war, missions, the company; saved games | `scripts/sim/` |
| `parity` | reads the reference files and counts differences; tests only | |
| `combat`, `ai`, `collide` | *next:* weapons and damage, computer pilots, rays and hulls | `scripts/combat/`, `scripts/ai/` |
| `engine` | window, renderer, input, sound, assets; built by somebody else | |

Dependencies point one way: `engine` and the game's `main` know the others, none of them knows `engine`.
Everything except `parity`, `engine` and `main` is pure: no `needs`, no clock, no files. Time and random numbers
come in as arguments, so the same inputs always give the same galaxy.

## Conventions

- **Units and axes** are those of the GDScript game: metres, seconds, kilograms, radians (names that end in
  `_deg` are degrees). Y is up, -Z is forward, +X is right. Quaternions and matrices turn local into world space.
- **State** lives in one struct per thing (`flight.Ship`), owned by whoever creates it and passed as a `mut`
  argument. There are no globals. Things refer to each other by id, never by reference.
- **Events** replace signals. What changes state takes a `mut events: Vec<Event>` and appends to it; the owner
  reads the list after the step, passes on what concerns sound, HUD and so on, and clears it. An event says
  who (`ship`) and `what`. Nothing is called back in the middle of a step.
- **Errors**: `fails` for what can go wrong outside the program (files) and for commands the rules forbid
  (`sim.Refused { why }`, a sentence for the player). Broken assumptions trap (`assert`, bounds); nothing hides them.
- **Numbers**: GDScript's `float` is an `f64`, vector components are `f32`. The port keeps that, also where a
  number is turned into an `f32` before it meets a vector. This is what makes exact comparison possible.
- **Names** follow `blood guide naming`; words are the GDScript game's unless they were wrong.

## Vectors: the official `math` package, plus `core`

`math` has the same axes and column order as Godot and is used for all types and for everything that rounds the
same: `add`, `sub`, `scale`, `dot`, `cross`, `Mat3.mul_vec3`. Its `length`, `distance`, `normalize` and `lerp` work
in `f64` or scale first, which is more careful and gives other last bits. `core` has those as Godot does them, so
use `core.length(v)`, not `v.length()`, in anything that is compared with Godot.

## Flying a ship

```blood
let ship = flight.Ship.new(id, .Marlin)
ship.piloted = true                       // a person: W/S move the throttle, and the pilot feels acceleration
let events: Vec<flight.Event> = []

// 60 times a second, always with the same dt
ship.step(flight.Command { translation, rotation, boost }, 1.0 / 60.0, mut events)

// every frame, `fraction` of a step after the last one
let view = ship.view(fraction)            // position, rotation, velocity, felt_accel, engine_output
```

`step` is `steer` (velocity and spin) and `drift` (position and rotation). With obstacles, contacts are resolved
between the two and told to the ship with `bounce`. One step does, in Godot's order: thrusters, throttle and felt
acceleration, then the changes the step decided on (travel drive on or off, end of a full stop).

Two things differ from `ShipController`. `Event` does not say why travel ended: whoever calls `stop_travel` knows
the reason. And a ship turns around `center_of_mass`, which is its origin unless somebody sets it; in Godot it is
the middle of the collision shapes.

## The galaxy

```blood
let g = sim.Galaxy.new(sim.NewGame { seed: 5, credits: 25_000, difficulty: .Normal })

g.advance(1.0 / 60.0)                     // every tick, or any longer stretch
for event in g.events { .. }              // messages, credits, losses, undocking, new orders, finished stations
g.events.clear()                          // the owner does this; nobody else does

g.buy(g.player, .Food, 10) catch { sim.Refused { why } => show(why) }
let runs = g.best_trades(g.player_slot() ?? 0, sim.RunSearch { limit: 5 })

let bytes = g.save()
let g = sim.load_game(bytes) catch { sim.Unreadable { why } => .. }
```

Everybody reads the fields of `Galaxy` and changes them only through its functions:

| File | For |
|---|---|
| `commands`, `company`, `missions`, `factions` | what the player can do and the screens show: trade, orders, ships, pilots, stations, missions, fines, books |
| `trade`, `routes` | best runs, price ranges and histories; ways and travel times |
| `reports` | the 3D world: which ships it flies (`set_in_world`) and what happened to them |
| `galaxy`, `ship`, `station`, `sector`, `order`, `mission` | the data |

- **Ids and slots.** Sectors and stations are never removed: their number is the place in `g.sectors` and
  `g.stations`. Ships have an `id: u32`, which is never used twice; commands, reports, orders and events use it.
  `g.slot(id)` is the ship's place in `g.ships`, or nothing if it is gone. Do not keep a slot: the next ship
  that is built may get it. `g.fleet` has the slots of all ships, `g.sectors[i].ships` those of one sector.
- **The 3D world** flies the ships of the loaded sector. The simulation gives them a `task` and never moves or
  hurts them; the world says `report_motion`, `report_damage`, `report_destroyed`, `report_docked`,
  `report_gate_jump`, `report_collected`, `report_task_done`. `sim/world_tests.blood` has a crude world in 60 lines.
- **Saved games** are JSON: `{"version":1,"galaxy":{..}}`. Types that are saved derive `core.Saved`. A field that is
  missing in a file gets its default, so adding one with a default needs no new version. For any other change
  raise `SAVE_VERSION` and convert old files in `load_game`. What can be worked out from the rest is not saved.
  Saves of the GDScript game are not read.

The rules are tested twice: `parity_tests` compares with GDScript, and the other tests state the intended behaviour.
Those stay when a rule is changed on purpose and the reference files no longer apply.

## Checking against Godot

`parity/make.sh` runs the scripts in `parity/godot/` against the real GDScript and engine and writes
`parity/data/*.bin`: inputs and results, plain numbers in a fixed order. The tests read them in the same order and
compare. The files in the repository are small; a thorough run is

```sh
parity/make.sh 20000 build/parity && PARITY_DIR=build/parity blood test --show-output
```

| | Compared in a thorough run | Result |
|---|---|---|
| random numbers, shuffles | 900,000 | identical |
| lengths, products, lerp, matrices | 940,000 | identical |
| rotation matrix from an angle, slerp | 240,000 | 1 % differ, by 1.2e-7 at most |
| sin, cos, exp, log, pow, atan2 (`f64`) | 120,000 | 4 % differ in the last bit |
| stats and flight model | 340,000 | identical |
| 24 ships, 50 minutes each, random pilots | 2,200,000 | identical |
| the same ships while travelling | 270,000 | 0.2 % differ, by 0.0005 at most (m, m/s) |

| tables of `game_data.gd` | all | identical |
| 3 galaxies, 12 hours each, 12,000 random commands and reports | 139 times the whole state | identical |

The differences come from sine and arc tangent: Godot takes those of the C library, whose last bit depends on the
machine anyway. Ships are compared as whole flights, without correction: only the pilots' inputs are given.
Exceptions are the travel drive and the position of ships that turn around another point (4 mm at most); there
the test takes over Godot's value once a second.

For galaxies "the whole state" is everything the simulation keeps, down to the state of the random numbers. Compared
as well: every answer to a command, every event, and what the screens ask for (prices, best runs, status lines, travel
times, accounts). Events and screens came later and are checked over 3 galaxies for 2 hours each, in the repository's
file. The files hold a hash for each kind of thing. If one differs, record again with `PARITY_FULL=1`: then they hold all
values, and the test names the first field that is not the same. A full hour is 2 MB:

```sh
PARITY_FULL=1 parity/make.sh 100 build/full sim && PARITY_DIR=build/full blood test sim -k "like in GDScript" --show-output
```

The number of cases is simulated hours times 100, 12 hours at most; from 2000 on there are 10 galaxies instead of 3.

## Speed

`blood bench` for one piece, `parity/speed.sh` for the same in GDScript. On the development server (built with
`--release`):

| | Blood | GDScript |
|---|---|---|
| one tick of the galaxy, 414 ships, on average | 0.8 us | 96 us |
| the slowest of 6000 ticks | 7.4 us | 738 us |
| 40 fighting ships, one step of `flight` | 6 us | 202 us |
| save, load | 1.1 ms, 3.4 ms | |

## Order of the port

1. `core`, `parity`, `data`, `flight`: done.
2. `sim`: done.
3. `combat` and `ai`: weapons, damage, targeting, aim assist, pilots.
4. `collide`: rays, sweeps and hulls, as far as the game uses them.
5. World logic: what `scripts/world/` does without drawing.

Bugs in Blood itself go to `docs/blood-issues.md`, with a small program that shows them.
