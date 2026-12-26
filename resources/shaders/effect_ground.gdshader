shader_type spatial;
// Pictures on the ground, thrown onto whatever the depth picture holds inside a flat box, so
// slopes, steps, and grass carry them without a cut edge. x and z of the box are the picture.
render_mode unshaded, cull_front, blend_mix, depth_draw_never, depth_test_disabled, shadows_disabled, fog_disabled;

#include "effect_tones.gdshaderinc"

uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;

// 0 shock with cracks, 1 a running ring, 2 the warning of a circle, 3 of a slice, 4 of a lane,
// 5 ground that goes on hurting, 6 the mark of a bullet, 7 a ring on water.
uniform int kind = 0;

const float BORDER = 0.09;

// Metres to the border of a danger area, positive within it. form.xy are its measures: half the
// angle for a slice, half the width and the length for a lane.
float area_inside(vec2 at, float reach) {
	float away = length(at);
	if (kind == 3) {
		// The slice opens along +z.
		float side = abs(atan(at.x, at.y));
		float gap = side > form.x + PI * 0.5 ? -away : side > form.x - PI * 0.5 ? sin(form.x - side) * away : away;
		return min(reach - away, gap);
	}
	if (kind == 4) {
		// play.y is the way of the lunge and play.z the depth of a body: beside the enemy a body
		// is struck a little outside the lane.
		float beside = abs(at.x) * (1.0 - play.z / max(length(vec2(at.x, max(at.y - play.y, 0.0))), max(play.z, 0.01)));
		return min(form.x - beside, min(at.y, form.y - at.y));
	}
	return reach - away;
}

