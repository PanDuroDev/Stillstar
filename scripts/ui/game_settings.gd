class_name GameSettings
extends RefCounted
## The player's preferences, and the one file that keeps them. It holds no game progress.

const FILE := "user://settings.cfg"
const SECTION := "settings"
const CUSTOM := -1

enum Display { WINDOWED, BORDERLESS, FULLSCREEN }
enum Smoothing { OFF, FXAA, MSAA_2X, MSAA_4X }

## Every setting that is kept, by the page it belongs to.
const GROUPS: Dictionary[StringName, Array] = {
	&"play": [&"look_scale", &"stick_scale", &"is_look_inverted", &"shake", &"flashes"],
	&"sound": [&"volume", &"world_volume", &"air_volume", &"interface_volume"],
	&"picture": [&"display", &"has_vsync", &"shadows", &"render_scale", &"smoothing"],
	&"interface": [&"interface_size", &"minimap", &"does_hud_fade", &"has_hints", &"text_speed", &"has_remarks", &"has_opening"],
}
## The lowest and the highest value of each number.
const LIMITS: Dictionary[StringName, Vector2] = {
	&"look_scale": Vector2(0.2, 3.0), &"stick_scale": Vector2(0.4, 2.0), &"shake": Vector2(0.0, 1.0),
	&"flashes": Vector2(0.0, 1.0),
	&"volume": Vector2(0.0, 1.0), &"world_volume": Vector2(0.0, 1.0),
	&"air_volume": Vector2(0.0, 1.0), &"interface_volume": Vector2(0.0, 1.0),
	&"display": Vector2(0, 2), &"shadows": Vector2(0, 3), &"render_scale": Vector2(0.5, 1.0),
	&"smoothing": Vector2(0, 3), &"interface_size": Vector2(0.8, 1.2), &"minimap": Vector2(0, 2),
	&"text_speed": Vector2(0, 3),
}
const BUSES: Dictionary[StringName, StringName] = {
	&"volume": &"Master", &"world_volume": &"World", &"air_volume": &"Air", &"interface_volume": &"Interface",
}
## Shadows, render scale, and edge smoothing of LOW, MEDIUM, HIGH, and ULTRA. HIGH is what
## the project itself uses.
const QUALITIES: Array[Array] = [
	[0, 0.7, Smoothing.FXAA], [1, 0.85, Smoothing.MSAA_2X], [2, 1.0, Smoothing.MSAA_2X], [3, 1.0, Smoothing.MSAA_4X],
]
## Size of the sun's shadow picture and the softness of its edge.
const SHADOWS: Array[Array] = [
	[1024, RenderingServer.SHADOW_QUALITY_HARD],
	[2048, RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW],
	[4096, RenderingServer.SHADOW_QUALITY_SOFT_LOW],
	[8192, RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM],
]

## Against the camera rig's own mouse sensitivity and stick speed.
var look_scale: float = 1.0
var stick_scale: float = 1.0
var is_look_inverted: bool = false
## Against the camera rig's own motion amount; 0 keeps the view still.
var shake: float = 1.0
## How much great blows may flash; 0 is for eyes that cannot bear it.
var flashes: float = 1.0

var volume: float = 1.0
var world_volume: float = 1.0
var air_volume: float = 1.0
var interface_volume: float = 1.0

var display: int = Display.WINDOWED
var has_vsync: bool = true
var shadows: int = 2
var render_scale: float = 1.0
var smoothing: int = Smoothing.MSAA_2X

var interface_size: float = 1.0
## Off, north at the top, or turning with the view, as in HudMinimap.Mode.
var minimap: int = HudMinimap.Mode.TURNING
var does_hud_fade: bool = true
var has_hints: bool = true
## Hints the player has learned. They come back with the page's own values.
var learned_hints := PackedStringArray()
## How fast words appear in a conversation, as in DialoguePage.Speed.
var text_speed: int = DialoguePage.Speed.NORMAL
## The characters say a few words while the game goes on.
var has_remarks: bool = true
## The next start shows the opening film. It turns itself off once the film was shown.
var has_opening: bool = true

var _stick_speed: float = 0.0
var _stick_up: Array[InputEvent] = []
var _stick_down: Array[InputEvent] = []


static func keys() -> Array[StringName]:
	var all: Array[StringName] = []
	for group: Array in GROUPS.values():
		all.append_array(group)
	return all


