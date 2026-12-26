shader_type spatial;
// The shader that Terrain3D 1.1.0 (MIT) generates for this material, with one change: the season
// and the weather repaint the ground just before the PBR output. Search for "Climate".
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx, skip_vertex_transform;

// --- a copy of climate.gdshaderinc: Terrain3D does not resolve includes ---
// What the climate, the season, and the weather do to a place. Everything that stands in the
// open reads the same field through this file, so that grass, trees, rocks, and ground change
// together. The numbers come from scripts/world/biome_weather.gd and sky_light.gd.

// Snowy land, desert, nearness of water, and nearness of the sea; see climate_field.gd.
global uniform sampler2D climate_map : filter_linear, repeat_disable;
// Colours of the district: crowns of trees, and ground with its flowers, linear, with their
// strength in alpha. See tools/plant_world.py.
global uniform sampler2D crown_map : filter_linear, repeat_disable;
global uniform sampler2D field_map : filter_linear, repeat_disable;
// Wet ground and fresh snow in the temperate land, the snowfields, the desert, and the coast.
global uniform vec4 climate_wet;
global uniform vec4 climate_fresh_snow;
// Spring blossom, high summer, autumn colour, and winter.
global uniform vec4 season_share;
// At the camera: rain, snowfall, wind, and night.
global uniform vec4 weather_now;
// The light on things that no lamp lights, and the colour of the sky low down, both linear.
global uniform vec4 sky_tint;
global uniform vec4 sky_mirror;

const vec2 CLIMATE_ORIGIN = vec2(-2048.0);
const float CLIMATE_SIZE = 4096.0;

struct Climate {
	float dry;    // Thirst: grass turns to straw near the desert.
	float snow;   // How much of the open ground lies under snow that no one painted there.
	float thaw;   // Summer opens the edge of the painted snow.
	float wet;    // Rain on the ground.
	float cold;   // The snowfields themselves.
	float desert; // The desert itself.
};

vec4 climate_field(vec2 place) {
	return textureLod(climate_map, (place - CLIMATE_ORIGIN) / CLIMATE_SIZE, 0.0);
}

// A district's colour at a place, already linear.
vec4 district_tint(sampler2D map, vec2 place) {
	vec4 tint = textureLod(map, (place - CLIMATE_ORIGIN) / CLIMATE_SIZE, 0.0);
	return vec4(tint.rgb * tint.rgb * (tint.rgb * 0.3 + 0.7), tint.a);
}

Climate climate_at(vec3 place) {
	vec4 field = climate_field(place.xz);
	float desert = field.g * (1.0 - field.r);
	float coast = field.a * (1.0 - field.r - desert);
	vec4 share = vec4(1.0 - field.r - desert - coast, field.r, desert, coast);
	Climate here;
	here.cold = field.r;
	here.desert = desert;
	// Water keeps the land green for a while.
	here.dry = smoothstep(0.015, 0.55, field.g) * (1.0 - 0.7 * field.b);
	here.dry = max(here.dry, season_share.y * 0.12 * (1.0 - field.b) * (1.0 - field.r));
	float high = smoothstep(16.0, 60.0, place.y);
	float warm_land = share.x + share.w * 0.8;
	// Frost reaches down from the snowfields all year, and further in winter.
	float frost = smoothstep(0.01, 0.42, field.r) * (0.66 - 0.5 * season_share.y);
	float winter = season_share.w * (0.62 + 0.3 * high + 0.6 * smoothstep(0.0, 0.3, field.r)) * (1.0 - smoothstep(0.0, 0.5, field.g));
	here.snow = clamp(max(max(frost, winter * (warm_land + share.y)), dot(climate_fresh_snow, share)), 0.0, 1.0);
	here.thaw = season_share.y * (1.0 - smoothstep(0.75, 1.0, field.r)) * (1.0 - smoothstep(55.0, 95.0, place.y)) * (1.0 - clamp(dot(climate_fresh_snow, share) * 1.5, 0.0, 1.0));
	here.wet = clamp(dot(climate_wet, share), 0.0, 1.0);
	return here;
}

// Soft blotches, 0 to 1, for edges of snow and puddles.
float climate_blotch(vec2 p) {
	float a = sin(p.x * 0.83 + sin(p.y * 0.61) * 1.7) * sin(p.y * 0.91 + sin(p.x * 0.47) * 1.9);
	float b = sin(p.x * 2.9 + sin(p.y * 2.3) * 1.3) * sin(p.y * 3.1 + sin(p.x * 1.9) * 1.6);
	return clamp(0.5 + a * 0.32 + b * 0.18, 0.0, 1.0);
}

const vec3 SNOW_LIT = vec3(0.86, 0.93, 1.0);

// Water in a porous surface darkens it and deepens its colour.
vec3 soaked(vec3 paint, float wet) {
	vec3 deep = paint * paint * 0.45 + paint * 0.42;
	return mix(paint, deep, wet * 0.85);
}

vec2 rain_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	q += dot(q, q.yzx + 33.33);
	return fract((q.xx + q.yz) * q.zy);
}

