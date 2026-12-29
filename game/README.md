# Space Pirate: flight prototype (Godot 4.6, GDScript)

A flyable interceptor (the "Marlin") in first person (cockpit) and third person (chase cam)
around a station, an asteroid field and a distant planet. Newtonian flight with flight assist.

## Run

```sh
# once after cloning, or after adding/changing class_name scripts or assets
godot-standard-4.6.2 --headless --path game --import

godot-standard-4.6.2 --path game                     # play (High quality, VSync FIFO)
godot-standard-4.6.2 -e --path game                  # open in the editor
godot-standard-4.6.2 --path game -- --placeholder-ship   # force the primitive placeholder ship
godot-standard-4.6.2 --path game -- --skip-menu          # start a new game at once, no main menu
godot-standard-4.6.2 --path game -- --quality=medium     # low | medium | high (or press F3 in-game)
godot-standard-4.6.2 --path game -- --vsync=on           # on | off | adaptive | mailbox
godot-standard-4.6.2 --path game -- --set=display/fov_chase=80   # any setting, see scripts/core/settings.gd
```

Command line arguments win over the player's settings and are not saved. Scripts run with `-s` and
capture mode ignore the settings file, so tests and pictures do not depend on it.

## Controls

These are the defaults. Everything except the mouse steering can be changed under Settings, Key bindings.

| Input | Action |
|---|---|
| **W / S** | Throttle up / down. With FA on, the throttle is a persistent *set speed* (shown as the ▶ marker on the speed gauge); it stops at 0 when crossing from forward to reverse (press again to go into reverse). With FA off, W/S fire the main/retro thrusters directly. |
| **A / D** | Strafe left / right |
| **Space / Ctrl** | Thrust up / down |
| **Q / E** | Roll left / right |
| **Mouse** | Pitch / yaw via a virtual joystick: moving the mouse moves a cursor away from the screen center; the offset (past a small deadzone) sets the turn rate. The cursor stays where you leave it; move it back to the center to stop turning. |
| **Left mouse** | Twin wing guns, 14 rounds/s. They overheat after ~4 s of continuous fire and re-arm once cooled to 30 %. |
| **Right mouse** | Plasma cannon under the nose: hold to charge (0.9 s), release to fire. Damage scales with the charge; the bolt has area damage and a proximity fuse. |
| **G** | Aim assist: Off / Low / High (default High) |
| **T** | Lock the next target |
| **Shift** | Boost (2.2× main thrust, set speed 400 m/s). Uses energy that regenerates 1.5 s after you stop boosting. If the tank runs dry, boost re-arms at 15 %. |
| **X** | Full stop: kills all velocity (also works with FA off). Any translation input cancels it. |
| **Z** | Toggle flight assist (key labelled Z, also on QWERTZ) |
| **V** | Toggle cockpit / chase camera (0.5 s blend) |
| **C** (hold) | Free look (mouse / right stick) |
| **Mouse wheel** | Chase camera zoom |
| **Esc** | Pause menu: save, load, settings, controls, main menu, quit |
| **F5 / F9** | Quick save / quick load |
| **F1** | Controls overlay |
| **F2** | Performance overlay (avg FPS, 1% low, p99/worst frame time, GPU/CPU ms, draw calls, live graph) |
| **F3** | Cycle graphics quality (`Low` / `Medium` / `High`; default `High`) |

Gamepad: left stick = throttle + strafe, right stick = pitch/yaw, LB/RB = roll, RT = wing guns, LT = plasma cannon, Back = next target,
D-pad up/down = thrust up/down, A = boost, B = full stop, Y = flight assist, X = camera, R3 = free look, D-pad left/right = zoom,
Start = pause menu. The default bindings are defined in `scripts/core/game_input.gd`.

**Flight assist ON** (default): thrusters hold the set forward speed and cancel any sideways drift
and spin; strafe/vertical keys command a lateral velocity. **FA OFF**: pure inertia, nothing is
damped. Switching FA back on keeps your current forward speed (the throttle picks it up).

## Verify

```sh
# Flight and combat tests (pure math + the real ship, cannon and drones in Jolt physics), exit code 0 = pass
godot-standard-4.6.2 --headless --path game --fixed-fps 60 -s res://tests/run_tests.gd
godot-standard-4.6.2 --headless --path game --fixed-fps 60 -s res://tests/test_aim_assist.gd
# Settings, key bindings, menus, saving, and the way menu -> game -> menu. Run it without --headless
# on a real display to check window mode, size and vsync too.
godot-standard-4.6.2 --headless --path game --fixed-fps 60 -s res://tests/test_menus.gd

# Scripted autopilot run on the real display; saves 21 PNGs (environment, ship close-ups,
# chase cam cruise/turn/boost, cockpit cruise/turn/boost, FA-off drift, full stop, combat, F1 overlay),
# prints frame-time stats, quits. Add --placeholder-ship to check the fallback ship.
godot-standard-4.6.2 --path game -- --capture=/absolute/output/dir

# Dump the ship glb's nodes, bounds and materials
godot-standard-4.6.2 --headless --path game -s res://tests/inspect_glb.gd
```

