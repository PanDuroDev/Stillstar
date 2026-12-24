shader_type spatial;
// Birds with flat paint: a coat from a row of coats, and two tones of light.
render_mode specular_disabled;

#define BIRD
#include "wildlife.gdshaderinc"
#include "wildlife_light.gdshaderinc"

uniform sampler2D coats : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float coat_count = 1.0;

void vertex() {
	move_bird(VERTEX, NORMAL, UV2, INSTANCE_CUSTOM);
	// The instance colour carries the coat's number.
	UV.x = (UV.x + floor(COLOR.r * 8.0 + 0.5)) / coat_count;
}

void fragment() {
	ALBEDO = texture(coats, UV).rgb;
	ROUGHNESS = 1.0;
}
