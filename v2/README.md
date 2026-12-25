# Screensavers 2.0 (tests)
Moving cameras, GPU simulation and HDR light instead of props in formation. Shared engine in `Engine/`, one folder per saver in `Savers/`.
- `./build.sh Leviathan` builds `build/Leviathan.saver` (ad-hoc signed); `QUICK=1` builds only the test tool.
- `build/<Name>-shot <saver>/Contents/Resources <outdir> <w> <h> <t1,t2,..>` renders frames and reports GPU time, peak nits and NaNs.
- `Tools/bake_points.py` turns GLB models (Assets/source, not included; Meshy, 80 credits) into point clouds.

- `build/host <X.saver> [seconds]` (from `Tools/host.swift`) loads a built bundle in a corner window: fps, HDR state, start-up errors.
- `Tools/review.sh <Saver> <times> <outdir>` quick build plus a contact sheet. It leaves a bundle without a program inside: run `./build.sh <Saver>` before testing or shipping.
- `Tools/pop.sh <Saver> [seconds]` plays the loop at 60 fps and lists frames where something switches on or off (fireworks and lightning also count).
- `Tools/bake_mesh.py` bakes a GLB sculpt (Assets/source, not included) into a small mesh for `Mesh.load`; Liberty in Star Spangled V2 is one (Meshy, 25 credits).

