# Day, Weather, and Seasons

The world has a clock, a sky that follows it, weather that belongs to each climate, and four seasons. The game opens on a clear morning at the start of summer. That moment looks exactly as the world was painted, and everything else is a change from it.

## Parts

| File | What it does |
|---|---|
| `scripts/world/day_clock.gd` | Counts the hour and the place in the year. `minutes_per_day` (24) and `days_per_season` (3) are exported on the `DayClock` node |
| `scripts/world/day_palette.gd` | The colours and light levels of the day, at key hours. Everything between is blended |
| `scripts/world/sky_light.gd` | Paints the light, the sky, the haze, and the ambient light from the clock and the weather |
| `scripts/world/climate_field.gd` | Where the climates lie, and how warm and moist a place is |
| `scripts/world/biome_weather.gd` | The spells of weather of each climate, wet ground, fresh snow, and when lightning strikes |
| `scripts/world/rainfall.gd` | Draws rain, splashes, and snow around the camera |
| `scripts/world/storm_strike.gd` | One stroke of lightning: its place, its shape, and the delay of its thunder |
| `scripts/world/storm_bolt.gd` | Shows a stroke and its thunder, and says when the thunder is heard |
| `scripts/world/weather_sound.gd` | Rain, blizzard, and thunder on the Air bus, which is muffled under water |
| `scripts/world/weather_keys.gd` | Keys for developers |
| `resources/shaders/climate.gdshaderinc` | What the climate does to grass, trees, rocks, ground, and ruins |

## The Day

One light serves as the sun and as the moon. They trade places at 5.3 and 19.6 hours, when the light is out. The light at nine is the light the world was painted in, so the sun rises over the western forest and sets over the eastern desert, against the compass of the real world. It never stands lower than a fixed angle, so that shadows do not grow without end.

The light turns in steps of 0.35 degrees. In a still picture, turning it a little in every frame made 0.24 % of all pixels jump in each frame, which reads as crawling edges. A step makes 0.46 % jump, once in about 1.4 seconds.

## Climates and Their Neighbours

`tools/build_climate_map.gd` makes one small picture of the world (256 by 256) from the painted ground: snowy land, desert, nearness of water, and nearness of the sea, all blurred. Run it again after the terrain is generated anew:

```
godot --headless --path . --script res://tools/build_climate_map.gd
```

Scripts and shaders read the same picture, so there is no line where a climate begins. Greenery near the snowfields carries frost, grass near the desert turns to straw, and grass by the water stays green.

Terrain3D does not resolve includes, so `terrain.gdshader` holds a copy of `climate.gdshaderinc`. The weather tests fail when the two differ.

## Weather

| Climate | Spells |
|---|---|
| Temperate | Clear, cloudy, rain, heavy rain with distant lightning |
| Snowfields | Snowfall, clear, cloudy, blizzard |
| Desert | Clear, heat haze, dust, and rarely rain |
| Coast | Clear, sea wind, rain, heavy rain |

A spell lasts from two and a half to five and a half minutes and takes about half a minute to turn into the next. Heavy rain follows only rain, and a blizzard only snowfall. Whether it rains or snows depends on the temperature, so in winter the rain of the meadow is snow.

Raindrops and flakes are placed by the vertex shader and are not simulated. A grid of 32 by 32 cells around the camera knows the highest cover, found with a few rays per frame, so nothing falls below a roof or a water surface. Its cells are 1.5 m wide, so the edge of a roof is only that exact.

Rain darkens the ground, makes puddles on flat places, and draws rings on water. Snow gathers on what faces up. Both fade within minutes.

## Lightning and Thunder

Heavy rain brings strokes of lightning. `StormStrike.choose` gives each one a place 80 to 1500 m away and a shape of its own. Three in ten are near, and about a third stay inside the clouds. None falls on a place of the map (houses, cities, camps, the World Tree, sky islands), on the player, on an enemy, or on a person to talk to. If no free place is found, the stroke stays in the clouds. It is only a sight and hurts nobody.

`StormBolt` draws it: a leader feels its way down in 0.1 s, then come two beats of light, and the line wears away within 0.8 s. The clouds light up in heaps around the stroke, and a light without shadows falls on the land from the same side. Nearer than 320 m, a mark stays on the ground for 2.6 s, or rings on water.

The thunder follows after 0.05 s (nearest) to 1.4 s (farthest), counted from the first beat. That is much faster than real sound, so that the two read as one event, but the nearer stroke is always heard sooner and louder. `StormBolt.thundered` starts the sound in the same frame as a faint second glow in the clouds and, for strokes nearer than 260 m, a small tremble of the camera. The recordings begin with up to 0.7 s of near silence. `WeatherSound.CLAP_AT` holds that time for each take, and playing starts behind it. **When a thunder take is made anew, measure this time again.**

- Each beat asks `EffectScreen.may_flash`, which allows three flashes a second in all. FLASHES dims the light, and at 0% only the line is drawn, in an even light. The tremble follows the setting for camera shake.
- Under water nothing is drawn.
- A pause or a film puts out the light at once. In a pause the thunder that is on its way waits; a film or another sky forgets it.

## Seasons

Broadleaf trees blossom in spring and turn gold and red in autumn, one after the other. In winter many stand bare, and a light snow lies on the land. The desert hardly changes. The snow line of the mountains comes down in winter and goes up in summer.

`foliage_wind.gdshader` (grass, ferns, shrubs) and `tree_leaves.gdshader` (trees, flowers) share `foliage.gdshaderinc`. Grass covers the screen in many layers, so its variant hands only a few numbers from vertex to pixel. One shader for both cost 1.6 ms more in the start meadow.

## Keys

In debug builds, T lets three hours run by, Y goes on to the next weather of the climate around the camera, and U runs on to the middle of the next season. See `docs/input_map.md`.

## Tests

```
godot --headless --path . --script res://tests/godot/weather_tests.gd
```

## Frame Cost

Median frame times in ms on a GTX 1660 SUPER at 1600 by 900 without vertical sync, over about three seconds with a still camera at nine o'clock (night: midnight). "Before" is the world without this system.

| View | Before | Clear | Night | Heaviest weather |
|---|---|---|---|---|
| Start meadow | 10.2 | 10.7 | 10.8 | 10.0 (heavy rain) |
| City | 6.3 | 7.0 | not measured | 7.3 (heavy rain) |
| Snow edge | 7.5 | 7.8 | not measured | not measured |
| Peaks | 6.5 | not measured | not measured | 5.6 (blizzard) |

Rain and snow are drawn, empty, in the first frames of the game, so that no shader is compiled when the weather turns. The same holds for the lightning.
