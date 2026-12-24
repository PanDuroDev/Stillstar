shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled, depth_draw_never;
// Water that falls from a floating land and never reaches the ground: a sheet at the rim, then
// torn strands, then a veil that the wind carries off. The mesh comes from scripts/world/sky_land.gd:
// UV.x is in metres around the water, UV2.x the share of the way down, UV2.y seconds since the lip.

#include "falling_water.gdshaderinc"

global uniform vec4 sky_tint;
global uniform vec4 weather_now;

void vertex() {
	float down = UV2.x;
	VERTEX += NORMAL * (fall_lump(UV.x, UV2.y, TIME) - 0.5) * mix(0.25, 1.6, down);
	// The wind takes hold of it the further it falls.
	float gust = sin(TIME * 0.7 - UV2.y * 1.1) + 0.5 * sin(TIME * 1.7 - UV2.y * 2.3);
	VERTEX.xz += vec2(0.6, 1.0) * gust * down * down * (0.7 + weather_now.z * 2.0);
}

void fragment() {
	float down = UV2.x;
	float away = smoothstep(120.0, 420.0, length(VERTEX));
	// From afar single strands would only flicker.
	float streaks = mix(fall_streaks(UV.x, UV2.y, TIME), 0.56, away * 0.8);
	float facing = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float body = smoothstep(0.05, 0.55, facing + (streaks - 0.5) * 0.7);
	float torn = mix(-0.35, 0.74, smoothstep(0.12, 0.95, down));
	float strands_left = smoothstep(torn, torn + mix(0.12, 0.42, down), streaks);
	ALBEDO = mix(fall_color(streaks + 0.05), fall_foam_color, smoothstep(0.15, 0.6, down) * 0.75) * sky_tint.rgb;
	ALPHA = body * strands_left * mix(0.95, 0.5, down) * (1.0 - smoothstep(0.7, 1.0, down));
}
