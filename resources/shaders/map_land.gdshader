shader_type canvas_item;
render_mode unshaded;
// The land of the map. Every line is decided here for each pixel from heights and distances,
// so it is as thin and as sharp in a close look as in a view of the whole world.

uniform sampler2D height : filter_linear_mipmap, repeat_disable;
uniform sampler2D ground : filter_linear_mipmap, repeat_disable;
uniform sampler2D ground_more : filter_linear_mipmap, repeat_disable;
uniform sampler2D crowns_and_houses : filter_linear, repeat_disable;
uniform sampler2D shores_and_streets : filter_linear, repeat_disable;
// How open each part of the land is; white is seen.
uniform sampler2D veil : filter_linear_mipmap, repeat_disable;

// The place in the world at `heart`, in pixels of this picture, and pixels for each metre.
uniform vec2 middle = vec2(0.0);
uniform vec2 heart = vec2(800.0, 450.0);
uniform vec2 extent = vec2(1600.0, 900.0);
uniform float scale = 1.0;
// How far the map is turned, in radians.
uniform float turn = 0.0;
// Pixels that the upper edge of the picture is shifted to the right; the small map leans.
uniform float lean = 0.0;
// The square of land in the pictures, and the part that can be reached: low and high corner.
uniform vec2 origin = vec2(-1024.0);
uniform float side = 2048.0;
uniform vec4 limit = vec4(-1024.0, -1024.0, 1024.0, 1024.0);

const float REACH = 16.0;
const vec3 INK = vec3(0.045, 0.045, 0.06);

const vec3 GRASS = vec3(0.345, 0.43, 0.30);
const vec3 SOIL = vec3(0.41, 0.375, 0.29);
const vec3 ROCK = vec3(0.40, 0.41, 0.44);
const vec3 SNOW = vec3(0.77, 0.80, 0.85);
const vec3 SAND = vec3(0.70, 0.60, 0.42);
const vec3 RED_ROCK = vec3(0.56, 0.33, 0.25);
const vec3 WATER = vec3(0.17, 0.27, 0.37);
const vec3 DEEP = vec3(0.10, 0.16, 0.24);
const vec3 ICE = vec3(0.62, 0.74, 0.82);
const vec3 STREET = vec3(0.60, 0.59, 0.58);
const vec3 HOUSE = vec3(0.17, 0.17, 0.21);

varying vec2 place;

void vertex() {
	vec2 at = (UV * extent - heart) / scale;
	place = middle + mat2(vec2(cos(turn), sin(turn)), vec2(-sin(turn), cos(turn))) * at;
}

// Smooth between texels, from four linear reads.
vec4 smooth_read(sampler2D map, vec2 uv, float level) {
	vec2 size = vec2(textureSize(map, 0));
	vec2 at = uv * size - 0.5;
	vec2 f = fract(at);
	vec2 base = at - f;
	vec2 w0 = (1.0 - f) * (1.0 - f) * (1.0 - f) / 6.0;
	vec2 w1 = (4.0 - 6.0 * f * f + 3.0 * f * f * f) / 6.0;
	vec2 w3 = f * f * f / 6.0;
	vec2 w2 = 1.0 - w0 - w1 - w3;
	vec2 low = w0 + w1;
	vec2 high = w2 + w3;
	vec2 a = (base - 0.5 + w1 / low + 0.0) / size;
	vec2 b = (base + 1.5 + w3 / high) / size;
	return mix(
		mix(textureLod(map, b, level), textureLod(map, vec2(a.x, b.y), level), low.x),
		mix(textureLod(map, vec2(b.x, a.y), level), textureLod(map, a, level), low.x), low.y);
}

// 1 inside an edge and 0 outside, with one pixel between them.
float side_of(float distance_in, float pixel) {
	return clamp(distance_in / pixel + 0.5, 0.0, 1.0);
}

float band(float value, float pixel, float width) {
	return clamp(width * 0.5 + 0.5 - abs(value) / pixel, 0.0, 1.0);
}