// Rings that raindrops draw on water: 1 on a ring's crest. Each cell has its own drops.
float rain_rings(vec2 place, float time, float rain) {
	float rings = 0.0;
	for (int layer = 0; layer < 2; layer++) {
		vec2 p = place * (layer == 0 ? 1.15 : 1.9) + float(layer) * 17.3;
		vec2 cell = floor(p);
		vec2 chance = rain_hash(cell);
		float beat = time * 1.15 + chance.x * 9.0;
		vec2 spot = rain_hash(cell + floor(beat) * 7.13) * 0.4 + 0.3;
		float age = fract(beat);
		float away = length(fract(p) - spot);
		float ring = 1.0 - smoothstep(0.0, 0.035, abs(away - age * 0.3));
		ring = max(ring, 0.6 * (1.0 - smoothstep(0.0, 0.03, abs(away - age * 0.17))));
		rings = max(rings, ring * (1.0 - age) * step(rain_hash(cell + floor(beat) * 3.7).y, rain));
	}
	return rings;
}
// --- end of the copy ---
// --- a copy of meadow.gdshaderinc ---
const vec3 MEADOW_DEEP = vec3(0.040, 0.190, 0.062);
const vec3 MEADOW_MIDDLE = vec3(0.150, 0.400, 0.075);
const vec3 MEADOW_TIP = vec3(0.400, 0.640, 0.130);
// The masses in shade, as a share of the light, and those that face the sun.
const vec3 MEADOW_SHADE = vec3(0.50, 0.66, 0.76);
const vec3 MEADOW_LIT = vec3(1.10, 1.06, 0.94);
const vec2 MEADOW_WIND = vec2(0.8, 0.6);

// Wide drifts of warm and cool green, -1 to 1.
float meadow_drift(vec2 p) {
	return sin(p.x * 0.043 + sin(p.y * 0.031) * 2.0) * sin(p.y * 0.051 + sin(p.x * 0.027) * 2.0) * 0.65
		+ sin(p.x * 0.19 + sin(p.y * 0.13) * 1.7) * sin(p.y * 0.17 + sin(p.x * 0.11) * 1.9) * 0.35;
}

// Colour from the shade between the roots, 0, to the tips, 1.
vec3 meadow_paint(vec2 place, float light) {
	vec3 paint = mix(mix(MEADOW_DEEP, MEADOW_MIDDLE, smoothstep(0.0, 0.5, light)), MEADOW_TIP, smoothstep(0.4, 1.0, light));
	float drift = meadow_drift(place);
	return paint * (vec3(1.0) + drift * vec3(0.24, 0.05, -0.12));
}

// Which way the tufts lean out of soft domes a few metres wide; x and z, up to about 1 long.
vec2 meadow_lean(vec2 p) {
	p += vec2(sin(p.y * 0.23 + 1.3), sin(p.x * 0.19)) * 2.4;
	vec2 a = vec2(p.x * 0.8 + p.y * 0.6, p.y * 0.8 - p.x * 0.6) * 0.42;
	vec2 b = vec2(p.x * 0.5 - p.y * 0.87, p.y * 0.5 + p.x * 0.87) * 1.05 + sin(a.yx) * 0.8;
	return vec2(cos(a.x) * sin(a.y), sin(a.x) * cos(a.y)) * 0.8 + vec2(cos(b.x) * sin(b.y), sin(b.x) * cos(b.y)) * 0.42;
}

// 0 on the side of a dome away from the light, 1 on the side towards it.
float meadow_mass(vec2 lean, vec3 to_light) {
	return smoothstep(-0.2, 0.06, dot(lean, normalize(to_light.xz + vec2(0.0001))) + 0.08);
}

// Long bright waves that travel with the wind, 0 to 1.
float meadow_gust(vec2 p, float time) {
	float along = dot(p, MEADOW_WIND);
	float across = dot(p, vec2(-MEADOW_WIND.y, MEADOW_WIND.x));
	float wave = sin(along * 0.15 - time * 1.25 + sin(across * 0.06 + time * 0.11) * 2.0);
	wave += 0.55 * sin(along * 0.37 - time * 2.3 + sin(across * 0.14 - 1.0) * 2.1);
	return smoothstep(0.45, 1.35, wave);
}
// --- end of the meadow ---

group_uniforms private;
uniform vec3 _target_pos = vec3(0.f);
uniform float _mesh_size = 48.f;
uniform float _subdiv = 1.f;
uniform float _tessellation_level = 0.f;
uniform uint _background_mode = 1u;
uniform uint _mouse_layer = 0x80000000u;
uniform float _vertex_spacing = 1.0;
uniform float _vertex_density = 1.0;
uniform float _region_size = 1024.0;
uniform float _region_texel_size = 0.0009765625;
uniform int _region_map_size = 32;
uniform int _region_map[1024];
uniform vec2 _region_locations[1024];

uniform float _texture_normal_depth_array[32];
uniform float _texture_ao_strength_array[32];
uniform float _texture_ao_affect_array[32];
uniform float _texture_roughness_mod_array[32];
uniform float _texture_uv_scale_array[32];
uniform vec2 _texture_detile_array[32];
uniform vec4 _texture_color_array[32];
uniform highp sampler2DArray _height_maps : repeat_disable;
uniform highp sampler2DArray _control_maps : repeat_disable;

uniform highp sampler2DArray _color_maps : source_color,  filter_linear_mipmap_anisotropic , repeat_disable;
uniform highp sampler2DArray _texture_array_albedo : source_color,  filter_linear_mipmap_anisotropic , repeat_enable;
uniform highp sampler2DArray _texture_array_normal : hint_normal,  filter_linear_mipmap_anisotropic , repeat_enable;
uniform vec3 _light_direction = vec3(0., 0., 0);
uniform vec3 _light_color : source_color = vec3(1.0, 1.0, .735);
group_uniforms;

