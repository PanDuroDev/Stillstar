shader_type spatial;
// The ink line of Birds: an inverted hull that moves with the paint.
render_mode unshaded, cull_front, shadows_disabled;

#define BIRD
#include "wildlife.gdshaderinc"

uniform vec3 outline_color : source_color = vec3(0.24, 0.15, 0.17);
uniform float width_per_metre = 0.0009;

void vertex() {
	move_bird(VERTEX, NORMAL, UV2, INSTANCE_CUSTOM);
	VERTEX = thicken(VERTEX, NORMAL, MODELVIEW_MATRIX, width_per_metre);
}

void fragment() {
	ALBEDO = outline_color;
}
