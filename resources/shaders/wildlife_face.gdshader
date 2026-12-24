shader_type spatial;
// Eyes and mouth: a picture per expression in the columns and per animal in the rows.
render_mode specular_disabled, shadows_disabled;

#include "wildlife_light.gdshaderinc"

uniform sampler2D faces : source_color, filter_linear_mipmap, repeat_disable;
uniform float row_count = 5.0;
uniform float row = 0.0;
/// 0 open, 1 shut, 2 smiling.
instance uniform float expression = 0.0;

void fragment() {
	float column = UV2.x > 0.5 ? 3.0 : floor(expression + 0.5);
	vec4 paint = texture(faces, vec2((clamp(UV.x, 0.02, 0.98) + column) / 4.0, (clamp(UV.y, 0.02, 0.98) + row) / row_count));
	if (paint.a < 0.45) {
		discard;
	}
	ALBEDO = paint.rgb;
	ROUGHNESS = 1.0;
}
