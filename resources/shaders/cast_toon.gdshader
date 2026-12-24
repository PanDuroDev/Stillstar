shader_type spatial;
// Cel shading for the cast. Shade is the paint's own colour, deeper and shifted towards the
// ambient tint, never plain gray, and a warm line runs where light turns into shade.
// Vertex colour: r moves the border of the shade (0 always shade, 0.5 as lit, 1 always light),
// g shows the paint without light, b is the outline's width.
render_mode cull_disabled, specular_disabled;

// Metres that the point moves out before it looks up shadows: hair then casts no noise on the face.
uniform float shadow_push = 0.03;
uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 shade_color : source_color = vec3(0.72, 0.68, 0.86);
/// Colour of the border between light and shade.
uniform vec3 border_color : source_color = vec3(1.0, 0.8, 0.75);
uniform float border_width : hint_range(0.0, 0.5) = 0.08;
uniform float softness : hint_range(0.0, 0.5) = 0.025;
uniform float light_strength : hint_range(0.0, 2.0) = 0.62;
uniform float shade_strength : hint_range(0.0, 1.0) = 0.34;
uniform float ambient_strength : hint_range(0.0, 1.0) = 0.55;
/// How much richer the paint's own colour gets in the shade.
uniform float shade_richness : hint_range(0.0, 1.0) = 0.35;
uniform float rim_strength : hint_range(0.0, 1.0) = 0.25;

varying vec3 marks;

void vertex() {
	marks = COLOR.rgb;
}

void fragment() {
	LIGHT_VERTEX = VERTEX + NORMAL * shadow_push;
	vec3 paint = texture(albedo_texture, UV).rgb;
	ALBEDO = paint * (1.0 - marks.g * 0.75);
	EMISSION = paint * marks.g * 0.62;
	ROUGHNESS = 1.0;
	AO = ambient_strength;
	AO_LIGHT_AFFECT = 0.0;
}

void light() {
	float turned = dot(NORMAL, LIGHT) + (marks.r - 0.5) * 2.0;
	// Cast shadows fade out towards the border, where the shadow map would only draw noise.
	float lit = smoothstep(-softness, softness, turned) * mix(1.0, smoothstep(0.42, 0.58, ATTENUATION), smoothstep(0.05, 0.2, turned));
	if (LIGHT_IS_DIRECTIONAL) {
		float gray = dot(ALBEDO, vec3(0.3, 0.55, 0.15));
		vec3 rich = max(mix(vec3(gray), ALBEDO, 1.0 + shade_richness), vec3(0.0)) / max(ALBEDO, vec3(0.004));
		vec3 shade = shade_color * min(rich, vec3(1.6)) * shade_strength;
		vec3 light = mix(border_color, vec3(1.0), smoothstep(softness, softness + border_width, turned)) * light_strength;
		// A bright edge on the side of the sun.
		float edge = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		light *= 1.0 + rim_strength * smoothstep(0.68, 0.74, edge) * step(0.2, turned);
		DIFFUSE_LIGHT += mix(shade, light, lit) * LIGHT_COLOR / PI;
	} else {
		DIFFUSE_LIGHT += light_strength * lit * LIGHT_COLOR / PI;
	}
}