| Saver | What happens | Technique |
|---|---|---|
| Leviathan | whale (breach at 15 s), phoenix, manta, dragon; 30 s each, dissolving into each other | 1.5M simulated particles over 900k points of sea |
| Fold City | street, fold overhead, valley, tube, corkscrew, tower waves, canyon; 20 s each | instanced city on a bending sheet |
| Ink & Ember | comets, flower, detonations, rivers, great wheel; 17 s each | fluid simulation ray-marched as relief |
| Event Horizon | a star is torn apart every 80 s (closest at 30 s), then jets | light rays bent by gravity per pixel |
| Fold City V2 | ten acts of 20 s: rain, hinging blocks, second city overhead, tube, corkscrew, morning, folding morning, curl, piano valley, canyon | as V1, plus landmark towers, rain, searchlights |
| Fold City V3 | 15 acts of 20 s: rain street, hinge, accordion, box, screw box, second city, tube, corkscrew, first light, morning rush, morning fold, tiny planet, loose blocks, night valley, canyon | own mesh catalogue (72 buildings, 14 landmarks, 13 vehicles, 10 people), CoreText billboard atlas, interior-mapped rooms, signal-timed traffic, screen-space wet reflections, sun shadows |
| Fold City V4 | 20 acts of 20 s: the V3 acts plus balloon day (180), box of city with turning layers (240), canals (280), snow (320, 340), the desk (360) and out of the window into act 0 (380) | V3 catalogue grown to 96 buildings, 18 landmarks, 24 vehicles, 14 people, 64 advertisements; two folds blended per block; flood and snow in the shaders; the ending draws two worlds in one frame, with shallow focus |
| Event Horizon V2 | 156 s: ring ship and ocean planet, star torn apart, disk skim, the plunge, the lattice inside, out through a wormhole | as V1, plus temporal smoothing |
| Event Horizon V3 | 278 s: station (0), telescope dive (47), deep field and galaxy (50), star nursery (80), ringed giant and probe (114), then the V2 story from the torn star to the wormhole (150) | V2 ray-march at 1.35 MP behind 4x MSAA PBR hardware with baked AO and shadows; procedural galaxies and spiked stars in the lensed sky; 130k-star galaxy; volumetric pillars |
| Event Horizon V4 | 428 s: V3 up to the nursery, then red giant, supernova and pulsar (114), storm climb (154), ringed giant (190), ringworld (226), black hole merger (264), the hole (300) | remnant and storm clouds marched at 0.4-0.6 MP with temporal smoothing; ringworld traced analytically with 2 rays a pixel; merger bends light round both holes |
| Trench Run | 94 s: dive, trench chase, strike, escape; original ship and station designs | Stage engine |
| Redwood Cathedral | 210 s: gold morning, silver mist, canopy sunrise, blue dusk with fireflies | Stage engine |
| Island Resort | 160 s: turquoise morning, sunset, lantern night with fireworks, dawn | Stage engine, mirror sea |
| North Pole | 150 s: village, frozen lake, giant tree, train, skaters, sleigh, aurora | Stage engine, mirror ice |
| Pop-Up Book | five spreads of 26 s: castle, sea, rocket, night forest, carnival | Stage engine, bending page, lens blur |
| Star Spangled V2 | 150 s: harbor sunset with Liberty, tall ships and an eagle, night fireworks, a flag drawn in fire (102 s), finale (116 s) | Stage engine, GPU shells reflected in open water |
| Spooky Jamboree V2 | 150 s: gate, graveyard, skeleton band round the bonfire, ghosts, mansion on the hill | Stage engine, glass ghosts |
| Love Burst V2 | 150 s: rose arches, ruby heart that bursts (63 s) and re-forms, lanterns, a heart drawn in the sky, diamond ring | Stage engine, mirror lake |
| Neon Horizon V2 | 150 s lap: sunset coast, rainy neon city, laser gates, pyramids | Stage engine, wet-road mirror, 2.2 MP internal |
| Abyssal Glow V2 | 150 s: reef, whales, jellyfish, anglerfish, vents, back to the surface | Stage engine, glass jellyfish |
| Harvest Gathering V2 | 156 s: escape through the pumpkin patch and corn maze, then dinner together | Story kit |
| Jolly Christmas V2 | 156 s: carolers, sleigh, chimney, toys awake, a farewell in stars | Story kit |
| Brass & Steam V2 | 156 s: airships, inside the clock, storm machine, sky pirates, noon whistle | Story kit |
| Dragon Realm V2 | 150 s: knights return, dragon siege, hoard, sunset ride | Story kit |
| Sakura Zen V2 | 150 s: koi, bridge, tea, paper cranes, rain, lanterns | Story kit |
| Firefly Summer Night V2 | 150 s: firefly chase, pond concert, campfire story in the sky | Story kit |
| Laissez Les Bons Temps V2 | 156 s: band, floats, a ride on one, second line, fireworks | Story kit |
| Year of the Goat V2 | 156 s: lanterns, dragon dance, mountain goats, a real dragon | Story kit |
| Winter Wonderland V2 | 150 s: skaters, sleds, snowball war, dancing snowmen, a twist at the end | Story kit |
| Festival of Lights V2 | 156 s: old city, the great menorah, dreidel battle, the jar of oil, stars | Story kit |
| Noche de Ofrenda V2 | 156 s: ofrenda, mariachi, monarchs, bridge of petals | Story kit |
| Midnight Countdown V2 | 156 s: square, rooftop party, countdown, fireworks | Story kit |
| Aurora Nights V2 | 150 s: caribou, wolves, bear and cubs, orcas, drum circle | Story kit |
| Dino Stomp V2 | 150 s: herds, nest, hunt, stampede, volcano, falling stars | Story kit |
| Cosmic Voyage V2 | 156 s: launch, asteroid chase, star whales, moon city, wormhole | Story kit |
| Hoppy Easter V2 | 150 s: egg village, hatching, egg-roll race, giant egg, chocolate river | Story kit |
| Shamrock Shine V2 | 156 s: chase, over the rainbow, pub session, stone ring, pot of gold | Story kit |
| Critical Hit | 156 s: minis wake, skeletons, a chest that bites, dragon, natural 20 | Story kit |
| Kaiju Night | 156 s: landing, chase, robot fight, doughnut, truce | Story kit |
| Hero City | 144 s: bank job, three heroes, giant robot, KA-BOOM; halftone print mode | Story kit |
| Dungeon Night | 144 s: traps, level-ups, loot, Safe Room waffles, boss, exit portal | Story kit |
| Two Suns | 150 s: raiders, sand whales, walkers, saloon, duel, space battle | Story kit |
| Arcade After Dark | 152 s: platformer, saucer wave, maze, falling blocks, dance floor | Story kit |
| Away Team | 150 s: bridge, beam down, glowing forest, giant friend, a fluffy problem | Story kit |
| The Wizard Is Out | 150 s: brooms, flying books, cauldron, giant frog, baby dragon, a quick tidy-up | Story kit |
| Time Tub | 154 s: workshop, T. rex chase, floating pyramid blocks, pirate battle, the future, a stowaway | Story kit |
| The Last Lantern | 246 s: village, snow ridge, the deep halls, river city, beacons, siege, fire mountain, home | Story kit |
| Dungeon Night: The Long Way Down | 214 s: kitchens, spore club, goblin rail, library, cold storage, petting zoo, robot works, treasury | Story kit |
| The Inside of the World | 176 s: town, river, weightless middle, night, the other side of the sky, and back | Story kit |
| Hello, World | 178 s: the bus, firewall, clock hall, memory lane, the duck, triangles, the screen | Story kit |
| The Star Hatchling | 180 s: hatching, comet, rings and whales, lighting a star, home | Story kit |
| A Thousand Years on Mars | 166 s: rover, first base, city, ice and rain, a sea, forests, the year 1000 | Story kit |
| The Dragon Cup | 164 s: the grid, waterfall, crystal cave, storm, sky fleet, old arches, a photo finish | Story kit |
| Big Seven | 172 s: assembly, the pilot, wake-up, lift, wading out, the rescue, harbour at dawn | Story kit |
| Leviathan V2 | 170 s: moonlit galleon and whales, breach, glowing mantas, firebird, storm serpent, face to face, dawn | World engine |
| Trench Run V2 | 152 s: attack over the surface, trench dive, chase, cockpit run, the shot, outrunning the fire, the machine breaks | World engine |
| Gnome Garden | 174 s: morning in the village, the barrow, watering, snail race, bees, parade in gold light, night dance | World engine |
| City Below | 172 s: the descent, tube train, inside the dome with whales above, reef, the liner, the city at night, jellyfish | World engine |
| Hive Station | 167 s: arrival, dark corridor, first contact, the hall, the hive, the run, the airlock, away | World engine |
| Dirt Bike Derby | 182 s: the gate, first corners, big jumps, ride-along, low sun, dusk, finish under the lights | World engine |
| Monster Truck Rally | 157 s: entrances, car crush, head to head, bus leap, doughnuts, wheelie, backflip, finale | World engine |
| Storm Road | 166 s: the open road, the pack closes, pole riders, the wall, inside the storm, twisters, the calm after | World engine |