float hash(vec2 at) {
	return fract(sin(dot(at, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 at) {
	vec2 cell = floor(at);
	vec2 f = smoothstep(0.0, 1.0, fract(at));
	return mix(mix(hash(cell), hash(cell + vec2(1.0, 0.0)), f.x), mix(hash(cell + vec2(0.0, 1.0)), hash(cell + 1.0), f.x), f.y);
}

void fragment() {
	// Metres across one pixel of the monitor.
	float pixel = max(length(dFdx(place)), 0.0001);
	vec2 uv = (place - origin) / side;
	float level = max(log2(pixel / 2.0), 0.0);

	// Heights and slopes.
	// From afar only the large shapes of the rock are worth a tone.
	float far = smoothstep(0.8, 2.2, pixel);
	float reach = max(2.0, pixel * (1.0 + far));
	float smoother = level + far * 1.4;
	vec2 step_x = vec2(reach / side, 0.0);
	float up = smooth_read(height, uv, level).r;
	vec2 slope = vec2(
		smooth_read(height, uv + step_x, smoother).r - smooth_read(height, uv - step_x, smoother).r,
		smooth_read(height, uv + step_x.yx, smoother).r - smooth_read(height, uv - step_x.yx, smoother).r) / (reach * 2.0);
	vec3 normal = normalize(vec3(-slope.x * 1.7, 1.0, -slope.y * 1.7));
	float light = dot(normal, normalize(vec3(-0.55, 0.72, -0.5)));

	// The kind of ground that is strongest here wins almost all of the pixel.
	vec4 first = pow(smooth_read(ground, uv, max(level - 1.0, 0.0)), vec4(7.0));
	vec4 raw_more = smooth_read(ground_more, uv, max(level - 1.0, 0.0));
	vec4 raw = smooth_read(ground, uv, max(level - 1.0, 0.0));
	float red = pow(raw_more.r, 7.0);
	float grass = pow(clamp(1.0 - dot(raw, vec4(1.0)) - raw_more.r, 0.0, 1.0), 7.0);
	float whole = first.r + first.g + first.b + first.a + red + grass + 0.00001;
	vec3 land = (SOIL * first.r + ROCK * first.g + SNOW * first.b + SAND * first.a + RED_ROCK * red + GRASS * grass) / whole;
	float snowy = first.b / whole;

	// Light falls from the north-west in three plain tones.
	float soft = 0.025 + far * 0.05;
	float tone = 0.80 + 0.13 * smoothstep(0.62 - soft, 0.62 + soft, light) + 0.13 * smoothstep(0.86 - soft, 0.86 + soft, light);
	tone -= 0.16 * (1.0 - smoothstep(0.42 - soft, 0.42 + soft, light));
	tone = mix(tone, 0.86, first.g / whole * far * 0.5);
	land *= tone + (light - 0.72) * 0.22;

	// Lines of equal height: every ten metres in a close look, every fifty from afar.
	float rise = max(length(slope), 0.02) * pixel;
	float fine = abs(fract(up / 10.0 - 0.5) - 0.5) * 10.0;
	float bold = abs(fract(up / 50.0 - 0.5) - 0.5) * 50.0;
	float near = smoothstep(1.7, 0.8, pixel);
	land = mix(land, INK, band(fine, rise, 1.0) * 0.20 * near * step(0.03, length(slope)));
	land = mix(land, INK, band(bold, rise, 1.6) * 0.34 * step(0.03, length(slope)));

	// Woods: a dark tone from afar, single crowns in a close look.
	vec2 firm = texture(crowns_and_houses, uv).rg;
	vec2 long_edges = texture(shores_and_streets, uv).rg;
	vec4 sides = (vec4(firm.r, long_edges.g, firm.g, long_edges.r) - 0.5) * 2.0 * REACH;
	vec3 leaf = mix(land * vec3(0.60, 0.70, 0.62), vec3(0.42, 0.50, 0.55), snowy * 0.75);
	float wood = smoothstep(0.30, 0.42, raw_more.g + (noise(place / 9.0) - 0.5) * 0.18);
	float single = smoothstep(1.9, 1.0, pixel);
	land = mix(land, leaf, wood * mix(0.85, 0.35, single));
	float crown = side_of(sides.r, pixel);
	float lit = side_of((texture(crowns_and_houses, uv + vec2(1.1, 1.1) / side).r - 0.5) * 2.0 * REACH - 0.6, pixel);
	land = mix(land, leaf * mix(0.72, 1.12, lit), crown * single);

	// Water with lines along its shore.
	float shore = sides.a;
	vec3 water = mix(WATER, DEEP, smoothstep(2.0, REACH, shore) * 0.8);
	water = mix(water, water * 1.45, band(shore - 4.5 - max(pixel - 1.0, 0.0) * 2.0, pixel, 1.0) * 0.55);
	water = mix(water, water * 1.3, band(shore - 9.0 - max(pixel - 1.0, 0.0) * 4.0, pixel, 1.0) * 0.45);
	// Long quiet strokes on the open sea.
	float swell = noise(vec2(place.x / 46.0, place.y / 5.0));
	water *= 1.0 + 0.16 * smoothstep(0.80, 0.84, swell) * smoothstep(12.0, 15.5, shore);
	land = mix(land, water, side_of(shore, pixel));
	land = mix(land, INK, band(shore, pixel, 1.6) * 0.65);
	float frozen = smoothstep(0.46, 0.54, raw_more.b);
	land = mix(land, ICE * (0.86 + 0.18 * step(0.5, noise(vec2(place.x + place.y, place.y - place.x) / vec2(26.0, 5.0)))), frozen);
	land = mix(land, INK, smoothstep(0.38, 0.46, raw_more.b) * (1.0 - smoothstep(0.52, 0.60, raw_more.b)) * 0.5);

	// Streets, bridges, and houses with a hard shadow.
	float way = side_of(sides.g, pixel);
	land = mix(land, INK, side_of(sides.g + 1.0, pixel) * 0.45);
	land = mix(land, STREET, way);
	float shadow = side_of((texture(crowns_and_houses, uv - vec2(2.2, 2.6) / side).g - 0.5) * 2.0 * REACH, pixel);
	float house = side_of(sides.b, pixel);
	land = mix(land, INK, max(shadow, house) * 0.75);
	land = mix(land, mix(HOUSE, vec3(0.86, 0.85, 0.82), band(sides.b - 1.2, pixel, 1.2 / max(pixel, 0.5)) * 0.8), house);

	// What nobody has seen yet lies under ink: only shores show through it.
	float open = smooth_read(veil, uv, 0.0).r + (noise(place / 14.0) - 0.5) * 0.22 + (noise(place / 5.0) - 0.5) * 0.08;
	float line = abs(fract((UV.x * extent.x + UV.y * extent.y * 0.28) / 9.0) - 0.5) * 9.0;
	vec3 hidden = INK + vec3(0.028, 0.028, 0.036) * smoothstep(1.4, 0.6, line);
	hidden = mix(hidden, vec3(0.30, 0.31, 0.36), band(shore, pixel, 1.4) * 0.6);
	float seen = smoothstep(0.46, 0.50, open);
	vec3 color = mix(hidden, land, seen);
	color = mix(color, INK, smoothstep(0.40, 0.47, open) * (1.0 - smoothstep(0.47, 0.56, open)) * 0.7);

	// Land beyond the walls is there to look at only.
	vec2 wall = max(limit.xy - place, place - limit.zw);
	float off = side_of(max(wall.x, wall.y), pixel);
	color = mix(color, mix(INK, color, 0.35) + 0.03 * smoothstep(1.4, 0.6, line), off);
	color = mix(color, vec3(0.96, 0.96, 0.93), band(max(wall.x, wall.y), pixel, 1.5) * 0.4);

	// Nothing lies beyond the end of the world.
	vec2 past = abs(place - origin - side * 0.5) - side * 0.5;
	float beyond = side_of(max(past.x, past.y), pixel);
	color = mix(color, INK * 0.6, beyond);
	color = mix(color, vec3(0.96, 0.96, 0.93), band(max(past.x, past.y), pixel, 2.0) * 0.5 * step(lean, 0.5));

	float alpha = 1.0;
	if (lean > 0.0) {
		vec2 at = UV * extent;
		float shift = lean * (1.0 - UV.y);
		float width = length(vec2(1.0, lean / extent.y));
		float inside = min(min((at.x - shift) / width, (extent.x - lean + shift - at.x) / width), min(at.y, extent.y - at.y));
		alpha = side_of(inside, max(length(dFdx(at)), 0.0001));
	}
	COLOR = vec4(color, alpha);
}
