// What the climate, the season, and the weather do to a place. Everything that stands in the
// open reads the same field through this file, so that grass, trees, rocks, and ground change
// together. The numbers come from scripts/world/biome_weather.gd and sky_light.gd.

// Snowy land, desert, nearness of water, and nearness of the sea; see climate_field.gd.
global uniform sampler2D climate_map : filter_linear, repeat_disable;
// Colours of the district: crowns of trees, and ground with its flowers, linear, with their
// strength in alpha. See tools/plant_world.py.
global uniform sampler2D crown_map : filter_linear, repeat_disable;
global uniform sampler2D field_map : filter_linear, repeat_disable;
// Wet ground and fresh snow in the temperate land, the snowfields, the desert, and the coast.
global uniform vec4 climate_wet;
global uniform vec4 climate_fresh_snow;
// Spring blossom, high summer, autumn colour, and winter.
global uniform vec4 season_share;
// At the camera: rain, snowfall, wind, and night.
global uniform vec4 weather_now;
// The light on things that no lamp lights, and the colour of the sky low down, both linear.
global uniform vec4 sky_tint;
global uniform vec4 sky_mirror;

const vec2 CLIMATE_ORIGIN = vec2(-2048.0);
const float CLIMATE_SIZE = 4096.0;

struct Climate {
	float dry;    // Thirst: grass turns to straw near the desert.
	float snow;   // How much of the open ground lies under snow that no one painted there.
	float thaw;   // Summer opens the edge of the painted snow.
	float wet;    // Rain on the ground.
	float cold;   // The snowfields themselves.
	float desert; // The desert itself.
};

vec4 climate_field(vec2 place) {
	return textureLod(climate_map, (place - CLIMATE_ORIGIN) / CLIMATE_SIZE, 0.0);
}

// A district's colour at a place, already linear.
vec4 district_tint(sampler2D map, vec2 place) {
	vec4 tint = textureLod(map, (place - CLIMATE_ORIGIN) / CLIMATE_SIZE, 0.0);
	return vec4(tint.rgb * tint.rgb * (tint.rgb * 0.3 + 0.7), tint.a);
}

Climate climate_at(vec3 place) {
	vec4 field = climate_field(place.xz);
	float desert = field.g * (1.0 - field.r);
	float coast = field.a * (1.0 - field.r - desert);
	vec4 share = vec4(1.0 - field.r - desert - coast, field.r, desert, coast);
	Climate here;
	here.cold = field.r;
	here.desert = desert;
	// Water keeps the land green for a while.
	here.dry = smoothstep(0.015, 0.55, field.g) * (1.0 - 0.7 * field.b);
	here.dry = max(here.dry, season_share.y * 0.12 * (1.0 - field.b) * (1.0 - field.r));
	float high = smoothstep(16.0, 60.0, place.y);
	float warm_land = share.x + share.w * 0.8;
	// Frost reaches down from the snowfields all year, and further in winter.
	float frost = smoothstep(0.01, 0.42, field.r) * (0.66 - 0.5 * season_share.y);
	float winter = season_share.w * (0.62 + 0.3 * high + 0.6 * smoothstep(0.0, 0.3, field.r)) * (1.0 - smoothstep(0.0, 0.5, field.g));
	here.snow = clamp(max(max(frost, winter * (warm_land + share.y)), dot(climate_fresh_snow, share)), 0.0, 1.0);
	here.thaw = season_share.y * (1.0 - smoothstep(0.75, 1.0, field.r)) * (1.0 - smoothstep(55.0, 95.0, place.y)) * (1.0 - clamp(dot(climate_fresh_snow, share) * 1.5, 0.0, 1.0));
	here.wet = clamp(dot(climate_wet, share), 0.0, 1.0);
	return here;
}

// Soft blotches, 0 to 1, for edges of snow and puddles.
float climate_blotch(vec2 p) {
	float a = sin(p.x * 0.83 + sin(p.y * 0.61) * 1.7) * sin(p.y * 0.91 + sin(p.x * 0.47) * 1.9);
	float b = sin(p.x * 2.9 + sin(p.y * 2.3) * 1.3) * sin(p.y * 3.1 + sin(p.x * 1.9) * 1.6);
	return clamp(0.5 + a * 0.32 + b * 0.18, 0.0, 1.0);
}

const vec3 SNOW_LIT = vec3(0.86, 0.93, 1.0);

// Water in a porous surface darkens it and deepens its colour.
vec3 soaked(vec3 paint, float wet) {
	vec3 deep = paint * paint * 0.45 + paint * 0.42;
	return mix(paint, deep, wet * 0.85);
}

vec2 rain_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.xx + q.yz) * q.zy);
}

// Rings that raindrops draw on water: 1 on a ring's crest. Each cell has its own drops.
float rain_rings(vec2 place, float time, float rain) {
	float rings = 0.0;
	for (int layer = 0; layer < 2; layer++) {
		vec2 p = place * (layer == 0 ? 1.15 : 1.9) + float(layer) * 17.3;
		vec2 cell = floor(p);
		vec2 chance = rain_hash(cell);
		float beat = time * 1.15 + chance.x * 9.0;
		vec2 spot = rain_hash(cell + floor(beat) * 7.13) * 0.4 + 0.3;
		float age = fract(beat);
		float away = length(fract(p) - spot);
		float ring = 1.0 - smoothstep(0.0, 0.035, abs(away - age * 0.3));
		ring = max(ring, 0.6 * (1.0 - smoothstep(0.0, 0.03, abs(away - age * 0.17))));
		rings = max(rings, ring * (1.0 - age) * step(rain_hash(cell + floor(beat) * 3.7).y, rain));
	}
	return rings;
}
