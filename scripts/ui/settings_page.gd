class_name SettingsPage
extends WidePage
## The settings that the game really has. A change is heard and seen at once.

signal changed

## From row to row: at least one behind the other, and with air between them where there is room.
const PITCH := MenuRow.HIGH
const WIDEST_PITCH := MenuRow.HIGH + UiStyle.UNIT * 2.0
const HELP := 64.0
## A bar would move away from the mouse while it changes the size of everything.
const SIZES: Array[float] = [0.8, 0.9, 1.0, 1.1, 1.2]
const ON_OFF: PackedStringArray = ["OFF", "ON"]

var _settings: GameSettings
var _groups: Array[StringName] = []
var _rows: Dictionary[StringName, MenuRow] = {}
var _pages: Dictionary[StringName, Array] = {}


func _init(settings: GameSettings) -> void:
	_settings = settings
	for group in GameSettings.GROUPS:
		_groups.append(group)
	super("SETTINGS", ["PLAY", "SOUND", "PICTURE", "INTERFACE"])
	var times := func(value: float) -> String: return "%.2fx" % value
	var percent := func(value: float) -> String: return "%d%%" % roundi(value * 100.0)

	_slider(&"play", &"look_scale", "MOUSE SENSITIVITY", "How far the view turns with the mouse.", 0.05, times)
	_slider(&"play", &"stick_scale", "STICK SENSITIVITY", "How fast the view turns with the right stick.", 0.05, times)
	_choice(&"play", &"is_look_inverted", "INVERT UP AND DOWN", "Pushing up looks down, for the mouse and the stick.", ON_OFF)
	_slider(&"play", &"shake", "CAMERA SHAKE", "Shakes, kicks, and zooms of the view. 0% keeps it still.", 0.05, percent)
	_slider(&"play", &"flashes", "FLASHES", "Bright flashes of great blows. 0% turns them off.", 0.05, percent)

	_slider(&"sound", &"volume", "MASTER VOLUME", "Everything together.", 0.05, percent)
	_slider(&"sound", &"world_volume", "FIGHTS AND STEPS", "Weapons, blows, footsteps, and water.", 0.05, percent)
	_slider(&"sound", &"air_volume", "SURROUNDINGS", "Wind, birds, waves, and the quiet of the cities.", 0.05, percent)
	_slider(&"sound", &"interface_volume", "MENU SOUNDS", "The sounds of these pages.", 0.05, percent)

	_choice(&"picture", &"display", "WINDOW", "A window, a borderless full screen, or a full screen of its own.", ["WINDOWED", "BORDERLESS", "FULL SCREEN"])
	_choice(&"picture", &"has_vsync", "VERTICAL SYNC", "Waits for the monitor, so the picture does not tear.", ON_OFF)
	var quality := _choice(&"picture", &"quality", "QUALITY", "Sets the three rows below at once.", ["LOW", "MEDIUM", "HIGH", "ULTRA"])
	quality._otherwise = "CUSTOM"
	_choice(&"picture", &"shadows", "SHADOWS", "How sharp and how soft the sun's shadows are.", ["LOW", "MEDIUM", "HIGH", "ULTRA"])
	_slider(&"picture", &"render_scale", "RENDER SCALE", "Draws the world smaller and enlarges it. Less is faster.", 0.05, percent)
	_choice(&"picture", &"smoothing", "EDGE SMOOTHING", "FXAA is the fastest and a little soft; MSAA is sharper.", ["OFF", "FXAA", "MSAA 2X", "MSAA 4X"])

	_choice(&"interface", &"interface_size", "INTERFACE SIZE", "The size of all words and signs, here and in the world.", ["80%", "90%", "100%", "110%", "120%"])
	_choice(&"interface", &"minimap", "SMALL MAP", "Without it, a compass strip takes its place.", ["OFF", "NORTH UP", "TURNS"])
	_choice(&"interface", &"does_hud_fade", "HIDE WHEN QUIET", "Health and weapons leave the screen while nothing happens.", ON_OFF)
	_choice(&"interface", &"has_hints", "HINTS", "Shows the right button until you know it.", ON_OFF)

	_choice(&"interface", &"text_speed", "TEXT SPEED", "How fast the words of a conversation appear.", ["SLOW", "NORMAL", "FAST", "AT ONCE"])
	_choice(&"interface", &"has_remarks", "SMALL TALK", "The characters say a few words while you play.", ON_OFF)
	_choice(&"interface", &"has_opening", "OPENING FILM", "Shows it at the next start. It turns off by itself afterwards.", ON_OFF)

	for group in _groups:
		var reset := MenuReset.new("RESTORE THIS PAGE", "Puts the settings of this page back.")
		reset.changed.connect(_reset.bind(group))
		_add_row(group, &"", reset)
	_tabs.picked.connect(_show_group)


