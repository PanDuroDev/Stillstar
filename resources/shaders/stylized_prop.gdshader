shader_type spatial;
// Painted look for rocks and bark: the source texture only drives a two-colour
// palette, and up-facing surfaces can carry a moss or grass cap.
render_mode specular_disabled;

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 dark_color : source_color = vec3(0.35, 0.37, 0.45);
uniform vec3 light_color : source_color = vec3(0.72, 0.73, 0.76);
// Linear luminance of the source texture that maps to the two palette ends.
uniform vec2 luminance_range = vec2(0.02, 0.18);
// Higher values smooth away photographic detail.
uniform float detail_blur : hint_range(0.0, 6.0) = 2.5;
uniform vec3 top_color : source_color = vec3(0.42, 0.62, 0.24);
uniform float top_coverage : hint_range(0.0, 1.0) = 0.0;
uniform vec3 shade_tint : source_color = vec3(0.75, 0.8, 0.95);

varying vec3 v_world_normal;

void vertex() {
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float tone = dot(texture(albedo_texture, UV, detail_blur).rgb, vec3(0.2126, 0.7152, 0.0722));
	tone = smoothstep(luminance_range.x, luminance_range.y, tone);
	vec3 color = mix(dark_color, light_color, tone);
	float top = smoothstep(0.0, 0.12, v_world_normal.y - 1.0 + top_coverage + (tone - 0.5) * 0.25);
	ALBEDO = mix(color, top_color, top * step(0.001, top_coverage));
	ROUGHNESS = 1.0;
}

void light() {
	float lit = smoothstep(0.0, 0.25, dot(NORMAL, LIGHT)) * ATTENUATION;
	vec3 shade = LIGHT_IS_DIRECTIONAL ? shade_tint * 0.2 : vec3(0.0);
	DIFFUSE_LIGHT += mix(shade, vec3(0.8), lit) * LIGHT_COLOR / PI;
}