func restore(path: String = FILE) -> void:
	var file := ConfigFile.new()
	if file.load(path) != OK:
		return
	# Older files knew only a window and a full screen.
	if file.get_value(SECTION, "is_fullscreen", false) is bool and file.get_value(SECTION, "is_fullscreen", false):
		display = Display.BORDERLESS
	for key in keys():
		var found: Variant = file.get_value(SECTION, key, get(key))
		if typeof(found) == typeof(get(key)):
			set(key, found)
	var hints: Variant = file.get_value(SECTION, "learned_hints", learned_hints)
	if hints is PackedStringArray:
		learned_hints = hints
	for key in LIMITS:
		var limit := LIMITS[key]
		if get(key) is int:
			set(key, clampi(get(key), int(limit.x), int(limit.y)))
		else:
			set(key, clampf(get(key), limit.x, limit.y) if is_finite(get(key)) else 1.0)
	interface_size = snappedf(interface_size, 0.1)


func save(path: String = FILE) -> Error:
	var file := ConfigFile.new()
	for key in keys():
		file.set_value(SECTION, key, get(key))
	file.set_value(SECTION, "learned_hints", learned_hints)
	return file.save(path)


## Puts one page back to how the game comes.
func reset(group: StringName) -> void:
	var fresh := GameSettings.new()
	for key: StringName in GROUPS[group]:
		set(key, fresh.get(key))
	if group == &"interface":
		learned_hints.clear()


## The preset that fits the three picture settings, or CUSTOM.
func quality() -> int:
	for index in range(QUALITIES.size()):
		var set_of := QUALITIES[index]
		if shadows == set_of[0] and is_equal_approx(render_scale, set_of[1]) and smoothing == set_of[2]:
			return index
	return CUSTOM


func choose_quality(index: int) -> void:
	shadows = QUALITIES[index][0]
	render_scale = QUALITIES[index][1]
	smoothing = QUALITIES[index][2]


func apply(window: Window, rig: ThirdPersonCameraRig, hud: CombatHud = null) -> void:
	for key in BUSES:
		var bus := AudioServer.get_bus_index(BUSES[key])
		if bus >= 0:
			AudioServer.set_bus_volume_linear(bus, get(key))
	EffectScreen.flashes = flashes
	if rig != null:
		_apply_view(rig)
	if hud != null:
		hud.does_fade = does_hud_fade
		hud.has_hints = has_hints
		hud.remember_hints(learned_hints)
		hud.set_minimap(minimap as HudMinimap.Mode)
	DialoguePage.text_speed = text_speed
	DialogueRemarks.is_on = has_remarks
	_apply_picture(window)


func _apply_view(rig: ThirdPersonCameraRig) -> void:
	# The engine measures the mouse in interface units, so a larger interface would slow it.
	rig.look_scale = look_scale * interface_size
	rig.motion.amount = rig.motion_amount * shake
	if _stick_speed <= 0.0:
		_stick_speed = rig.stick_look_speed_degrees
		_stick_up = InputMap.action_get_events(&"camera_look_up")
		_stick_down = InputMap.action_get_events(&"camera_look_down")
	rig.stick_look_speed_degrees = _stick_speed * stick_scale
	_bind(&"camera_look_up", _stick_down if is_look_inverted else _stick_up)
	_bind(&"camera_look_down", _stick_up if is_look_inverted else _stick_down)


static func _bind(action: StringName, events: Array[InputEvent]) -> void:
	InputMap.action_erase_events(action)
	for event in events:
		InputMap.action_add_event(action, event)


func _apply_picture(window: Window) -> void:
	var mode: Window.Mode = [Window.MODE_WINDOWED, Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN][display]
	var is_full_now := window.mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]
	# A maximized window stays so.
	if window.mode != mode and (is_full_now or display != Display.WINDOWED):
		window.mode = mode
	var sync := DisplayServer.VSYNC_ENABLED if has_vsync else DisplayServer.VSYNC_DISABLED
	if DisplayServer.window_get_vsync_mode() != sync:
		DisplayServer.window_set_vsync_mode(sync)
	if not is_equal_approx(window.content_scale_factor, interface_size):
		window.content_scale_factor = interface_size
	if not is_equal_approx(window.scaling_3d_scale, render_scale):
		window.scaling_3d_scale = render_scale
		window.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if render_scale < 1.0 else Viewport.SCALING_3D_MODE_BILINEAR
	window.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if smoothing == Smoothing.FXAA else Viewport.SCREEN_SPACE_AA_DISABLED
	window.msaa_3d = {Smoothing.MSAA_2X: Viewport.MSAA_2X, Smoothing.MSAA_4X: Viewport.MSAA_4X}.get(smoothing, Viewport.MSAA_DISABLED)
	RenderingServer.directional_shadow_atlas_set_size(SHADOWS[shadows][0], true)
	RenderingServer.directional_soft_shadow_filter_set_quality(SHADOWS[shadows][1])
