shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, specular_disabled;
// Shared foliage shader: wind sway, painted colour palettes, colour patches
// across the meadow, and soft two-tone lighting. Used by the procedural grass and tree leaves and by the
// Poly Haven grass, fern, flower, and shrub models.

group_uniforms surface;
uniform bool use_albedo_texture = false;
uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 albedo_tint : source_color = vec4(1.0);
// Repaints the texture by its luminance, so photographic plants match the style.
uniform float palette_strength : hint_range(0.0, 1.0) = 0.0;
uniform vec3 palette_dark : source_color = vec3(0.16, 0.38, 0.22);
uniform vec3 palette_light : source_color = vec3(0.62, 0.80, 0.30);
uniform vec2 palette_range = vec2(0.02, 0.30);
// Darkens the lower part of a plant or crown, up to the sway height.
uniform float height_shade : hint_range(0.0, 1.0) = 0.0;
// Procedural grass stores 0 at the root and 1 at the tip in COLOR.r.
uniform bool use_vertex_gradient = false;
uniform vec4 root_color : source_color = vec4(0.42, 0.64, 0.31, 1.0);
uniform vec4 tip_color : source_color = vec4(0.66, 0.80, 0.42, 1.0);
// Blender trees store a painted shade, 0 dark to 1 light, in UV2.x.
uniform bool use_painted_shade = false;
uniform bool use_normal_texture = false;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic;
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.35;
uniform vec3 shade_tint : source_color = vec3(0.60, 0.74, 0.88);
// Keep authored normals on back faces, so crowns and grass shade as one volume.
uniform bool volume_normals = true;
uniform float color_variation : hint_range(0.0, 0.5) = 0.12;

group_uniforms wind;
// Sway amplitude in metres at the reference height.
uniform float wind_strength = 0.12;
uniform float wind_speed = 1.3;
uniform vec2 wind_direction = vec2(0.8, 0.6);
// Height in model space where the sway reaches full strength.
uniform float sway_height = 1.0;
// Leaves flutter faster and smaller on top of the main sway.
uniform float flutter = 0.0;

varying float v_tip;
varying float v_height;
varying vec3 v_instance_tint;

float patch_noise(vec2 p) {
	return sin(p.x * 0.11 + sin(p.y * 0.07) * 2.0) * sin(p.y * 0.13 + sin(p.x * 0.05) * 2.0);
}

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float phase = hash12(origin.xz) * 6.2831;
	float height_factor = clamp(VERTEX.y / max(sway_height, 0.001), 0.0, 1.5);
	height_factor *= height_factor;
	vec3 world_vertex = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float gust = sin(TIME * wind_speed * 0.37 + dot(origin.xz, vec2(0.031, 0.027))) * 0.5 + 0.5;
	float sway = sin(TIME * wind_speed + phase + dot(world_vertex.xz, wind_direction) * 0.35);
	vec2 dir = normalize(wind_direction);
	vec3 offset = vec3(dir.x, 0.0, dir.y) * (sway * 0.6 + 0.4) * wind_strength * (0.5 + gust) * height_factor;
	offset += vec3(
		sin(TIME * 7.3 + world_vertex.x * 3.1 + phase),
		sin(TIME * 6.1 + world_vertex.z * 2.7) * 0.5,
		cos(TIME * 6.7 + world_vertex.y * 3.3 + phase)
	) * flutter * height_factor;
	// Convert the world-space offset back into model space.
	VERTEX += (inverse(MODEL_MATRIX) * vec4(offset, 0.0)).xyz;
	v_tip = COLOR.r;
	v_height = clamp(VERTEX.y / max(sway_height, 0.001), 0.0, 1.0);
	float tint = (hash12(origin.xz * 1.7) - 0.5) * 0.5 + patch_noise(origin.xz) * 0.5;
	v_instance_tint = vec3(1.0 + tint * color_variation, 1.0 + tint * color_variation * 0.4, 1.0 - tint * color_variation);
}

void fragment() {
	vec4 base = albedo_tint;
	if (use_albedo_texture) {
		base *= texture(albedo_texture, UV);
	}
	float tone = dot(base.rgb, vec3(0.2126, 0.7152, 0.0722));
	tone = smoothstep(palette_range.x, palette_range.y, tone);
	if (use_painted_shade) {
		// The atlas tones span about 0.05 to 0.55 in linear light.
		tone = use_albedo_texture ? sqrt(tone) * 1.25 * mix(0.45, 1.15, UV2.x) : UV2.x;
		tone = clamp(tone, 0.0, 1.0);
	}
	base.rgb = mix(base.rgb, mix(palette_dark, palette_light, tone), palette_strength);
	base.rgb *= mix(vec3(1.0), mix(vec3(0.55, 0.72, 0.85), vec3(1.0), v_height), height_shade);
	if (use_vertex_gradient) {
		base.rgb *= mix(root_color.rgb, tip_color.rgb, v_tip);
	}
	base.rgb *= v_instance_tint;
	ALBEDO = base.rgb;
	ALPHA = base.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor;
	if (volume_normals && !FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	ROUGHNESS = 1.0;
	if (use_normal_texture) {
		NORMAL_MAP = texture(normal_texture, UV).rgb;
	}
	// Grass roots sit in shadow of their neighbours.
	if (use_vertex_gradient) {
		AO = mix(0.75, 1.0, v_tip);
		AO_LIGHT_AFFECT = 0.4;
	}
}

void light() {
	float lit = smoothstep(-0.15, 0.45, dot(NORMAL, LIGHT)) * ATTENUATION;
	vec3 shade = LIGHT_IS_DIRECTIONAL ? shade_tint * 0.2 : vec3(0.0);
	DIFFUSE_LIGHT += mix(shade, vec3(0.85), lit) * LIGHT_COLOR / PI;
}
