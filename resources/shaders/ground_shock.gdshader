shader_type spatial;
// A blow on the ground: glowing cracks that shoot out from the middle and a ring that
// outruns them. The sheet lies flat, and its depth is pulled forward so grass cannot hide it.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 color : source_color = vec4(0.72, 1.0, 0.1, 1.0);
uniform vec4 accent : source_color = vec4(0.45, 0.2, 1.0, 1.0);
/// 0 to 1 over the whole effect.
uniform float progress = 0.0;
uniform float seed = 0.0;
uniform float cracks = 1.0;

float hash(float p) {
	return fract(sin(p * 91.345 + seed) * 47453.5453);
}

void vertex() {
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	POSITION = PROJECTION_MATRIX * view;
	float away = length(view.xyz);
	vec4 near = PROJECTION_MATRIX * vec4(view.xyz * (1.0 - 0.7 / max(away, 1.5)), 1.0);
	POSITION.z = near.z / near.w * POSITION.w;
}

void fragment() {
	vec2 at = UV * 2.0 - 1.0;
	float d = length(at);
	float turn = atan(at.y, at.x) / TAU + 0.5;
	float out_fast = 1.0 - pow(1.0 - clamp(progress * 2.2, 0.0, 1.0), 3.0);
	float ring_width = mix(0.2, 0.03, out_fast);
	float ragged = (hash(floor(turn * 40.0)) - 0.5) * 0.05;
	float ring = smoothstep(ring_width, 0.0, abs(d + ragged - out_fast * 0.92));
	ring *= 1.0 - smoothstep(0.25, 0.6, progress);

	float lanes = 13.0;
	float lane = floor(turn * lanes);
	float reach = (0.45 + 0.5 * hash(lane + 3.0)) * out_fast;
	float bend = (hash(floor(d * 9.0) + lane * 7.0) - 0.5) * 0.5;
	float next_bend = (hash(floor(d * 9.0) + 1.0 + lane * 7.0) - 0.5) * 0.5;
	float line = abs(fract(turn * lanes) - 0.5 - mix(bend, next_bend, fract(d * 9.0)) * 0.8);
	float thick = 0.034 * (1.0 - d / max(reach, 0.01)) / max(d, 0.06);
	float crack = smoothstep(thick, thick * 0.5, line) * step(d, reach) * cracks;
	crack *= 1.0 - smoothstep(0.45, 1.0, progress);

	float bloom = smoothstep(0.45, 0.0, d) * (1.0 - smoothstep(0.0, 0.3, progress)) * 0.8;
	float white = max(1.0 - progress * 3.0, 0.0);
	ALBEDO = mix(mix(accent.rgb, color.rgb, clamp(ring + 1.0 - d, 0.0, 1.0)), vec3(1.0), white) * 1.4;
	ALPHA = clamp(max(max(ring, crack), bloom), 0.0, 1.0) * smoothstep(1.0, 0.94, d);
}
