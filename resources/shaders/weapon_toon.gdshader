shader_type spatial;
// Cel shading for vertex-coloured weapons and machines, with a light band that crosses
// them when they appear and a flat tint when they are struck.
render_mode cull_disabled, specular_disabled;

uniform float glow : hint_range(0.0, 6.0) = 0.0;
uniform float shade_strength : hint_range(0.0, 1.0) = 0.42;
uniform float light_strength : hint_range(0.0, 1.5) = 0.62;
uniform vec4 tint : source_color = vec4(1.0);
instance uniform vec4 flash : source_color = vec4(1.0, 1.0, 1.0, 0.0);

void fragment() {
	vec3 base = COLOR.rgb * tint.rgb;
	ALBEDO = mix(base, flash.rgb, flash.a);
	EMISSION = base * glow + flash.rgb * flash.a * 1.5;
	ROUGHNESS = 1.0;
}

void light() {
	float lit = smoothstep(0.0, 0.08, dot(NORMAL, LIGHT)) * ATTENUATION;
	float shade = LIGHT_IS_DIRECTIONAL ? shade_strength : 0.0;
	DIFFUSE_LIGHT += mix(shade, light_strength, lit) * LIGHT_COLOR / PI;
}
