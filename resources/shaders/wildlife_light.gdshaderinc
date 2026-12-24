// Two tones of light on an animal: clear colour, and the same colour cooled in the shade.

uniform vec3 shade_color : source_color = vec3(0.66, 0.66, 0.92);

void light() {
	float lit = smoothstep(-0.02, 0.07, dot(NORMAL, LIGHT)) * ATTENUATION;
	vec3 shade = LIGHT_IS_DIRECTIONAL ? shade_color * 0.32 : vec3(0.0);
	DIFFUSE_LIGHT += mix(shade, vec3(0.6), lit) * LIGHT_COLOR / PI;
}
