# How the code is built

One Blood workspace. `apps/` holds the programs, `pkg/` what they are made of.

| Program | What |
|---|---|
| `game` | the game: the loop, menus around it, scripts and pictures (`tools/`), ships and sky (`draw/`), instruments (`hud/`) |
| `bake` | makes the game's own files out of `assets/`, at build time |
| `soak` | plays the game by itself for hours and looks for mistakes, see below |
| `showcase` | a scene that shows and measures what the engine can do |

| Package | What |
|---|---|
| `core` | random numbers, what `math` has no function for, `Saved` (values as JSON), words |
| `data` | tables: ship classes and their stats, wares, station types, factions |
| `flight` | one ship under its pilot's command |
| `sim` | the galaxy: ships and orders, economy, trade, war, missions, the company; saved games |
| `rock` | rocks as grids of distances that can be dug into and broken, and their surfaces as triangles |
| `collide` | solid things: hulls and rocks, rays, impacts |
| `shapes` | what `bake` takes from the ship and station models: solid parts, guns, turrets, ports, lamps |
| `combat` | weapons, turrets, aiming, hulls and shields |
| `world` | the loaded sector: crafts, stations, gates, drones, rounds, target trackers, rocks and the belt |
| `ai` | computer pilots |
| `session` | the running game without its picture: who is in the world, docks, damage, jumps, the player, the autopilot |
| `engine` | window, renderer, input, sound, assets: [engine.md](engine.md) |
| `scenery` | sun, planet, sky and belt as the engine draws them |
| `ui` | menus and the pages of the game: [ui.md](ui.md) |

Dependencies point one way: programs know packages, never the other way round, and nothing above `engine` in the table knows `engine`.
Everything above it is pure: no `needs`, no clock, no files. Time and random numbers
come in as arguments, so the same inputs always give the same galaxy.

## Conventions

- **Units and axes**: metres, seconds, kilograms, radians (names that end in
  `_deg` are degrees). Y is up, -Z is forward, +X is right. Quaternions and matrices turn local into world space.
- **State** lives in one struct per thing (`flight.Ship`), owned by whoever creates it and passed as a `mut`
  argument. There are no globals. Things refer to each other by id, never by reference.
- **Events**: what changes state takes a `mut events: Vec<Event>` and appends to it; the owner
  reads the list after the step, passes on what concerns sound, HUD and so on, and clears it. An event says
  who (`ship`) and `what`. Nothing is called back in the middle of a step.
- **Errors**: `fails` for what can go wrong outside the program (files) and for commands the rules forbid
  (`sim.Refused { why }`, a sentence for the player). Broken assumptions trap (`assert`, bounds); nothing hides them.
- **Numbers** are `f64`, vector components `f32`. The renderer takes positions as `f64`.
- **Names** follow `blood guide naming`.
- **Vectors** are those of the official `math` package. `core` adds only what it lacks: limits and approaches, axes and rotations
  of a pose, the nearest point of a line. `core.vec3` takes `f64`.
- **Random numbers** come from `core.Rng`, one stream for each thing that needs its own. The state of the galaxy's is saved, and the galaxy, its
  skies and its belts follow from the order of the draws: a change of that order, or of `Rng`, gives other galaxies for old seeds.
- **Tests** are in `*_tests.blood` beside what they test. An inner folder belongs to the package around it.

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
itself and tells the ship with `bounce` what is left of its speed. One step does, in this order: thrusters, throttle and felt
acceleration, then the changes the step decided on (travel drive on or off, end of a full stop).

`Event` does not say why travel ended: whoever calls `stop_travel` knows the reason. A ship turns around `center_of_mass`, which is its
origin unless somebody sets it.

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
- **A step** goes in this order: ships follow the commands of the step before, the player and the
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
  models that `apps/bake/rock.blood` makes have other outlines: with them rocks would change when they become real. Its
  textures fit.
- **`stone.surface(chunk)`** gives a chunk of 24³ cells as points, normals and triangles, for every `rock.Spot` below
  `stone.chunks()` along the three axes. Many chunks are empty.
  `looks` says how bright the skin is and how deep a corner is below it: broken stone looks fresh there
  (`pkg/engine/shaders/rock.frag` has the material).
- **Damage** (`r.own_shape`): the event `.Rock(.Reshaped { rock, first, last })` says which chunks to make anew, about 0.1 ms each.
  All others still look as they do for the `kind`. The first hole in a big rock appears up to 0.15 s after the hit, because
  its shape is copied over a few steps.
  A piece of a broken rock is a new rock without a `kind`, so make all its chunks. It has the body space of the rock it
  comes from: cracks, wounds and textures stay where they were, and nothing jumps.
- **`wounds`**, **`cracks`** and `open` are the shader's inputs in the rock's own space; `rock.BEND` and `Cracks.bend` say how the
  cracks are bent.
- **`vein`** says which ore is in a rock and how dense. Its strength is
  `density * 90`, between 0.2 and 0.7.
