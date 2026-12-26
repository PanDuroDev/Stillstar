// Shared foliage shader: grass and flowers, and the leaves of trees and bushes. Large masses of
// light and shade, colours that change from place to place, wind that travels as a wave, and
// seasons, drought, frost, and rain that repaint everything.
// foliage_wind.gdshader is the lean variant for low growth, and tree_leaves.gdshader the full one.

#include "climate.gdshaderinc"
#include "meadow.gdshaderinc"

const int LEAF_TREE = 1;
const int EVERGREEN = 2;
const int SNOW_CLAD = 3;
const int PALM = 5;

group_uniforms surface;
uniform vec3 shade_tint : source_color = vec3(0.60, 0.74, 0.88);
uniform float color_variation : hint_range(0.0, 0.5) = 0.12;
#ifdef LOW_GROWTH
// The low plants shrink into the ground up to this distance, where they are no longer drawn.
uniform float reach = 75.0;
// How far the meadow's own colours take part; the rest is the leaf colour.
uniform float meadow_share : hint_range(0.0, 1.0) = 1.0;
uniform vec3 leaf_dark : source_color = vec3(0.13, 0.36, 0.22);
uniform vec3 leaf_light : source_color = vec3(0.55, 0.76, 0.32);
// Those who walk through it now, each with how far the plants bend away; see PlantStreamer.
uniform vec4 walkers[4];
#else
// How much the colours of the district rule this plant's crown.
uniform float district_share : hint_range(0.0, 1.0) = 1.0;
uniform sampler2D dab_atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec3 palette_dark : source_color = vec3(0.16, 0.38, 0.22);
uniform vec3 palette_light : source_color = vec3(0.62, 0.80, 0.30);
uniform float alpha_scissor : hint_range(0.0, 1.0) = 0.4;
// How the plant lives through the year: trees that drop their leaves, evergreens, evergreens
// painted under snow, and palms.
uniform int season_kind : hint_range(1, 5) = 1;
// Where each level of detail ends, in metres. Before that its dabs turn into those of the next.
uniform vec4 lod_ends = vec4(24.0, 58.0, 130.0, 650.0);
uniform bool blends_levels = true;
// Metres by which a leaf looks for shadows outside its own crown.
uniform float shadow_reach = 1.7;
#endif

group_uniforms wind;
// Sway in metres at the reference height.
uniform float wind_strength = 0.12;
uniform float wind_speed = 1.3;
// Height in model space where the sway reaches full strength.
uniform float sway_height = 1.0;
// Leaves flutter faster and smaller on top of the main sway.
uniform float flutter = 0.0;

varying float v_tint;
#ifdef LOW_GROWTH
// Grass covers the screen in many thin layers, so it hands on as little as it can.
// Light from root to tip, what the vertex belongs to (0 blade, 1 petal, and a seed head between
// them), the passing gust, and how much of its height it keeps far away.
varying vec4 v_blade;
// Snow, wet, and how far it has turned to straw.
varying vec3 v_low;
// The colour of the district's meadow.
varying vec4 v_field;
varying vec3 v_paint;
varying vec2 v_lean;
#else
// Painted shade, a random number, how this dab changes with distance, and its level of detail.
varying vec4 v_dab;
// Colour that season and drought give the leaves, with its strength.
varying vec4 v_turned;
// Snow, wet, upward facing, and leaves lost.
varying vec4 v_state;
varying vec3 v_model;
#endif

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// How much blooms at a place, 0 to 1: drifts of flowers with open grass between them.
float bloom_at(vec2 p, float share) {
	float drift = sin(p.x * 0.093 + sin(p.y * 0.071) * 2.1) * sin(p.y * 0.11 + sin(p.x * 0.057) * 2.3);
	float spots = sin(p.x * 0.71 + sin(p.y * 0.53)) * sin(p.y * 0.67 + sin(p.x * 0.59));
	return smoothstep(0.05, 0.9, drift * 0.75 + spots * 0.3) * share;
}

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float chance = hash12(origin.xz);
	float phase = chance * 6.2831;
	float gale = 1.0 + weather_now.z * 1.6;
	float size = length(MODEL_MATRIX[1].xyz);
	float height_factor = clamp(VERTEX.y / max(sway_height, 0.001), 0.0, 1.5);
	height_factor *= height_factor;
	vec3 world_vertex = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_tint = ((hash12(origin.xz * 1.7) - 0.5) * 0.5 + meadow_drift(origin.xz) * 0.5) * color_variation;
	Climate here = climate_at(origin);
	// Neighbours turn one after the other, never all on one day.
	bool is_turning = season_share.x + season_share.z + season_share.w > 0.001;
	float early = is_turning ? hash12(origin.xz * 0.37 + 5.0) : 0.0;
	float autumn = is_turning ? smoothstep(early * 0.55, early * 0.55 + 0.45, season_share.z) : 0.0;

