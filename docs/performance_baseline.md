# Performance Baseline

## Validation Setup

The first representative terrain sample is intentionally small and is a content/technology validation target, not a performance target for the finished open world.

| Item | Recorded setup |
|---|---|
| Engine | Godot 4.8 stable |
| Terrain extension | Terrain3D 1.1.0 stable |
| Renderer setting | Forward+ (forward_plus) |
| Project viewport | 1600 × 900 |
| Terrain footprint | 4,096 m × 4,096 m (256 regions), and far land without collision |
| Terrain region size | 256 vertices |
| Vertex spacing | 1 m |
| Terrain texture layers | 6 painted 1K layers |
| Vegetation test | 13 instanced meshes; about 35,000 trees and 1.4 million instances, streamed around the camera |
| Structure/prop test | 1,592 rocks, bridges, two cities, and 1,465 pieces of camps, house, and landmarks |
| Terrain storage | One region data directory under resources/terrain/validation_meadow/data/ |

The generator prints the actual loaded region count, height range, and created transform count. The headless region test independently checks persisted region data, elevation variation, three texture assets, and the loaded instancer count. Use the CI log as the recorded source for those values rather than copying estimates into this document.

## The larger world (2026-12-24)

GeForce GTX 1660 SUPER, 1600 x 900, vsync off, 9 in the morning, clear. Two runs of each world: the old one of 2 km, and the new one of 4 km. Milliseconds are medians of a run. The second run of the new world was made later than the others, with no run of the old one beside it.

| | Old, runs 1 / 2 | New, runs 1 / 2 |
|---|---:|---:|
| Loading until the second frame | 13.7 / 13.9 s | 12.7 / 12.7 s |
| Memory the engine counts | 888 / 891 MB | 659 / 654 MB |
| Private memory of the process | 3,317 / 3,106 MB | 2,735 / 2,727 MB |
| Video memory | 638 / 641 MB | 770 / 771 MB |
| At the start | 10.0 / 10.0 ms | 11.6 / 13.1 ms |
| Home | | 9.9 / 10.5 ms |
| Inside a forest | 15.0 / 14.9 ms | 11.1 / 12.7 ms |
| Blossom wood | | 15.4 / 16.8 ms |
| River | 10.7 / 10.7 ms | 10.8 / 12.4 ms |
| City | 5.8 / 5.8 ms | 6.3 / 7.5 ms |
| Snow | 8.5 / 7.4 ms | 9.6 / 10.1 ms |
| Desert | 6.6 / 6.1 ms | 7.6 / 8.7 ms |
| From high above | 8.5 / 8.5 ms | 14.2 / 15.8 ms |
| Camp of the largest size | | 12.4 / 13.9 ms |
| Stronghold | | 6.3 / 7.8 ms |

The new world is slower in most views, by 1 to 3 ms, and by 6 to 7 ms from high above, where there is more to see. Its slowest view, the blossom wood, just misses 60 frames per second in the second run. Loading and main memory went down; video memory went up by 130 MB.

## Painted plants and new camps (2026-12-26)

GeForce GTX 1660 SUPER, 1600 x 900, vsync off, clear, 9 in the morning. Median time of the graphics card in milliseconds, before and after the plants of painted dabs, the new meadow, the doors, and the camps. Both are runs without other work on the card. While other programs used it, the same views took up to twice as long.

| | Before | After |
|---|---:|---:|
| At the start | 12.3 ms | 8.6 ms |
| Home | 10.5 ms | 8.6 ms |
| Inside a forest | 13.8 ms | 7.4 ms |
| Dense forest | 25.4 ms | 9.6 ms |
| Blossom wood | 14.6 ms | 7.7 ms |
| Snow | 6.6 ms | 6.2 ms |
| Desert | 15.1 ms | 6.7 ms |
| Coast | 13.6 ms | 6.4 ms |
| From high above | 6.1 ms | 5.4 ms |
| Camp | 8.8 ms | 6.3 ms |
| The start at night | 11.4 ms | 7.2 ms |
| Video memory | 830 to 840 MB | 801 to 818 MB |

After a jump of the camera the near grass now stands within 3 to 5 frames; before it took 31 to 88 frames, up to 2.4 s.

## Player Prototype

The player uses a single CharacterBody3D and one Phantom Camera rig. The character has 36.5k triangles in three skinned meshes, drawn again for its outlines, plus 22 spring-bone chains.

