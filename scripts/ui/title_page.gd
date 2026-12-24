class_name TitlePage
extends MenuPage
## The first screen: a leaning ink slab beside the living world.

signal start_chosen
signal controls_chosen
signal settings_chosen
signal quit_chosen

const WORDS := "MEADOW   ///   SNOWFIELDS   ///   DESERT   ///   COAST   ///   RUINED CITIES   ///   "


func _init() -> void:
	super()
	var choices := [
		["START", start_chosen], ["CONTROLS", controls_chosen],
		["SETTINGS", settings_chosen], ["QUIT", quit_chosen],
	]
	for index in range(choices.size()):
		var button := SlantButton.new(choices[index][0], index + 1)
		button.pressed.connect((choices[index][1] as Signal).emit)
		# Each entry steps left, along the slab's leaning edge.
		add_entry(button, Vector2(0.0, 0.5), Vector2(142.0 - index * 20.0, 28.0 + index * 76.0))


func _ready() -> void:
	link_entries()


func _draw() -> void:
	var wide := size.x
	var high := size.y
	var lean := high * UiStyle.SLANT
	var edge := wide * 0.43 - (1.0 - arrival) * 500.0
	var top := Vector2(maxf(edge + lean * 0.5, 1.0), 0.0)
	var bottom := Vector2(maxf(edge - lean * 0.5, 1.0), high)
	# Dots carry the slab's edge out into the picture.
	UiStyle.dots(self, PackedVector2Array([
		top - Vector2(2.0, 0.0), top + Vector2(330.0, 0.0), bottom + Vector2(330.0, 0.0), bottom - Vector2(2.0, 0.0)
	]), Color(UiStyle.INK, 0.92), true)
	# The slab hides the tape's ragged start.
	UiStyle.tape(self, Vector2(wide * 0.7, high - 80.0), deg_to_rad(-3.0), wide * 0.9, WORDS, clock * 40.0, UiStyle.PAPER, UiStyle.INK)
	UiStyle.shape(self, PackedVector2Array([Vector2.ZERO, top, bottom, Vector2(0.0, high)]), UiStyle.INK)
	UiStyle.stripes(self, PackedVector2Array([
		Vector2.ZERO, Vector2(maxf(edge * 0.62, 0.0) + lean, 0.0), Vector2(maxf(edge * 0.62, 0.0) + 1.0, high), Vector2(0.0, high)
	]), Color(1.0, 1.0, 1.0, 0.035), clock * 6.0)
	for band: Array in [[16.0, 12.0, UiStyle.LIME], [36.0, 5.0, UiStyle.PAPER]]:
		var shift := Vector2(band[0], 0.0)
		var width := Vector2(band[1], 0.0)
		UiStyle.shape(self, PackedVector2Array([
			top + shift, top + shift + width, bottom + shift + width, bottom + shift
		]), band[2])

	var middle := high * 0.5
	var rise := (1.0 - arrival) * -160.0
	draw_set_transform(Vector2(112.0 + rise, middle - 190.0), deg_to_rad(-5.0))
	UiStyle.write(self, Vector2(26.0, -62.0), "STYLIZED", 124, UiStyle.PAPER)
	var width := UiStyle.text_width("OPEN WORLD", 88) + 84.0
	UiStyle.slab(self, Rect2(8.0, -30.0, width, 112.0), UiStyle.VIOLET)
	UiStyle.slab(self, Rect2(0.0, -40.0, width, 112.0), UiStyle.LIME)
	UiStyle.write(self, Vector2(36.0, 48.0), "OPEN WORLD", 88, UiStyle.INK)
	draw_set_transform(Vector2.ZERO)

	draw_hints(Vector2(56.0, high - 60.0), false)
