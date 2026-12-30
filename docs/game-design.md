# Game design

Goal: an X4-like. You are one pilot in a galaxy that runs without you. Fly, trade, fight, mine, hire
pilots, build stations, and grow a company into an empire. Original names, factions, ships and look.

## The three layers

| Layer | Packages | Rule |
|---|---|---|
| **Simulation** | `sim` | The whole galaxy as plain data (`sim.Galaxy`). No picture, no clock, no files. The single source of truth, and what is saved. |
| **World** | `world`, `ai`, `session` | The *player's* sector in 3D: bodies for the ships and stations the simulation says are there, flown by pilots; reports back. |
| **Picture and pages** | `game`, `ui`, `engine` | Draw the world, read the simulation, and change it only through its commands. |

How the packages work together, with examples: [architecture.md](architecture.md). Pages and menus: [ui.md](ui.md).

### Who moves a ship
A ship's `orders` are what the owner wants ("trade wherever it pays"). The simulation turns the first order into a
`task`, one concrete step ("dock at station 7"). The task is executed by
- the simulation itself, cheaply, when the ship is not in the loaded sector, or
- a computer pilot (`ai`) flying a real ship, when it is.

The world reports what happens (`report_motion`, `report_damage`, `report_destroyed`, `report_docked`, `report_gate_jump`,
`report_collected`, `report_task_done`); the simulation then picks the next task. Trade logic, prices and order logic therefore
exist only once. The player's ship is always in the world, and has no task unless the autopilot is on.

### Orders and tasks
All kinds are in `pkg/sim/order.blood`, with what their fields mean.

- `Hold`, `Patrol`, `Escort`, `AutoTrade`, `Supply`, `Mine` and `Raid` run until replaced; the others are dropped from the list when done.
- Company ships other than the player's need a pilot (`hire_pilot`), else `set_orders` refuses.
- `Goto` with `follow` escorts a ship: a new position comes about every second, do not brake for it.
- `Flee` to a station ends with docking there; otherwise it leads to a gate or an open place.
- `Mine`: within 6 km of the place counts; the simulation fills the hold and ends the task.
- `Attack` ends by itself when the target is dead, docked or gone. The reaction to hits (fight back, flee, patrols, reputation) comes from
  `report_damage` with the attacker.
- Docked ships are always run by the simulation. It undocks them when loading is finished. The player's ship is never moved or
  undocked without orders.
- When the player's ship is destroyed, the replacement is already docked at the last station once `report_destroyed` returns.

### The simulation inside
Every ship has its own clock and is worked forward twice a second, spread over the ticks, in as many steps as things happen to it, so
results hardly depend on tick size. Read positions of far ships as `position + velocity * (galaxy.time - ship.clock)` for smooth motion on a map.

### Missions
`pkg/sim/mission.blood` has the data. Kinds: deliver and supply (sell so many units of a ware at a station), courier (dock at a station), bounty
(destroy a ship), escort (meet a ship, share its sector until it docks), patrol (stay in a sector for a while), and the opening
story (dock, trade, fight, freighter, automate). An offer ends at `expires`, an accepted mission at its `deadline`.

### Prices, costs and numbers behind the economy
- `Station.price(ware)` is the price of the next unit. A load is charged `bulk_price` per unit, the average along
  the curve, so nobody can buy a shelf empty and sell it back. Show that value when the player picks an amount.
- 19 wares in four tiers, one of them contraband. 18 station types. Factions keep their stations at a budget of 1.5 M Cr
  (hubs 6 M); taxes and upkeep pull treasuries towards 20 M. Consumption rises with full shelves and production slows with a full store, so
  stocks settle between the extremes.
- Lost faction ships become orders for shipyards, which take about 30 % of the ship's price in materials from their own shelves.
- Company stations cost a fee, materials, a deposit and the working capital to transfer once they run. They pay for themselves in
  roughly 5 to 12 hours, sooner with own miners and freighters. What exceeds their budget is sent home every minute.
- Pirates hunt in packs around the gates of weakly policed sectors, run from warships and rest at their den. They leave a new player alone
  for 20 minutes. About 25 to 35 of 414 ships are lost and replaced per hour.
- Average prices are kept every five minutes, for 24 hours at most.
- `Sorrow's Span` is the border sector (not a core sector): control over it falls while enemy fleets are stronger there and at 0 it changes hands.
- Death: the insurance takes 10 % of the ship's price for a new one of the same class, or hands out a free Skiff and up to 2,000 Cr.

### Sector looks
Every sector has a `Look` (`pkg/sim/sector.blood`): the colour of its sun, one of 7 kinds of planet or none, one of 16 nebulae, and how dense its
asteroid belt is. `apps/game/draw/sky.blood` paints it.

## Numbers
- 1 unit = 1 m. A sector is about 30 km in radius around its own origin. Neighbouring stations are 5–15 km apart.
- Speeds: flight 220 m/s, boost 400, travel drive 2–3 km/s (`travel_speed`). Crossing a sector takes 10–30 s.
- Simulated time equals real time. A freighter round trip should take 3–8 minutes and earn a player freighter
  about 3,000–8,000 Cr. A new player earns their first 100,000 Cr in roughly an hour.
- Scale target: 12+ sectors, 60+ stations and 400+ ships; one tick of the galaxy never takes
  long (measured: under 0.01 ms, see [architecture.md](architecture.md)); the thinking of ships is spread over many ticks. At most about 40 ships are bodies at once.
- Rendering target: 165 Hz (6 ms) on a GTX 1080 at 1600x900 High.

## Conventions
- No third-party assets: everything is made by code in this repo, except the font (`assets/fonts/OFL.txt`). No em dashes in player-facing text.
- Original names, factions, ships and look. `art/reference/` is third-party material: never commit or ship it.
- Rock that breaks off is only worth something once a ship has picked it up. What does not fit into the hold is lost.
