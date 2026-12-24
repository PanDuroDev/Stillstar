# Procedural Terrain Generator

## Purpose and editor workflow

The Procedural Terrain Generator is a separate editor add-on. World Region Builder remains responsible for creating and validating region scenes; this add-on owns heightfield synthesis and the terrain-derived material control weights.

Enable the Procedural Terrain Generator plugin in Project Settings > Plugins. Open a region scene that contains a Terrain3D node, choose a terrain type, apply the preset, adjust the world origin, seed, relief and landform controls in the dock, and run Preview Numerical Result first. The preview reports the terrain type, relief, the 95th-percentile slope, the share of terrain at or below 15 degrees, designated near-flat/semi-flat coverage, the largest connected plain component, isolated pit/peak counts, and the number of talus-relaxed samples. Generation is refused when the Terrain3D node already contains loaded regions or the requested output directory contains authored files. Generate into a new empty data directory, then save the edited scene.

The dock lists more controls than a typical editor window is tall, so all of its content sits inside a vertical scroll container. Its minimum height stays bounded; without that, Godot stretches the whole editor layout to the dock's content height and pushes the FileSystem dock, the bottom panel, and part of the 3D viewport off-screen.

The committed world is not made by this add-on. It is packed by the script below, which first needs the output of the Python steps in docs/world_generation.md, and the pinned Terrain3D 1.1.0 add-on:

    python tools/setup_editor_addons.py --only terrain3d
    godot --headless --path . --script res://tools/create_first_terrain_region.gd -- --replace-existing

The replacement flag is explicit. Existing scene and terrain files are moved to unique timestamped backup paths before a replacement is attempted. If generation fails, the script removes the incomplete output and restores the previous files. Never remove a backup until the new region has been reviewed.

The generation script creates a temporary active camera because Terrain3D needs one for clipmap updates in a headless run, and it applies the Full/Game collision mode after the Terrain3D node enters the scene tree; setting collision mode earlier is a no-op and would silently drop it from the saved scene.

## Selected landform model

This is a physically-inspired procedural model, not a geomorphological simulation and not a claim of geological accuracy.

1. Broad structure uses low-frequency Simplex Smooth fBm to establish rolling uplands and basins.
2. A second, shorter-scale fBm field and a ridged multifractal add coherent subordinate hills and crests. A lower-amplitude detail field is attenuated where the macro surface is already steep.
3. Two analytic, globally sampled, meandering drainage corridors carve connected low areas. Their centerlines use smooth world-coordinate functions and low-frequency warp, not radial distance from the tile center.
4. Domain warp offsets the sampling coordinates with two independent low-frequency noise fields. The warp is deliberately bounded so it breaks visible lattice/noise patterns without destroying the macro landforms.
5. A small three-pass hillslope-diffusion relaxation suppresses isolated spikes and pits. It is a cheap curvature smoothing approximation, not hydraulic erosion or a particle-water simulation.
6. A thermal talus pass moves material that exceeds the angle of repose to its downhill neighbors, then a smooth terracing blend pulls the surface toward evenly spaced bench levels. Both are bounded design controls, not sediment-transport simulations.
7. Height percentiles establish a controlled local relief. A smooth border blend returns to a shared world-space calibration field at region edges, so the same seed/settings produce matching samples at shared global coordinates across neighboring regions.
8. Slope, curvature and drainage masks drive the grass/soil overlay weights. Distance from the tile center is not used.

### Terrain profiles

Seven editable profiles cover the usual landform families. Choosing one and pressing Apply Terrain Preset writes every numeric control, so each value remains adjustable and auditable. The profile name is recorded with the generated region metrics.

| Profile | Relief | Broad scale | Ridge | Terrace | Talus |
|---|---:|---:|---:|---:|---:|
| meadow | 12 m | 180 m | 0.10 | none | 35° |
| rolling_hills | 26 m | 220 m | 0.25 | none | 34° |
| highlands | 42 m | 300 m | 0.45 | none | 33° |
| mountains | 78 m | 420 m | 0.80 | none | 32° |
| alpine_ridges | 80 m | 600 m | 1.00 | none | 30° |
| plateau_canyon | 64 m | 340 m | 0.15 | 0.85 at 8 m | 40° |
| dunes | 18 m | 140 m | 0.05 | 0.35 at 3 m | 33° |

Every profile keeps the same structural defaults (seed, dimensions, origin, flat/semi-flat placement and transition settings) and the same flat/semi-flat landform composition, so a profile change never silently drops the designed open areas. Profiles are stylized parameter sets, not measured regional terrain data.

