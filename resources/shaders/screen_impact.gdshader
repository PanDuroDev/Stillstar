shader_type canvas_item;
// What a great moment does to the whole picture: slanted speed strokes at its rim, a drawing in
// ink for an instant, and a cool rim while a perfect dodge holds time.
uniform sampler2D screen : hint_screen_texture, filter_nearest;
uniform vec4 line_color : source_color = vec4(1.0);
uniform vec4 dark : source_color = vec4(0.1, 0.05, 0.26, 1.0);
uniform vec4 light : source_color = vec4(0.97, 1.0, 0.86, 1.0);
uniform vec4 slow_color : source_color = vec4(0.62, 0.42, 1.0, 1.0);
uniform float lines : hint_range(0.0, 1.0) = 0.0;
uniform float impact : hint_range(0.0, 1.0) = 0.0;
uniform float slow : hint_range(0.0, 1.0) = 0.0;
uniform float aspect = 1.78;

float hash(float p) {
	return fract(sin(p * 57.31) * 43758.5453);
}

void fragment() {
	vec2 at = (SCREEN_UV - 0.5) * vec2(aspect, 1.0) * 2.0;
	// Drawn twelve times a second, as by hand.
	float beat = floor(TIME * 12.0);
	float turn = (atan(at.y, at.x) + length(at) * 0.12) / TAU + 0.5;
	float lane = floor(turn * 70.0);
	float across = abs(fract(turn * 70.0) - 0.5) * 2.0;
	float start = 1.3 + hash(lane + beat * 13.0) * 0.9 - lines * 0.2;
	float long = smoothstep(start, start + 0.8, length(at));
	float mark = step(across, long * 0.8) * step(0.6, hash(lane * 1.7 + beat)) * step(0.02, lines);
	vec3 seen = textureLod(screen, SCREEN_UV, 0.0).rgb;
	float grey = dot(seen, vec3(0.3, 0.55, 0.15));
	// Three flat tones: ink, the cool colour, and light.
	vec3 drawn = mix(dark.rgb, slow_color.rgb * 0.75, step(0.45, grey));
	drawn = mix(drawn, light.rgb, smoothstep(0.6, 0.66, grey));
	vec3 paint = mix(seen, drawn, impact);
	float rim = smoothstep(0.75, 2.0, length(at)) * slow;
	paint = mix(paint, vec3(grey), slow * 0.25);
	paint = mix(paint, paint * slow_color.rgb * 1.1, rim * 0.6);
	COLOR = vec4(mix(paint, line_color.rgb, mark * 0.5 * clamp(lines * 1.4, 0.0, 1.0)), 1.0);
}