#ifdef LOW_GROWTH
	vec2 at = world_vertex.xz;
	float gust = meadow_gust(at, TIME);
	float far = distance(origin, MAIN_CAM_INV_VIEW_MATRIX[3].xyz) / reach + (chance - 0.5) * 0.24;
	float kept = 1.0 - smoothstep(0.5, 0.96, far);
	// Taller and shorter drifts; what blooms stands above the grass around it.
	float grown = kept * (1.0 + 0.3 * meadow_drift(origin.zx * 1.9 + 31.0));
	v_field = district_tint(field_map, origin.xz);
	if (COLOR.a < 0.99) {
		float open_land = (1.0 - here.snow) * (1.0 - here.desert) * (1.0 - season_share.w) * (0.72 + 0.28 * season_share.x) * (1.0 - 0.6 * season_share.z);
		grown *= step(COLOR.a, bloom_at(origin.xz, open_land * (0.8 + 0.5 * v_field.a)));
	}
	VERTEX.y *= grown;
	VERTEX.xz *= step(0.001, grown);
	float beat = sin(TIME * wind_speed * 1.9 + phase + at.x * 0.9 + at.y * 0.7);
	vec2 push = MEADOW_WIND * wind_strength * (0.35 + gust * 1.9 + beat * 0.3) * gale;
	float drop = 0.0;
	for (int i = 0; i < 4; i++) {
		vec2 away = at - walkers[i].xz;
		float gap = length(away);
		float near = 1.0 - smoothstep(0.15, 1.0, gap / max(walkers[i].w, 0.001));
		near *= step(abs(origin.y - walkers[i].y), 1.2);
		push += away / max(gap, 0.05) * near * 0.34;
		drop = max(drop, near * 0.62);
	}
	vec3 offset = vec3(push.x, -dot(push, push) * 0.6, push.y) * height_factor * kept;
	VERTEX += (inverse(MODEL_MATRIX) * vec4(offset, 0.0)).xyz;
	VERTEX.y *= 1.0 - drop;
	// The whole tuft takes one normal, so that light and shade lie on the meadow and not on blades.
	NORMAL = vec3(0.0, 1.0, 0.0);
	v_lean = meadow_lean(origin.xz);
	v_blade = vec4(COLOR.r, COLOR.g, gust * COLOR.r * gale, kept);
	v_paint = meadow_paint(origin.xz, COLOR.r * (0.86 + 0.28 * COLOR.b));
	if (COLOR.g > 0.75) {
		// Neighbours share their colour; every drift of flowers has another.
		float pick = fract(meadow_drift(floor(origin.xz / 7.0) * 9.0) * 3.7 + COLOR.b * 0.12);
		vec3 petal = pick < 0.34 ? vec3(0.94, 0.93, 0.86) : (pick < 0.62 ? vec3(0.96, 0.70, 0.10) : (pick < 0.82 ? vec3(0.42, 0.34, 0.90) : vec3(0.95, 0.38, 0.52)));
		v_paint = mix(petal, v_field.rgb * 1.3, smoothstep(0.15, 0.45, v_field.a) * 0.85) * mix(0.8, 1.08, COLOR.r);
	} else if (COLOR.g > 0.25) {
		v_paint = mix(vec3(0.50, 0.42, 0.14), vec3(0.80, 0.68, 0.34), COLOR.r);
	}
	v_low = vec3(here.snow, here.wet, max(max(here.dry * 0.92, autumn * 0.78), season_share.w * 0.7));
