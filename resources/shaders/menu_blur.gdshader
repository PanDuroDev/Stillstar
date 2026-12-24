shader_type canvas_item;
render_mode unshaded;
// The world below the ink of an open page: soft and darker, so that the words are read first
// and the place is still felt. It ends exactly at the great cut; the other side stays clear.
// Small copies of the picture do most of the work; a spiral of samples hides their squares.

uniform sampler2D screen : hint_screen_texture, repeat_disable, filter_linear_mipmap;
/// 0 is the clear world, 1 the whole effect.
uniform float amount : hint_range(0.0, 1.0) = 0.0;
/// Where the cut crosses the middle of the height, as a share of the width.
uniform float edge = 0.5;
/// How far the cut leans over the whole height, as a share of the width.
uniform float lean = 0.15;
/// Reach of the blur as a share of the picture's height.
uniform float reach = 0.03;
uniform float darkness : hint_range(0.0, 1.0) = 0.3;

const int SAMPLES = 20;
const float GOLDEN = 2.39996;

void fragment() {
	if (UV.x > edge + (0.5 - UV.y) * lean) {
		discard;
	}
	float pixels = reach / SCREEN_PIXEL_SIZE.y * amount;
	// Each sample covers the gap to the next one.
	float level = max(log2(pixels * 0.42), 0.0);
	vec3 sum = vec3(0.0);
	float weight = 0.0;
	for (int i = 0; i < SAMPLES; i++) {
		float share = sqrt((float(i) + 0.5) / float(SAMPLES));
		vec2 way = vec2(cos(float(i) * GOLDEN), sin(float(i) * GOLDEN)) * share * pixels;
		float part = exp(-share * share * 1.6);
		sum += textureLod(screen, SCREEN_UV + way * SCREEN_PIXEL_SIZE, level).rgb * part;
		weight += part;
	}
	COLOR = vec4(sum / weight * (1.0 - darkness * amount), 1.0);
}
