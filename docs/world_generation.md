# World Generation

The world is 4096 x 4096 m, from -2048 m to 2047 m on x and z. Python works out everything heavy, and Godot packs it. The same numbers always make the same world.

## Steps

Run them in this order. Blender is only needed when a model changes. The Python scripts need NumPy, SciPy, Numba, and Matplotlib.

| Command | Makes |
|---|---|
| Godot, tools/export_start_meadow.gd | The heights of the start meadow for the next step |
| Python, tools/shape_land.py | Plans the world with tools/plan_world.py, shapes it at 1 m, and writes resources/world/land_plan.json |
| Godot, tools/build_ruined_cities.gd | Both cities, and the ground they cover for the next step |
| Python, tools/plant_world.py | Places paths and their ramps, paints the ground, and places rocks and plants |
| Godot, tools/create_first_terrain_region.gd --replace-existing | Terrain, water, bridges, rocks, and plant files |
| Godot, tools/build_climate_map.gd | climate_map, crown_map, and field_map |
| Godot, tools/build_far_land.gd | The land and sea beyond the border |
| Blender, tools/build_place_models.py | Camps, house, and landmarks in assets/models/places/. Add -- name to build only some |
| Godot, tools/build_place_assets.gd | Their scenes with material, collision, and lamps in assets/places/ |
| Godot, tools/build_places.gd | places.tres and scenes/world/places.tscn |
| Godot, tools/build_map_land.gd | The picture and the data of the map |

What passes between the Python and the Godot steps lies in .asset_cache/world/ and is not in the repository.

## Rules of the plan

The numbers are constants at the top of tools/plan_world.py, with their reasons.

- Someone who walks finds something of interest within about 200 m: 45 seconds at 4.5 m/s.
- Snow, desert, forest, and open green each lie in many parts of the world.
- Camps stand on level ground, away from the house and from each other.
- Water only runs downhill, into a lake or the sea.
- Paths join the house, cities, camps, and larger landmarks. They end at the gate of a camp, and get a ramp where the ground is steeper than 38 degrees; the player can climb 48.

tests/godot/world_places_tests.gd checks the finished world against these rules.

## Water

- A lake is longer one way, with bays and a shelf of shallow water whose width changes. LandscapeBuilder.LAKE_REACH is how far its surface reaches under the banks.
- A river is wide and shallow on the inner side of a bend, and steep and deep on the outer side. RIVER_SPREAD must be the same in tools/shape_land.py and scripts/world/landscape_builder.gd.
- Where a river ends at the sea, a channel runs on until the water is deep.
- Banks change between grass, pebbles, mud, and sand. Reeds stand in the shallows.

## Areas

The world has 38 districts. Each gives its forest, green, desert, and snow a name and a colour of its own, so two snowfields differ. AreaTracker.land_name(point) and AreaTracker.kind_at(tree, point) answer for any point, near or far.

## Plants and trunks

1.4 million plants would not fit in memory at once. PlantStreamer reads one file per tile while the camera moves: trees within 660 m, and grass within 100 m, the nearest first. When the camera jumps, at a start, a journey, or a cut, it lays all that grows within 60 m before the next picture. A file that is missing or broken leaves bare ground. TreeColliders gives trunks their bodies within 200 m. TreeFeller tells the streamer about felled trees, so they stay felled.

### Leaves

A crown is a few puffs. Each has a dark core, so that no sky shows through it, and a skin of dabs: cards of a few large leaves that turn to the camera, or to the sun when they cast their shadow. All four corners of a dab share one normal, half of its puff and half of the crown, so the sun paints whole masses in light, middle, and shade.

Terrain3D swaps the levels of detail of a cell of 32 m at once. That does not show, because the shader has already changed the dabs by then: over the last part of a level those that the next one lacks shrink away, and the others grow to the size they will have there. tools/build_blender_assets.py describes the vertex data. lod_ends in the material must match the ranges of the mesh in resources/terrain/validation_meadow/assets.tres.

### Meadow

Grass and ground take their colours, their masses of light and shade, and the waves of wind from meadow.gdshaderinc. terrain.gdshader holds a copy, and vegetation_tests.gd compares the two. The blades sink into the ground towards the end of their reach, so there is no ring where the grass ends. Flowers and seed heads are part of every tuft and show only in drifts, never in snow or desert. Low plants bend away from the player and the nearest three others, which PlantStreamer tells the materials.

The ground itself is solid only around the camera (Terrain3D collision mode 1).