#else
	float gust = meadow_gust(origin.xz, TIME);
	float sway = sin(TIME * wind_speed + phase + dot(world_vertex.xz, MEADOW_WIND) * 0.35);
	vec3 offset = vec3(MEADOW_WIND.x, 0.0, MEADOW_WIND.y) * (sway * 0.5 + 0.4 + gust * 0.6) * wind_strength * height_factor * gale;
	offset += vec3(
		sin(TIME * 5.3 + world_vertex.x * 2.1 + phase), sin(TIME * 4.7 + world_vertex.z * 1.7) * 0.6, cos(TIME * 4.9 + world_vertex.y * 2.3 + phase)
	) * flutter * (0.5 + gust) * gale;
	v_model = VERTEX;
	v_dab = COLOR;
	if (season_kind != PALM) {
		// Terrain3D shows a level of detail for a whole cell of 32 m at once, by the way to its
		// middle, so the dabs count from there too.
		vec3 eye = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
		vec3 middle = vec3((floor(origin.xz / 32.0) * 32.0 + 16.0), origin.y + 5.0).xzy;
		float end = lod_ends[int(COLOR.a * 4.0 + 0.5)];
		float turned = blends_levels ? smoothstep(end * 0.6, end * 0.97, distance(eye, middle)) : 0.0;
		float grown = mix(1.0, COLOR.b * 2.0, turned);
		// A dab faces whoever looks, the sun too when it casts its shadow.
		offset += (INV_VIEW_MATRIX[0].xyz * UV2.x + INV_VIEW_MATRIX[1].xyz * UV2.y) * size * grown;
	}
	VERTEX += (inverse(MODEL_MATRIX) * vec4(offset, 0.0)).xyz;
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
	}
	if (season_kind == LEAF_TREE) {
		// Blossom, maple, and glowcap woods keep their colour all year; neighbours differ a little.
		vec4 crown = district_tint(crown_map, origin.xz) * vec4(1.0, 1.0, 1.0, district_share);
		// Pink over green turns grey, so each tree is one or the other.
		float own = step(hash12(origin.xz * 5.7 + 3.0), smoothstep(0.08, 0.6, crown.a)) * 0.97 * (1.0 - v_turned.a * step(0.001, season_share.w));
		vec3 shade = crown.rgb * mix(vec3(0.86, 0.80, 0.92), vec3(1.12, 1.08, 1.0), hash12(origin.xz * 2.3));
		v_turned = mix(v_turned, vec4(shade, 1.0), own);
	}
	if (season_kind == SNOW_CLAD) {
		// The snow that is painted on these trees slides off in a warm summer.
		v_state.x = -here.thaw;
	}
#endif
}

