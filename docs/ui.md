# The interface

Package `pkg/ui`: a toolkit (`toolkit/`), the settings (`settings/`), the menus with the saved games (`menus/`), and the pages of the running game (`pages/`, `map/`). The flight instruments are not part of it; they are in `apps/game/hud/`.

## How it works

Immediate mode: every picture, a page is a function that draws its widgets and gets their answers back.
`if u.button(box, "Start", .Primary) { ... }`. There are no widget objects, so nothing has to be kept in step with the game, and
what is not on the page costs nothing. Only a few things last from picture to picture, all in `Ui`: the focus, how far areas are
scrolled, the open list, the dragged slider.

- **Units** are pixels at 1080 lines, times the interface scale. `u.screen` is the room there is; pages cut it up with
  `Rect.cut_top`, `cut_left`, ... and never see real pixels. A page never has less than 1200 x 675 units: in a
  window too small for the chosen scale, a smaller one is used.
- **Focus**: every widget reports its box with `u.touch`. Arrow keys and the gamepad go to the nearest one in that direction; a page
  remembers its focus. A widget that wants an arrow key for itself takes it with `u.take(.Left)`.
- **Layers**: a dialog calls `u.raise()`; what lies below is drawn but no longer answers.
- **Sounds** are events in `u.sounds`; `apps/game/chimes.blood` plays them.
- **Text in front of a picture** (`u.on_picture`) gets a dark edge. Dim text has a contrast
  of 10:1 on panels and of 6:1 in the pause menu in front of something white.
- **Colours** are in `theme.blood`. Friend, warning and enemy come from `u.good()`, `u.warn()`, `u.bad()`, which follow the colour vision
  setting; never use fixed colours for them.
- **Notes**: with `u.watch` on, every widget and text leaves a note of what it says and where. Tests and scripts find things by
  their text with it. Off in the game.

| File | What |
|---|---|
| `rect`, `theme`, `text` | boxes, colours and sizes, lines and paragraphs, numbers and units |
| `ui` | input, focus, layers, scrolling, basic drawing |
| `widgets`, `popup`, `field`, `table` | buttons, tabs, sliders, switches, steppers; lists, tooltips, dialogs; text input; sorted tables |
| `settings`, `settings_file` | the table `DEFS` of all options; the file |
| `settings_page`, `bindings_page` | their pages; both are built from `DEFS` and from the actions |
| `saves`, `save_page` | files with a first line for the list, a picture beside them; the page to load and save |
| `menus`, `front_pages`, `pause_page` | the stack of pages, questions, saving; main menu, new game, credits; pause, controls, loading |
| `screens` | the pages of the game: which one is open, the bar at the top, news, questions |
| `station_page`, `market`, `yard`, `missions_page` | a station with its parts: market; shipyard, ships in the dock, pilots; missions |
| `company_page`, `fleet_page`, `works_page` | the company: money; ships with pilot, orders and trades; its stations, and the page where a new one is chosen |
| `encyclopedia` | wares, ship classes, types of stations, factions |
| `chain` | what a station makes from what, as a picture; the state of a station in a few words; lines that lead somewhere |
| `map_view`, `map_page` | the map with its camera, what is under the pointer, drawing; the list beside it, the card of what is chosen, the menu of orders, placing a station |
| `orders` | the orders of one ship and the form for another one |
| `trade` | what sells where: offers for a ware, loads worth taking along |
| `words`, `chart` | orders, places, standings in words; graphs and bars |

## What the owner of the menus does

`apps/game/shell.blood` shows it in full. `Menus` decides nothing about the game:

- it calls `menus.frame` while `is_open`, and `loading_frame` while `is_loading`;
- it takes `menus.wishes` (start, load, save, resume, leave, quit, play a sample) and `menus.told` (lines for the pilot);
- it applies `settings.changed` and clears it;
- it sends `menus.outbox` to a thread that calls `Parcel.deliver`, and hands the receipts to `delivered`. A parcel is a copy of
  the galaxy, which costs 0.12 ms; turning it into text (1.7 ms) and waiting for the disk (10 to 600 ms on the test server) is left to `deliver`.
  Nor does an automatic save look into the folder: the list is read when a menu opens, and `Saves.note` keeps it right in between. Before a menu opens or a game is loaded it waits for what is
  underway.

## The pages of the game

`Screens` is a sibling of `Menus` and borrows its `Ui`, settings and actions: `screens.frame(mut menus, mut session, ...)`. The galaxy goes
on while a page is open; `session.step(.None, dt)` says that nobody has the controls. A page reads the galaxy in every picture and
changes it only through its functions. What is refused is shown at the bottom in the simulation's words.

- **One place at a time.** Where a button leads to another page, to the ship or out of the station, it leaves a `Go`, which is followed
  when the picture is complete. So no page draws in a state that another widget has just changed.
- **Tables** ask for their rows only once or twice a second (`wants_rows`) and format only what is visible.
- **Searches** through the galaxy run every two seconds (`quotes_around`, `loads_from`) or ten (`loads_nearby`), not with every picture.
- **Focus** has a number for each page (`page_number`), so that a page is found again as it was left.
- `tell(text, good)` puts a line at the bottom of the page. Warnings are not pushed aside by other news for a few seconds.
- With a gamepad LB and RB change the page, LT and RT its tabs. With keys the letters of the actions change and close pages,
  Page Up and Page Down go through the tabs.

