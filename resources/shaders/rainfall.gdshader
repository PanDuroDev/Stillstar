shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;
// Rain and snow around the camera, placed from the time alone. See rainfall.gd.

global uniform vec4 sky_tint;
global uniform vec4 sky_mirror;

// Height of the first thing under the open sky, and whether it is water. It repeats.
uniform sampler2D cover_map : filter_nearest, repeat_enable;
uniform float cover_reach = 48.0;
uniform vec3 box = vec3(27.0, 18.0, 27.0);
uniform bool is_snow = false;
uniform float amount = 0.0;
// Metres per second, and metres fallen since the start.
uniform vec3 speed = vec3(1.0, -21.0, 0.6);
uniform vec3 travel = vec3(0.0);

varying float v_alpha;

void vertex() {
	vec3 chance = VERTEX;
	float own = fract(UV2.y);
	// Small drops lag behind great ones.
	float pace = mix(0.8, 1.15, own);
	vec3 place = chance * box + travel * pace;
	if (is_snow) {
		place += vec3(sin(TIME * 0.9 + own * 40.0), 0.0, cos(TIME * 0.7 + own * 55.0)) * 0.45;
	}
	vec3 corner = CAMERA_POSITION_WORLD - box * 0.5;
	place = corner + mod(place - corner, box);
	float cover = textureLod(cover_map, place.xz / cover_reach, 0.0).r;
	vec3 to_eye = CAMERA_POSITION_WORLD - place;
	float away = length(to_eye);
	vec2 side = UV - 0.5;
	float shown = step(UV2.x, amount) * step(cover, place.y);
	// The last metres of the box fade out, and nothing pops up in front of the lens.
	v_alpha = smoothstep(box.x * 0.5, box.x * 0.36, away) * smoothstep(0.5, 1.6, away);
	vec3 offset;
	if (is_snow) {
		float size = mix(0.05, 0.12, own * own) * (1.0 + 0.03 * away);
		vec3 right = INV_VIEW_MATRIX[0].xyz;
		vec3 up = INV_VIEW_MATRIX[1].xyz;
		offset = (right * side.x + up * side.y) * size;
		// In a blizzard the flakes blur into streaks.
		offset += speed * (side.y * smoothstep(6.0, 18.0, length(speed)) * 0.022);
	} else {
		vec3 along = normalize(speed);
		vec3 across = normalize(cross(along, to_eye));
		// Never thinner than a pixel, or far rain would sparkle; thin rain is fainter instead.
		float width = mix(0.009, 0.016, own);
		float pixel = away * 1.3 / VIEWPORT_SIZE.y;
		v_alpha *= min(width / pixel, 1.0) * mix(0.5, 1.0, own);
		offset = along * side.y * mix(0.4, 0.95, own) + across * side.x * max(width, pixel);
	}
	VERTEX = (place + offset * shown);
	if (shown < 0.5 || v_alpha < 0.004) {
		VERTEX = CAMERA_POSITION_WORLD;
	}
}

void fragment() {
	vec2 from = UV * 2.0 - 1.0;
	if (is_snow) {
		ALBEDO = vec3(0.97, 0.99, 1.0) * mix(sky_tint.rgb, vec3(1.0), 0.12);
		ALPHA = v_alpha * (1.0 - smoothstep(0.35, 1.0, length(from)));
	} else {
		ALBEDO = mix(sky_mirror.rgb, sky_tint.rgb, 0.6);
		// Bright at the lower end, as a painter draws a falling drop.
		ALPHA = v_alpha * smoothstep(1.0, 0.0, abs(from.x) * 0.5) * smoothstep(-1.0, 0.8, from.y) * 0.75;
	}
}