group_uniforms general_uniforms;
uniform bool flat_terrain_normals = false;
uniform float distant_normal_scale : hint_range(1.0, 10.0, 0.1) = 2.0;
uniform float blend_sharpness : hint_range(0, 1) = 0.5;
group_uniforms;

group_uniforms macro_variation;
uniform vec3 macro_variation1 : source_color = vec3(1.);
uniform vec3 macro_variation2 : source_color = vec3(1.);
uniform float macro_variation_slope : hint_range(0., 1.) = 0.333;
uniform highp sampler2D noise_texture : source_color,  filter_linear_mipmap_anisotropic , repeat_enable;
uniform float noise1_scale : hint_range(0.001, 1.) = 0.04;
uniform float noise1_angle : hint_range(0, 6.283) = 0.;
uniform vec2 noise1_offset = vec2(0.5);
uniform float noise2_scale : hint_range(0.001, 1.) = 0.076;
group_uniforms;

group_uniforms mipmaps;
uniform float bias_distance : hint_range(0.0, 16384.0, 0.1) = 512.0;
uniform float mipmap_bias : hint_range(0.5, 1.5, 0.01) = 1.0;
uniform float depth_blur : hint_range(0.0, 35.0, 0.1) = 0.0;
group_uniforms;

struct material {
	vec4 albedo_height;
	vec4 normal_rough;
	float normal_map_depth;
	float ao;
	float ao_affect;
	float total_weight;
	// Shares of grass, soil, snow, and sand of both colours.
	vec4 kinds;
};

varying vec3 v_vertex;
varying float v_vertex_xz_dist;
varying vec3 v_camera_pos;

ivec3 get_index_coord(const vec2 uv) {
	vec2 r_uv = round(uv);
	ivec2 pos = ivec2(floor(r_uv * _region_texel_size)) + (_region_map_size / 2);
	int bounds = int(uint(pos.x | pos.y) < uint(_region_map_size));
	int map_val = _region_map[pos.y * _region_map_size + pos.x];
	int raw_index = map_val - 1;

	int is_region = bounds * int(raw_index >= 0) * int(raw_index <  1024 );

	int is_dummy = bounds * int(map_val < 0);
	int layer_index = is_region * raw_index
	+ is_dummy * (map_val - 1)
	- (1 - is_region - is_dummy);
	return ivec3(ivec2(mod(r_uv, _region_size)), layer_index);
}

vec3 get_index_uv(const vec2 uv2) {
	ivec2 pos = ivec2(floor(uv2)) + (_region_map_size / 2);
	int bounds = int(uint(pos.x | pos.y) < uint(_region_map_size));
	int map_val = _region_map[pos.y * _region_map_size + pos.x];
	int raw_index = map_val - 1;
	int is_region = bounds * int(raw_index >= 0) * int(raw_index <  1024 );
	int is_dummy = bounds * int(map_val < 0);
	int layer_index = is_region * raw_index
	+ is_dummy * (map_val - 1)
	- (1 - is_region - is_dummy);
	return vec3(uv2 - _region_locations[layer_index], float(layer_index));
}

float interpolated_height(vec2 pos) {
	const vec2 offsets = vec2(0, 1);
	vec2 index_id = floor(pos);
	ivec3 index[4];
	index[0] = get_index_coord(index_id + offsets.xy);
	index[1] = get_index_coord(index_id + offsets.yy);
	index[2] = get_index_coord(index_id + offsets.yx);
	index[3] = get_index_coord(index_id + offsets.xx);
	float h0 = texelFetch(_height_maps, index[0], 0).r;
	float h1 = texelFetch(_height_maps, index[1], 0).r;
	float h2 = texelFetch(_height_maps, index[2], 0).r;
	float h3 = texelFetch(_height_maps, index[3], 0).r;
	vec2 f = fract(pos);
	vec2 i = 1.0 - f;
	vec4 w = vec4(i.x * f.y, f.x * f.y, f.x * i.y, i.x * i.y);
	float h = h0 * w[0] + h1 * w[1] + h2 * w[2] + h3 * w[3];
	return h;
}

bool is_none_bg(const vec2 uv) {
	ivec4 regions = ivec4(
		get_index_coord(uv - vec2(0.5, 0.0)).z,
		get_index_coord(uv - vec2(0.0, 0.5)).z,
		get_index_coord(uv + vec2(1.0, 0.0)).z,
		get_index_coord(uv + vec2(0.0, 1.0)).z);
	return any(equal(regions, ivec4(-1)));
}

