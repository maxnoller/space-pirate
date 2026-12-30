# The engine

`pkg/engine` draws with SDL 3's GPU interface (Vulkan below it) from plain Blood, without a line of C.
SDL also opens the window and delivers input and sound. It must be **SDL 3.4 or newer**: 3.2 has no
`SDL_GetGPUDeviceProperties`. `scripts/toolchain.sh` unpacks an older one where the system has none; that is enough
for the tests, not for a program that draws.

## Why not Fletch

Fletch (github.com/jonathanperis/fletch, read and ported to Blood 0.0.26 for this) has much of what is
needed: glTF, PBR, shadows, HDR targets, instancing, audio, physics. Its native code opens no network
connection. It was not taken because its renderer, 8,800 lines of C, would need replacing where it matters
here:

- It can only present with vsync: no frame limit, no mailbox or immediate mode.
- Depth is conventional, near 0 and far 1: too coarse for a cockpit and a station 20 km away in one picture.
- Two shadow cascades; positions are 32 bit throughout.
- Shaders are compiled from source at every start and the driver's pipeline cache is not kept.
- Uploads wait for the card on the main thread.

## How a frame is made

1. The game fills lists between `begin` and `end`: objects, plumes, trails, glows, flat drawing.
2. `draw` drops what neither the camera nor a shadow map can see, picks the coarsest of four levels of
   detail that is less than 0.7 pixels off, and writes one row of 16 numbers per object and view.
3. `end` copies all of it to the card in one go, then records: 4 shadow maps, solid things, sky and stars,
   transparent effects, bloom, tone mapping (AgX) with flat drawing on top.

Rules that keep it cheap and exact:

- World positions are `f64`. Only `Renderer` makes them `f32`, after subtracting the camera's position.
- Depth is reversed (1 near, 0 at infinity) without a far plane.
- All meshes share one vertex and one index buffer; the vertex shaders read them directly. A material is a
  texture binding, never a buffer change.
- The sky, the planet's surface and the sky's light are drawn once at the start.

SDL's limits: no timestamps on the card (`--gpu` waits for the frame instead), no reading of multisampled
textures (distance is therefore a second colour target that gets resolved).

## The other parts

| File | What | Good to know |
|---|---|---|
| `window` | size, borderless, exclusive, monitor, vsync / mailbox / immediate, capturing the mouse, rumble, list of monitors, clipboard | `apply` changes only what differs; a present mode the driver lacks becomes vsync, and `settings` says so |
| `input` | keys by place or by letter, mouse, gamepad; actions with four slots each, by number and by name | fed with plain events, so tests press keys without a window; `text` is what was typed, for menus |
| `laps` | what a thread did with its time, piece by piece: worked, waited for a processor, waited for something else | only while `--watch` is on |
| `pacing` | `Steps`: 60 simulation steps a second and the fraction to draw at; `Pacer`: frame limit | after a hitch the simulation slows down rather than doing more than 8 steps at once |
| `sound` | WAV, buses, 3D positions, volume and pitch while playing | mixed on its own thread; the game only sends lists of commands; silent without a device; `sound_outputs`, `Sounds.set_output` choose one by name |
| `loader` | packs and sounds on two or more threads | returns a number at once; nothing is drawn or heard for it until the file is there |

Without a window everything works the same: `Gpu.open(0, ...)`, `Window.none()`, `run_sound(line, false)`,
then `Renderer.picture()`. In `game` that is `--demo SECONDS OUT.png`: a scripted flight, always the same.

**The second layer of the gamepad**: `Actions.opener` is the action whose button opens it, `Source.Second(n)` a button pressed while that one is held.
A button belongs to the layer in which it went down until it is let go; one without a meaning in the second layer keeps its usual one. The opener itself acts only
when it is let go within 0.35 s with nothing pressed in between, so it may be bound to another action too, unless that one `lasts`. The owner
hands `Actions.openers` to `Input.openers`, and calls `Input.spend` when the controls change hands. `Actions.describe` names a source as in "X + D-pad up".

**Sound devices** come and go. `Window.poll` sets `outputs_changed`; the owner then asks for the list and says once more which device it
wants. The sound thread moves only if it has to: a chosen device that is gone gives way to the system's choice until it is back. SDL
itself follows when the system's choice changes. With PulseAudio, SDL 3.4.22 crashes when the *last* device goes and none takes its place
(`ServerInfoCallback` compares with a name that is not there); PulseAudio and PipeWire normally put in an empty one.

