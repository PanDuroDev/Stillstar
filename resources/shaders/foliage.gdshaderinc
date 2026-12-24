// Shared foliage shader: wind sway, painted colour palettes, colour patches across the meadow,
// and soft two-tone lighting. Seasons, drought, frost, and rain repaint it.
// foliage_wind.gdshader is the lean variant for grass, and tree_leaves.gdshader the full one.

#include "climate.gdshaderinc"

const int LEAF_TREE = 1;
const int EVERGREEN = 2;
const int SNOW_CLAD = 3;
const int FLOWER = 4;
const int PALM = 5;

// How much the colours of the district rule this plant's crown.
uniform float district_share : hint_range(0.0, 1.0) = 1.0;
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
#ifndef LOW_GROWTH
// How the plant lives through the year: trees that drop their leaves, evergreens, evergreens
// painted under snow, flowers, and palms.
uniform int season_kind : hint_range(1, 5) = 1;
#endif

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
varying float v_tint;
#ifdef LOW_GROWTH
// Grass covers the screen in many thin layers, so it hands on as little as it can.
// Snow, wet, and how far it has turned to straw.
varying vec3 v_low;
// The colour of the district's meadow.
varying vec4 v_field;
#else
// Colour that season and drought give the leaves, with its strength.
varying vec4 v_turned;
// Snow, wet, upward facing, and leaves lost.
varying vec4 v_state;
varying vec3 v_model;
#endif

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
	float chance = hash12(origin.xz);
	float phase = chance * 6.2831;
	float gale = 1.0 + weather_now.z * 1.6;
	float height_factor = clamp(VERTEX.y / max(sway_height, 0.001), 0.0, 1.5);
	height_factor *= height_factor;
	vec3 world_vertex = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float gust = sin(TIME * wind_speed * 0.37 + dot(origin.xz, vec2(0.031, 0.027))) * 0.5 + 0.5;
	float sway = sin(TIME * wind_speed + phase + dot(world_vertex.xz, wind_direction) * 0.35);
	vec2 dir = normalize(wind_direction);
	vec3 offset = vec3(dir.x, 0.0, dir.y) * (sway * 0.6 + 0.4) * wind_strength * (0.5 + gust) * height_factor * gale;
	offset += vec3(
		sin(TIME * 7.3 + world_vertex.x * 3.1 + phase),
		sin(TIME * 6.1 + world_vertex.z * 2.7) * 0.5,
		cos(TIME * 6.7 + world_vertex.y * 3.3 + phase)
	) * flutter * height_factor * gale;
	// Convert the world-space offset back into model space.
	VERTEX += (inverse(MODEL_MATRIX) * vec4(offset, 0.0)).xyz;
	v_tip = COLOR.r;
	v_height = clamp(VERTEX.y / max(sway_height, 0.001), 0.0, 1.0);
	v_tint = ((hash12(origin.xz * 1.7) - 0.5) * 0.5 + patch_noise(origin.xz) * 0.5) * color_variation;

	Climate here = climate_at(origin);
	// Neighbours turn one after the other, never all on one day.
	bool is_turning = season_share.x + season_share.z + season_share.w > 0.001;
	float early = is_turning ? hash12(origin.xz * 0.37 + 5.0) : 0.0;
	float autumn = is_turning ? smoothstep(early * 0.55, early * 0.55 + 0.45, season_share.z) : 0.0;
#ifdef LOW_GROWTH
	v_field = district_tint(field_map, origin.xz);
	v_low = vec3(here.snow, here.wet, max(max(here.dry * 0.92, autumn * 0.78), season_share.w * 0.7));
