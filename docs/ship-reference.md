# Ship reference: Swordfish II → "Marlin"

The Marlin is an **original** ship *inspired by* the Swordfish II (Spike Spiegel's ship in
*Cowboy Bebop*, mechanical design by Kimitoshi Yamane). This file records what we studied and
how our design differs. Reference images live in `art/reference/` (gitignored, local study only).
They are third-party copyrighted photos and must never be committed or shipped.

## Sources
- Good Smile Company 1/48 Swordfish II special site (supervised by Yamane; top, front, side, rear and 3/4 photos):
  https://special.goodsmile.info/swordfish-II/en
- Good Smile product page (specs and 14 product photos): https://www.goodsmile.info/en/product/8545/1+48+Scale+Swordfish+II.html
- Good Smile / MODEROID kit listings (size data): https://goodsmile.com/en/product/6253 ,
  https://www.bigbadtoystore.com/product/cowboy-bebop-moderoid-dx-scale-swordfish-ii-1_48-scale-model-kit-191093
- Background (Mono Racer type, name taken from the Fairey Swordfish biplane): https://toonami.fandom.com/wiki/Cowboy_Bebop
- Older Bandai kit build notes: https://starshipmodeler.com/other/gc_swordfish.htm

Downloaded files: `art/reference/gsc_*.png|jpg` (special-site renders and photos) and
`art/reference/gscprod_01..12.jpg` (product photos). `gscprod_07` is a clean top view,
`gsc_img_main_product.png` a clean front view, and `gscprod_05` / `gscprod_06` show the side and rear.

## Defining traits of the Swordfish II
- **Silhouette (top):** a cross. A long flat dagger-shaped nose blade, one straight, high-aspect wing
  crossing it just ahead of mid-length, and a wide ring-shaped engine cowl at the tail.
  Span is roughly equal to body length (top view: ~615 px span vs ~585 px length).
- **Nose / cannon:** the forward fuselage is a thin triangular blade with a slight center ridge.
  A long gunmetal "plasma cannon" barrel runs under it from a **red ball-shaped chin pod**
  below the wing root and sticks out ~15% of the body length past the nose tip. Two small bullet-shaped
  fittings sit on the blade just ahead of the canopy.
- **Canopy:** an almost spherical amber-tinted bubble sitting **behind** the wing, wrapped in a thick
  red horseshoe collar with grab handles and rivet rows. A metal hoop frame crosses the bubble.
  The pilot sits in a removable ball-shaped cockpit pod.
- **Wings:** straight, thin, nearly constant chord (~12% of length), mounted at mid height, with no
  visible dihedral. Panel lines and an aileron line along the trailing edge. Each tip carries
  **endplate fins** above and below (the lower one larger), canted slightly. The wings fold up for parking.
- **Engine block:** a dark-gray, bulbous engine core behind the cockpit (a black "waist" under the
  red collar), ending in a **ring cowl / thrust reverser** that is wider than the fuselage, with
  a pointed spike fin top and bottom, two short red cylindrical fittings on the sides, and a
  cross-shaped hub in the nozzle.
- **Landing gear:** spindly tricycle gear (off-white struts, small black wheels) folding into the wing
  root area and the engine section.
- **Color scheme:** deep matte crimson red overall, dark gunmetal / near-black for the engine core,
  under-cockpit pod and cannon, silver/aluminium trim (canopy frame, handles, fittings), amber canopy glass,
  off-white gear legs, and small green details in the gear bays.
- **Weathering:** worn, "vintage" look: darker red gradients toward panel edges, panel lines,
  rivet rows, chipped edges. A well-used, hand-maintained racer, not a factory-fresh military jet.
- **Approximate size:** no canonical figure. The 1/48 kit is ~360 mm long (with cannon) and ~300 mm wide,
  which scales to ~17 m × 14 m, larger than the ship reads on screen next to Spike. Our contract uses a
  smaller, more believable single-seater scale (≈10 m).

## Our design: Marlin
Goal: at a glance it should read as "a lean red racer in the Swordfish II style", but every part is our own.

