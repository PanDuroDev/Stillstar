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
| points | PackedVector3Array | Where enemies may stand, the leader first, in camps and forts at the gate; some are on tower floors and in huts |
| gate | Vector3 | From the middle to the main entrance, one metre long |
| gates | Array[Dictionary] | Every way in, the main one first: see below |
| posts | Array[Dictionary] | One for each of points, in the same order: which way to look there, and what for |
| patrol | PackedVector3Array | A round inside the walls. From each point to the next, and from the last to the first, the way is straight and free |
| rounds | PackedVector3Array | The same outside the walls |
| cover | Array[Dictionary] | Spots behind something that stops shots |

All points lie on the ground or on a floor, and all directions are level and one metre long.

| Entry of gates | Type | Meaning |
|---|---|---|
| point | Vector3 | The middle of the opening |
| out | Vector3 | From the opening out of the camp. point + out * 3 and point - out * 3 are free to stand on |
| width | float | Clear width in metres, at least 3 |
| state | StringName | open: nothing shuts it. door: a WorldDoor stands in it. broken: its leaves lie beside it, and it is open for good |

| Entry of posts | Type | Meaning |
|---|---|---|
| point | Vector3 | The same as in points |
| look | Vector3 | Where one who stands there looks |
| duty | StringName | leader, gate, tower, hearth, home, or yard |

| Entry of cover | Type | Meaning |
|---|---|---|
| point | Vector3 | Where to stand or crouch, 0.6 m behind the thing |
| to | Vector3 | From there over the thing. It shelters from shots that come from this side |
| high | float | How high the thing is. Up to 1.3 m one can shoot over it standing |
| wide | float | How wide it is. To shoot past it, step half of this and 0.5 m to a side |

resources/world/camp_enemies.json says who lives in each camp; see [enemies.md](enemies.md). Its rows use the ids of this list, so check it after the places were built again.

## Shape of a camp

scripts/world/camp_plan.gd lays every camp out. Its wall, gate, and low cover follow the setting: logs in forest and green land, clay in the desert, ice and snow, and driftwood at the coast.

| Size | Ways in |
|---|---|
| outpost | An open gate, and a gap where the wall was broken |
| camp | A main gate, shut in every second camp, and a gate at the side that was broken through |
| fort | Shut gates in front and at one side, and a broken one at the back |
| stronghold | The great gate, and a smaller one behind the hall |

Walls, tents, towers, and banners are drawn up to 800 m, because one sees them through the sniper's scope.

## Doors

scripts/world/world_door.gd is every door and gate that opens: one leaf or two, away from whoever opens it. All of them are in the group world_door.

- The player opens and shuts one with interact; HudPrompt says so.
- An enemy needs to know nothing. A door opens for a body on the enemies' layer that walks towards it within 3 m, and shuts 4 s after the last one has passed. Steer for the point of the gate as if the way were free.
- tools/build_place_assets.gd makes the kinds: door_home, door_camp, and door_fort in assets/places. A new one needs the model of one leaf, with its hinge at the origin, and a line in DOORS.
- is_open, clear_width(), and middle() answer questions. open(from) opens it away from a point, and shut() shuts it, unless somebody stands in the way.
- The signal used(by, is_opening, handle) is for the hand that reaches for it.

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