#else
	v_model = VERTEX;
	v_state = vec4(here.snow, here.wet, normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz).y, 0.0);
	if (season_kind == LEAF_TREE && !is_turning) {
		v_turned = vec4(0.62, 0.55, 0.16, here.dry * 0.55);
	} else if (season_kind == LEAF_TREE) {
		vec3 gold = mix(vec3(0.95, 0.66, 0.10), vec3(0.90, 0.33, 0.05), smoothstep(0.35, 0.6, chance));
		gold = mix(gold, vec3(0.74, 0.09, 0.06), smoothstep(0.7, 0.85, chance));
		float winter = smoothstep(early * 0.4, early * 0.4 + 0.5, season_share.w);
		float blossom = step(0.62, chance) * smoothstep(early * 0.3, early * 0.3 + 0.6, season_share.x);
		v_turned = vec4(mix(vec3(0.62, 0.55, 0.16), gold, max(autumn, winter)), max(max(autumn, winter), here.dry * 0.55));
		// What still hangs on in winter is brown and dry.
		v_turned.rgb = mix(v_turned.rgb, vec3(0.42, 0.27, 0.17), winter * 0.8);
		v_turned = mix(v_turned, vec4(0.98, 0.52, 0.66, 1.0), blossom);
		// Some crowns stand bare in winter, and the rest keep a few leaves under the snow.
		v_state.w = winter * mix(0.62, 0.96, step(0.4, early));
	} else if (season_kind == PALM) {
		v_turned = vec4(0.62, 0.50, 0.16, max(here.dry * 0.25, season_share.w * 0.2));
	} else {
		v_turned = vec4(0.42, 0.44, 0.16, season_kind == EVERGREEN ? here.dry * 0.6 : 0.0);
		v_state.w = season_kind == FLOWER ? season_share.w : 0.0;
	}
	if (season_kind == LEAF_TREE && VERTEX.y > 0.0) {
		// Blossom, maple, and glowcap woods keep their colour all year; neighbours differ a little.
		vec4 crown = district_tint(crown_map, origin.xz) * vec4(1.0, 1.0, 1.0, district_share);
		// Pink over green turns grey, so each tree is one or the other.
		float own = step(hash12(origin.xz * 5.7 + 3.0), smoothstep(0.08, 0.6, crown.a)) * 0.97 * (1.0 - v_turned.a * step(0.001, season_share.w));
		vec3 shade = crown.rgb * mix(vec3(0.86, 0.80, 0.92), vec3(1.12, 1.08, 1.0), hash12(origin.xz * 2.3));
		v_turned = mix(v_turned, vec4(shade, 1.0), own);
	} else if (season_kind == FLOWER) {
		vec4 petal = district_tint(field_map, origin.xz);
		v_turned = vec4(petal.rgb * 1.15, smoothstep(0.1, 0.4, petal.a));
	}
	if (season_kind == SNOW_CLAD) {
		// The snow that is painted on these trees slides off in a warm summer.
		v_state.x = -here.thaw;
	}
#endif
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
	base.rgb *= vec3(1.0 + v_tint, 1.0 + v_tint * 0.4, 1.0 - v_tint);
	float lightness = use_vertex_gradient ? v_tip : clamp(tone, 0.0, 1.0);
#ifdef LOW_GROWTH
	base.rgb *= mix(vec3(1.0), vec3(1.02, 1.08, 0.86), season_share.x) * mix(vec3(1.0), vec3(0.84, 0.95, 0.80), season_share.y);
	base.rgb = mix(base.rgb, v_field.rgb * mix(0.45, 1.15, lightness), v_field.a * lightness * 0.8);
	vec3 straw = mix(vec3(0.80, 0.60, 0.22), vec3(0.64, 0.58, 0.44), season_share.w);
	base.rgb = mix(base.rgb, straw * mix(0.42, 1.08, lightness), v_low.z);
	if (v_low.x > 0.01) {
		// Frost takes the tips first, on some blades sooner than on others.
		float reach = (use_vertex_gradient ? v_tip : v_height) * 0.75 + lightness * 0.25 + (fract(v_tint * 571.0) - 0.5) * 0.25;
		base.rgb = mix(base.rgb, SNOW_LIT * mix(0.62, 1.0, lightness), smoothstep(1.02 - v_low.x, 1.2 - v_low.x, reach));
	}
	float wet = v_low.y;
#else
	if (season_share.w > 0.0 && v_state.w > 0.01) {
		// Whole tufts fall, not single pixels.
		vec3 tuft = floor(v_model * (season_kind == FLOWER ? 9.0 : 2.6));
		base.a *= step(v_state.w, hash12(tuft.xz + tuft.y * 7.7));
	}
	base.rgb = mix(base.rgb, v_turned.rgb * mix(0.42, 1.08, lightness), v_turned.a);
	if (season_kind == SNOW_CLAD) {
		base.rgb = mix(base.rgb, mix(vec3(0.02, 0.10, 0.09), vec3(0.17, 0.42, 0.16), lightness), -v_state.x);
	} else if (v_state.x > 0.01) {
		// The top of a crown turns white first. Boughs of evergreens stay dark
		// below, and palms get a dusting at most.
		float height = season_kind == FLOWER ? v_height : v_state.z * 0.5 + 0.5;
		float reach = height * 0.75 + lightness * 0.25 + (hash12(floor(v_model.xz * 6.0)) - 0.5) * 0.25;
		float load = v_state.x * (season_kind == EVERGREEN ? 0.86 : (season_kind == PALM ? 0.4 : 1.0));
		base.rgb = mix(base.rgb, SNOW_LIT * mix(0.62, 1.0, lightness), smoothstep(1.02 - load, 1.2 - load, reach));
	}
	float wet = v_state.y;
#endif
	if (wet > 0.01) {
		base.rgb = soaked(base.rgb, wet * 0.45);
	}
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