### Height model

Let W(x,z) be the globally warped coordinate, B and R be broad and rolling fBm samples, Q be the ridged multifractal, D be restrained detail, V be the maximum of the primary and secondary valley masks, s_r the ridge strength, s_t the terrace strength, and s_v the valley strength.

The macro field is:

    M(x,z) = 0.76 B(W) + 0.14 R(W) + 0.15 s_r Q(W) - 0.045 s_v V(x,z)

The detail term is:

    D'(x,z) = 0.02 s_d D(W) [1 - 0.65 clamp(S_m / 0.24, 0, 1)]

where S_m is the local macro slope magnitude and s_d is detail strength. The ridged multifractal uses three octaves of squared ridged noise; each octave's contribution weights the next, which sharpens crests while keeping basin floors broad. Ten stable diffusion passes blend each sample toward the four-neighbor mean according to erosion strength. Four thermal passes then move half of any height excess above the talus drop to the downhill neighbors, capped so a spike can never overshoot into a pit and conserving material. The percentile-remapped result receives a smooth tanh compression at half the target relief, avoiding hard clipping plateaus while keeping outlier elevations controlled. Terracing then blends each sample toward the nearest multiple of the terrace step, which produces plateau tops with short connecting cliffs. Within a narrow edge band, smoothstep blends the local mapping into a seed-stable global mapping. This avoids per-tile height offsets or scale jumps at region borders; the sample padding covers the full diffusion and thermal reach so shared border samples stay identical.

The default Rolling Meadow uses a 12 m relief target, 180 m broad feature scale, 0.12 detail strength, 0.8 valley strength, a 45 m valley width, and 0.9 hillslope-relaxation strength. The acceptance envelope for the 256 m validation region is 8–12 m measured total relief, p95 slope at or below 12 degrees, at least 90 percent of samples at or below 15 degrees, and no more than two isolated one-cell pits or peaks in the numerical detector.

### Material controls

Grass is the base layer. Soil overlay strength is derived from terrain slope, positive curvature, and a valley/moisture mask. Steeper and locally convex terrain exposes more soil; lower drainage corridors remain predominantly grass. The control weights are computed from the same height samples imported into Terrain3D.

## Explicit flat and semi-flat composition

The Rolling Meadow profile deliberately places broad open landforms after the macro field is generated. These areas are not inferred from low-slope noise samples after the fact. Each is a softly bounded elliptical core with a deterministic world-space center, an editable elevation preference, and a controlled planar grade. The surrounding terrain is blended toward the target field over a configurable transition band.

The default 256 × 256 m profile is:

| Setting | Default | Meaning |
|---|---:|---|
| Near-flat coverage | 26% | One large, connected plain |
| Semi-flat coverage | 14% | Two broad open field/bench areas |
| Combined design target | 40% | Near-flat plus semi-flat core coverage before edge clipping and overlap |
| Near-flat count | 1 | Keeps one unmistakably large plain |
| Semi-flat count | 2 | Places two additional connected open areas |
| Minimum area radius | 32 m | Prevents small patch-like results |
| Near-flat target grade | 0.6° | Must remain at or below 2° |
| Semi-flat target grade | 3.0° | Must remain between 2° and 5° |
| Edge transition width | 18 m | Blends each area into the surrounding landform |
| Blend strength | 1.0 | Shapes the transition falloff |

The editor dock exposes near-flat and semi-flat coverage percentages, count, minimum radius, X/Z placement, elevation preference, target grade, transition width, and blend strength. Elevation preference ranges from -1 (lower/valley floor) through 0 (middle elevation) to +1 (raised field). The area count is adjustable up to six; the generator distributes multiple areas around the selected placement anchor while keeping their radii bounded by the region extent.

The classification thresholds are applied to measured surface gradients:
- **Near-flat:** slope at or below 2°.
- **Semi-flat:** slope above 2° and at or below 5°.
- **Combined open terrain:** slope at or below 5°.

The generator separately reports the actual designed-core coverage, full-region slope-classification coverage, connected-component counts and largest-component area/fraction, plus maximum and 95th-percentile slopes within each designated core. The default acceptance tests require a connected near-flat component covering at least 20% of the region, at least 8% designated semi-flat coverage, 30–45% combined designated coverage, no more than 2° maximum slope in the near-flat core, and no more than 5° maximum slope in the semi-flat core. The slope-classification ratios are reported independently because the transition bands and the surrounding natural surface can add other low-slope samples.