func _slider(group: StringName, key: StringName, title: String, help: String, step: float, format: Callable) -> void:
	_add_row(group, key, SlantSlider.new(title, help, GameSettings.LIMITS[key], step, format))


func _choice(group: StringName, key: StringName, title: String, help: String, names: PackedStringArray) -> SlantChoice:
	var row := SlantChoice.new(title, help, names)
	_add_row(group, key, row)
	return row


func _add_row(group: StringName, key: StringName, row: MenuRow) -> void:
	add_child(row)
	row.visible = false
	row.focus_entered.connect(queue_redraw)
	_pages.get_or_add(group, []).append(row)
	if not key.is_empty():
		_rows[key] = row
		row.changed.connect(_change.bind(key))


func _change(key: StringName) -> void:
	var value: Variant = _rows[key].get(&"value")
	if key == &"quality":
		_settings.choose_quality(value)
	elif key == &"interface_size":
		_settings.interface_size = SIZES[value]
	elif _settings.get(key) is bool:
		_settings.set(key, value == 1)
	else:
		_settings.set(key, value)
	_show_values()
	changed.emit()


func _reset(group: StringName) -> void:
	_settings.reset(group)
	_show_values()
	changed.emit()


func _show_values() -> void:
	for key in _rows:
		var value: Variant = _settings.quality() if key == &"quality" else _settings.get(key)
		if key == &"interface_size":
			value = roundi((_settings.interface_size - SIZES[0]) / 0.1)
		_rows[key].call(&"show_value", value)


func open() -> void:
	_show_values()
	_tabs.pick(0, true)
	_fill(0)
	super()


func _show_group(index: int) -> void:
	_fill(index)
	_layout()
	_enter_entries()
	_last_focus = null
	take_focus()
	arrival = 1.0


func _fill(index: int) -> void:
	# A change to the picture has to be seen in a clear one.
	var is_picture := _groups[index] == &"picture"
	blur = 0.0 if is_picture else 1.0
	for group in _pages:
		for row: MenuRow in _pages[group]:
			row.visible = group == _groups[index]
	_entries.assign(_pages[_groups[index]])
	link_entries()


func _layout() -> void:
	super()
	var box := field()
	for group in _pages:
		var rows: Array = _pages[group]
		for index in range(rows.size()):
			var row: MenuRow = rows[index]
			row.position = box.position + Vector2(0.0, index * pitch())
			row.size = Vector2(box.size.x, MenuRow.HIGH)


## The same on every tab, so that the longest one decides.
func pitch() -> float:
	var most: int = _pages.values().map(func(rows: Array) -> int: return rows.size()).max()
	var room := (size.y - FOOT - FIELD - HELP) / most
	return clampf(floorf(room / UiStyle.UNIT) * UiStyle.UNIT, PITCH, WIDEST_PITCH)


func hints() -> Array[Array]:
	return [[[&"ui_left", &"ui_right"], "Change"], [[&"ui_cancel"], "Back"]]


func _draw() -> void:
	super()
	var focused := get_viewport().gui_get_focus_owner() as MenuRow
	if focused != null and focused in _entries:
		var line := field().position.y + _entries.size() * pitch() + 36.0
		UiStyle.write(self, Vector2(UiStyle.LEFT, line), focused.help, UiStyle.TEXT, UiStyle.PAPER, 0, UiStyle.plain())
