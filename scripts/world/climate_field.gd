class_name ClimateField
extends RefCounted
## The climate of every place, read from one small texture that tools/build_climate_map.gd
## makes. The shaders read the same texture through climate.gdshaderinc, so what grows, what
## lies on the ground, and what falls from the sky all agree.
##
## Red is how snowy the land is, green how much of a desert, blue how near fresh or salt water
## is, and alpha how near the sea is. All four are blurred, so a climate reaches into its
## neighbours and no border is a line.

enum Climate { TEMPERATE, SNOW, DESERT, COAST }

const MAP_PATH := "res://resources/terrain/validation_meadow/climate_map.res"
## Colours of the district around a place, with their strength in alpha: tree crowns, and
## ground with its flowers. Only the shaders read them.
const CROWNS_PATH := "res://resources/terrain/validation_meadow/crown_map.res"
const FIELDS_PATH := "res://resources/terrain/validation_meadow/field_map.res"
## World-space corner and side length that the texture covers, in metres.
const ORIGIN := -2048.0
const SIZE := 4096.0
## Below this temperature, on a scale from 0 to 1, rain falls as snow.
const FREEZING := 0.26

static var _image: Image


## The four channels at a point, blended between texels as the shaders do.
static func sample(point: Vector3) -> Color:
	if _image == null:
		_image = (load(MAP_PATH) as Texture2D).get_image()
	var side := _image.get_width()
	var x := clampf((point.x - ORIGIN) / SIZE * side - 0.5, 0.0, side - 1.001)
	var y := clampf((point.z - ORIGIN) / SIZE * side - 0.5, 0.0, side - 1.001)
	var column := int(x)
	var row := int(y)
	var top := _image.get_pixel(column, row).lerp(_image.get_pixel(column + 1, row), x - column)
	var bottom := _image.get_pixel(column, row + 1).lerp(_image.get_pixel(column + 1, row + 1), x - column)
	return top.lerp(bottom, y - row)


## How much each climate rules a point, in the order of Climate. The shares add up to 1.
static func shares(field: Color) -> Vector4:
	var snow := field.r
	var desert := field.g * (1.0 - snow)
	var coast := field.a * (1.0 - snow - desert)
	return Vector4(1.0 - snow - desert - coast, snow, desert, coast)


## The climate that rules a point.
static func strongest(share: Vector4) -> Climate:
	return share.max_axis_index() as Climate


## 0 is bitter cold and 1 scorching. A season adds its own warmth.
static func temperature(point: Vector3, season_warmth: float = 0.0) -> float:
	var field := sample(point)
	var level := 0.5 - 0.4 * field.r + 0.42 * field.g * (1.0 - field.r) - 0.04 * field.a
	return clampf(level - 0.001 * maxf(point.y - 30.0, 0.0) + season_warmth, 0.0, 1.0)


## 0 is bone dry and 1 soaked.
static func moisture(point: Vector3) -> float:
	var field := sample(point)
	return clampf(0.55 - 0.5 * field.g + 0.4 * field.b, 0.0, 1.0)
