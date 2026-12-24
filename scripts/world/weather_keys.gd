class_name WeatherKeys
extends CanvasLayer
## Debug builds only: keys that skip hours, spells of weather, and seasons, with a line that
## says what the world is now.

const HOURS_PER_PRESS := 3.0
const SHOWN_SECONDS := 4.0
const SEASON_NAMES: Array[String] = ["Spring", "Summer", "Autumn", "Winter"]

var _shown_for := 0.0
var _note := Label.new()

@onready var _weather: BiomeWeather = get_parent() as BiomeWeather
@onready var _clock: DayClock = DayClock.of(self)


func _ready() -> void:
	_note.add_theme_font_size_override(&"font_size", 22)
	_note.add_theme_constant_override(&"outline_size", 8)
	_note.add_theme_color_override(&"font_outline_color", Color(0.05, 0.07, 0.12, 0.85))
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_note.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 24)
	_note.grow_horizontal = Control.GROW_DIRECTION_BOTH
	add_child(_note)
	visible = false


func _unhandled_input(event: InputEvent) -> void:
	if not OS.is_debug_build():
		return
	if event.is_action_pressed("skip_time"):
		_clock.skip_hours(HOURS_PER_PRESS)
	elif event.is_action_pressed("next_weather"):
		_weather.hurry_on()
	elif event.is_action_pressed("next_season"):
		_clock.skip_season()
	else:
		return
	_shown_for = SHOWN_SECONDS
	get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_shown_for -= delta
	visible = _shown_for > 0.0
	if visible:
		_note.text = describe(_clock.season(), _clock.hour, _weather.spell_here())


static func describe(season: int, hour: float, spell: StringName) -> String:
	var minutes := floori(hour * 60.0)
	return "%s  |  %02d:%02d  |  %s" % [SEASON_NAMES[season], minutes / 60, minutes % 60, String(spell).capitalize()]
