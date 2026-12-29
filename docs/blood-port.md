# The Blood port

The game becomes a native [Blood](https://github.com/anomalyco/blood) program with its own engine, in `blood/`.
Until it can replace the Godot project, the GDScript in `game/` says how things must behave, and headless Godot
writes the reference data the Blood tests compare with.

## Packages

| Package | What | From |
|---|---|---|
| `core` | Godot's random numbers, and vector functions that round like Godot's | engine |
| `data` | tables: ship classes and their stats; wares, stations and factions follow | `*.tres`, `game_data.gd`, `ship_factory.gd` |
| `flight` | one ship under its pilot's command | `flight_model.gd`, `ship_controller.gd` |
| `parity` | reads the reference files and counts differences; tests only | |
| `sim` | *next:* the galaxy, and its save files | `scripts/sim/` |
| `combat`, `ai`, `collide` | *then:* weapons and damage, computer pilots, rays and hulls | `scripts/combat/`, `scripts/ai/` |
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
- **Errors**: `fails` for what can go wrong outside the program (files). A command the rules forbid returns why
  not. Broken assumptions trap (`assert`, bounds); nothing hides them.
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

The differences come from sine and arc tangent: Godot takes those of the C library, whose last bit depends on the
machine anyway. Ships are compared as whole flights, without correction: only the pilots' inputs are given.
Exceptions are the travel drive and the position of ships that turn around another point (4 mm at most); there
the test takes over Godot's value once a second.

`parity/speed.sh` prints what GDScript needs for what `blood bench` measures.

## Order of the port

1. `core`, `parity`, `data`, `flight`: done.
2. `sim`: data types, galaxy builder, saves; then ships and orders, economy, trade, combat, factions, missions,
   company. Compared as whole galaxies over hours, for several seeds.
3. `combat` and `ai`: weapons, damage, targeting, aim assist, pilots.
4. `collide`: rays, sweeps and hulls, as far as the game uses them.
5. World logic: what `scripts/world/` does without drawing.

Bugs in Blood itself go to `docs/blood-issues.md`, with a small program that shows them.
