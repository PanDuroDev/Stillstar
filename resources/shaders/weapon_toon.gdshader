shader_type spatial;
// Cel shading for vertex-coloured weapons and machines, with a light band that crosses
// them when they appear and a flat tint when they are struck.
render_mode cull_disabled, specular_disabled;

uniform float glow : hint_range(0.0, 6.0) = 0.0;
uniform float shade_strength : hint_range(0.0, 1.0) = 0.42;
uniform float light_strength : hint_range(0.0, 1.5) = 0.62;
uniform vec4 tint : source_color = vec4(1.0);
instance uniform vec4 flash : source_color, instance_index(0) = vec4(1.0, 1.0, 1.0, 0.0);
/// The grip in world space, and how many metres around it exist while a weapon forms.
instance uniform vec4 formed : instance_index(1) = vec4(0.0, 0.0, 0.0, 100000.0);

varying vec3 v_world;
varying vec3 v_local;

#include "weapon_forming.gdshaderinc"

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_local = VERTEX;
}

void fragment() {
	vec3 base = COLOR.rgb * tint.rgb;
	ALBEDO = mix(base, flash.rgb, flash.a);
	EMISSION = base * glow + flash.rgb * flash.a * 1.5;
	ROUGHNESS = 1.0;
	float edge = forming_edge(v_world, v_local, formed);
	if (edge < 0.0) {
		discard;
	}
	// The newest part is still light: white at the very edge, then lime.
	vec3 heat = mix(vec3(0.72, 1.0, 0.1), vec3(1.0), smoothstep(0.1, 0.03, edge));
	float fresh = smoothstep(0.22, 0.12, edge);
	ALBEDO = mix(ALBEDO, heat, fresh);
	EMISSION = mix(EMISSION, heat * 1.6, fresh);
}

void light() {
	float lit = smoothstep(0.0, 0.08, dot(NORMAL, LIGHT)) * ATTENUATION;
	float shade = LIGHT_IS_DIRECTIONAL ? shade_strength : 0.0;
	DIFFUSE_LIGHT += mix(shade, light_strength, lit) * LIGHT_COLOR / PI;
}