### The map

One plane from the galaxy down to a sector; a sector is a disc at its place. `Atlas` keeps the camera and what is chosen, `Thing` is
whatever can be pointed at. There is nothing to rebuild: every picture draws what is visible, with less detail from afar.

| | Mouse | Keyboard | Gamepad |
|---|---|---|---|
| Move | drag | arrows | right stick |
| Zoom | wheel | + - | triggers |
| Choose; once more: closer | left | Enter | A |
| Menu with orders and course | right | Del | X |
| Several ships | Shift, or Shift and drag a box | | |
| Own ship | | Home | |
| Queue an order behind the others | Shift | Shift | |

Keys and gamepad work on what is under the cross in the middle. The menu shows only orders the ship can carry out. Esc ends the placing
of a station first, then the search, then the page.

### Gamepad

The defaults are in `apps/game/controls.blood`. X switches the view when tapped and opens the second layer when held: travel drive, dock, map and autopilot on the
D-pad, missions and company on LB and RB, aim assist on Back, the help on Start. After 0.2 s the instruments list what is there (`Hud.second_layer`);
the lower right corner says "HOLD X  MORE CONTROLS". On a page X means something else, so the second layer is closed there (`Screens.keys`).
Every text that names a button gets it from `Actions.describe`, `engine.pad_name` or `Ui.with_buttons`, which know a gamepad by Sony.
Without a button are quick save and quick load, the frame rate, the graphics preset and freeing the mouse; on the map, choosing several ships and queueing
an order. `apps/game/scripts/gamepad.txt` plays through all of it.

**Help in flight** (F1) is not a page: the ship flies on, there is no pointer, so nothing in it can be clicked. `Menus.help_over` draws the list of
keys on top of the instruments, as small as it takes to show all of it at once; `Shell.helps` says whether it is there. The lower right corner of the
instruments names the key. `Shell.name_keys` renews such names when the player changes a key or takes up the gamepad.

The owner opens the station when `News.Docked` comes (or tells it, if another page is open), hides the instruments, and hands the controls back when
`is_open` ends.

A frame costs 20 to 160 us with 89 stations and 420 ships at 1920x1080, one with a search up to 0.8 ms.

### The company and the encyclopedia

- **Money** (`Office.add_up`) is worked out twice a second: `ledger_series` in bars of 5 minutes, 10 minutes or an hour, the sums by kind, what
  the company is worth. A double click on a booking leads to the ship or station that did it.
- **Pilots** are hired where the ship is chosen, here or on the map; the simulation asks for no visit to a station.
- **A new station** is chosen on the page "Build a station" (cost, value per hour at average prices, who buys and sells its wares in the
  known sectors) and placed on the map. The other way round, "Build a station here" in the menu of the map keeps the place in
  `Office.site` until the kind is chosen.
- **`look_up(chapter, key)`** opens an entry of the encyclopedia from anywhere, for instance from a ware in a chain. `Go.Prices` leads from a ware to the
  map with its prices.
- A tab has no tooltip, since it would lie on the tabs below; only one that is closed says why.

## Settings

One line in `DEFS` makes an option: its name in the file, its page, texts, range, default. `settings.toml` holds only what differs from the
defaults. Unknown and broken lines are left out. A new option needs a reader: `Flight.follow` in `apps/game/shell.blood` for
the flight, `Settings.quality` for the renderer. Options without one are `hidden`: voice, subtitles.

A change of window mode, monitor or window size asks "Keep this display setting?" and returns by itself after ten seconds; until then the file
has the old value.

`--set display/fov_chase=80` changes a setting for one run: `Settings.lend` remembers what the file has, and `to_text` writes that.

Without a setting, because the engine has nothing like it: a choice of upscalers, smoothing after the picture, sky reflections,
adaptive vsync.

The **output device** is kept by its name, in the file as in `Settings.outputs`, a list of all names ever heard of; the setting's value is the place
in it. So a headset that is not plugged in stays chosen, and the list says "not connected".

## Tests and pictures

- `pkg/ui/**/*_tests.blood` play with keys, mouse and gamepad on a file system in memory.
- `apps/game/menus_tests.blood` checks every page in six windows (1280x720 to 3440x1440) at 75, 100, 125 and 150 %: no text cut short, nothing beside the
  screen, no two widgets on top of each other.
- `game --album DIR [--size W H] [--scale PERCENT] [--only PAGE] [--time]` draws every page to a JPG; `--time` measures instead.
- `game --script FILE [--data DIR]` plays the whole program without a window from a list of events, see `apps/game/tools/script.blood`. Only the pictures it is asked for
  are drawn, so a run takes seconds even without a graphics card. It fails when the script looked for something in vain.
  `apps/game/scripts/new_player.txt` is the first quarter of an hour of a new player, up to a freighter with orders and a founded station;
  money for those two is a gift (`gift 600000`). Run it after changes that touch several pages: it found what no single test had.

Without a graphics card: `VK_DRIVER_FILES` for lavapipe, SDL 3.4 with `SDL_VIDEO_DRIVER=offscreen` and
`SDL_AUDIO_DRIVER=dummy`.
