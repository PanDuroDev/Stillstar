# World Places

resources/world/places.tres lists every place that other systems may need. tools/build_places.gd writes it from the plan of the world, together with the scene scenes/world/places.tscn that holds the buildings. Do not edit either by hand.

    var world_places := WorldPlaces.read()
    var home := world_places.of_kind(&"house")[0]
    var camp := world_places.find("camp_728_16")
    world_places.has_point(point)   # Inside the walkable world?
    world_places.inwards(point)     # x and z: the way inwards; y: metres to the border, negative beyond it

## Keys

Every place has these:

| Key | Type | Meaning |
|---|---|---|
| id | String | kind, x, and z at the time it was made. Never used again for another place |
| kind | StringName | See the next table |
| title | String | The name to show |
| point | Vector3 | On the ground, in the middle |
| reach | float | Within this many metres one has found it |
| radius | float | How far its buildings go |
| landing | Vector3 | A safe dry spot to arrive at, or Vector3.INF if there is none. At a camp it is where the path meets the gate, unless that is wet |
| facing | Vector3 | What somebody who arrives should look at |

A landmark also has model, the shape that stands there, such as windmill or shipwreck. Camps and the stronghold have these too:

| Key | Type | Meaning |
|---|---|---|
| size | String | outpost, camp, fort, or stronghold |
| setting | String | forest, green, desert, snow, or coast |
| strength | int | How many enemies the site is made for |
| suits | PackedStringArray | Files of resources/enemies/masked that would suit it |
| points | PackedVector3Array | Where enemies may stand, the leader first; some are on tower floors and in huts |
| gate | Vector3 | From the middle to the main entrance, one metre long |

No camp has enemies yet. To fill one:

    var enemy_camp: EnemyCamp = load("res://resources/enemies/masked/%s.tres" % camp["suits"][0])
    parent.add_child(EnemySpawner.make(enemy_camp, camp["point"], camp["gate"], camp["points"]))

## Kinds

| Kind | What it is |
|---|---|
| city | A ruined city |
| camp | A camp of the Masked |
| leader | Sovra's stronghold |
| house | The player's house. The game starts beside it |
| viewpoint | A summit or ledge with a view |
| island | An island that can be reached by swimming |
| world_tree | The World Tree, seen from most of the world |
| sky_island | An island in the air, out of reach |
| landmark | Anything else worth a walk |

## The World Tree and the floating lands

They belong together: the tree lifted people off the roads to the sky islands. Pale roots of the same wood hold each island, a young tree with the same blossom stands on it, and a piece of road that came along ends at its rim. The petals around the World Tree rise.

- tools/build_place_models.py makes the wood and the land, and writes where the leaves, trees, and water belong to resources/world/world_tree.json and resources/world/sky_lands.json. scripts/world/world_tree.gd and scripts/world/sky_land.gd grow them when the world loads.
- The front of the World Tree has a gate, and its hollow can be entered.
- LAMP_ISLAND in tools/build_places.gd is the island above the house. It has one lamp, which looks like a low star at night: SkyLand.lamp_point() says where. No other window up there is lit, so that nothing is given away.
- Falling water uses resources/shaders/sky_fall.gdshader and ends in the air.

A new kind needs a line here, and one in MapMark.GROUPS so that the map shows it.

## The border

border is a polygon in x and z. On land steep cliffs stand on it, and at sea WorldEdge pushes a swimmer back from 130 m before it, faster than anyone can swim. The invisible walls at the last metre of the terrain are only there if both fail. What lies beyond is scenes/world/far_land.tscn: it has no collision and is not part of Terrain3D.
