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
| `rock` | rocks as grids of distances that can be dug into and broken, and their surfaces as triangles | `asteroid_volume.gd`, `asteroid_shape.gd`, `rock_mesh_generator.gd` |
| `collide` | solid things: hulls and rocks, rays, impacts | Jolt |
| `shapes` | what `bake` takes from the ship and station models: solid parts, guns, turrets, ports, lamps | `ship_model.gd`, `world_station.gd` |
| `combat` | weapons, turrets, aiming, hulls and shields | `scripts/combat/` |
| `world` | the loaded sector: crafts, stations, gates, drones, rounds, target trackers, rocks and the belt | `scripts/combat/`, `scripts/world/`, `scripts/environment/asteroid_*.gd` |
| `ai` | computer pilots | `scripts/ai/` |
| `session` | the running game without its picture: who is in the world, docks, damage, jumps, the player, the autopilot | `sector_view.gd`, `player_session.gd`, `player_flight_input.gd` |
| `soak` | a program that plays the game by itself for hours and looks for mistakes, see below | |
| `parity` | reads the reference files and counts differences; tests only | |
| `engine` | window, renderer, input, sound, assets; built by somebody else | |

Dependencies point one way: `engine` and the game's `main` know the others, none of them knows `engine`.
Everything except `parity`, `soak`, `engine` and `main` is pure: no `needs`, no clock, no files. Time and random numbers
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

`step` is `steer` (velocity and spin) and `drift` (position and rotation). `world` calls `steer`, moves all bodies
itself and tells the ship with `bounce` what is left of its speed. One step does, in Godot's order: thrusters, throttle and felt
acceleration, then the changes the step decided on (travel drive on or off, end of a full stop).

Two things differ from `ShipController`. `Event` does not say why travel ended: whoever calls `stop_travel` knows
the reason. And a ship turns around `center_of_mass`, which is its origin unless somebody sets it; in Godot it is
the middle of the collision shapes.

## Running the game

```blood
let shapes = shapes.Library.open(bytes_of("shapes.bin"))?      // written by `bake`
let s = session.Session.new(galaxy, shapes)                    // a new or a loaded one

// 60 times a second
let hands = controls.hands(session.Held { translation, roll, pad, boost, fire, .. }, 1.0 / 60.0)
s.step(.Some(hands), 1.0 / 60.0)                               // .None while a menu is open

// every frame: draw what `s.world` holds, then act on what happened
for event in s.world.events { .. }                             // shots, impacts, hits, engines: effects and sound
for news in s.news { .. }                                      // notices, docked, launched, hurt, died, explosions, jumps
for event in s.galaxy.events { .. }                            // messages, credits
s.clear_events()                                               // clears all three
```

- **Keys** are functions of `Session`: `press_dock`, `toggle_travel`, `toggle_autopilot`, `full_stop`,
  `toggle_flight_assist`, `cycle_target`, `undock`. In a station the screens talk to `s.galaxy` directly; a new
  `galaxy.player` or a call of `galaxy.undock` is noticed by the next step.
- **What is there**: `s.world.crafts` (with `ship.view(fraction)` for the picture, guns, turrets, health, relation),
  `stations`, `gates`, `drones`, `rounds`. A craft's place in the list changes, its `ship.id` does not. The player's is
  `s.world.find(s.player.ship)`; it is missing while they are dead. Everybody else in the sector is in `s.contacts`.
- **`News.SectorEntered`** means that everything in `world` is new, **`Boarded`** that the camera starts anew,
  **`AutopilotOn`** that whoever keeps the mouse's stick lets go of it (`controls.let_go()`).
- **`s.cover`** darkens the screen for a jump, a respawn or a change of ships. The change happens when `left` runs out;
  fade in again afterwards.
- **Layers**: `world` only knows what is physically there and decides nothing. `ai` commands crafts through `world`.
  `session` is the only one that tells the galaxy what happened, and hears from it.
- **A step** goes in the order of the Godot game: ships follow the commands of the step before, the player and the
  pilots command anew, the galaxy advances, guns fire, rounds fly, everything moves and bumps into each other, and damage
  is settled.

## Rocks

A rock is a grid of distances to its surface (`rock.Volume`), in its own space, in which it is about 1 in radius.
Digging keeps the larger distance, splitting cuts along bent planes, and the surface is always closed. Rays walk through
the grid and end on the surface that is drawn; ships feel for it with points on their hulls, so they can fly into a hole.

**What to draw** (`s.world`):

