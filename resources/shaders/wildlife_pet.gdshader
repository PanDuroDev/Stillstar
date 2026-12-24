shader_type spatial;
// The coat of a cat, dog, or rabbit; the skeleton moves it.
render_mode specular_disabled;

#include "wildlife_light.gdshaderinc"

uniform sampler2D coat : source_color, filter_linear_mipmap_anisotropic, repeat_disable;

void fragment() {
	ALBEDO = texture(coat, UV).rgb;
	ROUGHNESS = 1.0;
}
