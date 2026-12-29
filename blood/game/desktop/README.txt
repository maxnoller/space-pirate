SPACE PIRATE

Start it with a double click on "space-pirate", or in a terminal: ./space-pirate
"add-to-menu.sh" puts it into the menu of your desktop.

It needs 64-bit Linux, a processor from 2013 or later (AVX2) and a graphics card with Vulkan.
Keep the folder together; it may lie anywhere.

FIRST STEPS

"New game" lets you choose where you begin and how hard it will be. The first missions, at the upper left, show
the way: fly to the station, dock, buy goods and sell them elsewhere. F1 shows all keys while you fly.

  Mouse                turn                  M   map
  W, S                 throttle              K   company
  A, D, Space, Ctrl    sideways, up, down    L   missions
  Q, E                 roll                  F   ask to dock; press again to land by itself; leave
  Shift                boost                 J   travel drive
  Left, right mouse    guns, cannon          P   autopilot to the destination
  T                    next target           V   cockpit or from behind
  X                    stop                  Esc pause, F5 quick save, F9 quick load

Everything can be changed under Settings > Key bindings. Gamepads work, too.

IF SOMETHING IS WRONG

No graphics card found: install the Vulkan driver of your card (mesa-vulkan-drivers, vulkan-radeon, vulkan-intel, or
NVIDIA's own driver).
It stutters: Settings > Graphics > Quality, or F3 while you fly.
It does not start after you changed a setting: delete settings.toml, see below. "./space-pirate --mode windowed"
starts in a window once.

Settings and saved games are in ~/.config/space-pirate. Deleting the game's folder leaves them alone.

The licences of what the game is made with are in "licences".
