shader_type spatial;
// Painted look for the ruined cities, camps, house, and landmarks, whose models come from
// tools/build_ruins.py and tools/build_place_models.py.
// COLOR is the paint in sRGB, UV.x the kind of surface, UV.y how near a break is, and
// UV2.x a painted shade. One material covers every building, so that they draw together.
render_mode specular_disabled;

#include "climate.gdshaderinc"

uniform sampler2D detail_texture : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 shade_tint : source_color = vec3(0.6, 0.62, 0.86);
uniform vec3 frame_color : source_color = vec3(0.2, 0.22, 0.34);
uniform vec3 circuit_color : source_color = vec3(0.32, 0.9, 1.0);
uniform vec3 moss_color : source_color = vec3(0.44, 0.65, 0.27);
uniform float moss_coverage : hint_range(0.0, 1.0) = 0.15;
uniform vec3 dust_color : source_color = vec3(0.78, 0.72, 0.64);
uniform float dust_coverage : hint_range(0.0, 1.0) = 0.15;
uniform float glow_energy = 0.9;

const int PANEL = 1;
const int SOLAR = 2;
const int GLASS = 3;
const int GLOW = 4;
const int METAL = 5;
const int ASPHALT = 6;
const int PAVING = 7;
const int WOOD = 8;
const int CLOTH = 9;
const int TILE = 10;
const int LEAF = 11;
const int ROCK = 12;
const int CRYSTAL = 13;

varying vec3 v_model;
varying vec3 v_model_normal;
varying vec3 v_world;
varying vec3 v_world_normal;
varying vec3 v_paint;
varying flat float v_phase;
// Snow, wet, and thirst.
varying vec3 v_state;

void vertex() {
	int kind = int(UV.x + 0.5);
	if (kind == CLOTH || kind == LEAF) {
		// Cloth and leaves move a little, all vertices of one place alike.
		vec3 at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		float wind = 0.35 + weather_now.z;
		float beat = TIME * (kind == CLOTH ? 2.6 : 1.3) + at.x * 0.9 + at.z * 0.7 + at.y * 1.3;
		VERTEX += vec3(0.4, 0.0, 1.0) * sin(beat) * (kind == CLOTH ? 0.07 : 0.05) * wind * smoothstep(0.7, 2.2, VERTEX.y);
	}
	v_model = VERTEX;
	v_model_normal = NORMAL;
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_paint = pow(COLOR.rgb, vec3(2.2));
	v_phase = fract(dot(MODEL_MATRIX[3].xz, vec2(0.137, 0.271)));
	Climate here = climate_at(v_world);
	v_state = vec3(here.snow, here.wet, max(max(here.dry, season_share.z * 0.7), season_share.w * 0.5));
}

float detail_tone(vec3 p, vec3 weight) {
	return texture(detail_texture, p.zy).r * weight.x
		+ texture(detail_texture, p.xz).r * weight.y
		+ texture(detail_texture, p.xy).r * weight.z;
}

vec2 cell_point(vec2 cell) {
	return fract(sin(vec2(dot(cell, vec2(127.1, 311.7)), dot(cell, vec2(269.5, 183.3)))) * 43758.5453);
}

// Distance to the nearest border between random cells: a net of cracks.
float cracks(vec2 p) {
	vec2 cell = floor(p);
	vec2 place = fract(p);
	float first = 8.0;
	float second = 8.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 near = vec2(float(x), float(y));
			float d = length(near + cell_point(cell + near) - place);
			if (d < first) {
				second = first;
				first = d;
			} else {
				second = min(second, d);
			}
		}
	}
	return second - first;
}

// 1 between the blocks of a wall laid in rows; w softens far lines away.
float joints(vec2 p, vec2 size, float gap) {
	vec2 q = p / size;
	q.x += 0.5 * mod(floor(q.y), 2.0);
	vec2 edge = min(fract(q), 1.0 - fract(q)) * size;
	vec2 blur = fwidth(p) * 0.8 + 0.001;
	vec2 line = 1.0 - smoothstep(vec2(gap) - blur * 0.5, vec2(gap) + blur, edge);
	line *= clamp(1.6 - blur / (size * 0.35), 0.0, 1.0);
	return max(line.x, line.y);
}