| | What | Shape |
|---|---|---|
| `rocks` | can be touched | body `space.bodies[r.body]`: `position`, `rotation`, `scale` (times `r.size` while it shrinks away) |
| `belt.waiting` | not solid yet, see below | `position`, `rotation`, `size` is its scale; light ball |
| `belt.far` | only looked at; skip those that are `is_real` | the same in `plan` |
| `lumps` | loose bits | body as for rocks; `rock.Volume.lump(lump.shape + 1, 18)`, one chunk |
| `ore` | to pick up | any lump, scaled `0.55 + 0.12 * sqrt(units)` |

- **Undamaged rocks** share the shape of their `kind`: make each once from `space.solids[body.solid].stone`. From further away
  `rock.Outline.new(kind.seed).ball(level)` has the same outline: level 3 has 1,280 triangles, level 1 has 80. The
  models that `bake/rock.blood` makes have other outlines: with them rocks would change when they become real. Its
  textures fit.
- **`stone.surface(chunk)`** gives a chunk of 24³ cells as points, normals and triangles, for every `rock.Spot` below
  `stone.chunks()` along the three axes. Many chunks are empty.
  `looks` says how bright the skin is and how deep a corner is below it: broken stone looks fresh there
  (`asteroid.gdshader` has the whole material: `COLOR.r * 1.25` is `brightness`, `COLOR.g * 4.0` is `depth * 4.0`).
- **Damage** (`r.own_shape`): the event `.Rock(.Reshaped { rock, first, last })` says which chunks to make anew, about 0.1 ms each.
  All others still look as they do for the `kind`. The first hole in a big rock appears up to 0.15 s after the hit, because
  its shape is copied over a few steps.
  A piece of a broken rock is a new rock without a `kind`, so make all its chunks. It has the body space of the rock it
  comes from: cracks, wounds and textures stay where they were, and nothing jumps.
- **`wounds`**, **`cracks`** and `open` are the shader's inputs in the rock's own space; `rock.BEND` and `Cracks.bend` say how the
  cracks are bent.
- **`vein`** says which ore is in a rock and how dense. Its looks are `ORE_LOOKS` in `asteroid_field.gd`, its strength is
  `density * 90`, between 0.2 and 0.7.
- **The other rock events** are for dust, chips, sparks and sound: `Struck`, `Chipped`, `Breaking`, `Vented`, `Broke`, `Crumbled`, `Collected`.

**Heavy work.** Making the shape of a kind takes 40 to 180 ms (up to 24 of them in a sector), cutting a big rock into pieces up to
100 ms. Whoever runs the game should do this on other threads. Jobs carry everything they need, and nothing breaks if they take
long: rocks are drawn, but not solid, until then, and cracks stay open a little longer. What nobody has taken after a moment, a step
does itself, and stutters. Some jobs only prepare memory, because memory nobody has used before is slow; without helpers the first
hits take 1 or 2 ms instead of 0.3. Answers to jobs from a game that is over do no harm. Complete, with a test, in `session/belt_tests.blood`
(both channels are unbounded, `Channel.new(0)`, so nothing is lost):

```blood
while s.world.next_job() is .Some(job) { let _ = jobs.try_send(job) }           // every frame, to the helpers' channel
while answers.try_recv() is .Ok(answer) { s.world.finish(answer) }              // what `job.run()` gave them
```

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
compare.

**The data in the repository are frozen.** They come from the Godot game of commit `452d17b`, the last one that changed them;
made again from there, all 12 files are the same to the byte. The tests need only the files, not Godot. So `parity/make.sh`,
`parity/speed.sh` and `parity/godot/` can go together with `game/`, but `parity/data/` has to stay: `shapes.bin` in it is also what the
tests of `world` and `session` and the program `soak` fly with. One test reads `game/` itself: `bake/shapes_tests.blood` takes the
models from `game/assets`, wherever those move.

To compare with Godot again after that, take the old game out of the history. The script needs `game/` next to `blood/`, Godot 4.6.2
as `godot-standard-4.6.2` and no window:

```sh
git worktree add ../old-game 452d17b
(cd ../old-game/blood && parity/make.sh 800 build/full sim)      # any number of cases, any of the files
cd blood && PARITY_DIR=../../old-game/blood/build/full blood test sim -k "like in GDScript" --release --show-output
```

What has been changed on purpose since then is turned back in the tests as far as it is a matter of words and sums
(`sim/godot_words_tests.blood`). One change of the rules shows in long runs only: beaten hunters look for shelter in other sectors
(`seek_shelter` in `sim/thinking.blood`), for the first time after 4.6 hours of the first galaxy. Without that line, 3 galaxies
are the same for 8 hours.