A short desktop capture on a GeForce GTX 1660 SUPER (1600 x 900, MSAA 2x, vsync off) measured 64 to 66 frames per second at the spawn point, 53 inside the forest, the heaviest view, 76 to 78 beside a river, and 80 to 117 in the snow, the desert, and over the forest, with up to 1.9 million primitives and 1,000 draw calls. Another copy of the game was running at the same time, so these are lower bounds. The world takes about 7 s to load, of which roughly 3 s is terrain collision, and uses about 730 MB of memory and 545 MB of video memory. This is a quick check, not a full profile.

The baseline movement values are stored in resources/player/default_player_movement.tres and documented in player_controller.md. These values are initial tuning defaults, not measured performance or final gameplay balance.

The player prototype starts in the 256 m validation meadow. Its spawn marker is placed at the center of the designated near-flat plain; Terrain3D height data determines the vertical spawn coordinate. The region's game collision mode is configured for all saved terrain regions so the world does not depend on camera-centered collision streaming when the player first appears.

## Procedural generation measurement (2026-12-11)

Measured by the dedicated GitHub Actions job on an Ubuntu 24.04 headless runner using Godot 4.8 stable and Terrain3D 1.1.0. The measurement is for one deterministic 256 × 256 sample at 1 m vertex spacing; it is not a desktop rendering benchmark.

| Metric | Observed result |
|---|---:|
| Generator elapsed wall time | 1.16 s |
| Generator process peak resident memory | 155,452 kB (about 151.8 MiB) |
| User CPU time | 1.12 s |
| System CPU time | 0.02 s |
| Generated height range | -4.8311 m to +5.4575 m |
| Total generated relief | 10.2886 m |
| Generated-grid p95 slope | 11.3759° |
| Generated-grid samples at or below 15° | 97.875% |
| Near-flat designated core coverage | 26.288% (17,228 m²) |
| Near-flat core maximum / p95 slope | 1.452° / 0.600° |
| Semi-flat designated core coverage | 13.197% |
| Semi-flat connected components | 2 |
| Largest semi-flat component | 4,351 m² (6.639% of region) |
| Semi-flat core maximum / p95 slope | 3.811° / 3.000° |
| Combined designated flat + semi-flat coverage | 39.485% |
| Isolated pit / peak detector count | 0 / 0 |
| Maximum neighboring height-sample delta | 0.7844 m |

The persisted Terrain3D resource reload test independently measured 10.2886 m height span, 10.9443° p95 slope on its own coarser sample grid, 98.231% samples at or below 15°, two texture layers, one loaded Terrain3D region, and 81 saved vegetation transforms. Those counts predate the current vegetation. The generator and persisted-region p95 slope numbers use different sampling grids and must not be treated as contradictory.

These CPU time and memory values are specific to the hosted CI runner and this generation script. They do not predict performance on the target desktop or for larger/multiple regions.

## Measurements Not Yet Available

Automated validation uses a headless Linux CI runner. It measures procedural generation CPU time and peak process memory as recorded above, and validates resource loading, scene startup, the Terrain3D native extension, and scripted CharacterBody3D movement against the saved terrain. It does **not** provide representative desktop GPU profiling or replace manual interactive gameplay verification.

The following are intentionally unreported until measured in the Godot desktop editor on the target machine:

- Average/worst-case frame time and FPS.
- CPU and GPU frame time.
- System RAM and VRAM use.
- GPU model, driver, and actual rendering resolution during visual inspection.
- Terrain rendering/collision cost and vegetation shadow cost under a moving camera.
- Interactive movement feel, jump clearance, crouch clearance, and camera collision in the desktop runtime.

Do not infer these values from headless CI or invent benchmark numbers. Record the machine, driver, renderer, viewport, camera position, warm-up period, capture duration, and profiler source when these measurements are collected.

## Profiling Gate Before World Expansion

Before increasing the region size or adding production vegetation, record:

- Average and worst-case frame time, plus CPU/GPU timing where available.
- System RAM and VRAM usage.
- Number of visible terrain regions.
- Visible foliage and prop instance counts.
- Texture memory, active material count, and shadow settings.
- Import time and scene load time.

Do not implement region streaming, world partitioning, or aggressive quality tiers until representative multi-region measurements demonstrate a need.
