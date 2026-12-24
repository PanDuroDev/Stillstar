// Weapons form out of small tiles, outwards from the grip.

float forming_hash(vec3 p) {
	return fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453);
}

// Metres behind the edge of the part that already exists; below 0 there is nothing yet.
float forming_edge(vec3 world, vec3 local, vec4 grip) {
	return grip.w - distance(world, grip.xyz) - forming_hash(floor(local * 32.0)) * 0.16;
}