The files in the repository are small; a thorough run is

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

| rays against ships and stations | 3,000 | the same thing is met, at most 2.5 mm apart |
| impacts of two hulls | 1,109 | 2 only happen in one of them; speeds afterwards differ by a few per cent |
| a fight with guns, turrets, drones: rounds, hits, kills, targets | 20,000 steps | 7 of 1,550 impacts differ |
| noise and outlines of rocks, places, sizes and turns of the rocks in 3 belts | 25,000 | identical, or in the last bits |
| 10 rocks, dug into and broken: distances | 288,000 | identical |
| the same: surfaces, volumes, pieces | 162,000 | identical, or in the last bit |
| 10 computer pilots at work, fighting and fleeing: decisions | 1,620,000 | identical |
| the same: stick, throttle, triggers | 2,000,000 | 1 differs by more than 0.01 |

The differences of the flights come from sine and arc tangent: Godot takes those of the C library, whose last bit depends on the
machine anyway. Ships are compared as whole flights, without correction: only the pilots' inputs are given.
Exceptions are the travel drive and the position of ships that turn around another point (4 mm at most); there
the test takes over Godot's value once a second.

Impacts are the one thing that is not ported but written anew: Jolt spreads them over several steps and contact points.
A round that grazes a hull may miss it in the other engine; from then on the two fights have nothing to do with each
other, so both start anew every 300 steps. `session` is not compared number by number. Its tests do what
`game/tests/test_world.gd` does, and take about as long:

| | Blood | Godot |
|---|---|---|
| a freighter flies to a station and docks | 58 s | 59 s |
| through the gate | 42 s | 41 s |
| automatic docking | 32 s | 32 s |
| autopilot: 12 km, a gate, 13 km, docking | 65 s | 65 s |
| travel drive stops before a station | at 907 m | at 907 m |
| 10 s of gun fire at a big rock | a hole of 23 m | 27 m |

(Where rounds go and how lumpy holes are is up to chance.)

`sim/first_hour_tests.blood` guards the balance: a scripted newcomer has 100,000 Cr after 32, 47 and 52 minutes with seeds 1 to 3,
and a Mule with a pilot earns 46,564 Cr per hour. Both are to the credit what Godot's `test_sim_first_hour.gd` gives.

For galaxies "the whole state" is everything the simulation keeps, down to the state of the random numbers. Compared
as well: every answer to a command, every event, and what the screens ask for (prices, best runs, status lines, travel
times, accounts). Events and screens came later and are checked over 3 galaxies for 2 hours each, in the repository's
file. The files hold a hash for each kind of thing. If one differs, record again with `PARITY_FULL=1`: then they hold all
values, and the test names the first field that is not the same. A full hour is 2 MB:

```sh
PARITY_FULL=1 parity/make.sh 100 build/full sim && PARITY_DIR=build/full blood test sim -k "like in GDScript" --show-output
```

The number of cases is simulated hours times 100, 12 hours at most; from 2000 on there are 10 galaxies instead of 3.

## Playing by itself

`soak` plays whole games without a picture: an automatic player with an aim for the next minutes (a mission, a trade, a yard, a
hunt, a rock, a stroll, ramming a station) and now and then careless hands, who also asks for every screen and gives every order
there is, sensible or not. It is not part of the tests; run it after changes to anything below `game`:

```sh
blood build soak.main --release -o build/soak && build/soak --hours 10 --seeds 4      # about 25 s for each hour
```

- **Once a second** it checks numbers, lists that must agree, ships that stand still for too long or fly out into nothing, promises of
  stations and ships that do not match, journeys that take three times as long as planned, and that a refused order changed nothing.
- **Every 20 minutes** it saves and loads. The loaded galaxy must be the same, also ten minutes later; two sessions from one save, with the
  same hands, must stay the same; and the player must be where they were. Half of the time it goes on with the loaded game.
- **Once a minute**, and for each message, it reads the texts: whether a name is missing or double, "1 units", line ends.
- **Every hour** it says how much memory, how big a save and how long the longest lists are.
- The same options give the same game, up to the checksum at the end. So a finding can be looked at again, and a change that should
  not change anything can be checked. `--passes 2` plays everything twice and counts the faster run of each step, because other load on the
  machine makes single steps a hundred times longer.

