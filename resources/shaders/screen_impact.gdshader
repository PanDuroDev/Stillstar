shader_type canvas_item;
// Comic speed lines around the edge of the screen, and for an instant a two-tone picture.
uniform sampler2D screen : hint_screen_texture, filter_nearest;
uniform vec4 line_color : source_color = vec4(1.0);
uniform vec4 dark : source_color = vec4(0.1, 0.04, 0.22, 1.0);
uniform vec4 light : source_color = vec4(0.94, 1.0, 0.8, 1.0);
uniform float lines : hint_range(0.0, 1.0) = 0.0;
uniform float impact : hint_range(0.0, 1.0) = 0.0;
uniform float aspect = 1.78;

float hash(float p) {
	return fract(sin(p * 57.31) * 43758.5453);
}

void fragment() {
	vec2 at = (SCREEN_UV - 0.5) * vec2(aspect, 1.0) * 2.0;
	float beat = floor(TIME * 24.0);
	float turn = atan(at.y, at.x) / TAU + 0.5;
	float lane = floor(turn * 110.0);
	float across = abs(fract(turn * 110.0) - 0.5) * 2.0;
	float start = 0.95 + hash(lane + beat * 13.0) * 1.1 - lines * 0.15;
	float long = smoothstep(start, start + 0.7, length(at));
	float mark = step(across, long * 0.9) * step(0.45, hash(lane * 1.7 + beat)) * lines;
	vec3 seen = textureLod(screen, SCREEN_UV, 0.0).rgb;
	float tone = smoothstep(0.68, 0.76, dot(seen, vec3(0.3, 0.55, 0.15)));
	vec3 drawn = mix(seen, mix(dark.rgb, light.rgb, tone), impact);
	COLOR = vec4(mix(drawn, line_color.rgb, mark * 0.6), 1.0);
}
