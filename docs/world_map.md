# World map

The map (M, or the View button of a gamepad) shows the real land: heights, ground, water,
woods, streets, and houses come from the finished world, and so does every place on it.

## Parts

| File | Does |
| --- | --- |
| `tools/build_map_land.gd` | Reads the world and writes `resources/map/land.res` |
| `scripts/map/map_land.gd` | That resource: pictures, size, walls, summits, area names |
| `resources/shaders/map_land.gdshader` | Draws the land for both maps, sharp at every size |
| `scripts/map/world_atlas.gd` | The node `WorldAtlas`: places, camps, target, discovery |
| `scripts/map/map_journal.gd` | What the player saw and wrote, in `user://world_map.json` |
| `scripts/map/fast_travel.gd` | Whether, where, and how the player travels |
| `scripts/map/map_view.gd` | Places on the screen and back, zoom, limits |
| `scripts/ui/map_page.gd`, `map_board.gd` | The page of the menu and the land on it |
| `scripts/ui/hud_minimap.gd`, `hud_guide.gd` | The small map, and the target in the world |

Names of wide areas step aside for signs and city names, and wait for a closer look when no
free place near them is left or a part would be cut off.

## After the world changes

Run the tool again whenever terrain, plants, water, bridges, or cities change:

```
godot --headless --path . --script res://tools/build_map_land.gd
```

Size, origin, and walls come from the terrain tiles and from the node `WorldBounds`, so a
world of another size needs no change in code. `tests/godot/map_tests.gd` compares the
picture with the land and fails when the tool was forgotten.

The land is stored as distances to edges and not as a painted picture. The shader decides
every line for each pixel, which is why nothing blurs in a close look. A world wider than
2048 m keeps shores and streets at half the detail.

## Places

`WorldAtlas` reads cities, lakes, rivers, falls, river mouths, ice, and bridges from the
nodes of the world. Summits are tops that a walker can reach, found by the tool. A place on
open land shows a question mark until the player has been there.

`places_file` may name a resource with an array `places`. Each entry, a Dictionary or an
object, has `id`, `kind`, `title`, `point`, and `reach`, and may have `landing` and `facing`.
Its kinds replace what is read from the nodes. Without the file the nodes are enough.

A new kind needs a line in `MapMark.GROUPS` and a picture in `MapIcon.sign_of()`.

## Camps and their leader

A thing puts itself on the map. Nothing in the map needs to know it:

```gdscript
WorldAtlas.mark_node(camp, &"camp", "North Camp")
WorldAtlas.mark_node(leader, &"leader", "Sovra")
```

In the editor, the group `map_mark` and the metadata `map_kind` and `map_title` do the same.
The mark follows the node, shows once the land around it is open, and goes with the node.
Living enemies in the group `combat_target` appear on the small map within 70 m by themselves.

## The player's file

`user://world_map.json` keeps open land, found places, up to 100 pins, the target, and hidden
groups. It is written when the map closes, every 15 seconds if something changed, and at the
end. A new file replaces the old one only once it is whole. A file that cannot be read is put
aside as `.broken`. In a world of another size, land and places start again; pins inside its
walls stay and are put on the new ground.

Tests and tools never read or write it.

## Travel

A found place offers TRAVEL. It is refused during a fight, in the air, and while lying down.
The landing is dry, free, level ground near the place. Behind the wipe the player waits until
the ground carries her and the camera is still; if no ground comes, she returns.
