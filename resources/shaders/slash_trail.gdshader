shader_type spatial;
// A drawn slash: a white rim, a flat body, and streaks that break up as it fades.
// UV.x runs from the oldest edge (0) to the newest (1); UV.y from the grip to the tip.
// Painted rather than added, so it does not wash out over bright grass.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 color : source_color = vec4(0.72, 1.0, 0.1, 1.0);
uniform vec4 accent : source_color = vec4(0.45, 0.2, 1.0, 1.0);
uniform float strength : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	float streaks = fract(sin(floor(UV.y * 22.0) * 91.7) * 437.5);
	float body = smoothstep(streaks * 0.55, streaks * 0.55 + 0.25, UV.x * strength);
	float rim = smoothstep(0.84, 0.95, UV.y);
	float width = smoothstep(0.15, 0.7, UV.y);
	vec3 paint = mix(accent.rgb, color.rgb, smoothstep(0.35, 0.7, UV.y));
	ALBEDO = mix(paint, vec3(1.0), rim * 0.85) * 1.3;
	ALPHA = clamp(body * (width * 0.75 + rim) * strength, 0.0, 0.95);
}