void vertex() {

	v_camera_pos = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;

	v_vertex = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;

	v_vertex_xz_dist = length(v_vertex.xz - _target_pos.xz);

	float scale = MODEL_MATRIX[0][0];
	float inv_scale = 1.0 / scale;
	float max_xz = max(abs(v_vertex.x - _target_pos.x), abs(v_vertex.z - _target_pos.z));
	float vertex_lerp = smoothstep(0.0, 1.0, (max_xz * inv_scale - _mesh_size - 4.0) / (_mesh_size - 4.0));
	vec2 vertex_fract = fract(VERTEX.xz * 0.5) * 2.0;

	vec2 shift = (scale < _vertex_spacing / _subdiv + 1e-6) ?

	mix(vertex_fract, vec2(vertex_fract.x, -vertex_fract.y),
		round(fract(round(mod(v_vertex.z * inv_scale, 4.0)) *
				round(mod(v_vertex.x * inv_scale, 4.0)) * 0.25))) :

	vertex_fract * round((fract(v_vertex.xz * 0.25 * inv_scale) - 0.5) * 4.0);
	vec2 start_pos = v_vertex.xz * _vertex_density;
	vec2 end_pos = (v_vertex.xz - shift * scale) * _vertex_density;
	v_vertex.xz -= shift * scale * vertex_lerp;

	UV = v_vertex.xz * _vertex_density;

	UV2 = fma(UV, vec2(_region_texel_size), vec2(0.5 * _region_texel_size));

	ivec3 v_region = get_index_coord(start_pos);
	uint control = floatBitsToUint(texelFetch(_control_maps, v_region, 0)).r;
	bool hole =  bool(control >>2u & 0x1u) ;

	vec3 displacement = vec3(0.);

	if ( !(CAMERA_VISIBLE_LAYERS == _mouse_layer) && (hole
			|| (_background_mode == 0u && is_none_bg(UV))
	)){
		v_vertex.x = 0. / 0.;
	} else {

		float h;

		if (scale < _vertex_spacing) {
			h = interpolated_height(UV);
		} else {
			ivec3 coord_a = get_index_coord(start_pos);
			ivec3 coord_b = get_index_coord(end_pos);
			h = mix(texelFetch(_height_maps, coord_a, 0).r, texelFetch(_height_maps, coord_b, 0).r, vertex_lerp);
		}

		v_vertex.y = h;
	}

	VERTEX = (VIEW_MATRIX * vec4(v_vertex + displacement, 1.0)).xyz;
	NORMAL = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	BINORMAL = normalize((MODELVIEW_MATRIX * vec4(BINORMAL, 0.0)).xyz);
	TANGENT = normalize((MODELVIEW_MATRIX * vec4(TANGENT, 0.0)).xyz);
}

float random(in vec2 xy) {
	return fract(sin(dot(xy, vec2(12.9898, 78.233))) * 43758.5453);
}

vec2 rotate_vec2(const vec2 v, const vec2 cs) {
	return vec2(fma(cs.x, v.x, cs.y * v.y), fma(cs.x, v.y, -cs.y * v.x));
}