void fragment() {
	vec4 seen = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, max(texture(depth_texture, SCREEN_UV).r, 0.00001), 1.0);
	vec3 from = (INV_VIEW_MATRIX * vec4(seen.xyz / seen.w, 1.0)).xyz - MODEL_MATRIX[3].xyz;
	if (kind == 7) {
		// Water leaves no depth, so a ripple lies on its own plane, behind whatever is nearer.
		vec3 eye = CAMERA_POSITION_WORLD - MODEL_MATRIX[3].xyz;
		vec3 up = normalize(MODEL_MATRIX[1].xyz);
		float way = dot(eye, up) / max(dot(eye - from, up), 0.0001);
		if (way > 1.0 || way < 0.0) {
			discard;
		}
		from = mix(eye, from, way);
	}
	vec3 sizes = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	vec3 metres = vec3(dot(from, MODEL_MATRIX[0].xyz) / sizes.x, dot(from, MODEL_MATRIX[1].xyz) / sizes.y, dot(from, MODEL_MATRIX[2].xyz) / sizes.z);
	float reach = sizes.x;
	vec2 at = metres.xz / reach;
	float d = length(at);
	float height = 1.0 - smoothstep(0.75, 1.0, abs(metres.y) / sizes.y);
	// Grass carries a picture, but legs and crystals that stand in it stay clear.
	if (kind <= 5) {
		height *= 1.0 - 0.85 * smoothstep(0.35, 0.55, metres.y);
	}
	if (height <= 0.0 || d > 1.45) {
		discard;
	}
	float progress = play.x;
	float turn = atan(at.y, at.x) / TAU + 0.5;
	vec3 paint = tone_base.rgb;
	float alpha = 0.0;
	if (kind == 0) {
		float out_fast = 1.0 - pow(1.0 - clamp(progress * 3.2, 0.0, 1.0), 3.0);
		// The ring outruns the cracks and tears.
		float torn = texture(wear_map, vec2(turn * 4.0, play.y)).r;
		float width = mix(0.13, 0.02, clamp(progress * 2.6, 0.0, 1.0));
		float ring = (width - abs(d - out_fast * 0.93 + torn * 0.05)) / 0.09 - smoothstep(0.1, 0.42, progress) * torn * 1.5;
		// Cracks glow while they run, then stay as ink, and wear away from their tips.
		float lanes = 9.0;
		float lane = floor(turn * lanes);
		float tip = mix(0.5, 0.95, effect_chance(lane + 3.0)) * out_fast * (1.0 - smoothstep(0.55, 1.0, progress));
		float step_at = d * 7.0;
		float bend = mix(effect_chance(floor(step_at) + lane * 7.0), effect_chance(floor(step_at) + 1.0 + lane * 7.0), fract(step_at)) - 0.5;
		float across = abs(fract(turn * lanes) - 0.5 - bend * 0.55) / lanes * TAU * d;
		float crack = (0.034 * (1.0 - d / max(tip, 0.01)) - across) / 0.03;
		float crater = (0.16 * out_fast - d + (texture(wear_map, at * 0.6).b - 0.5) * 0.12) / 0.1 - smoothstep(0.4, 0.9, progress) * 2.0;
		crack = max(crack, crater);
		vec4 rim = effect_paint(ring, 0.1, 0.55, step(0.16, progress));
		float hot = 1.0 - smoothstep(0.12, 0.42, progress);
		vec4 line = effect_paint(crack, mix(1.4, 0.22, hot), mix(2.0, 0.6, hot), step(0.2, progress));
		paint = mix(line.rgb, rim.rgb, rim.a);
		alpha = max(line.a * mix(0.75, 1.0, hot), rim.a);
	} else if (kind == 1 || kind == 7) {
		// form.x is the width of the ring at its start.
		float out_fast = 1.0 - pow(1.0 - progress, 3.0);
		float torn = texture(wear_map, vec2(turn * 3.0, play.y)).r;
		float width = max(form.x, 0.08) * (1.0 - progress * 0.8);
		float inside = (width - abs(d - out_fast * 0.92)) / 0.1 - smoothstep(0.35, 1.0, progress) * torn * 1.4;
		vec4 ring = effect_paint(inside, 0.1, max(form.x, 0.08) * 7.5, step(d, out_fast * 0.92 - width * 0.3));
		paint = ring.rgb;
		alpha = ring.a;
	} else if (kind <= 4) {
		// The border is where the blow ends, to the centimetre. A second line runs out to meet it
		// when the blow falls, and slanted strokes say that this is no plain light.
		float inside = area_inside(metres.xz, form.z);
		float widest = form.w;
		float soft = max(fwidth(inside), 0.002);
		float within = smoothstep(-soft, soft, inside);
		float rim = 1.0 - smoothstep(BORDER - soft, BORDER + soft, inside);
		float ink = 1.0 - smoothstep(BORDER * 1.7 - soft, BORDER * 1.7 + soft, inside);
		float strokes = step(0.62, fract((metres.x + metres.z * 0.55) * 1.7));
		float fill = widest * (1.0 - progress);
		float filled = smoothstep(-soft, soft, inside - fill);
		float runner = 1.0 - smoothstep(0.03, 0.03 + soft * 2.0, abs(inside - fill));
		// play.w is 1 once the aim is fixed.
		alpha = mix(0.16, 0.3, filled) + strokes * mix(0.1, 0.22, play.w);
		alpha = max(alpha, runner * 0.8 * step(0.02, progress));
		paint = mix(tone_base.rgb, tone_dark.rgb, 0.0);
		alpha = max(alpha, ink * 0.75);
		paint = mix(paint, tone_dark.rgb, ink);
		paint = mix(paint, mix(tone_base.rgb, tone_core.rgb, 0.45 * play.w * step(inside, BORDER * 0.5)), rim);
		alpha = max(alpha, rim) * within * smoothstep(0.0, 0.08, progress);
	} else if (kind == 5) {
		// Seconds since it began run in play.x and what is left of it in form.x. play.w is the
		// EffectTone.Motif: fire lies in lumps, and a shade turns in long arms about its middle.
		float inside = reach * (1.0 - d);
		float soft = max(fwidth(inside), 0.002);
		vec2 drift = metres.xz * 0.16;
		float lumps = texture(wear_map, drift + vec2(progress * 0.05, play.y)).g * 0.6
			+ texture(wear_map, drift * 1.9 - vec2(play.y, progress * 0.09)).g * 0.4;
		if (play.w == 6.0) {
			float wound = atan(at.y, at.x) / TAU * 3.0 + d * 1.6 - progress * 0.35;
			lumps = 0.62 * (1.0 - abs(fract(wound) * 2.0 - 1.0)) + 0.38 * texture(wear_map, vec2(wound * 0.5, d * 0.7 + play.y)).r;
		}
		float level = (1.0 - form.x) * 1.1 + 0.52 + 0.1 * d;
		float pool = (lumps - level) * 3.0;
		vec4 fire = effect_paint(pool, 0.12, 0.98, step(pool, 0.42));
		float rim = 1.0 - smoothstep(BORDER - soft, BORDER + soft, inside);
		float ink = 1.0 - smoothstep(BORDER * 1.8 - soft, BORDER * 1.8 + soft, inside);
		float whole = smoothstep(0.0, 0.25, form.x);
		paint = mix(tone_dark.rgb, fire.rgb, fire.a);
		alpha = max(0.3, fire.a * 0.92);
		paint = mix(paint, tone_dark.rgb, ink);
		paint = mix(paint, tone_base.rgb, rim);
		alpha = max(alpha, max(ink * 0.8, rim)) * smoothstep(-soft, soft, inside) * whole;
	} else {
		// A hole with short cracks; its rim glows for a moment.
		float lane = floor(turn * 7.0);
		float tip = mix(0.45, 1.0, effect_chance(lane));
		float across = abs(fract(turn * 7.0) - 0.5) / 7.0 * TAU * d;
		float inside = max(0.26 - d, (0.09 * (1.0 - d / tip) - across));
		float hot = 1.0 - smoothstep(0.0, 0.06, progress);
		float soft = max(fwidth(inside), 0.001);
		paint = mix(tone_dark.rgb, mix(tone_base.rgb, tone_core.rgb, step(d, 0.2)), hot);
		alpha = smoothstep(0.0, soft * 1.5, inside) * mix(0.7, 1.0, hot) * (1.0 - smoothstep(0.8, 1.0, progress));
	}
	ALBEDO = paint;
	ALPHA = alpha * height;
}
