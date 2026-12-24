class_name PausePage
extends MenuPage
## The game stands still behind a tinted print of itself.

signal resume_chosen
signal controls_chosen
signal settings_chosen
signal quit_chosen

## Where the player is, in large letters at the side.
var area: String = ""


func _init() -> void:
	super()
	var choices := [
		["RESUME", resume_chosen], ["CONTROLS", controls_chosen],
		["SETTINGS", settings_chosen], ["QUIT", quit_chosen],
	]
	for index in range(choices.size()):
		var button := SlantButton.new(choices[index][0], index + 1)
		button.pressed.connect((choices[index][1] as Signal).emit)
		add_entry(button, Vector2(0.0, 0.5), Vector2(150.0 - index * 20.0, -86.0 + index * 76.0))


func _ready() -> void:
	link_entries()


func _draw() -> void:
	var wide := size.x
	var high := size.y
	var lean := high * UiStyle.SLANT
	draw_rect(Rect2(Vector2.ZERO, size), Color(UiStyle.INK, 0.5 * arrival))
	var edge := wide * 0.36 - (1.0 - arrival) * 400.0
	var top := Vector2(maxf(edge + lean * 0.5, 1.0), 0.0)
	var bottom := Vector2(maxf(edge - lean * 0.5, 1.0), high)
	UiStyle.dots(self, PackedVector2Array([
		top, top + Vector2(420.0, 0.0), bottom + Vector2(420.0, 0.0), bottom
	]), Color(UiStyle.INK, 0.85), true)
	var words := "PAUSED   ///   TAKE A BREATH   ///   "
	UiStyle.tape(self, Vector2(wide * 0.72, high - 62.0), deg_to_rad(-2.0), wide * 0.8, words, clock * 30.0, UiStyle.LIME, UiStyle.INK)
	UiStyle.shape(self, PackedVector2Array([Vector2.ZERO, top, bottom, Vector2(0.0, high)]), Color(UiStyle.INK, 0.94))
	UiStyle.shape(self, PackedVector2Array([
		top + Vector2(14.0, 0.0), top + Vector2(24.0, 0.0), bottom + Vector2(24.0, 0.0), bottom + Vector2(14.0, 0.0)
	]), UiStyle.LIME)

	var middle := high * 0.5
	draw_set_transform(Vector2(96.0 - (1.0 - arrival) * 200.0, middle - 168.0), deg_to_rad(-5.0))
	var width := UiStyle.text_width("PAUSED", 104) + 96.0
	UiStyle.slab(self, Rect2(10.0, -92.0, width, 124.0), UiStyle.LIME)
	UiStyle.slab(self, Rect2(0.0, -102.0, width, 124.0), UiStyle.PAPER)
	UiStyle.write(self, Vector2(44.0, -2.0), "PAUSED", 104, UiStyle.INK)
	draw_set_transform(Vector2.ZERO)

	if not area.is_empty():
		var name := area.to_upper()
		var letters := 120 if UiStyle.text_width(name, 120) < wide * 0.5 else 76
		var start := wide - 70.0 - UiStyle.text_width(name, letters) + (1.0 - arrival) * 240.0
		UiStyle.slab(self, Rect2(start - 6.0, high - 276.0, UiStyle.text_width("YOU ARE IN", 20) + 40.0, 34.0), UiStyle.LIME)
		UiStyle.write(self, Vector2(start + 14.0, high - 252.0), "YOU ARE IN", 20, UiStyle.INK)
		UiStyle.write(self, Vector2(start, high - 128.0), name, letters, UiStyle.PAPER, 14)
	draw_hints(Vector2(56.0, high - 60.0), true)