void accumulate_material(vec3 base_ddx, vec3 base_ddy, const mat3 TNB, const float weight, const ivec3 index,
	const uint control, const vec2 texture_weight, const ivec2 texture_id, const vec3 i_normal,
	float h, inout material mat) {

	vec3 i_vertex = v_vertex;

	float control_scale =  (0.9 - float(((control >>7u & 0x7u) + 3u) % 8u + 1u) * 0.1) ;
	base_ddx *= control_scale;
	base_ddy *= control_scale;
	i_vertex *= control_scale;
	h *= control_scale;

	vec2 i_pos = fma(_region_locations[index.z], vec2(_region_size), vec2(index.xy));
	i_pos *= _vertex_spacing * control_scale;

	vec2 i_uv = i_vertex.xz;
	vec4 i_dd = vec4(base_ddx.xz, base_ddy.xz);
	mat2 p_align = mat2(1.);
	if (i_normal.y <= 0.7071067811865475) {

		p_align = mat2(vec2(i_normal.z, -i_normal.x), vec2(i_normal.x, i_normal.z));

		vec2 xz = round(normalize(-i_normal.xz) * 1.3065629648763765);
		xz *= abs(xz.x) + abs(xz.y) > 1.5 ? 0.7071067811865475 : 1.0;
		xz = vec2(-xz.y, xz.x);
		i_pos = floor(vec2(dot(i_pos, xz), -h));
		i_uv = vec2(dot(i_vertex.xz, xz), -i_vertex.y);

		i_dd.xy = vec2(dot(base_ddx.xz, xz), -base_ddx.y);
		i_dd.zw = vec2(dot(base_ddy.xz, xz), -base_ddy.y);

	}

	float c_angle =  float(control >>10u & 0xFu) *  -0.392699081698724  ;
	vec2 c_cs_angle = vec2(cos(c_angle), sin(c_angle));
	i_uv = rotate_vec2(i_uv, c_cs_angle);
	i_pos = rotate_vec2(i_pos, c_cs_angle);

	float world_normal = 1.;

	float blend =  float(control >>14u & 0xFFu) *  0.003921568627450  ;
	float sharpness = fma(60., blend_sharpness, 4.);

	if (blend < 1.0
	) {
		int id = texture_id[0];
		float id_w = texture_weight[0];
		float id_scale = _texture_uv_scale_array[id];
		vec4 id_dd = i_dd * id_scale;

		vec2 uv_center = floor(fma(i_pos, vec2(id_scale), vec2(0.5)));
		vec2 id_detile = fma(random(uv_center), 2.0, -1.0) * _texture_detile_array[id] * TAU;
		vec2 id_cs_angle = vec2(cos(id_detile.x), sin(id_detile.x));

		vec2 id_uv = rotate_vec2(fma(i_uv, vec2(id_scale), -uv_center), id_cs_angle) + uv_center + id_detile.y - 0.5;

		id_cs_angle = vec2(
			fma(id_cs_angle.x, c_cs_angle.x, -id_cs_angle.y * c_cs_angle.y),
			fma(id_cs_angle.y, c_cs_angle.x, id_cs_angle.x * c_cs_angle.y));

		id_dd.xy = rotate_vec2(id_dd.xy, id_cs_angle);
		id_dd.zw = rotate_vec2(id_dd.zw, id_cs_angle);

		vec4 alb = textureGrad(_texture_array_albedo, vec3(id_uv, float(id)), id_dd.xy, id_dd.zw);
		vec4 nrm = textureGrad(_texture_array_normal, vec3(id_uv, float(id)), id_dd.xy, id_dd.zw);
		alb.rgb *= _texture_color_array[id].rgb;
		nrm.a = clamp(nrm.a + _texture_roughness_mod_array[id], 0., 1.);

		nrm.xyz = fma(nrm.xzy, vec3(2.0), vec3(-1.0));
		float ao = length(nrm.xyz) * 2.0 - 1.0;
		ao = mix(ao * ao * _texture_ao_strength_array[id] + 1.0 - _texture_ao_strength_array[id], 1.0, alb.a * alb.a);
		nrm.xyz = normalize(nrm.xyz);
		nrm.xz = rotate_vec2(nrm.xz, id_cs_angle) * p_align;

		world_normal =  fma(TNB[0], vec3(nrm.x), fma(TNB[2], vec3(nrm.z), TNB[1] * vec3(nrm.y))) .y;

		float id_weight = exp2(sharpness * log2(weight + id_w + alb.a)) * weight;
		mat.albedo_height = fma(alb, vec4(id_weight), mat.albedo_height);
		mat.normal_rough = fma(nrm, vec4(id_weight), mat.normal_rough);
		mat.normal_map_depth = fma(_texture_normal_depth_array[id], id_weight, mat.normal_map_depth);
		mat.ao = fma(ao, id_weight, mat.ao);
		mat.ao_affect = fma(_texture_ao_affect_array[id], id_weight, mat.ao_affect);
		mat.total_weight += id_weight;
		mat.kinds += id_weight * vec4(equal(ivec4(id, id, id, max(id, 4)), ivec4(0, 1, 3, id)));
	}

	if (blend > 0.0 && texture_id[1] != texture_id[0]
	) {
		int id = texture_id[1];
		float id_w = texture_weight[1];
		float id_scale = _texture_uv_scale_array[id];
		vec4 id_dd = i_dd * id_scale;

		vec2 uv_center = floor(fma(i_pos, vec2(id_scale), vec2(0.5)));
		vec2 id_detile = fma(random(uv_center), 2.0, -1.0) * _texture_detile_array[id] * TAU;
		vec2 id_cs_angle = vec2(cos(id_detile.x), sin(id_detile.x));

		vec2 id_uv = rotate_vec2(fma(i_uv, vec2(id_scale), -uv_center), id_cs_angle) + uv_center + id_detile.y - 0.5;

		id_cs_angle = vec2(
			fma(id_cs_angle.x, c_cs_angle.x, -id_cs_angle.y * c_cs_angle.y),
			fma(id_cs_angle.y, c_cs_angle.x, id_cs_angle.x * c_cs_angle.y));

		id_dd.xy = rotate_vec2(id_dd.xy, id_cs_angle);
		id_dd.zw = rotate_vec2(id_dd.zw, id_cs_angle);

		vec4 alb = textureGrad(_texture_array_albedo, vec3(id_uv, float(id)), id_dd.xy, id_dd.zw);
		vec4 nrm = textureGrad(_texture_array_normal, vec3(id_uv, float(id)), id_dd.xy, id_dd.zw);
		alb.rgb *= _texture_color_array[id].rgb;
		nrm.a = clamp(nrm.a + _texture_roughness_mod_array[id], 0., 1.);

		nrm.xyz = fma(nrm.xzy, vec3(2.0), vec3(-1.0));
		float ao = length(nrm.xyz) * 2.0 - 1.0;
		ao = mix(ao * ao * _texture_ao_strength_array[id] + 1.0 - _texture_ao_strength_array[id], 1.0, alb.a * alb.a);
		nrm.xyz = normalize(nrm.xyz);
		nrm.xz = rotate_vec2(nrm.xz, id_cs_angle) * p_align;

		float id_weight = exp2(sharpness * log2(weight + id_w + alb.a * clamp(world_normal, 0., 1.))) * weight;
		mat.albedo_height = fma(alb, vec4(id_weight), mat.albedo_height);
		mat.normal_rough = fma(nrm, vec4(id_weight), mat.normal_rough);
		mat.normal_map_depth = fma(_texture_normal_depth_array[id], id_weight, mat.normal_map_depth);
		mat.ao = fma(ao, id_weight, mat.ao);
		mat.ao_affect = fma(_texture_ao_affect_array[id], id_weight, mat.ao_affect);
		mat.total_weight += id_weight;
		mat.kinds += id_weight * vec4(equal(ivec4(id, id, id, max(id, 4)), ivec4(0, 1, 3, id)));
	}
}

float get_height(const ivec3 index, const vec2 index_id, const vec2 offset) {
	float height = texelFetch(_height_maps, index, 0).r;
	return height;
}

float get_height(const vec2 index_id, const vec2 offset) {
	return get_height(get_index_coord(index_id + offset), index_id, offset);
}

