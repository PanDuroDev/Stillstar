shader_type spatial;
// Light that bursts out of the ground in torn vertical streaks, on an open cylinder.
render_mode unshaded, cull_disabled, blend_add, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 color : source_color = vec4(0.72, 1.0, 0.1, 1.0);
uniform float progress = 0.0;

float hash(float p) {
	return fract(sin(p * 73.13) * 43758.5453);
}

void vertex() {
	VERTEX.xz *= 0.55 + progress * 0.9;
}

void fragment() {
	float lane = floor(UV.x * 34.0);
	float across = abs(fract(UV.x * 34.0) - 0.5) * 2.0;
	float tall = hash(lane) * (0.35 + 0.65 * sin(min(progress * 2.4, 1.0) * PI * 0.5));
	float up = 1.0 - UV.y;
	float streak = smoothstep(1.0, 0.3, across + up / max(tall, 0.01) * 0.8) * step(up, tall);
	float base = smoothstep(0.22, 0.0, up) * 0.55;
	ALBEDO = mix(color.rgb, vec3(1.0), clamp(1.0 - up * 2.5, 0.0, 1.0) * 0.6) * 1.5;
	ALPHA = clamp(streak + base, 0.0, 1.0) * (1.0 - smoothstep(0.35, 1.0, progress));
}