Capture mode turns vsync off so the FPS numbers reflect real GPU cost (with vsync on, GNOME may
throttle an unfocused or covered window to a few FPS).

## Layout

```
project.godot                 Forward+, Jolt physics, physics interpolation on, zero gravity
scenes/ui/menus/main_menu.tscn   Start scene
scenes/main.tscn              The game: environment, station, asteroids, ship, input, camera, dust, HUD
scenes/ship/player_ship.tscn  RigidBody3D (ShipController) + Model (ShipModel)
resources/ships/marlin_stats.tres   ShipStats for the Marlin (mass, thrust per axis, speeds, rates, boost)
scripts/main.gd               Entry point: input registration, settings, warmup, capture mode
scripts/core/
  game_input.gd               All InputMap actions + default keyboard/mouse/gamepad bindings
  settings.gd                 Every setting: default, range, texts, file, command line, live changes
  settings_binder.gd          Pushes the settings into the camera, flight input, HUD, sky and asteroids of a scene
  graphics_settings.gd        Low/Medium/High quality presets and what each graphics option does
  audio_buses.gd              Master, Music, SFX (with limiter), Engine, UI and Voice buses
  gamepad_rumble.gd, units.gd   Vibration; speeds and distances in the player's units
  shader_warmup.gd            Behind the loading screen: 1-shot GPU nebula/planet bakes + pipeline precompilation
scripts/ship/
  ship_stats.gd               ShipStats resource (one .tres per ship class)
  ship_command.gd             Pilot intent per physics step (player, AI or autopilot write it)
  flight_model.gd             Pure flight-assist math (unit tested)
  ship_controller.gd          RigidBody3D flight model: FA on/off, throttle, boost, full stop, collisions
  player_flight_input.gd      Keyboard/mouse virtual joystick/gamepad -> ShipCommand (+ scripted mode)
  ship_model.gd               Loads the contract glb (or GLTFDocument at runtime), else the placeholder; finds markers
  placeholder_ship_builder.gd Primitive-mesh Marlin with the same node and material names
  engine_exhaust.gd           Plume, glow, light at each Thruster_* marker, scaled by thrust; boost ignition flare
  rcs_jets.gd                 Gas jets from the RCS_* nozzles that match the current strafe/turn
  exhaust_trail.gd            Camera-facing ribbon trail
scripts/combat/
  weapon_stats.gd             WeaponStats resource (one .tres per gun, in resources/weapons/)
  ship_weapon.gd              "Weapon" / "HeavyWeapon" child of a ship: automatic or charged fire, heat, flash
  wing_gun_mounts.gd          Builds the gun pods under the wings and their muzzle markers
  aim_assist.gd               Bends shots towards the intercept point (unit tested)
  combat_audio.gd             Weapon, impact and explosion sounds, SFX bus, limiter
  projectile_system.gd        All rounds in flight: ray sweep per physics tick, one MultiMesh, `hit` signal
  health.gd                   Add as child "Health" to make any physics body damageable
  ballistics.gd               Pure lead/intercept math (unit tested)
  target_tracker.gd           Tracks the target nearest the nose, solves the lead marker
  target_drone.gd, drone_range.gd   Patrolling practice targets that explode and respawn
  combat_effects.gd           Pooled sparks, glows, explosions and scorch decals
scripts/camera/camera_rig.gd  Cockpit + chase cameras, blend, G-force head motion, boost shake, free look, zoom
scripts/environment/
  space_environment.gd        WorldEnvironment (sky shader, AgX tonemap, glow), sun + fill light, stars, planet; galaxy and nebula placement
  star_field.gd               Star catalogue as one mesh of screen-space points (many faint, few bright)
  planet.gd                   Planet surface + atmosphere shell
  asteroid_field.gd           Collidable near rocks (StaticBody3D, convex) + MultiMesh far belt that gathers in drifts
  rock_mesh_generator.gd      Procedural asteroid meshes (noise-displaced icosphere with craters)
  space_station.gd            Primitive station: hub, spindle, rotating ring (AnimatableBody3D), beacons
  space_dust.gd               Camera-wrapped dust streaks that show speed (invisible at rest)
  procedural_textures.gd      Runtime hull-panel and noise textures
scripts/ui/                   HUD (hud.gd, hud_overlay.gd), F1 help (help_overlay.gd), F2 perf (perf_overlay.gd)
  ui_theme.gd                 Colours, fonts and the theme of every control
  menus/                      Main menu, pause menu, settings, key bindings, saves, loading screen, dialogs, UI sounds
scripts/debug/capture_director.gd   --capture autopilot + screenshots
shaders/                      Sky, sky bake (galactic band, nebulae), stars, planet, atmosphere, dust, ray-marched exhaust plume, exhaust trail, RCS jets, glow sprite (+ shared noise include)
tests/                        run_tests.gd (flight and combat tests), test_menus.gd (settings and menus), inspect_glb.gd (asset dump)
```

