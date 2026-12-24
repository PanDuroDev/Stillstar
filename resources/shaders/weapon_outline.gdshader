shader_type spatial;
// The hull of anime_outline.gdshader, which waits for the weapon to form.
render_mode unshaded, cull_front, shadows_disabled;

uniform vec3 outline_color : source_color = vec3(0.05, 0.03, 0.08);
uniform float width_per_metre = 0.0007;
instance uniform vec4 formed : instance_index(1) = vec4(0.0, 0.0, 0.0, 100000.0);

varying vec3 v_world;
varying vec3 v_local;

#include "weapon_forming.gdshaderinc"

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_local = VERTEX;
	float view_distance = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	VERTEX += NORMAL * clamp(view_distance * width_per_metre, 0.0008, 0.008);
}

void fragment() {
	if (forming_edge(v_world, v_local, formed) < 0.1) {
		discard;
	}
	ALBEDO = outline_color;
}
