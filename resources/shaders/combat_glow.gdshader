shader_type spatial;
// A flat, bright shape for flashes, sparks, tracers, and rings. Painted rather than added, so
// it does not wash out over bright grass.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled, fog_disabled;

// 0 disc, 1 four-point star, 2 ring, 3 streak along UV.y.
uniform int shape = 0;
uniform vec4 color : source_color = vec4(1.0);
uniform bool billboard = true;
instance uniform float fade = 1.0;

void vertex() {
	if (billboard) {
		mat4 facing = mat4(
			INV_VIEW_MATRIX[0] * length(MODEL_MATRIX[0]), INV_VIEW_MATRIX[1] * length(MODEL_MATRIX[1]),
			INV_VIEW_MATRIX[2] * length(MODEL_MATRIX[2]), MODEL_MATRIX[3]
		);
		MODELVIEW_MATRIX = VIEW_MATRIX * facing;
	}
}

void fragment() {
	vec2 at = abs(UV * 2.0 - 1.0);
	float d = length(at);
	float mask;
	if (shape == 0) {
		mask = smoothstep(1.0, 0.0, d);
	} else if (shape == 1) {
		// Astroid: thin arms and a small bright heart.
		mask = smoothstep(1.0, 0.6, pow(at.x, 0.5) + pow(at.y, 0.5));
	} else if (shape == 2) {
		mask = smoothstep(0.72, 0.86, d) * smoothstep(1.0, 0.92, d);
	} else {
		mask = smoothstep(1.0, 0.1, at.x) * smoothstep(1.0, 0.7, at.y);
	}
	ALBEDO = mix(color.rgb, vec3(1.0), mask * mask * 0.8) * 1.4;
	ALPHA = mask * color.a * fade;
}