- **The other rock events** are for dust, chips, sparks and sound: `Struck`, `Chipped`, `Breaking`, `Vented`, `Broke`, `Crumbled`, `Collected`.

**Heavy work.** Making the shape of a kind takes 40 to 180 ms (up to 24 of them in a sector), cutting a big rock into pieces up to
100 ms. Whoever runs the game should do this on other threads. Jobs carry everything they need, and nothing breaks if they take
long: rocks are drawn, but not solid, until then, and cracks stay open a little longer. What nobody has taken after a moment, a step
does itself, and stutters. Some jobs only prepare memory, because memory nobody has used before is slow; without helpers the first
hits take 1 or 2 ms instead of 0.3. Answers to jobs from a game that is over do no harm. Complete, with a test, in `pkg/session/belt_tests.blood`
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
  `report_gate_jump`, `report_collected`, `report_task_done`. `pkg/sim/world_tests.blood` has a crude world in 60 lines.
- **Saved games** are JSON: `{"version":1,"galaxy":{..}}`. Types that are saved derive `core.Saved`. A field that is
  missing in a file gets its default, so adding one with a default needs no new version. For any other change
  raise `SAVE_VERSION` and convert old files in `load_game`. What can be worked out from the rest is not saved.

## Tests

```sh
eval "$(scripts/toolchain.sh)"
blood check && blood test --release && blood lint
```

Without `--release` a few tests that measure or play for long run into their time limit on a busy machine.

- `pkg/shapes/testdata/shapes.bin` is what the tests of `world`, `ai` and `session` and the program `soak` fly with: the `shapes.bin` that
  `bake` makes. A test in `apps/bake` says when it no longer fits the models. Then copy the new one:
  `cp build/packs/shapes.bin pkg/shapes/testdata/`.
- `pkg/core/rng_tests.blood` pins the random numbers, on which old seeds and saved games rest.
- `pkg/sim/first_hour_tests.blood` guards the balance: how soon a scripted newcomer has 100,000 Cr, and what a freighter with a pilot earns.

## Playing by itself

`soak` plays whole games without a picture: an automatic player with an aim for the next minutes (a mission, a trade, a yard, a
hunt, a rock, a stroll, ramming a station) and now and then careless hands, who also asks for every screen and gives every order
there is, sensible or not. It is not part of the tests; run it after changes to anything in `pkg/`:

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

It ends with 1 if it found something.

## Speed

`blood bench` measures one piece. On the development server (built with `--release`):

| | |
|---|---|
| one tick of the galaxy, 414 ships, on average | 0.8 us |
| the slowest of 6000 ticks | 7.4 us |
| 40 fighting ships, one step of `flight` | 6 us |
| one step of the game, small galaxy, 40 ships around the player, 24 of them fighting | 28 us |
| the same with 456 ships in the galaxy and 70 rocks | 37 us, at worst 60 us |
| the same among the rocks | 50 us, at worst 0.4 ms |
| a big rock and its pieces under fire from guns and a cannon until all is broken | 75 us, at worst 0.6 ms |
| a hole in a rock, with its new surface | 0.5 ms |
| making the shapes for a sector | 2.5 s, on 4 threads about 1 s |
| save, load | 1.1 ms, 3.4 ms |

## Rules that are easy to break

Each of these was a mistake once:

- Computer pilots stop shooting at a player who is docked.
- The autopilot has flight assist, whatever the player's switch says; without it a ship tumbles and drifts away.
- Whoever flees turns back 40 km from the middle of a sector, or a pirate with somebody at its heels flies on for ever.
- Who has been in front of a gate for 45 seconds without getting through goes in slowly: a ship that comes from the
  side can swing through the line to the gate, and back, for ever.
- Who has been wedged between the arms of a station for 15 seconds pushes sideways to where there is room.
- A beaten hunter looks for a station that lets it in, also in other sectors (`seek_shelter`).
- A piece of a rock needs a place of its own that is deep enough. If there is no room for two, the rock flies apart into lumps;
  otherwise rocks and ore would multiply.
- A station that is founded in the sector where the player is appears at once, as a building site.
- The player's ship also flies to a place that is closer than 1.5 km, and goes on with the next order when it is there.
- `core.fault_in(text)` says what reads badly ("1 units", a name that is missing or double); tests and `soak` ask it about every text.
- A company is also worth the material its stations are made of, and what a building site has got so far, at average prices. Cargo aboard
  ships is not counted in either.
- The autopilot gives way to the mouse and to the gamepad's stick, and an old destination does not overrule orders given on the map.
- Holes in rocks are there one step after the hit. Loose rocks are solid where they are seen.
- The camera behind the ship gives way to walls and rocks with five rays (`Space.room`), so that the picture's corners stay
  outside, too. It goes up first and then back, never into the ship, and falls back gently when the way is free. Small ships and lumps
  that cross do not move it.
- Far rocks become real around the player's ship, not around the camera.

Bugs in Blood itself go to [blood-issues.md](blood-issues.md), with a small program that shows them.