`Renderer.set_quality` changes everything about the picture while the game runs; `Quality.scale` is the size of the 3D picture relative
to the screen, while the flat drawing always has the full size. Below 1 the finished picture is enlarged along its edges (`upscale.frag`) and
then sharpened as far as the contrast allows (`sharpen.frag`, `Quality.sharpness`); both follow FidelityFX Super Resolution 1.0,
whose licence is in `shaders/fsr.txt`, and textures get the detail of the full size. `shadow_size` 0 leaves the shadow maps out,
`rock_pixels` is the level of detail of rocks alone, and `Renderer.bloom_steps` says how far the bloom spreads.
`Renderer.snapshot` is the last scene in small, without the instruments, for saved games.

The flat drawing (`Canvas`) knows boxes, outlines, lines, arcs, triangles, text, gradients, soft shadows and pictures
(`Renderer.add_picture`), and can be cut to a rectangle (`clip`). `dim` fades everything drawn so far.

Not there yet: adaptive vsync (SDL's GPU interface has none), compressed sound files.

The performance display shows no time of the graphics card: SDL's GPU interface has no timestamps, and the time until a fence is
signalled also counts waiting in the queue and for the screen. "waiting" is how long the main thread stood still for the card or the
screen; without vsync and with little WORK, FRAME is about the card's time. Without a window nothing else is waited for:
`--gpu` in `showcase` and `game --demo 6 out.png --every --watch --scene stations [--set graphics/shadows=off]` give the card's time per picture.

Measuring on a GNOME desktop without a screen (`gnome-shell --headless --virtual-monitor`): while its overview is open or nothing on it
moves it stops drawing, and every program that waits for vertical sync stands still, `vkcube` too. Close the overview and keep something moving.

### Hitches

`--watch` writes for every page, and every minute, the ten longest pictures and the five with the most work. Their time is divided into

- *work*: processor time of the main thread. While other programs run it is up to twice as long, since two threads share a core.
- *no processor*: the thread was ready, but others had the processors (`/proc/thread-self/schedstat`).
- *card*: the graphics card had not finished an earlier picture.
- *screen*: the desktop had not given a picture back. If the card is not busy, the desktop itself was late, often because *it* got no
  processor; its share of the time is in the report's third line.
- *other*: another thread, the driver, or memory that had to be made free or read back from the disk.
- *not due*: the frame limit.

Then come the parts that took long, as time/work, how often the thread was taken off the processor (`getrusage`), and new memory pages.

What was found that way on the test computer (GTX 1080, driver 580, GNOME on Wayland) while 12 threads were busy with builds:

- Nearly all late pictures wait for the desktop, which waits for a processor itself, up to 120 ms at a time.
- Every 341st picture the driver works 3 ms longer inside `vkQueuePresentKHR`. Nothing of ours is involved, and it fits into a picture.
- With two pictures in flight the driver has two images to swap with vertical sync, and each delay costs a whole refresh; hence three.
- Copying a rock for the helpers takes 2.5 ms and 3 MB of new memory. In one run, while the computer was swapping, the part with the
  rocks stood still for up to 0.8 s, most likely for that. Keeping freed memory (`mallopt`) did not avoid it.
- A higher priority for the main thread changed nothing: systemd gives each program its own share, and priorities count only within it.
  For the same reason the game must not be started from the shell that also runs builds; it shares their part of the processors then.
  `systemd-run --user --slice=app.slice space-pirate`, or a menu entry, gives it its own.

## Models, effects, sky

- A pack holds many models, found by name: `r.model("marlin")` gives a number at once, before the pack is
  loaded; drawing a model that is not there (yet) does nothing. Turning parts are models of their own in their
  own frame: `mule/Turret_1`, `trade_hub/Spin_1`; so are `marlin/Cargo` and `marlin/Cockpit`.
- Per frame, after `Renderer.begin`: `glow`, `streak`, `jet`, `dust`, `ray`, `portal`, `burn`, and `lamp`: at most
  8 point lights, the first ones win. Colours are light and may be brighter than 1.
- `order_snapshot`, `is_there_yet`, `take_snapshot`: a small picture of the last frame without waiting for the card; saved games use it.
- `set_sky(environment, turn)` gives a sector its sun and its view of the galaxy.
- `Canvas.cover` is the screen's cover for jumps and new ships.

## The game's picture

| File in `apps/game` | What |
|---|---|
| `main` | the loop; `Flight` holds the `Session`, passes hands in, and turns events into picture and sound |
| `draw/scene` | ships, stations, gates, drones, far ships |
| `draw/effects`, `draw/exhaust` | rounds, sparks, explosions, burns, muzzle flashes, control jets, dust, travel lines |
| `noises` | which event makes which sound |
| `hud/` | instruments; markers and docking guide; text at the edges |
| `draw/sky` | a sector's look |
| `shell` | what lies around the flight: menus, loading, saving, settings and who they reach; see [ui.md](ui.md) |
| `chimes` | sounds of the interface, music of the main menu |
| `tools/album`, `draw/backdrop` | pictures of all menus (`--album DIR`); what flies behind the main menu |
| `tools/script` | the whole program played from a list of events, `--script FILE`; with `--show` in a window and in real time |
| `tools/watch` | `--watch`: loading times, picture and work times per page; every minute the ten longest pictures and what they waited for; see "Hitches" |
| `tools/demo` | scripted scenes for pictures: `--scene range --demo 2 OUT.png` |
| `draw/rocks` | rocks, lumps, ore, chips and dust |
| `hud/perf` | the performance display (F2, or `--perf`) |

`--every` draws every picture of a demo and does not wait for meshes, as the game does: for the validation layer.

## Rocks and other shapes that change

`Renderer.new_shape` gives a number, `Renderer.shape` a mesh for it (`MeshData`, made on any thread), `drop_shape` takes
both back. Meshes live in a part of the shared buffers of their own, where free places are joined again. At most 1 MB goes to the
card per picture, and the old mesh is drawn until all of the new one is there. `part_of` makes a model from some triangles of another.

What `Renderer.rock(RockLook)` is told (ore, wounds, cracks) goes into the frame's data once per rock, and its answer into
`params[1]`; 0 is plain stone. The four textures of `rock.frag` come with `rocks.pack`.

`apps/game/draw/rocks.blood` keeps the meshes up with the world:

- Two threads run `Errand`s: the world's jobs, the mesh of each kind of rock (its chunks one after the other, and three coarser levels
  from its outline), the balls for the distance, and lumps.
