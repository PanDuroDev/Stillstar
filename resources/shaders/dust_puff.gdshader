shader_type spatial;
// A drawn puff of dust: a lumpy disc in two flat tones that is eaten away as it thins.
// The particle's colour gives the tone, and its alpha how much is left. DustRecipe sets the
// uniforms for each kind of ground; without lumps it is a plain flake or grain.
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never, shadows_disabled;

/// The darker tone as a share of the particle's colour.
// The light of the hour, from SkyLight.
global uniform vec4 sky_tint;

uniform vec4 shade = vec4(0.8, 0.8, 0.8, 1.0);
uniform vec2 stretch = vec2(1.0);
uniform float opacity : hint_range(0.0, 1.0) = 0.85;
uniform float lumps : hint_range(0.0, 1.0) = 1.0;

varying float kind;
varying vec3 paint;

void vertex() {
	kind = float(INSTANCE_ID);
	// Particle colours are chosen by eye, so they arrive in sRGB.
	paint = pow(COLOR.rgb, vec3(2.2));
	float size = length(MODEL_MATRIX[0].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		INV_VIEW_MATRIX[0] * size * stretch.x, INV_VIEW_MATRIX[1] * size * stretch.y,
		INV_VIEW_MATRIX[2] * size, MODEL_MATRIX[3]
	);
}

void fragment() {
	vec2 at = UV * 2.0 - 1.0;
	float turn = atan(at.y, at.x);
	// Round bulges of two sizes, as on a drawn cloud.
	float bulges = 0.15 * abs(sin(turn * 2.5 + kind * 1.7)) + 0.07 * abs(sin(turn * 4.0 - kind * 2.3));
	float edge = 0.78 + (bulges - 0.06) * lumps;
	float d = length(at) / edge;
	float hole = mix(1.0, length(at - vec2(0.25, 0.3)) / edge, lumps);
	float left = COLOR.a;
	float shape = smoothstep(1.0, 0.94, d) * smoothstep(1.0 - left, 1.04 - left, hole + 0.02);
	// The light comes from above, so the shade is a crescent along the lower edge.
	float lit = 1.0 - smoothstep(0.74, 0.82, length(at - vec2(-0.12, -0.3)) / edge);
	// A thin line of its own darker colour holds it together before ground of the same colour.
	float rim = smoothstep(0.85, 0.89, d) * lumps;
	vec3 body = paint * mix(pow(shade.rgb, vec3(2.2)), vec3(1.0), lit) * mix(1.0, 0.5, rim);
	ALBEDO = body * sky_tint.rgb;
	ALPHA = shape * min(left * 2.0, 1.0) * opacity;
}
