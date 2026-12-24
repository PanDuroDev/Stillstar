class_name GameSettings
extends RefCounted
## The player's preferences, and the one file that keeps them. It holds no game progress.

const FILE := "user://settings.cfg"
const SECTION := "settings"
const KEYS: Array[StringName] = [&"look_scale", &"volume", &"shake", &"is_fullscreen"]

## Against the camera rig's own mouse sensitivity.
var look_scale: float = 1.0
var volume: float = 1.0
## Against the camera rig's own motion amount; 0 keeps the view still.
var shake: float = 1.0
var is_fullscreen: bool = false


func restore(path: String = FILE) -> void:
	var file := ConfigFile.new()
	if file.load(path) != OK:
		return
	for key in KEYS:
		var found: Variant = file.get_value(SECTION, key, get(key))
		if typeof(found) == typeof(get(key)):
			set(key, found)
	look_scale = clampf(look_scale, 0.2, 3.0)
	volume = clampf(volume, 0.0, 1.0)
	shake = clampf(shake, 0.0, 1.0)


func save(path: String = FILE) -> Error:
	var file := ConfigFile.new()
	for key in KEYS:
		file.set_value(SECTION, key, get(key))
	return file.save(path)


func apply(window: Window, rig: ThirdPersonCameraRig) -> void:
	AudioServer.set_bus_volume_linear(0, volume)
	if rig != null:
		rig.look_scale = look_scale
		rig.motion.amount = rig.motion_amount * shake
	var is_full_now := window.mode in [Window.MODE_FULLSCREEN, Window.MODE_EXCLUSIVE_FULLSCREEN]
	if is_fullscreen != is_full_now:
		window.mode = Window.MODE_FULLSCREEN if is_fullscreen else Window.MODE_WINDOWED
