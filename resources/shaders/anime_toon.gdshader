shader_type spatial;
// Two-tone cel shading: the sun either lights a surface or leaves it in a tinted shade.
render_mode cull_disabled, specular_disabled;

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D highlight_texture : source_color, hint_default_black, filter_linear_mipmap;
uniform vec3 highlight_color : source_color = vec3(0.0);
uniform vec3 shade_color : source_color = vec3(0.8);
uniform float light_strength : hint_range(0.0, 1.0) = 0.62;
uniform float shade_strength : hint_range(0.0, 1.0) = 0.3;

void fragment() {
	// Deepens pastel textures that the tone mapper would wash out; white stays white.
	ALBEDO = pow(texture(albedo_texture, UV).rgb, vec3(1.4)) + texture(highlight_texture, UV).rgb * highlight_color;
	ROUGHNESS = 1.0;
}

void light() {
	float lit = smoothstep(0.0, 0.1, dot(NORMAL, LIGHT)) * ATTENUATION;
	vec3 shade = LIGHT_IS_DIRECTIONAL ? shade_color * shade_strength : vec3(0.0);
	DIFFUSE_LIGHT += mix(shade, vec3(light_strength), lit) * LIGHT_COLOR / PI;
}