Round 4 (26 savers: V2s of the remaining 17 themes and nine new stories) runs on the story kit: `Engine/Kit.swift` + `kit.metal` add detailed models (`Models/*.kit`, baked in Blender), people with poses, faces and hair, numbered dice, 3D text and a comic-book print mode (`Look.comic`).
- A story saver subclasses `StoryScene`: `cycle`, camera `keys`, `build()` and `story(s, t)`. Kit models face -z; place moving ones with `facing` or `track` so they travel nose first.
- Names in `kit.model("...")` must be literal: `build.sh` reads them to decide which models go into the bundle.
- Anything closer than 0.75 units to the lens dissolves. Use `avoid(center, radius)` when a camera path runs past something big.
- `Tools/rv.sh "Saver t1,t2" ...` renders several savers at once; `Tools/kitsheet.sh` draws every model; `Tools/meta.py` writes catalog and README entries.

Round 5 (eight savers: Leviathan V2, Trench Run V2 and six new ones) runs on `Engine/World.swift` + `world.metal`, with `Motion.swift` (routes, footfalls planned ahead, spring suspension) and `Cast.swift` (riders, trucks, beasts, swimmers, explosions).
- A saver subclasses `WorldScene` and lists its `acts`; each act is one closure that puts things in the world and returns the camera. Names in `w.model("...")` must be literal.
- Models are Python scripts in `Tools/bl/`, baked headless by `Tools/bake.sh file:model,model` into `Models5/*.mdl`. All model names share one folder: check that a new name is not taken.
- `Tools/look.sh out.png Saver t1,t2,t3 ...` builds, checks the shader and draws a contact sheet. `Tools/ms.sh` shows single models.
- Feet: `Steps` fixes every footprint before the act starts, `Human.stride` brings the body to it. `Human.settle` moves the hips until hands and feet reach what they hold.
- `Tools/pop.sh` also counts whole-screen flashes per second; keep it at 3 or fewer.

The approved first versions are tagged `v1` in git, with the built bundles in `versions/v1/` (not in git). V1 and V2 have different bundle names, so both stay installed.

`Engine/Stage.swift` + `stage.metal` are the shared world renderer: mesh builder, instancing with a simpler far mesh (`Group.low`), two shadow maps, mirror pass, 16 lamps, light shafts, lens blur, sparks. Watch triangles, not pixels: before `low`, the redwood and island scenes ran at 40 fps at any window size.

Round 2 GPU per frame at 3472x2266 on an M5 Max: 2-7 ms; Redwood 10-11, Island 6-9, Event Horizon V2 6-13.

Round 3 (the five holiday and classic V2s): 4-8 ms, Neon Horizon V2 15-17 in the city, measured on a busy machine. Their V1s are the original savers in their own repos (`StarSpangled`, `SpookySaver`, `LoveBurst`, `NeonHorizon`, `AbyssalGlow`), untouched.

First four: GPU per frame at 3472x2266 on an M5 Max: about 3-5 ms, Event Horizon 6-13 ms. Older GPUs get smaller simulations plus adaptive resolution; that path is untested. No Windows versions yet.

## PC versions (win/)

The same scenes on Windows: a C# / OpenGL 4.1 engine (`win/Engine`) that mirrors `Engine/*.swift`, with HDR10 through a Direct3D 11
swapchain. Shaders are not ported by hand: `win/Tools/msl2glsl.py` translates `common.metal` and each `scene.metal`.

- `win/build.sh [Saver ...]` makes `build/win/<Name>.scr` and `<Name>Setup.exe` on this Mac.
- `win/check.sh <Saver> <w> <h> <t,t,..>` renders the same moments with both engines here; `build/win/compare` measures the difference.
- To port another saver: write `win/Savers/<Saver>.cs` from its `Scene.swift`, then run check.sh. Savers that use Stage, particles or
  running compute simulations need those parts of the engine added first.
- The window, HDR10 output, settings and installer only run on Windows. Each full-screen run logs the GPU, HDR state and frame rate to `%TEMP%\<Name>.log`.
