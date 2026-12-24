class_name SettingsPage
extends MenuPage
## The settings that the game really has. A change is heard and seen at once.

signal back_chosen
signal changed

var _settings: GameSettings
var _look: SlantSlider
var _volume: SlantSlider
var _shake: SlantSlider
var _fullscreen: SlantButton


func _init(settings: GameSettings) -> void:
	super()
	_settings = settings
	var percent := func(value: float) -> String: return "%d%%" % roundi(value * 100.0)
	_look = SlantSlider.new(
		"MOUSE SENSITIVITY", 0.2, 3.0, func(value: float) -> String: return "%.2fx" % value
	)
	_volume = SlantSlider.new("MASTER VOLUME", 0.0, 1.0, percent)
	_shake = SlantSlider.new("CAMERA SHAKE", 0.0, 1.0, percent)
	_fullscreen = SlantButton.new("FULLSCREEN", 4)
	_fullscreen.toggle_mode = true
	_fullscreen.custom_minimum_size = Vector2(860.0, 62.0)
	var back := SlantButton.new("BACK", 5)
	back.pressed.connect(back_chosen.emit)
	var rows: Array[Control] = [_look, _volume, _shake, _fullscreen]
	for index in range(rows.size()):
		add_entry(rows[index], Vector2(0.5, 0.5), Vector2(-660.0 - index * 14.0, -186.0 + index * 94.0))
	add_entry(back, Vector2(0.5, 0.5), Vector2(-700.0, 306.0))


func _ready() -> void:
	link_entries()
	_look.value_changed.connect(func(value: float) -> void: _change(&"look_scale", value))
	_volume.value_changed.connect(func(value: float) -> void: _change(&"volume", value))
	_shake.value_changed.connect(func(value: float) -> void: _change(&"shake", value))
	_fullscreen.toggled.connect(func(is_on: bool) -> void: _change(&"is_fullscreen", is_on))


func open() -> void:
	_look.set_value_no_signal(_settings.look_scale)
	_volume.set_value_no_signal(_settings.volume)
	_shake.set_value_no_signal(_settings.shake)
	_fullscreen.set_pressed_no_signal(_settings.is_fullscreen)
	super()


func _change(property: StringName, value: Variant) -> void:
	_settings.set(property, value)
	changed.emit()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(UiStyle.INK, 0.62 * arrival))
	var middle := size * 0.5 + Vector2((1.0 - arrival) * -260.0, 0.0)
	ControlsPage.draw_header(self, middle, "SETTINGS")
	var panel := PackedVector2Array([
		middle + Vector2(400.0, -262.0), middle + Vector2(780.0, -262.0),
		middle + Vector2(736.8, 278.0), middle + Vector2(356.8, 278.0),
	])
	UiStyle.dots(self, panel, Color(UiStyle.LIME, 0.9))
	draw_hints(Vector2(size.x * 0.5 + 440.0, size.y * 0.5 + 330.0), true)