It ends with 1 if it found something. The last long run, seeds 11 to 14 for 10 hours each on `05100df`, found nothing: 8.6 million steps,
16 us on average, 2.1 million sentences read, between 205 and 332 MB of memory without a trend, saves of 430 to 500 kB.
Single steps say little on a shared machine: of seed 14, played four times for 6 hours with the fastest run of each step counted, 2 of
1.3 million steps took more than 1 ms, 1.4 ms at worst, both while mining.
Before it, 80 hours with seeds 1 to 8 were clean as well. What earlier runs found is fixed; where Godot has the same mistake, it is in the
last list of this page.

## Speed

`blood bench` for one piece, `parity/speed.sh` for the same in GDScript. On the development server (built with
`--release`):

| | Blood | GDScript |
|---|---|---|
| one tick of the galaxy, 414 ships, on average | 0.8 us | 96 us |
| the slowest of 6000 ticks | 7.4 us | 738 us |
| 40 fighting ships, one step of `flight` | 6 us | 202 us |
| one step of the game, small galaxy, 40 ships around the player, 24 of them fighting | 28 us | 4460 us |
| the same with 456 ships in the galaxy and 70 rocks | 37 us, at worst 60 us | |
| the same among the rocks | 50 us, at worst 0.4 ms | |
| a big rock and its pieces under fire from guns and a cannon until all is broken | 75 us, at worst 0.6 ms | |
| a hole in a rock, with its new surface | 0.5 ms | 46 ms on a worker |
| making the shapes for a sector | 2.5 s, on 4 threads about 1 s | 3.5 s on its workers |
| save, load | 1.1 ms, 3.4 ms | |

## Order of the port

1. `core`, `parity`, `data`, `flight`: done.
2. `sim`: done.
3. `combat`, `ai`, `collide`: done.
4. `world` and `session`, what `scripts/world/` does without drawing: done.
5. Rocks, the belts, ore: done.

## What differs from the Godot game on purpose

- Computer pilots stop shooting at a player who is docked.
- The autopilot has flight assist, whatever the player's switch says. In Godot a ship without it tumbles and drifts away.
- Whoever flees turns back 40 km from the middle of a sector. In Godot a pirate with somebody at its heels flies on for ever.
- Who has been in front of a gate for 45 seconds without getting through goes in slowly. In Godot a ship that comes from the
  side can swing through the line to the gate, and back, for ever.
- Who has been wedged between the arms of a station for 15 seconds pushes sideways to where there is room.
- A beaten hunter looks for a station that lets it in, also in other sectors. In Godot it can fly back and forth between two sectors
  without one for ever.
- A rock breaks into different pieces. In Godot a rock with hardly any place deep enough for the middle of a piece, a small or
  hollow one, falls back on its centre for several of them, and each becomes the whole rock again: rocks and ore multiply, and the copies stay
  stuck in each other. If there is no room for two pieces it flies apart into lumps.
- A station that is founded in the sector where the player is appears at once, as a building site. In Godot it only does when it is
  finished, and freighters with material for it wait in front of nothing.
- The player's ship flies to a place that is closer than 1.5 km, and goes on with the next order when it is there. In Godot the
  autopilot switches itself off without a word, and the other orders are lost.
- Texts: "1 unit of Hull Parts" and "1,250 Hull Parts", "Free Haulers refuse", no "Jackal Jackal 475", no "Fly to in Helios", names of
  lost ships and of ships without a pilot. `core.fault_in(text)` says what reads badly; tests and `soak` ask it about every text.
- A company is also worth the material its stations are made of, and what a building site has got so far, at average prices. In Godot
  its value falls while it builds. Cargo aboard ships is not counted in either.
- The autopilot also gives way to the gamepad's stick, and an old destination no longer overrides orders given on the map.
- The big wheel of the trade hub is there and solid. In Godot its nodes are called `*_Wheel*`, so the importer makes
  `VehicleWheel3D` of them: it is neither visible nor solid.
- Holes in rocks are there one step after the hit, not after a worker has finished. Loose rocks are solid where they are
  seen, not where blocks around them are.
- A small rock that is hit on all sides at once stays. In Godot it vanishes: `drop_floaters` takes it for a crumb if the
  craters of one job reach around it.
- The camera behind the ship gives way to walls and rocks with five rays instead of one (`Space.room`), so that the picture's corners stay
  outside, too. It goes up first and then back, never into the ship, and falls back gently when the way is free. Small ships and lumps
  that cross do not move it.
- Far rocks become real around the player's ship, not around the camera. Which rocks hold ore is another choice, just as random.

Bugs in Blood itself go to `docs/blood-issues.md`, with a small program that shows them.
