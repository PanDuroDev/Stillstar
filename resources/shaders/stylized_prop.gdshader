shader_type spatial;
// Painted look for the models from tools/build_blender_assets.py: rocks, bark, wood, and
// cactus. The greyscale texture and the shade painted in UV2.x pick a colour between
// two paints, worn edges in UV2.y catch the light, and up-facing surfaces can carry a cap of moss, snow, or sand.
render_mode specular_disabled;

#include "climate.gdshaderinc"

uniform sampler2D detail_texture : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 dark_color : source_color = vec3(0.35, 0.37, 0.45);
uniform vec3 light_color : source_color = vec3(0.72, 0.73, 0.76);
uniform vec3 edge_color : source_color = vec3(0.9, 0.9, 0.88);
uniform float edge_strength : hint_range(0.0, 1.0) = 0.0;
// How far tones gather into flat steps, as in a gouache painting.
uniform float tone_steps : hint_range(0.0, 1.0) = 0.0;
uniform float detail_strength : hint_range(0.0, 1.0) = 0.6;
// Repeats per metre when projected from three sides in model space; 0 uses UV.
uniform float projection_scale = 0.0;
uniform vec3 top_color : source_color = vec3(0.42, 0.62, 0.24);
uniform float top_coverage : hint_range(0.0, 1.0) = 0.0;
uniform vec3 shade_tint : source_color = vec3(0.75, 0.8, 0.95);

varying vec3 v_world_normal;
varying vec3 v_model_normal;
varying vec3 v_model_position;
varying vec3 v_world;
// Snow, wet, thirst, and thaw.
varying vec4 v_state;

void vertex() {
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_model_normal = NORMAL;
	v_model_position = VERTEX;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	Climate here = climate_at(v_world);
	v_state = vec4(here.snow, here.wet, max(here.dry, season_share.z * 0.6), here.thaw);
}

float detail_tone(vec2 uv) {
	if (projection_scale <= 0.0) {
		return texture(detail_texture, uv).r;
	}
	vec3 p = v_model_position * projection_scale;
	vec3 weight = pow(abs(v_model_normal), vec3(6.0));
	weight /= weight.x + weight.y + weight.z;
	return texture(detail_texture, p.zy).r * weight.x
		+ texture(detail_texture, p.xz).r * weight.y
		+ texture(detail_texture, p.xy).r * weight.z;
}

void fragment() {
	float detail = detail_tone(UV);
	float tone = clamp(UV2.x + (detail - 0.5) * detail_strength, 0.0, 1.0);
	float stepped = (floor(tone * 4.0) + smoothstep(0.35, 0.65, fract(tone * 4.0))) / 4.0;
	tone = mix(tone, stepped, tone_steps);
	float top = smoothstep(0.0, 0.1, v_world_normal.y - 1.0 + top_coverage + (detail - 0.5) * 0.35);
	vec3 paint = mix(dark_color, light_color, tone);
	// Strokes break the edge light up, so it never reads as an outline.
	float edge = smoothstep(0.3, 0.55, UV2.y + (detail - 0.5) * 1.1) * edge_strength;
	paint = mix(paint, edge_color, edge);
	// Moss browns where the grass does.
	vec3 cap = mix(top_color, vec3(0.52, 0.40, 0.16), v_state.z * step(top_color.b, top_color.g * 0.8));
	paint = mix(paint, cap * (0.88 + detail * 0.24), top * step(0.001, top_coverage));
	if (v_state.x > 0.01) {
		float reach = v_world_normal.y + (detail - 0.5) * 0.5 + (climate_blotch(v_world.xz * 0.7) - 0.5) * 0.35;
		paint = mix(paint, SNOW_LIT * (0.9 + detail * 0.12), smoothstep(1.28 - v_state.x, 1.40 - v_state.x, reach));
	}
	ALBEDO = soaked(paint, v_state.y * 0.8);
	if (v_state.y > 0.01) {
		float glance = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
		EMISSION = sky_mirror.rgb * glance * v_state.y * 0.3 * smoothstep(0.1, 0.7, v_world_normal.y);
	}
	ROUGHNESS = 1.0;
}

void light() {
	float lit = smoothstep(0.0, 0.25, dot(NORMAL, LIGHT)) * ATTENUATION;
	vec3 shade = LIGHT_IS_DIRECTIONAL ? shade_tint * 0.2 : vec3(0.0);
	DIFFUSE_LIGHT += mix(shade, vec3(0.8), lit) * LIGHT_COLOR / PI;
}
