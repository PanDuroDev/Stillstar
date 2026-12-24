shader_type spatial;
// A drawn puff of dust: a lumpy disc in two flat tones that is eaten away as it thins.
// The particle's colour gives the tone, and its alpha how much is left.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled;

varying float kind;

void vertex() {
	kind = float(INSTANCE_ID);
	float size = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		INV_VIEW_MATRIX[0] * size, INV_VIEW_MATRIX[1] * size, INV_VIEW_MATRIX[2] * size, MODEL_MATRIX[3]
	);
}

void fragment() {
	vec2 at = UV * 2.0 - 1.0;
	float turn = atan(at.y, at.x);
	float lumps = 0.78 + 0.1 * sin(turn * 5.0 + kind * 1.7) + 0.06 * sin(turn * 9.0 - kind);
	float d = length(at) / lumps;
	float hole = length(at - vec2(0.25, 0.3)) / lumps;
	float shape = smoothstep(1.0, 0.94, d) * smoothstep(1.0 - COLOR.a, 1.04 - COLOR.a, hole + 0.02);
	ALBEDO = COLOR.rgb * mix(0.8, 1.0, step(at.y, 0.1 - at.x * 0.4));
	ALPHA = shape * min(COLOR.a * 2.0, 0.85);
}