void fragment() {
#ifdef LOW_GROWTH
	bool is_leaf = v_blade.y < 0.25;
	float lightness = v_blade.x;
	vec3 base = is_leaf ? mix(mix(leaf_dark, leaf_light, lightness), v_paint, meadow_share) : v_paint;
	base *= vec3(1.0 + v_tint, 1.0 + v_tint * 0.4, 1.0 - v_tint);
	if (is_leaf) {
		base *= mix(vec3(1.0), vec3(1.02, 1.08, 0.86), season_share.x) * mix(vec3(1.0), vec3(0.84, 0.95, 0.80), season_share.y);
		base = mix(base, v_field.rgb * mix(0.45, 1.15, lightness), v_field.a * lightness * 0.55);
		vec3 straw = mix(vec3(0.80, 0.60, 0.22), vec3(0.64, 0.58, 0.44), season_share.w);
		base = mix(base, straw * mix(0.42, 1.08, lightness), v_low.z);
		base *= 1.0 + v_blade.z * vec3(0.42, 0.36, 0.30);
	}
	if (v_low.x > 0.01) {
		// Frost takes the tips first, on some blades sooner than on others.
		float reach_now = lightness + (fract(v_tint * 571.0) - 0.5) * 0.25;
		base = mix(base, SNOW_LIT * mix(0.62, 1.0, lightness), smoothstep(1.02 - v_low.x, 1.2 - v_low.x, reach_now));
	}
	float wet = v_low.y;
	// Roots sit in the shadow of their neighbours.
	AO = mix(0.75, 1.0, lightness);
	AO_LIGHT_AFFECT = 0.3;
#else
	float tone = v_dab.r;
	if (season_kind == PALM) {
		tone = UV2.x;
	} else {
		vec4 dab = texture(dab_atlas, UV);
		tone = clamp(tone + (sqrt(dab.r) - 0.46) * 0.8, 0.0, 1.0);
		ALPHA = dab.a;
		ALPHA_SCISSOR_THRESHOLD = alpha_scissor;
	}
	vec3 base = mix(palette_dark, palette_light, tone);
	base *= vec3(1.0 + v_tint, 1.0 + v_tint * 0.4, 1.0 - v_tint);
	if (season_share.w > 0.0 && v_state.w > 0.01 && v_dab.g < v_state.w) {
		// Whole tufts fall, not single pixels.
		discard;
	}
	base = mix(base, v_turned.rgb * mix(0.34, 1.10, tone), v_turned.a);
	if (season_kind == SNOW_CLAD) {
		base = mix(base, mix(vec3(0.02, 0.10, 0.09), vec3(0.17, 0.42, 0.16), tone), -v_state.x);
	} else if (v_state.x > 0.01) {
		// The top of a crown turns white first. Boughs of evergreens stay dark
		// below, and palms get a dusting at most.
		float reach_now = (v_state.z * 0.5 + 0.5) * 0.75 + tone * 0.25 + (v_dab.g - 0.5) * 0.25;
		float load = v_state.x * (season_kind == EVERGREEN ? 0.86 : (season_kind == PALM ? 0.4 : 1.0));
		base = mix(base, SNOW_LIT * mix(0.62, 1.0, tone), smoothstep(1.02 - load, 1.2 - load, reach_now));
	}
	float wet = v_state.y;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	// A crown would throw a shadow of leaves on itself, which reads as noise. Its own normals
	// shade it, and the shadows of others still fall on it.
	LIGHT_VERTEX = VERTEX + NORMAL * shadow_reach;
#endif
	if (wet > 0.01) {
		base = soaked(base, wet * 0.45);
	}
	ALBEDO = base;
	ROUGHNESS = 1.0;
}

void light() {
	vec3 shade = LIGHT_IS_DIRECTIONAL ? shade_tint * 0.2 : vec3(0.0);
#ifdef LOW_GROWTH
	float lit = smoothstep(-0.05, 0.4, dot(NORMAL, LIGHT)) * ATTENUATION;
	vec3 bright = vec3(0.85);
	if (LIGHT_IS_DIRECTIONAL) {
		bright *= mix(MEADOW_SHADE, MEADOW_LIT, meadow_mass(v_lean, mat3(INV_VIEW_MATRIX) * LIGHT));
	}
	DIFFUSE_LIGHT += mix(shade, bright, lit) * LIGHT_COLOR / PI;
#else
	// Two steps, whose edges run from dab to dab.
	float facing = dot(NORMAL, LIGHT) + (v_dab.g - 0.5) * 0.24;
	float middle = smoothstep(-0.14, 0.02, facing) * ATTENUATION;
	float top = smoothstep(0.38, 0.52, facing) * ATTENUATION;
	vec3 bright = mix(vec3(0.52, 0.60, 0.62), vec3(1.04, 1.0, 0.86), top);
	// Leaves let the low sun through.
	bright += vec3(0.5, 0.46, 0.2) * pow(max(dot(VIEW, -LIGHT), 0.0), 6.0) * v_dab.r;
	DIFFUSE_LIGHT += mix(shade, bright, middle) * LIGHT_COLOR / PI;
#endif
}
