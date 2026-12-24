shader_type spatial;
// Land beyond the end of the world. It is only ever seen from far away, so slope, height, and the
// climate of the nearest walkable ground choose its colours. Colours match the main terrain.
render_mode diffuse_burley, specular_disabled;

#include "res://resources/shaders/climate.gdshaderinc"

const vec3 MEADOW = vec3(0.235, 0.46, 0.115);
const vec3 WOODS = vec3(0.085, 0.25, 0.115);
const vec3 STONE = vec3(0.235, 0.275, 0.42);
const vec3 STONE_LIT = vec3(0.40, 0.44, 0.56);
const vec3 RED_STONE = vec3(0.50, 0.21, 0.135);
const vec3 DUNE = vec3(0.83, 0.64, 0.41);
const vec3 BEACH = vec3(0.78, 0.68, 0.47);
const float SEA_LEVEL = -6.0;

varying vec3 v_world;
varying vec3 v_up;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_up = NORMAL;
}

void fragment() {
	Climate here = climate_at(v_world);
	float blotch = climate_blotch(v_world.xz * 0.028) * 0.6 + climate_blotch(v_world.xz * 0.009 + 4.0) * 0.4;
	float level = normalize(v_up).y;
	// The climate map ends with the world; farther out the desert gives way to green land.
	float away = max(max(abs(v_world.x), abs(v_world.z)) - 2048.0, 0.0);
	float desert = here.desert * (1.0 - smoothstep(500.0, 1500.0, away + blotch * 500.0));
	float dry = here.dry * (1.0 - smoothstep(500.0, 1500.0, away));
	vec3 green = mix(MEADOW, WOODS, smoothstep(0.42, 0.58, blotch));
	float faded = max(max(dry * 0.9, season_share.z * 0.6), season_share.w * 0.68);
	green = mix(green, mix(vec3(0.42, 0.30, 0.10), vec3(0.34, 0.30, 0.22), season_share.w), faded);
	vec3 paint = mix(green, DUNE, desert);
	paint = mix(BEACH, paint, smoothstep(SEA_LEVEL + 1.5, SEA_LEVEL + 5.0 + blotch * 3.0, v_world.y));
	vec3 stone = mix(mix(STONE, STONE_LIT, smoothstep(0.3, 0.7, climate_blotch(v_world.xy * vec2(0.03, 0.12) + v_world.z * 0.02))), RED_STONE, desert);
	paint = mix(stone, paint, smoothstep(0.68, 0.84, level + (blotch - 0.5) * 0.1));
	float high = smoothstep(92.0, 126.0, v_world.y + blotch * 24.0) * (1.0 - desert);
	float cover = max(high, smoothstep(blotch * 0.62 + 0.24, blotch * 0.62 + 0.36, here.snow)) * smoothstep(0.55, 0.74, level);
	paint = mix(paint, SNOW_LIT, cover * step(SEA_LEVEL, v_world.y));
	ALBEDO = paint;
	ROUGHNESS = 1.0;
}
