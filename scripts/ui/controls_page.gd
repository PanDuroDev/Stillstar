class_name ControlsPage
extends WidePage
## Every action with its button, read from the Input Map: one device at a time, and first
## the one in the player's hands.

const GROUPS: Array[Array] = [
	["MOVE", [
		["Walk", [&"move_forward", &"move_left", &"move_backward", &"move_right"]],
		["Jump", [&"jump"]],
		["Dodge, hold to run", [&"sprint"]],
		["Crouch, dive", [&"crouch"]],
	]],
	["VIEW", [
		["Closer, farther", [&"camera_zoom_in", &"camera_zoom_out"]],
		["Look ahead", [&"camera_reset"]],
		["Lock on", [&"lock_on"]],
		["Talk", [&"interact"]],
		["Map, pause", [&"open_world_map", &"pause_game"]],
	]],
	["FIGHT", [
		["Draw, put away", [&"weapon_1", &"weapon_2", &"weapon_3", &"weapon_4", &"weapon_5"]],
		["Next weapon", [&"next_weapon"]],
		["Next character", [Party.ACTION]],
		["Light attack, fire", [&"primary_action"]],
		["Heavy attack, aim", [&"secondary_action"]],
		["Ultimate", [&"ultimate"]],
		["Reload", [&"reload"]],
		["Guard with a blade", [&"guard"]],
		["Sit down", [&"rest"]],
	]],
]
## Only builds for developers can turn the world's time and weather.
const DEVELOPER: Array = ["DEVELOPER", [
	["Hour, weather, season", [&"skip_time", &"next_weather", &"next_season"]],
]]
const ROW := 40.0
const HEAD := 40.0
const GAP := 56.0

var _was_gamepad: bool = false


func _init() -> void:
	super("CONTROLS", ["KEYBOARD AND MOUSE", "GAMEPAD"], true)
	_entries.append(_tabs)
	_tabs.picked.connect(func(_index: int) -> void: queue_redraw())


func _ready() -> void:
	link_entries()
	_tabs.focus_neighbor_left = ^""
	_tabs.focus_neighbor_right = ^""


func open() -> void:
	_was_gamepad = InputGlyph.is_gamepad
	_tabs.pick(1 if _was_gamepad else 0, true)
	super()


## The page turns to the device that was touched.
func _process(_delta: float) -> void:
	if visible and _was_gamepad != InputGlyph.is_gamepad:
		_was_gamepad = InputGlyph.is_gamepad
		_tabs.pick(1 if _was_gamepad else 0)


func hints() -> Array[Array]:
	return [[[&"ui_left", &"ui_right"], "Other device"], [[&"ui_cancel"], "Back"]]


func _draw() -> void:
	super()
	var box := field().grow_individual(-UiStyle.INSET, 0.0, 0.0, 0.0)
	var wide := (box.size.x - GAP) * 0.5
	var at := box.position
	for index in range(GROUPS.size()):
		if index == 2:
			at = box.position + Vector2(wide + GAP, 0.0)
		at.y = _draw_group(at, wide, GROUPS[index]) + 16.0
	if OS.is_debug_build() and _tabs.index == 0:
		_draw_group(at, wide, DEVELOPER)


## Returns where the group ends.
func _draw_group(at: Vector2, wide: float, group: Array) -> float:
	var tone := Color(UiStyle.PAPER, arrival)
	UiStyle.write(self, at + Vector2(0.0, UiStyle.TEXT), group[0], UiStyle.TEXT, Color(UiStyle.LIME, arrival))
	at.y += HEAD
	var is_pad := _tabs.index == 1
	for row: Array in group[1]:
		var room := InputGlyph.draw_row(null, Vector2.ZERO, row[1], UiStyle.KEY, is_pad)
		if room <= 0.0:
			continue
		draw_rect(Rect2(at + Vector2(0.0, -1.0), Vector2(wide, 1.0)), Color(UiStyle.PAPER, 0.16 * arrival))
		UiStyle.write(self, at + Vector2(0.0, UiStyle.baseline(0.0, ROW, UiStyle.TEXT)), row[0], UiStyle.TEXT, tone, 0, UiStyle.plain())
		InputGlyph.draw_row(self, at + Vector2(wide - room, (ROW - UiStyle.KEY) * 0.5), row[1], UiStyle.KEY, is_pad)
		at.y += ROW
	return at.y