## Ship asset contract

See `../docs/asset-contract.md`. The game loads `assets/ships/marlin/marlin.glb` if present and
looks up `Cockpit_Eye`, `Thruster_Main`, `Thruster_L/R` (optional), `Gun_Muzzle` and `Canopy` by
name. Only marker *positions* are used; orientation always comes from the ship body (-Z forward).
Missing markers are estimated from the model bounds with a warning. Collision shapes are sized
from the model's bounding box. Transparent (glass) materials are replaced at runtime by a plain
alpha-blended glass with the authored tint (the importer's depth pre-pass mode dithers the view
from inside the cockpit).

## Performance & frame pacing notes

- **165 Hz smoothness with 60 Hz physics:** `physics_interpolation=true` with `physics_jitter_fix=0.0`
  (leaving `physics_jitter_fix` at its 0.5 default adds micro-jitter to `get_physics_interpolation_fraction()`
  on non-60 Hz displays). `ShipController` exposes physics-interpolated velocity, angular velocity,
  felt acceleration and engine output; `CameraRig` (`process_priority=0`), `SpaceDust` (`5`),
  `ExhaustTrail` (`10`) and `HudOverlay` (`20`) all read interpolated state in deterministic order.
  `EngineExhaust` scales plumes/glows via shader uniforms so physics-interpolated child transforms are
  never mutated inside `_process`. Keeping 60 Hz physics preserves low CPU cost and `--fixed-fps 60` test
  determinism while rendering smoothly at 165+ Hz.
- **VSync & display driver:** Default is FIFO (`vsync_mode=1`, `max_fps=0`) — tear-free and supported
  everywhere. On Linux with NVIDIA Vulkan under the default X11/XWayland driver, Adaptive and Mailbox
  fall back to FIFO; under `--display-driver wayland`, Mailbox (`--vsync=mailbox`) is supported.
- **Startup warmup & static bakes:** `ShaderWarmup` runs behind a brief startup curtain to pre-bake the
  static sky, i.e. galactic band and nebulae (`3072×1536` linear FP16, 36 MB) and planet surface (`2048×1024` linear FP16) once
  on the GPU, wait for async asteroid `NoiseTexture2D` uploads, and precompile all scene/MultiMesh/trail/UI
  pipelines before gameplay starts.
- **Sky:** per pixel the sky shader only reads the baked map and adds the sun. Stars are a single mesh
  (`star_field.gd`, one draw call) of Gaussian points about 2 px wide at any resolution, so they do not flicker
  when the camera turns. The map's alpha channel holds the dust, which dims the stars behind it. Colors and
  shapes are in `nebula_bake.gdshader`. Viewport debanding hides 8-bit steps in the dark gradients.
- **Quality presets (`F3`, settings, `--quality=`):** `High` (default: MSAA 4×, 4096 4-split soft shadows, 6-level
  bicubic glow, 12 km asteroid belt), `Medium` (MSAA 2× + FXAA, 2048 shadows, 4-level linear glow, 10 km),
  `Low` (FXAA, 1024 2-split shadows, 3-level linear glow, 7.5 km).
- **Ship collision proxy:** `ShipController` builds a lightweight `CapsuleShape3D` + `BoxShape3D` proxy
  from the model's AABB and `ShipModel` strips any imported colliders so high-poly hull glbs never create
  trimesh collision shapes.

## Combat notes

- **Aim assist** never steers the ship. High fully corrects aim errors up to 3° and fades out at 7°, Low
  1.2° / 3°. The lead circle turns green while the next shot will be fully corrected. It ignores obstacles.
- **Sounds** are synthesised by `../art/audio/make_weapon_sfx.py` (`uv run`), no samples involved.
  Re-run the import after changing them.
- Rounds inherit the ship's velocity and converge on the nose line at the tracked target's distance.
- To make something shootable, give its physics body a `Health` child. To make it trackable, also add
  it to the `targets` group (it must be a `RigidBody3D`).
- The decorative far belt has no collision, so rounds pass through those rocks.

## Settings and menus notes

- **A new setting** is one entry in `Settings._build_table()` plus the code that uses it. `SettingsBinder` is the place for
  anything in the 3D scene. `test_menus.gd` fails while a visible setting has no probe that shows its effect. Mark a setting
  `hidden` until something reads it.
- React to changes with `Settings.value_changed.connect(func(key, value): ...)`.
- After replacing the sky, asteroid field or ship of the running scene, set the new object on the scene's
  `SettingsBinder` and call `refresh()`.
- Key names in texts come from `GameInput.action_text(action)`, speeds and distances from `Units`, colours that carry a
  meaning from `UiTheme` (they follow the colour vision setting).
- Hover and click sounds are attached to every button and slider by `UiRuntime`. They and the menu music are synthesised by
  `../art/audio/make_ui_sfx.py`.

## Adding a ship

Create a new `ShipStats` .tres, duplicate `scenes/ship/player_ship.tscn`, point `stats` at the
new resource and `Model.model_path` at the new glb (same marker names).
