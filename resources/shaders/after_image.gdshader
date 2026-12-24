shader_type spatial;
// A copy of the character left behind by a dodge: a bright outline around a thin body.
render_mode unshaded, cull_back, blend_mix, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 color : source_color = vec4(0.55, 0.3, 1.0, 1.0);
uniform float fade : hint_range(0.0, 1.0) = 1.0;

void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 1.4);
	ALBEDO = mix(color.rgb, vec3(1.0), rim * 0.55) * 1.3;
	ALPHA = clamp(0.4 + rim, 0.0, 1.0) * min(fade * 1.4, 1.0) * 0.85;
}