| Aspect | Swordfish II | Marlin |
|---|---|---|
| Fuselage | flat dagger blade + separate ball pods | one smooth lofted fuselage: a flattened lens-section "bill" nose that swells into the cockpit body and tapers into an engine neck |
| Nose / gun | ball chin pod + very long barrel | a teardrop gun fairing faired into the belly, with a shorter barrel and a slotted muzzle brake |
| Canopy | spherical amber bubble, front collar with handles | elongated egg-shaped bubble with a windscreen arch and a roll hoop, set in a slim collar; warm-tinted but lighter glass |
| Wings | straight, constant chord, endplates top and bottom | slightly tapered, slightly swept, mild dihedral, mid-mounted; leading-edge root strakes; endplate fins in the off-white accent color |
| Engine | gray core inside a C-shaped ring cowl with two side cylinders and spike fins | dark core with a glowing main nozzle inside a full elliptical ring cowl, two slim side thruster pods (glowing), raked dorsal fin and small ventral fin |
| Livery | all crimson, silver trim, no stripes | crimson hull, off-white accents (bill tip, fin tips, stripe), gunmetal engine and belly details. No show logos, numbers or markings |
| Size | (kit-scaled ~17 m) | 10.7 m long incl. cannon (9.9 m body), 9.25 m wingspan, 2.6 m tall |

The ship keeps the cross-shaped silhouette, the long nose with its underslung cannon, the bubble canopy behind
the wing root, low straight wings with endplates, and the ring-cowled engine. Those are the cues that say
"Swordfish-style". Proportions, surfaces, canopy, engine layout and livery are original.

## Weapons
Sources for the Swordfish II's armament are thin; no official spec sheet was found:
- A large plasma cannon: "telescoping and swiveling" on the Good Smile kit (special site above).
- "a pair of machine guns" besides the plasma gun: https://www.starshipmodeler.com/other/pre_ban_sword.htm (kit reviewer).
- Guns at the wing ends: https://travellerrpg.com/threads/the-swordfish.9598 (fan description).
- Charging the cannon before each shot appears only in a fan-made RPG profile:
  https://ffg-forum-archive.entropicdreams.com/topic/134083-starship-profile-swordfish-ii

The Marlin follows that layout with its own parts and numbers: twin guns in slim pods under the wingtips and a
charged plasma cannon under the nose. All sounds are original. The cannon is fixed; it does not swivel.

## As built (v2: art/blender/build_marlin.py + art/blender/marlin/)
- Source: `build_marlin.py` drives the `marlin` package (`common`, `hull`, `wings`, `cockpit`, `texturing`,
  `livery`, `render`). Full build incl. 4K bakes and previews ≈ 17 min (`-- --tex-scale=0.5` for quick iterations,
  `--no-render` to skip previews).
- Blender frame: nose +Y, top +Z, origin on the centerline just behind the pilot (eye is 0.4 m ahead of it).
- Size: 10.76 m long incl. cannon, 9.27 m span, 3.09 m tall incl. tail whip antenna. Gun muzzle y = +6.60 (z −0.46),
  main nozzle exit y = −4.02, wing hinge at (±0.60, 1.62, 0.04).
- Geometry: lofted fuselage with a sharper bill nose, canopy collar with sill rail and latches, windscreen arch +
  roll hoop + mirror, rotary-style cannon with breech, cooling shroud and muzzle brake, engine core with bolt rings,
  stator vanes, 18 nozzle petals and actuators inside the ring cowl, side pods with nozzles, blister intakes with
  ducts and splitters, louvered vents, hinge fairings with bands, antennas and pitot, 12 RCS nozzle blocks, emissive
  nav lights (red left, green right, white tail).
- Cockpit: tub with frames and wiring, seat with headrest, harness and eject handle, side consoles with switches,
  knobs, breakers and guarded switches, throttle (left), stick with boot (centre), pedals, instrument panel with
  glare-shield hood, three emissive MFDs with bezel buttons, warning-light row, HUD combiner.
- `Cockpit_Eye` at (0, 0.40, 1.08). At the game's 76° vertical FOV the view shows the windscreen arch and mirror,
  the nose ahead, the HUD frame, and the hood with the MFD row at the bottom of the frame.
- PBR textures baked in Cycles + synthesised in numpy: panel seams, hatches, rivets, edge chips to primer/bare
  metal, grime, soot at the muzzle/exhaust/RCS, paint fade, roughness variation, original stencils
  ("MR-07", "07", "DANGER INTAKE" with hazard stripes, "RESCUE >", "EXT PWR", "FUEL", "DANGER JET BLAST",
  "NO STEP"/"WALK", cockpit labels).
- 89.2k triangles total. Previews are in `art/blender/previews/`.
