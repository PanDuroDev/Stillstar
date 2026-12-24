class_name GameMenu
extends CanvasLayer
## Title, pause, controls, and settings, and the only place that pauses the game and hands
## the mouse between the menu and the camera.

## How long the world settles behind the first slab: the player finds the ground, and
## every effect shows itself once.
const SETTLING_FRAMES := 24

@export var player_path: NodePath
@export var hud_path: NodePath
@export var area_tracker_path: NodePath

## Hints name the buttons of whatever was touched last.
static var is_gamepad_in_use: bool = false

var settings := GameSettings.new()

var _home: MenuPage
var _page: MenuPage
var _is_launched: bool = false
var _title := TitlePage.new()
var _pause := PausePage.new()
var _controls := ControlsPage.new()
var _options: SettingsPage
var _wipe := ScreenWipe.new()
var _view: TitleView
var _voice := AudioStreamPlayer.new()
var _move_sound := preload("res://assets/audio/combat/ui_move.wav")
var _accept_sound := preload("res://assets/audio/combat/ui_accept.wav")

@onready var _player: PlayerController = get_node(player_path) as PlayerController
@onready var _rig: ThirdPersonCameraRig = _player.get_node(^"CameraRig") as ThirdPersonCameraRig
@onready var _hud: CombatHud = get_node(hud_path) as CombatHud
@onready var _tracker: AreaTracker = get_node(area_tracker_path) as AreaTracker


## The title belongs to the game as people start it. Tests and tools load the same world and
## need the player at once.
static func is_launched(world: Node) -> bool:
	if DisplayServer.get_name() == "headless" or world.get_tree().current_scene != world:
		return false
	var arguments := OS.get_cmdline_args()
	return not ("-s" in arguments or "--script" in arguments)


func _ready() -> void:
	_options = SettingsPage.new(settings)
	for page: MenuPage in [_title, _pause, _controls, _options]:
		add_child(page)
	add_child(_wipe)
	add_child(_voice)
	_title.start_chosen.connect(_start)
	_pause.resume_chosen.connect(resume)
	for page: MenuPage in [_title, _pause]:
		page.connect(&"controls_chosen", _show.bind(_controls))
		page.connect(&"settings_chosen", _show.bind(_options))
		page.connect(&"quit_chosen", func() -> void: get_tree().quit())
	_controls.back_chosen.connect(_go_back)
	_options.back_chosen.connect(_go_back)
	_options.changed.connect(_apply_settings)
	get_viewport().gui_focus_changed.connect(_on_focus_changed)
	_is_launched = is_launched(owner)
	if _is_launched:
		settings.restore()
		_apply_settings()
		_open_first.call_deferred()


func is_open() -> bool:
	return _page != null


func _open_first() -> void:
	_wipe.cover_now()
	_hud.visible = false
	for _frame in range(SETTLING_FRAMES):
		await get_tree().process_frame
	open_title()
	await _wipe.open()


func open_title() -> void:
	_hud.visible = false
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_set_title_life(Node.PROCESS_MODE_ALWAYS)
	_view = TitleView.new()
	add_child(_view)
	_view.show_player(_player)
	_home = _title
	_show(_title)


## While the rest of the world stands still, the character breathes and the air moves.
func _set_title_life(mode: Node.ProcessMode) -> void:
	_player.get_node(^"VisualRoot/Character").process_mode = mode
	for path: NodePath in [^"BiomeWeather", ^"AreaAir"]:
		var air := owner.get_node_or_null(path)
		if air != null:
			air.process_mode = mode


func _start() -> void:
	if _wipe.is_busy():
		return
	_play(_accept_sound)
	await _wipe.close()
	_leave_page(false)
	_set_title_life(Node.PROCESS_MODE_INHERIT)
	(_rig.get_node(^"Camera3D") as Camera3D).make_current()
	_view.queue_free()
	_view = null
	_play_on()
	await _wipe.open()
	_hud.announce(_tracker.area)


func open_pause() -> void:
	if is_open() or _wipe.is_busy():
		return
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_hud.visible = false
	_pause.area = _tracker.area
	_home = _pause
	_show(_pause)
	_play(_accept_sound)


func resume() -> void:
	_leave_page(false)
	_play_on()
	_play(_accept_sound)


func _play_on() -> void:
	_home = null
	_hud.visible = true
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _show(page: MenuPage) -> void:
	_leave_page(page != _home)
	_page = page
	page.open()


func _leave_page(does_remember: bool) -> void:
	if _page != null:
		_page.close(does_remember)
	_page = null


func _go_back() -> void:
	if _page == _options and _is_launched:
		settings.save()
	_play(_accept_sound)
	_show(_home)


func _apply_settings() -> void:
	settings.apply(get_window(), _rig)


## Runs before the camera and the fight see the key.
func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton or event is InputEventJoypadMotion and absf(event.axis_value) > 0.5:
		is_gamepad_in_use = true
	elif event is InputEventKey or event is InputEventMouseButton:
		is_gamepad_in_use = false
	var is_pause := event.is_action_pressed("pause_game")
	if not is_open():
		if is_pause and not get_tree().paused:
			open_pause()
			get_viewport().set_input_as_handled()
		return
	if not (is_pause or event.is_action_pressed("ui_cancel")):
		return
	get_viewport().set_input_as_handled()
	if _wipe.is_busy():
		return
	if _page != _home:
		_go_back()
	elif _home == _pause:
		resume()


func _on_focus_changed(_control: Control) -> void:
	# Opening a page also moves the focus; only the player's own moves are heard.
	if is_open() and _page.arrival >= 1.0:
		_play(_move_sound)


func _play(sound: AudioStream) -> void:
	_voice.stream = sound
	_voice.volume_db = -8.0
	_voice.play()
