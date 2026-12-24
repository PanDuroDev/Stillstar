class_name DayPalette
extends RefCounted
## The colours of the day, painted hour by hour and blended in between. Daytime is the look
## that the world was painted for. Shadows and nights are blue and violet, never black, and the
## light and the shade of an hour are never the same hue.

var zenith: Color
var horizon: Color
var ground: Color
## Warmth low in the sky around the sun; alpha is its strength.
var glow: Color
var cloud_lit: Color
var cloud_shade: Color
var light: Color
var light_energy: float
var fog: Color
## Multiplies everything that no lamp or sun lights by itself, such as water.
var tint: Color
var ambient: float
## The colour of the open shade, and how much of it the sky itself gives. Grass under a pink sky
## alone would turn brown.
var fill: Color
var sky_fill: float
var stars: float
var saturation: float

const COLORS: Array[StringName] = [&"zenith", &"horizon", &"ground", &"glow", &"cloud_lit", &"cloud_shade", &"light", &"fog", &"tint", &"fill"]
const LEVELS: Array[StringName] = [&"light_energy", &"ambient", &"stars", &"saturation", &"sky_fill"]
## Hour, then the values in the order of COLORS and LEVELS. The one light of the world is
## the sun by day and the moon by night, and it is out at 5.3 and 19.6, where the two trade places.
const HOURS: Array[Array] = [
	[0.0, Color(0.045, 0.1, 0.32), Color(0.16, 0.32, 0.6), Color(0.1, 0.2, 0.42), Color(0.3, 0.5, 0.9, 0.0),
		Color(0.4, 0.53, 0.84), Color(0.12, 0.2, 0.46), Color(0.58, 0.74, 1.0), Color(0.14, 0.28, 0.54), Color(0.4, 0.52, 0.8), Color(0.42, 0.56, 0.95),
		0.95, 1.4, 1.0, 1.12, 1.0],
	[4.3, Color(0.05, 0.11, 0.34), Color(0.18, 0.33, 0.62), Color(0.1, 0.2, 0.42), Color(0.6, 0.45, 0.8, 0.0),
		Color(0.42, 0.54, 0.84), Color(0.13, 0.21, 0.47), Color(0.58, 0.74, 1.0), Color(0.16, 0.29, 0.55), Color(0.42, 0.53, 0.8), Color(0.42, 0.56, 0.95),
		0.8, 1.4, 0.9, 1.12, 1.0],
	[5.3, Color(0.13, 0.22, 0.56), Color(0.72, 0.56, 0.74), Color(0.32, 0.34, 0.58), Color(1.0, 0.56, 0.52, 0.55),
		Color(0.86, 0.62, 0.74), Color(0.3, 0.32, 0.62), Color(1.0, 0.7, 0.6), Color(0.52, 0.5, 0.72), Color(0.66, 0.66, 0.86), Color(0.56, 0.62, 0.95),
		0.0, 1.25, 0.35, 1.1, 0.45],
	[6.4, Color(0.22, 0.42, 0.82), Color(1.0, 0.82, 0.72), Color(0.66, 0.66, 0.76), Color(1.0, 0.62, 0.4, 0.75),
		Color(1.0, 0.84, 0.74), Color(0.55, 0.58, 0.84), Color(1.0, 0.8, 0.62), Color(0.84, 0.76, 0.8), Color(0.92, 0.86, 0.9), Color(0.72, 0.8, 1.0),
		1.15, 0.95, 0.0, 1.12, 0.35],
	[8.6, Color(0.13, 0.42, 0.86), Color(0.66, 0.88, 0.98), Color(0.5, 0.74, 0.86), Color(1.0, 0.85, 0.6, 0.0),
		Color(1.0, 0.99, 0.96), Color(0.62, 0.74, 0.93), Color(1.0, 0.96, 0.87), Color(0.62, 0.84, 0.97), Color(1.0, 1.0, 1.0), Color(0.74, 0.86, 1.0),
		1.2, 0.9, 0.0, 1.08, 1.0],
	[15.6, Color(0.13, 0.42, 0.86), Color(0.66, 0.88, 0.98), Color(0.5, 0.74, 0.86), Color(1.0, 0.85, 0.6, 0.0),
		Color(1.0, 0.99, 0.96), Color(0.62, 0.74, 0.93), Color(1.0, 0.96, 0.87), Color(0.62, 0.84, 0.97), Color(1.0, 1.0, 1.0), Color(0.74, 0.86, 1.0),
		1.2, 0.9, 0.0, 1.08, 1.0],
	[17.3, Color(0.18, 0.4, 0.8), Color(0.98, 0.88, 0.7), Color(0.66, 0.68, 0.7), Color(1.0, 0.72, 0.36, 0.6),
		Color(1.0, 0.92, 0.76), Color(0.64, 0.64, 0.84), Color(1.0, 0.84, 0.58), Color(0.86, 0.82, 0.76), Color(1.0, 0.93, 0.85), Color(0.78, 0.84, 1.0),
		1.2, 0.9, 0.0, 1.1, 0.5],
	[18.5, Color(0.2, 0.28, 0.66), Color(1.0, 0.62, 0.42), Color(0.6, 0.42, 0.52), Color(1.0, 0.42, 0.16, 0.9),
		Color(1.0, 0.68, 0.48), Color(0.5, 0.4, 0.68), Color(1.0, 0.62, 0.36), Color(0.86, 0.58, 0.56), Color(0.95, 0.74, 0.72), Color(0.7, 0.72, 1.0),
		1.4, 0.95, 0.0, 1.14, 0.35],
	[19.6, Color(0.11, 0.17, 0.5), Color(0.66, 0.44, 0.68), Color(0.28, 0.26, 0.52), Color(1.0, 0.4, 0.36, 0.6),
		Color(0.72, 0.5, 0.74), Color(0.24, 0.24, 0.54), Color(0.8, 0.6, 0.9), Color(0.44, 0.38, 0.64), Color(0.6, 0.56, 0.82), Color(0.5, 0.56, 0.95),
		0.0, 1.25, 0.35, 1.1, 0.4],
	[20.8, Color(0.055, 0.12, 0.38), Color(0.24, 0.38, 0.7), Color(0.14, 0.24, 0.48), Color(0.6, 0.45, 0.8, 0.15),
		Color(0.42, 0.52, 0.84), Color(0.14, 0.21, 0.48), Color(0.58, 0.74, 1.0), Color(0.2, 0.33, 0.6), Color(0.45, 0.56, 0.84), Color(0.44, 0.57, 0.95),
		0.8, 1.4, 0.85, 1.12, 0.9],
	[24.0, Color(0.045, 0.1, 0.32), Color(0.16, 0.32, 0.6), Color(0.1, 0.2, 0.42), Color(0.3, 0.5, 0.9, 0.0),
		Color(0.4, 0.53, 0.84), Color(0.12, 0.2, 0.46), Color(0.58, 0.74, 1.0), Color(0.14, 0.28, 0.54), Color(0.4, 0.52, 0.8), Color(0.42, 0.56, 0.95),
		0.95, 1.4, 1.0, 1.12, 1.0],
]


static func at(hour: float) -> DayPalette:
	hour = fposmod(hour, 24.0)
	var next := 1
	while HOURS[next][0] < hour:
		next += 1
	var from := HOURS[next - 1]
	var to := HOURS[next]
	var weight := smoothstep(0.0, 1.0, inverse_lerp(from[0], to[0], hour))
	var palette := DayPalette.new()
	for index in range(COLORS.size()):
		palette.set(COLORS[index], (from[index + 1] as Color).lerp(to[index + 1], weight))
	for index in range(LEVELS.size()):
		var column := index + 1 + COLORS.size()
		palette.set(LEVELS[index], lerpf(from[column], to[column], weight))
	return palette
