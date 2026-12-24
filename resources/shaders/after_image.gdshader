shader_type spatial;
// A copy of the character left behind by a dodge: a flat silhouette with a bright rim on one
// side. It wears away from the feet up, so it never hides what comes behind it for long.
render_mode unshaded, cull_back, blend_mix, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 base : source_color = vec4(0.62, 0.42, 1.0, 1.0);
uniform vec4 core : source_color = vec4(1.0);
uniform float fade : hint_range(0.0, 1.0) = 1.0;
uniform sampler2D wear_map : repeat_enable, filter_linear_mipmap;

varying vec3 v_world;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = step(facing, 0.42);
	float fibre = texture(wear_map, vec2(v_world.x + v_world.z, v_world.y * 1.4) * 0.45).r;
	if (fibre > fade * 1.5) {
		discard;
	}
	ALBEDO = mix(base.rgb, core.rgb, rim * 0.8);
	ALPHA = mix(0.22, 0.75, rim) * min(fade * 2.0, 1.0);
}