void fragment() {
	int kind = int(UV.x + 0.5);
	float damage = UV.y;
	vec3 weight = pow(abs(v_model_normal), vec3(6.0));
	weight /= weight.x + weight.y + weight.z;
	vec3 facing = pow(abs(v_world_normal), vec3(6.0));
	float broad = detail_tone(v_world * 0.07, facing / (facing.x + facing.y + facing.z));
	float detail = detail_tone(v_model * 0.33, weight);
	// Coordinates across a wall: along it, and up.
	vec2 wall = abs(v_model_normal.y) > 0.75 ? v_model.xz
		: vec2(dot(v_model.xz, normalize(vec2(-v_model_normal.z, v_model_normal.x))), v_model.y);
	float upright = 1.0 - smoothstep(0.35, 0.6, abs(v_world_normal.y));
	vec3 paint = v_paint;
	float shade = UV2.x;

	vec3 live = vec3(0.0);
	if (kind == PANEL) {
		// Cladding falls off near a break and shows the ribbed frame beneath, with a bright rim.
		float fallen = damage * 1.2 + (detail - 0.5) * 1.3 + (broad - 0.5) * 0.9 - 0.7;
		float bare = smoothstep(0.0, 0.03, fallen);
		float rim = smoothstep(-0.07, -0.02, fallen) * (1.0 - bare);
		// Wide plates, some a shade darker, with thin seams.
		vec2 size = vec2(1.9, 1.15);
		vec2 plate = vec2(wall.x / size.x + 0.5 * mod(floor(wall.y / size.y), 2.0), wall.y / size.y);
		float seam = joints(wall, size, 0.014) * upright;
		float chance = cell_point(floor(plate)).x;
		paint *= mix(1.0, mix(0.86, 1.03, chance), step(0.62, chance) * upright);
		paint = mix(paint, paint * vec3(0.52, 0.55, 0.72), seam);
		// Rain leaves streaks, and dirt climbs from the ground.
		float streak = texture(detail_texture, vec2(wall.x * 0.45, wall.y * 0.035)).r;
		paint *= mix(vec3(1.0), vec3(0.82, 0.83, 0.9), smoothstep(0.52, 0.66, streak) * upright * 0.7);
		paint = mix(paint, paint * vec3(0.74, 0.72, 0.74), smoothstep(1.2, 0.1, v_model.y + (detail - 0.5) * 2.4) * upright);
		paint = mix(paint, min(paint * 1.2 + 0.08, vec3(1.0)), rim);
		// The frame: slanted struts, and a few circuits that still carry power.
		float cross_line = min(abs(fract((wall.x + wall.y) * 0.9) - 0.5), abs(fract((wall.x - wall.y) * 0.9) - 0.5));
		float blur = fwidth(wall.x) + fwidth(wall.y);
		float strut = 1.0 - smoothstep(0.07, 0.09 + blur, cross_line);
		vec3 frame = frame_color * mix(0.65, 1.9, strut);
		float circuit = joints(wall + vec2(0.3, 0.6), vec2(2.6, 0.9), 0.02) * step(0.72, cell_point(floor(plate * 0.5)).y);
		paint = mix(paint, frame, bare);
		live = circuit_color * circuit * bare * 1.1;
	} else if (kind == SOLAR) {
		vec2 at = weight.y > 0.9 ? v_model.xz : vec2(dot(v_model.xz, normalize(vec2(-v_model_normal.z, v_model_normal.x) + 1e-4)), v_model.y * 1.3);
		vec2 cell = floor(at / vec2(0.7, 0.55));
		float joint = 1.0 - (1.0 - joints(at - vec2(0.35 * mod(floor(at.y / 0.55), 2.0), 0.0), vec2(0.7, 0.55), 0.022));
		paint *= 0.75 + 0.5 * cell_point(cell).y;
		paint = mix(paint, vec3(0.62, 0.8, 0.95), joint * 0.7);
	} else if (kind == GLASS) {
		// Two slanted glints, as painted on anime windows.
		float slant = fract((wall.x + wall.y * 0.8) * 0.42);
		float glint = smoothstep(0.55, 0.56, slant) * (1.0 - smoothstep(0.72, 0.73, slant))
			+ smoothstep(0.78, 0.79, slant) * (1.0 - smoothstep(0.83, 0.84, slant));
		paint = mix(mix(paint, vec3(0.32, 0.26, 0.62), 0.5 * fract(wall.y * 0.29)) * 0.8, vec3(0.75, 0.95, 1.0), glint * 0.65);
		shade = max(shade, 0.6);
		// By night a few rooms still have power, each behind its own window.
		if (weather_now.w > 0.01) {
			vec2 room = floor(wall / vec2(3.4, 3.1)) + floor(v_phase * 91.0);
			vec2 chance = cell_point(room);
			vec3 lamp = chance.y > 0.72 ? vec3(0.25, 0.75, 1.0) : mix(vec3(1.0, 0.50, 0.16), vec3(1.0, 0.72, 0.36), chance.y);
			vec2 inside = abs(fract(wall / vec2(3.4, 3.1)) - 0.5);
			live = lamp * step(chance.x, 0.2) * weather_now.w * (0.55 + 0.35 * glint);
			live *= 1.0 - 0.5 * smoothstep(0.2, 0.5, max(inside.x, inside.y));
		}
	} else if (kind == METAL) {
		// Scratched lacquer.
		float bare = smoothstep(0.6, 0.66, detail + damage * 0.12);
		paint = mix(paint, vec3(0.3, 0.32, 0.42), bare * 0.7);
	} else if (kind == ASPHALT) {
		float gap = cracks(v_world.xz * 0.42 + (detail - 0.5) * 0.7);
		float line = (1.0 - smoothstep(0.0, 0.05, gap)) * smoothstep(0.46, 0.56, broad + damage * 0.3);
		paint *= 0.9 + (detail - 0.5) * 0.45 + (broad - 0.5) * 0.3;
		paint = mix(paint, paint * 0.45, line);
	} else if (kind == PAVING) {
		float joint = joints(v_world.xz, vec2(1.6, 0.8), 0.02) * weight.y;
		vec2 q = v_world.xz / vec2(1.6, 0.8);
		q.x += 0.5 * mod(floor(q.y), 2.0);
		paint *= 0.88 + 0.2 * cell_point(floor(q)).x;
		paint = mix(paint, paint * vec3(0.56, 0.56, 0.66), joint);
	}

	bool is_soft = kind == CLOTH || kind == LEAF || kind == CRYSTAL;
	if (kind == WOOD) {
		// Boards with their grain, each a little different.
		bool lies = abs(v_model_normal.y) > 0.75;
		vec2 at = lies ? v_model.xz : vec2(wall.y, wall.x);
		float board = floor(at.y / 0.3);
		float grain = texture(detail_texture, vec2(at.x * 0.09 + board * 0.37, at.y * 0.9)).r;
		paint *= 0.86 + 0.26 * cell_point(vec2(board, 3.0)).x;
		paint = mix(paint, paint * vec3(0.66, 0.58, 0.6), smoothstep(0.5, 0.62, grain) * 0.6);
		float gap = abs(fract(at.y / 0.3) - 0.5) * 0.3;
		paint = mix(paint, paint * vec3(0.5, 0.42, 0.46), smoothstep(0.132, 0.143, gap) * clamp(1.5 - fwidth(at.y) * 12.0, 0.0, 1.0));
	} else if (kind == CLOTH) {
		float fold = sin(wall.x * 5.0 + sin(wall.y * 1.1) * 1.4);
		paint *= mix(vec3(0.82, 0.8, 0.9), vec3(1.05), smoothstep(-0.25, 0.1, fold));
	} else if (kind == TILE) {
		// Rows of round tiles, each row over the next one.
		vec2 side = abs(v_model_normal.x) > abs(v_model_normal.z) ? v_model.zy : v_model.xy;
		float row = side.y / 0.3;
		float along = side.x / 0.42 + 0.5 * mod(floor(row), 2.0);
		float chance = cell_point(vec2(floor(along), floor(row))).x;
		float near = clamp(1.5 - fwidth(side.x) * 6.0, 0.0, 1.0);
		paint *= mix(1.0, 0.8 + 0.36 * chance, near);
		float lip = smoothstep(0.22, 0.05, fract(row) + 0.25 * pow(abs(fract(along) - 0.5) * 2.0, 2.0) - 0.05);
		paint = mix(paint, paint * vec3(0.5, 0.48, 0.66), lip * near * step(0.1, v_world_normal.y));
	} else if (kind == LEAF) {
		// Masses of leaves: lit tufts over a deep shade.
		float tuft = texture(detail_texture, wall * 0.42 + v_model.y * 0.11).r * 0.6 + detail * 0.4;
		float lit = clamp(v_world_normal.y * 0.5 + 0.5, 0.0, 1.0);
		paint *= mix(vec3(0.5, 0.56, 0.74), vec3(1.16, 1.12, 0.98), smoothstep(0.32, 0.36, tuft * 0.62 + lit * 0.42 - 0.14) * 0.55 + smoothstep(0.5, 0.54, tuft * 0.62 + lit * 0.42 - 0.1) * 0.45);
		paint = mix(paint, vec3(0.55, 0.36, 0.13), v_state.z * 0.35);
	} else if (kind == ROCK) {
		// Layers of stone that wave a little, light and dark, as on the slopes of the land.
		float high = v_model.y + (broad - 0.5) * 2.2 + (detail - 0.5) * 0.7;
		float chance = cell_point(vec2(floor(high * 0.8), 7.0)).x;
		float edge = smoothstep(0.0, 0.22, fract(high * 0.8));
		float next = mix(cell_point(vec2(floor(high * 0.8) - 1.0, 7.0)).x, chance, edge);
		paint *= mix(vec3(0.66, 0.66, 0.82), vec3(1.16, 1.1, 1.0), next);
		paint *= mix(vec3(0.84, 0.84, 0.94), vec3(1.05), smoothstep(0.4, 0.6, detail));
	} else if (kind == CRYSTAL) {
		float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
		float facet = clamp(dot(v_world_normal, normalize(vec3(0.5, 0.7, 0.3))) * 0.5 + 0.5, 0.0, 1.0);
		paint = mix(paint * vec3(0.5, 0.5, 0.85), min(paint * 1.35 + 0.1, vec3(1.0)), facet);
		paint = mix(paint, vec3(0.95, 0.99, 1.0), rim * 0.55);
		live = v_paint * (0.10 + 0.5 * rim + 0.55 * weather_now.w * (0.5 + 0.5 * sin(TIME * 0.7 + v_model.y * 0.3)));
	}

	if (kind != GLOW && kind != GLASS) {
		// Tones gather into flat steps, as in a gouache painting.
		float tone = clamp(shade + (detail - 0.5) * 0.45, 0.0, 1.0);
		float stepped = (floor(tone * 4.0) + smoothstep(0.35, 0.65, fract(tone * 4.0))) / 4.0;
		tone = mix(tone, stepped, 0.55);
		paint *= mix(shade_tint * 0.62, vec3(1.06), tone);
		float up = smoothstep(0.55, 0.85, v_world_normal.y);
		float dust = smoothstep(0.02, 0.1, dust_coverage + (broad - 0.5) * 1.3 + (detail - 0.5) * 0.5 - 0.1);
		paint = mix(paint, dust_color * (0.7 + 0.4 * tone), is_soft ? 0.0 : dust * up * 0.6);
		float moss = smoothstep(0.0, 0.05, moss_coverage + (broad - 0.5) * 1.6 + (detail - 0.5) * 0.9 - 0.28);
		// Moss also creeps up the feet of walls.
		float foot = upright * smoothstep(0.7, 0.0, v_model.y + (detail - 0.5) * 2.6) * 0.7;
		vec3 moss_now = mix(moss_color, vec3(0.50, 0.38, 0.14), v_state.z * 0.8);
		paint = mix(paint, moss_now * (0.62 + 0.5 * tone + (detail - 0.5) * 0.4), is_soft ? 0.0 : max(moss * up, kind == PANEL ? foot * step(0.02, moss_coverage) : 0.0));
	}
	float up_face = smoothstep(0.55, 0.85, v_world_normal.y);
	if (v_state.x > 0.01 && kind != GLOW) {
		float lies = v_state.x + (broad - 0.5) * 0.9 + (detail - 0.5) * 0.35;
		paint = mix(paint, SNOW_LIT * (0.9 + detail * 0.12), smoothstep(0.42, 0.5, lies) * up_face);
	}
	if (v_state.y > 0.01) {
		// Wet streets mirror the sky, most of all in the hollows where water gathers.
		float pool = smoothstep(0.7, 0.73, climate_blotch(v_world.xz * 0.45) + (detail - 0.5) * 0.12 + v_state.y * 0.16) * up_face;
		pool *= smoothstep(0.2, 0.8, v_state.y);
		paint = soaked(paint, v_state.y * mix(0.45, 0.9, up_face)) * (1.0 - 0.35 * pool);
		float glance = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
		float mirror = mix(v_state.y * 0.22, 0.95, pool) * glance * max(up_face, 0.35) + pool * 0.08;
		if (pool > 0.01 && length(VERTEX) < 28.0) {
			mirror += rain_rings(v_world.xz * 1.4, TIME, weather_now.x) * pool * 0.22;
		}
		paint *= 1.0 - mirror * 0.6;
		live += sky_mirror.rgb * mirror;
	}
	if (kind == GLOW) {
		// Signs on failing power: most hold steady, and some blink out for a moment.
		float beat = fract(TIME * 0.23 + v_phase);
		float flicker = beat > 0.9 ? step(0.45, fract(beat * 47.0)) : 1.0;
		EMISSION = paint * glow_energy * mix(0.12, 1.0, flicker) * (1.0 + weather_now.w * 0.9);
		paint *= 0.55;
	}
	if (kind != GLOW) {
		EMISSION = live;
	}
	ALBEDO = paint;
	ROUGHNESS = 1.0;
}

void light() {
	float lit = smoothstep(0.0, 0.18, dot(NORMAL, LIGHT)) * ATTENUATION;
	vec3 shade = LIGHT_IS_DIRECTIONAL ? shade_tint * 0.22 : vec3(0.0);
	DIFFUSE_LIGHT += mix(shade, vec3(0.82), lit) * LIGHT_COLOR / PI;
}
