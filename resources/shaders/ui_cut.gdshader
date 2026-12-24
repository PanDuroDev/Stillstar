shader_type canvas_item;
// Keeps only the part of a drawing on one side of a line, so that a word can be cut in two.

/// A point of the line and the way across it, in the drawing's own pixels.
uniform vec2 line_point;
uniform vec2 line_normal = vec2(0.0, 1.0);

varying vec2 place;

void vertex() {
	place = VERTEX;
}

void fragment() {
	COLOR.a *= clamp(dot(place - line_point, line_normal) + 0.5, 0.0, 1.0);
}
