shader_type spatial;
render_mode cull_disabled, depth_draw_opaque, diffuse_burley, specular_schlick_ggx;
// Shared foliage shader: wind sway, per-instance colour variation, and soft
// back-lighting. Used by the procedural grass and tree leaves and by the
// Poly Haven grass, fern, flower, and shrub models.

group_uniforms surface;
uniform bool use_albedo_texture = false;
uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 albedo_tint : source_color = vec4(1.0);
// Procedural grass stores 0 at the root and 1 at the tip in COLOR.r.
uniform bool use_vertex_gradient = false;
uniform vec4 root_color : source_color = vec4(0.10, 0.15, 0.045, 1.0);
uniform vec4 tip_color : source_color = vec4(0.36, 0.43, 0.17, 1.0);
uniform bool use_normal_texture = false;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic;
uniform float roughness_value : hint_range(0.0, 1.0) = 0.85;
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.35;
uniform float translucency : hint_range(0.0, 1.0) = 0.45;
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
varying vec3 v_instance_tint;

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
	float tint = hash12(origin.xz * 1.7) - 0.5;
	v_instance_tint = vec3(1.0 + tint * color_variation, 1.0 + tint * color_variation * 0.4, 1.0 - tint * color_variation);
}

void fragment() {
	vec4 base = albedo_tint;
	if (use_albedo_texture) {
		base *= texture(albedo_texture, UV);
	}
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
	ROUGHNESS = roughness_value;
	SPECULAR = 0.25;
	if (use_normal_texture) {
		NORMAL_MAP = texture(normal_texture, UV).rgb;
	}
	BACKLIGHT = base.rgb * translucency;
	// Grass roots sit in shadow of their neighbours.
	if (use_vertex_gradient) {
		AO = mix(0.45, 1.0, v_tip);
		AO_LIGHT_AFFECT = 0.6;
	}
}
