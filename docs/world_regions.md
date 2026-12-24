# World Region Authoring Conventions

## Region Identity and Scene Files

- Use lowercase snake_case identifiers containing letters, digits, and single underscores.
- Keep region scene files in scenes/world/regions/; name each file after its identifier (for example, validation_meadow.tscn).
- The root node should use a readable PascalCase form of the region name.
- Create scenes from region_template.tscn with the World Region Builder. Keep its five content roots unless a concrete authoring requirement justifies a documented change.

## Dimensions, Origin, and Axes

The first validation region establishes a modest default tile of **256 m × 256 m**:

- Terrain3D region_size: 256 vertices.
- Terrain3D vertex_spacing: 1 m.
- Nominal world-space extent: 256 m on X and 256 m on Z.
- Region origin: the minimum X/Z corner of the tile. The validation meadow starts at (0, 0, 0).
- Axis convention: +X east, +Y up, and +Z south. This is a project map convention; Godot's camera-forward convention remains unchanged.
- Grid coordinate: (floor(world_x / 256), floor(world_z / 256)).
- Logical region ownership uses half-open bounds: [min_x, max_x) × [min_z, max_z). This assigns a shared boundary to exactly one logical region and avoids duplicate placement. Terrain3D retains control of its own heightmap edge representation.

The world extends the meadow with 255 more tiles in the same Terrain3D node, from grid coordinate (-8, -8) to (7, 7). [world_generation.md](world_generation.md) explains how to change and rebuild it.

To change the cities, edit their models in tools/build_ruins.py or their layout in scripts/world/ruined_city_plan.gd, then run, in order: tools/build_ruins.py in Blender (add `-- name` to build only some models), a Godot import, tools/build_ruins_assets.gd, tools/build_ruined_cities.gd, and, if the layout changed, tools/plant_world.py and tools/create_first_terrain_region.gd.

The plan gives every thing the ground that its mesh covers and keeps a lane of 3.5 m free along each street; tests/godot/city_tests.gd checks both. Things that touch on purpose are listed in TOGETHER. Outer streets end in broken plates, and paths run into the nearest of these ends.

Future regions must use integer multiples of the same grid spacing and must align their origin and vertex spacing. Do not rotate terrain tiles to connect them.

## Terrain Data and Resources

Keep editable Terrain3D map data and reusable resources outside the scene file:

    resources/terrain/<region_id>/
      data/          # Terrain3D region map resources written by Terrain3DData
      assets.tres    # Texture and mesh asset list
      material.tres  # Region terrain material
      *_albedo.tres  # Original generated or imported albedo textures
      *_normal.tres  # Matching normal/roughness textures

Use a region-specific data_directory so terrain data is not accidentally mixed between independently authored regions. Reference external resources from the region's Terrain3D node. Do not commit add-on binaries or generated Godot import caches.

## Template Content Roots

- TerrainRoot: Terrain3D nodes, terrain map data, and terrain-specific resources.
- VegetationRoot: separately authored vegetation scenes or nodes that are not managed by Terrain3D's instancer. For repeated foliage attached to the terrain, use Terrain3D's supported instancer and keep its transforms with that region's Terrain3D data.
- StructuresRoot: buildings, modular structures, and large architectural assemblies.
- PropsRoot: small environmental props and scale references.
- EnvironmentEffectsRoot: region-local particles, decals, and other local effects. Keep world-wide sky and sunlight in world.tscn.

Keep region-only content inside its region scene. Do not put regional resources in the global world root.

## Connecting Future Regions

A future region should choose an integer grid location and place its origin at that location multiplied by 256 m. Keep the same vertex spacing and coordinate orientation. Record intentional gaps, cliffs, rivers, or other transition design explicitly. Shared edges should be aligned by coordinates, not by visually estimating transforms.

This convention does not implement streaming, world partitioning, cross-region blending, or automatic edge stitching. Those are later decisions that require multiple representative regions and measured load/memory behavior.


## Procedural Terrain Generation

The reusable Procedural Terrain Generator owns heightfield and material-control synthesis. It is separate from World Region Builder, which remains responsible for region scene creation and structural validation.

The default Rolling Meadow uses a 256 m tile, 1 m vertex spacing, a 12 m target relief (with an 8–12 m measured acceptance range), globally sampled world coordinates, connected analytic valley corridors, one deliberately connected near-flat plain targeting 26% coverage, two semi-flat areas targeting 14% combined coverage, and slope/curvature/drainage-derived material blending. Near-flat cores target slopes at or below 2 degrees; semi-flat cores target 2–5 degrees. See procedural_terrain_generator.md for controls, equations, coverage/component metrics, research, limitations, deterministic border rules, and validation commands.

Use the generator preview before writing a region. Its editor workflow refuses to overwrite loaded Terrain3D data or a non-empty output directory. The dedicated validation-meadow script requires the explicit --replace-existing flag and preserves the previous scene/data in backup paths before regeneration.