The CI artifact `validation_meadow_landforms.png` is a top-down mask: green pixels are designated near-flat plain, blue pixels are designated semi-flat areas, and dark pixels are surrounding terrain. `validation_meadow_slope.png` remains the grayscale slope map. These maps expose coverage and layout rather than relying on a favorable camera angle. They do not replace the required desktop editor/runtime inspection.

## Research and trade-offs

- Godot FastNoiseLite documents fBm and ridged fractal modes as well as domain-warp modes. These are used as controllable building blocks, not as a standalone geology model: https://docs.godotengine.org/en/stable/classes/class_fastnoiselite.html
- Musgrave, Kolb and Mace describe ridged multifractals that weight each octave by the previous one, producing sharp crests with smooth basin floors. The three-octave ridged field follows that construction: https://doi.org/10.1145/74333.74337
- Roering, Kirchner and Dietrich model nonlinear diffusive hillslope transport, which supports bounded slope relaxation rather than unconstrained smoothing. The talus pass additionally uses the standard loose-material angle of repose (roughly 30-40 degrees, adjusted per profile): https://doi.org/10.1029/1998WR900090
- Grenier et al. describe terrain-oriented procedural erosion patterns guided by terrain characteristics and control maps. This supports aligning secondary detail with slope and drainage rather than adding isotropic noise everywhere: https://doi.org/10.1111/cgf.14992
- Tzathas et al. present analytical stream-power-law erosion with river-network solving, multigrid acceleration, and additional hillslope/landslide processes. It is a stronger physical model, but its drainage-network and convergence machinery is disproportionate for a single 256 m low-relief meadow. The current implementation adopts only the high-level principle of drainage-aware landform structure; it does not implement or claim their analytical erosion solution: https://doi.org/10.1111/cgf.15033
- Terrain3D 1.1 import APIs apply height offset and scale to the supplied images. The generator therefore writes real-valued float samples and imports them with scale 1, rather than applying an arbitrary 24 m multiplier: https://terrain3d.readthedocs.io/en/1.1/api/class_terrain3ddata.html
- Copernicus DEM GLO-30 was evaluated but is not used for the default sample. It is a 30 m digital surface model that can include buildings, infrastructure and vegetation; only around eight native samples would span this 256 m region. It is not a suitable substitute for this controlled stylized meadow without source-specific filtering and resampling: https://dataspace.copernicus.eu/explore-data/data-collections/copernicus-contributing-missions/collections-description/COP-DEM

## Reproducibility and limits

The seed, region origin and all noise sampling use world coordinates. Adjacent region builds must use the same seed and parameter set. Region dimensions and vertex spacing are explicit settings. The shared global border calibration is sampled over Terrain3D's supported world range and uses fixed global coordinates, while the local percentile transform controls the interior relief.

The erosion strength is a bounded smoothing control. It does not calculate flow accumulation, sediment transport, soil hardness, rainfall, river discharge or geological time. The analytic valley corridors provide coherent drainage-like forms, but they are design guides rather than a simulated watershed. Closed depressions beyond the local-extrema detector may remain if deliberately created by broad terrain structure.

No real-world elevation tiles, external art, scattering packages or new third-party code are included. No additional asset license is required.

## Validation and performance reporting

Run the generator tests:

    godot --headless --path . --script res://tests/godot/procedural_terrain_generator_tests.gd

Run the terrain visualization diagnostics before replacing the original meadow:

    godot --headless --path . --script res://tests/godot/procedural_terrain_visual_diagnostics.gd

Run the existing Terrain3D region reload test after generation:

    godot --headless --path . --script res://tests/godot/terrain3d_region_tests.gd

The CI workflow reports the generated region's actual min/max, relief, elevation percentiles, slope percentiles, gentle-area fraction, and detected extrema. It also checks persisted Terrain3D resources and scene reload. The desktop Godot editor/runtime review remains a separate requirement: inspect the surface from several camera angles, check material transitions and shadows, paint/undo, save/reopen, and test the player on representative grades.

Generation time and memory must be recorded from the CI step or a named target machine. This repository does not claim GPU frame-time or desktop memory performance based on headless data. The CI diagnostic script emits before/after grayscale heightfield maps and a slope map as an artifact. These are map diagnostics, not perspective screenshots. Visual screenshots must still be captured from the actual Godot editor/runtime; headless maps are not a substitute for that review.