- A rock is drawn with the mesh of its kind until it is dug into; from then on in chunks, of which only the touched ones are
  its own. These are made on the main thread, up to 8 per picture.
- A piece of a broken rock gets a mesh of its own. Until all pieces have theirs, the old rock stays in the picture.

## Files

`bake` turns GLB models, the asteroids and a font into packs that are uploaded as they are: BC7/BC5
textures with mipmaps, four levels of detail. Packs are not in Git. After
`eval "$(scripts/toolchain.sh)"`:

    blood build bake.main --release -o build/bake
    build/bake assets assets/fonts/OpenSans-SemiBold.ttf build/packs
    blood build showcase.main --release -o build/showcase
    build/showcase --window --frames 2000
    blood build game.main --release -o build/game
    build/game --mode borderless

`scripts/pack.sh` does all of this and makes one folder of it that runs from anywhere: `build/space-pirate/`, with SDL beside the program
(rpath `$ORIGIN`) and the rest in `data`. `game --album --icon FILE.png` draws the game's picture, which is `packaging/space-pirate.png`.

The font is Open Sans SemiBold, under the SIL Open Font License: `assets/fonts/OFL.txt` has to be
shipped with the game.

Shaders are GLSL in `pkg/engine/shaders`, compiled by `build.sh` there into `spv` (in Git).

## Showcase

A Marlin with plumes and trail, 40 more, a trade hub, 1,500 asteroids, planet with atmosphere, nebula,
8,000 stars, instruments. `--view 1` to `3` are other places to look from, `--offset 20000` moves
everything away from the origin, `--validate` turns on Vulkan's validation layer, `--gpu` measures the card.

Checked in software (lavapipe): no validation messages, with and without a window; moved by 20 km, 0.02 %
of the pixels differ visibly. Times on the GTX 1080: not measured yet.