void fragment() {

	vec2 uv = UV;
	vec2 uv2 = UV2;

	vec3 region_uv = get_index_uv(uv2);
	const vec3 offsets = vec3(0, 1, 2);
	vec2 index_id = floor(uv);
	vec2 weight = min(fract(uv), 1.0 - 1e-7);
	vec2 invert = 1.0 - weight;
	vec4 weights = vec4(
		invert.x * weight.y,
		weight.x * weight.y,
		weight.x * invert.y,
		invert.x * invert.y
	);

	ivec3 index[4];

	index[3] = get_index_coord(index_id + offsets.xx);
	bool idx_fast = index[3].z >= 0 && max(index[3].x, index[3].y) < int(_region_size) - 2;
	if (idx_fast) {
		index[0] = index[3] + ivec3(0, 1, 0);
		index[1] = index[3] + ivec3(1, 1, 0);
		index[2] = index[3] + ivec3(1, 0, 0);
	} else {
		index[0] = get_index_coord(index_id + offsets.xy);
		index[1] = get_index_coord(index_id + offsets.yy);
		index[2] = get_index_coord(index_id + offsets.yx);
	}

	vec3 base_ddx = dFdxCoarse(v_vertex);
	vec3 base_ddy = dFdyCoarse(v_vertex);

	float region_mip = log2(max(length(base_ddx.xz), length(base_ddy.xz)) * _vertex_density);
	bool bilerp = region_mip < 4.0 && any(greaterThan(ivec4(index[0].z, index[1].z, index[2].z, index[3].z), ivec4(-1)));

	vec3 index_normal[4];
	float h[4];

	float u = 0.0;
	float v = 0.0;

	h[3] = get_height(index[3], index_id, offsets.xx);
	h[2] = get_height(index[2], index_id, offsets.yx);
	h[0] = get_height(index[0], index_id, offsets.xy);
	index_normal[3] = normalize(vec3(h[3] - h[2] + u, _vertex_spacing, h[3] - h[0] + v));

	vec3 w_normal = index_normal[3];

	float bias = mix(mipmap_bias,
		depth_blur + 1.,
		smoothstep(0.0, 1.0, (v_vertex_xz_dist - bias_distance) *  0.0009765625 ));
	base_ddx *= bias;
	base_ddy *= bias;

	vec4 color_map = region_uv.z > -1.0 ? textureLod(_color_maps, region_uv, region_mip) :  vec4(1.0, 1.0, 1.0, 0.5) ;

	if (bilerp) {

		vec4 col_map[4];
		col_map[3] = index[3].z > -1 ? texelFetch(_color_maps, index[3], 0) :  vec4(1.0, 1.0, 1.0, 0.5) ;

		col_map[0] = index[0].z > -1 ? texelFetch(_color_maps, index[0], 0) :  vec4(1.0, 1.0, 1.0, 0.5) ;
		col_map[1] = index[1].z > -1 ? texelFetch(_color_maps, index[1], 0) :  vec4(1.0, 1.0, 1.0, 0.5) ;
		col_map[2] = index[2].z > -1 ? texelFetch(_color_maps, index[2], 0) :  vec4(1.0, 1.0, 1.0, 0.5) ;

		color_map =
		col_map[0] * weights[0] +
		col_map[1] * weights[1] +
		col_map[2] * weights[2] +
		col_map[3] * weights[3] ;

		h[1] = get_height(index[1], index_id, offsets.yy);

		ivec3 i4, i5, i6, i7;
		if (idx_fast) {
			i4 = index[3] + ivec3(1, 2, 0);
			i5 = index[3] + ivec3(2, 1, 0);
			i6 = index[3] + ivec3(2, 0, 0);
			i7 = index[3] + ivec3(0, 2, 0);
		} else {
			i4 = get_index_coord(index_id + offsets.yz);
			i5 = get_index_coord(index_id + offsets.zy);
			i6 = get_index_coord(index_id + offsets.zx);
			i7 = get_index_coord(index_id + offsets.xz);
		}

		float h_4 = get_height(i4, index_id, offsets.yz);
		float h_5 = get_height(i5, index_id, offsets.zy);
		float h_6 = get_height(i6, index_id, offsets.zx);
		float h_7 = get_height(i7, index_id, offsets.xz);

		index_normal[0] = normalize(vec3(h[0] - h[1] + u, _vertex_spacing, h[0] - h_7 + v));
		index_normal[1] = normalize(vec3(h[1] - h_5 + u, _vertex_spacing, h[1] - h_4 + v));
		index_normal[2] = normalize(vec3(h[2] - h_6 + u, _vertex_spacing, h[2] - h[1] + v));

		w_normal =
		index_normal[0] * weights[0] +
		index_normal[1] * weights[1] +
		index_normal[2] * weights[2] +
		index_normal[3] * weights[3] ;
	}

	vec3 w_tangent = normalize(cross(w_normal, vec3(0.0, 0.0, 1.0)));
	vec3 w_binormal = normalize(cross(w_normal, w_tangent));
	mat3 TNB = mat3(w_tangent, w_normal, w_binormal);

	if (flat_terrain_normals) {
		NORMAL = normalize(cross(dFdyCoarse(VERTEX), dFdxCoarse(VERTEX)));
		TANGENT = normalize(cross(NORMAL, VIEW_MATRIX[2].xyz));
		BINORMAL = normalize(cross(NORMAL, TANGENT));
	} else {
		NORMAL = mat3(VIEW_MATRIX) * w_normal;
		TANGENT = mat3(VIEW_MATRIX) * w_tangent;
		BINORMAL = mat3(VIEW_MATRIX) * w_binormal;
	}

	uvec4 control = uvec4(floatBitsToUint(texelFetch(_control_maps, index[3], 0).r));
	if (bilerp) {
		control = uvec4(
			floatBitsToUint(texelFetch(_control_maps, index[0], 0).r),
			floatBitsToUint(texelFetch(_control_maps, index[1], 0).r),
			floatBitsToUint(texelFetch(_control_maps, index[2], 0).r),
			control[3]);
	}

	ivec4 t_id[2] = {ivec4(control >> uvec4(27u) & uvec4(0x1Fu)),
		ivec4(control >> uvec4(22u) & uvec4(0x1Fu))};
	ivec2 texture_ids[4] = ivec2[4](
		ivec2(t_id[0].x, t_id[1].x),
		ivec2(t_id[0].y, t_id[1].y),
		ivec2(t_id[0].z, t_id[1].z),
		ivec2(t_id[0].w, t_id[1].w));

	vec4 weights_id_1 = vec4(control >> uvec4(14u) & uvec4(0xFFu)) *  0.003921568627450 ;
	vec4 weights_id_0 = 1.0 - weights_id_1;
	vec2 t_weights[4] = vec2[4](
		vec2(weights_id_0[0], weights_id_1[0]),
		vec2(weights_id_0[1], weights_id_1[1]),
		vec2(weights_id_0[2], weights_id_1[2]),
		vec2(weights_id_0[3], weights_id_1[3]));

	if (bilerp) {
		t_weights = {vec2(0), vec2(0), vec2(0), vec2(0)};
		weights_id_0 *= weights;
		weights_id_1 *= weights;
		for (int i = 0; i < 4; i++) {
			vec2 w_0 = vec2(weights_id_0[i]);
			vec2 w_1 = vec2(weights_id_1[i]);
			ivec2 id_0 = texture_ids[i].xx;
			ivec2 id_1 = texture_ids[i].yy;
			t_weights[0] += fma(w_0, vec2(equal(texture_ids[0], id_0)), w_1 * vec2(equal(texture_ids[0], id_1)));
			t_weights[1] += fma(w_0, vec2(equal(texture_ids[1], id_0)), w_1 * vec2(equal(texture_ids[1], id_1)));
			t_weights[2] += fma(w_0, vec2(equal(texture_ids[2], id_0)), w_1 * vec2(equal(texture_ids[2], id_1)));
			t_weights[3] += fma(w_0, vec2(equal(texture_ids[3], id_0)), w_1 * vec2(equal(texture_ids[3], id_1)));
		}
	}

	material mat = material(vec4(0.0), vec4(0.0), 0., 0., 0., 0., vec4(0.0));

	accumulate_material(base_ddx, base_ddy, TNB, weights[3], index[3], control[3], t_weights[3],
		texture_ids[3], index_normal[3], h[3], mat);

	if (bilerp) {
		accumulate_material(base_ddx, base_ddy, TNB, weights[2], index[2], control[2], t_weights[2],
			texture_ids[2], index_normal[2], h[2], mat);
		accumulate_material(base_ddx, base_ddy, TNB, weights[1], index[1], control[1], t_weights[1],
			texture_ids[1], index_normal[1], h[1], mat);
		accumulate_material(base_ddx, base_ddy, TNB, weights[0], index[0], control[0], t_weights[0],
			texture_ids[0], index_normal[0], h[0], mat);
	}

	float weight_inv = 1.0 / max(mat.total_weight, 1e-8);
	mat.albedo_height *= weight_inv;
	mat.normal_rough *= weight_inv;
	mat.normal_map_depth *= weight_inv;
	mat.ao *= weight_inv;
	mat.ao_affect *= weight_inv;

	vec3 normal_map = fma(normalize(mat.normal_rough.xzy), vec3(0.5), vec3(0.5));
	float distant_normal_amplifier = clamp(max(length(base_ddx.xz), length(base_ddy.xz)), 1., distant_normal_scale);
	mat.normal_map_depth *= distant_normal_amplifier;

	{
		float noise1 = texture(noise_texture, rotate_vec2(fma(uv, vec2(noise1_scale * .1), noise1_offset) , vec2(cos(noise1_angle), sin(noise1_angle)))).r;
		float noise2 = texture(noise_texture, uv * noise2_scale * .1).r;
		vec3 macrov = mix(macro_variation1, vec3(1.), noise1);
		macrov *= mix(macro_variation2, vec3(1.), noise2);
		mat.albedo_height.rgb *= mix(vec3(1.0), macrov, clamp(w_normal.y + macro_variation_slope, 0., 1.));
	}

	float wetness = fma(color_map.a, -2., 1.);
	float roughness = clamp(mat.normal_rough.a - wetness, 0., 1.);

	float terrain_facing_light = clamp(dot(w_normal, normalize(_light_direction)), 0.0, 1.0);
	float specular = 1. - mat.normal_rough.a;
	specular *= mix(0.0, 1.0, terrain_facing_light);
	specular = clamp(specular + wetness, 0., 1.);

	// Climate, season, and weather.
	Climate here = climate_at(v_vertex);
	vec4 kinds = mat.kinds * weight_inv;
	vec3 paint = mat.albedo_height.rgb * color_map.rgb;
	// Far away the ground alone is the meadow, so it takes the colours of the grass, and near the
	// eye the shade between the blades.
	float open_grass = smoothstep(8.0, 60.0, v_vertex_xz_dist);
	vec3 meadow = meadow_paint(v_vertex.xz, mix(0.44, 0.63, open_grass) + (mat.albedo_height.g - 0.3) * 0.25);
	paint = mix(paint, meadow, kinds.x * mix(0.85, 1.0, open_grass));
	// The bumps of the ground's picture turn into stripes where it is seen at a flat angle.
	mat.normal_map_depth *= 1.0 - kinds.x * open_grass;
	float blotch = climate_blotch(v_vertex.xz * 0.23) * 0.65 + climate_blotch(v_vertex.xz * 0.031 + 4.0) * 0.35;
	float tone = clamp(dot(paint, vec3(0.3, 0.6, 0.1)) * 3.2, 0.0, 1.4);
	vec3 straw = mix(vec3(0.66, 0.46, 0.15), vec3(0.47, 0.42, 0.31), season_share.w);
	// The district's own colour lies in soft drifts on grass, sand, and snow.
	vec4 field = district_tint(field_map, v_vertex.xz);
	float drift = field.a * mix(0.55, 1.0, blotch) * (kinds.x + (1.0 - kinds.x) * smoothstep(0.02, 0.3, max(here.desert, here.cold)));
	paint = mix(paint, field.rgb * mix(0.55, 1.05, clamp(tone, 0.0, 1.0)), drift * 0.62);
	float autumn = smoothstep(blotch * 0.5, blotch * 0.5 + 0.5, season_share.z);
	float faded = max(max(here.dry * 0.9, autumn * 0.72), season_share.w * 0.68);
	vec3 green = paint * mix(vec3(1.0), vec3(1.02, 1.08, 0.86), season_share.x) * mix(vec3(1.0), vec3(0.84, 0.95, 0.80), season_share.y);
	paint = mix(paint, mix(green, straw * tone, faded), kinds.x);
	// Summer pushes the snow line up, and alpine grass shows below it.
	float open_ground = smoothstep(blotch * 0.75, blotch * 0.75 + 0.1, here.thaw) * kinds.z;
	vec3 alpine = mix(vec3(0.30, 0.29, 0.27), vec3(0.17, 0.34, 0.08), smoothstep(0.55, 0.8, w_normal.y));
	paint = mix(paint, alpine * (0.75 + 0.4 * mat.albedo_height.g), open_ground);
	// Snow settles in patches that grow together, and never on a cliff.
	float cover = smoothstep(blotch * 0.62 + 0.28, blotch * 0.62 + 0.36, here.snow) * smoothstep(0.62, 0.78, w_normal.y);
	float meadow_here = kinds.x * (1.0 - cover) * smoothstep(0.55, 0.8, w_normal.y);
	paint *= mix(vec3(1.0), mix(MEADOW_SHADE, MEADOW_LIT, meadow_mass(meadow_lean(v_vertex.xz), _light_direction)), meadow_here * (1.0 - 0.75 * smoothstep(60.0, 200.0, v_vertex_xz_dist)));
	paint *= 1.0 + meadow_gust(v_vertex.xz, TIME) * (1.0 + weather_now.z * 1.6) * vec3(0.24, 0.20, 0.16) * meadow_here * open_grass;
	paint = mix(paint, SNOW_LIT * (0.94 + 0.06 * blotch), cover);
	mat.normal_map_depth *= 1.0 - cover * 0.8;
	float wet = here.wet * (1.0 - cover) * (1.0 - kinds.z * 0.8);
	if (wet > 0.01) {
		// Puddles stand on level soil, sand, and trodden grass.
		float pool = smoothstep(0.66, 0.69, climate_blotch(v_vertex.xz * 0.37 + 9.0) + wet * 0.1);
		pool *= smoothstep(0.985, 0.997, w_normal.y) * smoothstep(0.35, 0.9, wet) * (1.0 - kinds.x * 0.75);
		paint = soaked(paint, wet * mix(1.0, 0.55, kinds.x)) * (1.0 - 0.3 * pool);
		float glance = pow(1.0 - clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0), 4.0);
		float mirror = glance * mix(wet * 0.16 * (1.0 - kinds.x * 0.7), 0.8, pool) + pool * 0.1;
		if (pool > 0.01 && v_vertex_xz_dist < 30.0) {
			mirror += rain_rings(v_vertex.xz * 1.4, TIME, weather_now.x) * pool * 0.2;
		}
		paint *= 1.0 - mirror * 0.7;
		EMISSION = sky_mirror.rgb * mirror;
		roughness = mix(roughness, 0.45, wet * 0.6 * (1.0 - kinds.x * 0.6));
		mat.normal_map_depth *= 1.0 - pool;
	}

	ALBEDO = paint;
	ROUGHNESS = roughness;
	SPECULAR = specular;

	NORMAL_MAP = normal_map;
	NORMAL_MAP_DEPTH = mat.normal_map_depth;
	AO = clamp(mat.ao, 0., 1.);
	AO_LIGHT_AFFECT = mat.ao_affect;

}
