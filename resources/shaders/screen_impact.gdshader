shader_type canvas_item;
// What a great moment does to the picture itself: a drawing in ink for an instant, a cut that
// shifts its halves, and a rim of broken glass while a perfect dodge holds time.
uniform sampler2D screen : hint_screen_texture, filter_linear;
uniform vec4 base : source_color = vec4(0.7, 1.0, 0.3, 1.0);
uniform vec4 core : source_color = vec4(0.97, 1.0, 0.86, 1.0);
uniform vec4 dark : source_color = vec4(0.1, 0.05, 0.26, 1.0);
uniform vec4 slow_color : source_color = vec4(0.62, 0.42, 1.0, 1.0);
uniform float impact : hint_range(0.0, 1.0) = 0.0;
uniform float split : hint_range(0.0, 1.0) = 0.0;
/// The way of the blow on the screen.
uniform float turn = 0.5;
uniform float slow : hint_range(0.0, 1.0) = 0.0;
uniform float aspect = 1.78;

float hash(float p) {
	return fract(sin(p * 57.31) * 43758.5453);
}

float grey_at(vec2 uv) {
	return dot(textureLod(screen, uv, 0.0).rgb, vec3(0.3, 0.55, 0.15));
}

void fragment() {
	vec2 at = (SCREEN_UV - 0.5) * vec2(aspect, -1.0) * 2.0;
	vec2 uv = SCREEN_UV;
	vec2 way = vec2(cos(turn), sin(turn));
	float beside = dot(at, vec2(-way.y, way.x));
	uv += way * vec2(1.0 / aspect, -1.0) * sign(beside) * split * split * 0.012;

	// Panes of glass around the middle, each with its own small shift.
	vec2 wide = at / vec2(aspect, 1.0);
	float pane = floor((atan(wide.y, wide.x) / TAU + 0.5) * 11.0);
	// Each breaks along a straight line of its own slant, so the hole is no circle.
	float middle = (pane + 0.5) / 11.0 * TAU - PI + (hash(pane + 2.0) - 0.5) * 1.1;
	float rim = dot(wide, vec2(cos(middle), sin(middle)));
	float edge = 1.4 - (0.38 + 0.3 * hash(pane + 4.0)) * slow;
	float is_glass = step(edge, rim) * step(0.01, slow);
	uv += (vec2(hash(pane), hash(pane + 9.0)) - 0.5) * 0.035 * is_glass * slow;

	vec3 paint = textureLod(screen, uv, 0.0).rgb;
	if (impact > 0.0) {
		// Three flat tones, and a line of ink where they meet. Only the brightest is light, for a
		// white picture would be a flash.
		vec2 pixel = SCREEN_PIXEL_SIZE * 1.5;
		float grey = grey_at(uv);
		float change = abs(grey - grey_at(uv + vec2(pixel.x, 0.0))) + abs(grey - grey_at(uv + vec2(0.0, pixel.y)));
		vec3 drawn = mix(dark.rgb, base.rgb * 0.62, step(0.44, grey));
		drawn = mix(drawn, core.rgb, step(0.8, grey));
		drawn = mix(drawn, dark.rgb, step(0.24, change));
		paint = mix(paint, drawn, impact);
	}
	float thin = 0.012 * split - abs(beside);
	paint = mix(paint, core.rgb, step(0.0, thin) * step(0.01, split));
	if (slow > 0.0) {
		float grey = dot(paint, vec3(0.3, 0.55, 0.15));
		paint = mix(paint, vec3(grey), slow * 0.2);
		paint = mix(paint, mix(slow_color.rgb * (0.35 + grey), slow_color.rgb, 0.25), is_glass * 0.5 * slow);
		// A bright line along the broken edge.
		float line = step(abs(rim - edge), 0.007) * step(0.3, slow);
		paint = mix(paint, vec3(0.96, 0.92, 1.0), line);
	}
	COLOR = vec4(paint, 1.0);
}
