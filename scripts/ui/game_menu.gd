class_name GameMenu
extends CanvasLayer
## Opens and closes the pages of the menu, and is the only place that pauses the game and
## hands the mouse between the menu and the camera.

## How long the world settles behind the first slab: the player finds the ground, and
## every effect shows itself once.
const SETTLING_FRAMES := 24
const OPENING := &"opening"
const SMALLEST_WINDOW := Vector2i(1024, 576)
## A smaller push of a stick or the mouse does not change the hints.
const STICK_TOUCH := 0.5
const MOUSE_TOUCH := 3.0
const TICK_TIME := 0.08

@export var player_path: NodePath
@export var hud_path: NodePath
@export var area_tracker_path: NodePath

var settings := GameSettings.new()

var _pages: Dictionary[StringName, MenuPage] = {}
## The pages below the open one; going back returns to the last.
var _trail: Array[MenuPage] = []
var _page: MenuPage
var _is_launched: bool = false
var _title := TitlePage.new()
var _pause := PausePage.new()
var _controls := ControlsPage.new()
var _options: SettingsPage
var _map := MapPage.new()
var _backdrop := MenuBackdrop.new()
var _wipe := ScreenWipe.new()
var _view: MenuView
## The character looks at the player until an entry is touched, and then at the entries.
var _is_touched: bool = false
## What the character did when the menu stopped her: clip, time, and speed.
var _held_pose: Array = []
var _tick_left: float = 0.0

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
	_complete_gamepad()
	add_child(_backdrop)
	_options = SettingsPage.new(settings)
	add_page(&"title", _title)
	add_page(&"pause", _pause)
	add_page(&"controls", _controls)
	add_page(&"settings", _options)
	add_page(&"quit", LeavePage.new())
	add_page(&"map", _map)
	add_page(&"tasks", QuestsPage.new())
	_map.travel_wanted.connect(_travel)
	add_child(_wipe)
	_options.changed.connect(_on_settings_changed)
	_hud.hint_learned.connect(func(id: StringName) -> void:
		settings.learned_hints.append(id)
		_save_settings()
	)
	get_viewport().gui_focus_changed.connect(_on_focus_changed)
	_give_atlas.call_deferred()
	_is_launched = is_launched(owner)
	if _is_launched:
		get_window().min_size = SMALLEST_WINDOW
		settings.restore()
		_apply_settings()
		_open_first.call_deferred()


func _give_atlas() -> void:
	var atlas := WorldAtlas.of(self)
	if atlas != null:
		_map.set_atlas(atlas, _player.get_node_or_null(^"Party") as Party)


## The engine's own menu actions leave out these two buttons.
static func _complete_gamepad() -> void:
	for pair: Array in [[&"ui_accept", JOY_BUTTON_A], [&"ui_cancel", JOY_BUTTON_B]]:
		if InputGlyph.event_for(pair[0], true) == null:
			var press := InputEventJoypadButton.new()
			press.device = -1
			press.button_index = pair[1]
			InputMap.action_add_event(pair[0], press)


## Gives the menu a page that others open by its name.
func add_page(title: StringName, page: MenuPage) -> void:
	_pages[title] = page
	add_child(page)
	# The wipe stays in front of all pages.
	if _wipe.get_parent() == self:
		move_child(_wipe, -1)
	page.chosen.connect(_on_chosen)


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
	_stop_world()
	_set_title_life(Node.PROCESS_MODE_ALWAYS)
	_open_view(_title)
	_show(_title)


## The character takes a calm stance for her portrait if nothing else holds her.
func _open_view(page: MenuPage) -> void:
	var combat := _player.get_node(^"Combat") as PlayerCombat
	var can_pose := _player.is_on_floor() and not _player.is_swimming() and not _player.is_crouching() and not (_player.get_node(^"PlayerAnimator") as PlayerAnimator).is_acting()
	_is_touched = false
	# Her head is free of the game's view; the animator takes it back when the game goes on.
	var look := (_player.get_node(^"PlayerAnimator") as PlayerAnimator).look_pose
	look.head_target = 0.0
	look.gun_target = 0.0
	_view = MenuView.new()
	add_child(_view)
	_view.aim = page.free_middle()
	_view.show_player(_player, _rig.get_node(^"Camera3D") as Camera3D, can_pose)
	if _view.is_portrait:
		var clips := _clips()
		_held_pose = [clips.current_animation, clips.current_animation_position, clips.speed_scale]
		clips.speed_scale = 1.0
		clips.play(combat.weapon.idle_clip if combat.weapon != null else &"Idle", 0.0)
		_player.get_node(^"VisualRoot/Character").process_mode = Node.PROCESS_MODE_ALWAYS


func _close_view() -> void:
	if _view == null:
		return
	if not _held_pose.is_empty():
		var clips := _clips()
		if not String(_held_pose[0]).is_empty():
			clips.play(_held_pose[0], 0.0)
			clips.seek(_held_pose[1])
		clips.speed_scale = _held_pose[2]
		_held_pose.clear()
	_set_title_life(Node.PROCESS_MODE_INHERIT)
	(_rig.get_node(^"Camera3D") as Camera3D).make_current()
	_view.queue_free()
	_view = null


func _clips() -> AnimationPlayer:
	return _player.get_node(^"VisualRoot/Character").find_children("*", "AnimationPlayer")[0] as AnimationPlayer


func _stop_world() -> void:
	_hud.visible = false
	get_tree().paused = true
	_trail.clear()
	_show_pointer()


## A pointer that nobody moves is only in the way of a gamepad.
func _show_pointer() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN if InputGlyph.is_gamepad else Input.MOUSE_MODE_VISIBLE


## While the rest of the world stands still, the character breathes and the air moves.
func _set_title_life(mode: Node.ProcessMode) -> void:
	_player.get_node(^"VisualRoot/Character").process_mode = mode
	for path: NodePath in [^"BiomeWeather", ^"AreaAir"]:
		var air := owner.get_node_or_null(path)
		if air != null:
			air.process_mode = mode


func _on_chosen(target: StringName) -> void:
	if _wipe.is_busy():
		return
	match target:
		&"start":
			_start()
		&"resume":
			resume()
		&"back":
			_go_back()
		&"leave":
			get_tree().quit()
		_:
			if target not in _pages:
				push_error("The menu has no page named %s." % target)
				return
			_play(&"map_open" if _pages[target] == _map else &"ui_accept")
			_trail.append(_page)
			_show(_pages[target])


func _start() -> void:
	_play(&"ui_start")
	await _wipe.close()
	_leave_page(false)
	_close_view()
	if settings.has_opening:
		await _show_opening()
	else:
		_play_on()
		await _wipe.open()
	_hud.announce(_tracker.area)


## The film covers the screen by itself, so the slabs only leave behind it.
func _show_opening() -> void:
	# Written down first: whoever closes the game in the middle has seen it, too.
	settings.has_opening = false
	_save_settings()
	_wipe.open()
	await FilmTheatre.of(self).play(OPENING)
	_play_on()


func open_pause() -> void:
	if is_open() or _wipe.is_busy():
		return
	_stop_world()
	_pause.area = _tracker.area
	_open_view(_pause)
	_show(_pause)
	_play(&"ui_open")


## The map stops the world like the other pages, so it can be read in peace. It covers the
## whole screen, and the world behind it is not drawn.
func open_map() -> void:
	if is_open() or _wipe.is_busy() or _map.atlas == null:
		return
	_stop_world()
	_show(_map)
	_play(&"map_open")


## Goes to a place behind the wipe, and gives control back once the ground carries her.
func _travel(mark: MapMark) -> void:
	if _wipe.is_busy():
		return
	var reason := FastTravel.refusal(_player, _hud.is_fighting())
	var spot := FastTravel.landing_for(_player, mark, _map.atlas.land.limit.grow(-6.0)) if reason.is_empty() else Vector3.INF
	if not spot.is_finite():
		_map.say(reason if not reason.is_empty() else "There is no safe ground")
		return
	_play(&"travel_out")
	await _wipe.close()
	_leave_page(false)
	_close_view()
	_trail.clear()
	get_tree().paused = false
	var is_there := await FastTravel.move(_player, spot, FastTravel.view_from(mark, spot))
	_play_on()
	_play(&"travel_in")
	await _wipe.open()
	if is_there:
		_hud.announce(_tracker._area_at(_player.global_position))


func resume() -> void:
	var was_map := _page == _map
	_leave_page(false)
	_close_view()
	_play_on()
	_play(&"map_close" if was_map else &"ui_close")


func _play_on() -> void:
	_trail.clear()
	# The press that closed the menu must not also make the character jump or crouch.
	Input.action_release(&"jump")
	Input.action_release(&"crouch")
	_hud.visible = true
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _show(page: MenuPage) -> void:
	# The cut goes on from where it stands. The map has none.
	page.came_from = _page.cut() if _page != null and _page != _map else NAN
	# A page that stays on the way back remembers its entry.
	_leave_page(_page in _trail)
	_page = page
	page.open()
	get_viewport().disable_3d = page == _map


func _leave_page(does_remember: bool) -> void:
	if _page == null:
		return
	if _page == _options:
		_save_settings()
	_page.close(does_remember)
	_page = null
	get_viewport().disable_3d = false


func _go_back() -> void:
	_play(&"map_close" if _page == _map else &"ui_back")
	if not _trail.is_empty():
		_show(_trail.pop_back())


## One step back from anywhere: to the page before, into the game, or out of it.
func _step_back() -> void:
	if _page.step_back():
		_play(&"ui_back")
	elif not _trail.is_empty():
		_go_back()
	elif _page == _pause or _page == _map:
		resume()
	elif _page == _title:
		_on_chosen(&"quit")


## The map's own button closes it at once, whatever is open on it.
func _leave_map() -> void:
	if _trail.is_empty():
		resume()
	else:
		_go_back()


func _save_settings() -> void:
	if _is_launched:
		settings.save()


func _on_settings_changed() -> void:
	_apply_settings()
	if _tick_left <= 0.0:
		_tick_left = TICK_TIME
		_play(&"ui_change")


func _apply_settings() -> void:
	settings.apply(get_window(), _rig, _hud)


func _process(delta: float) -> void:
	_tick_left = maxf(_tick_left - delta, 0.0)
	_backdrop.focus(1.0 if is_open() else 0.0)
	if is_open():
		_backdrop.cut_at(_page.cut())
		if _view != null:
			_view.aim = _page.free_middle()
			_view.softness = _page.blur
			var touched := get_viewport().gui_get_focus_owner() if _is_touched else null
			_view.looks_at = touched.get_global_rect().get_center() if touched != null else Vector2.INF
	# A click beside the entries must not leave the keys without one.
	if is_open() and get_viewport().gui_get_focus_owner() == null:
		_page.take_focus()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and _page != null and _page == _options:
		_save_settings()


## Runs before the camera and the fight see the event.
func _input(event: InputEvent) -> void:
	_watch_device(event)
	if event is InputEventMouseMotion and settings.is_look_inverted and not is_open():
		# The camera reads the same event later, so it sees the turned one.
		(event as InputEventMouseMotion).relative.y *= -1.0
	var is_pause := event.is_action_pressed(&"pause_game")
	if not is_open():
		if is_pause and not get_tree().paused:
			open_pause()
			get_viewport().set_input_as_handled()
		elif event.is_action_pressed(&"open_world_map") and not get_tree().paused:
			open_map()
			get_viewport().set_input_as_handled()
		return
	_is_touched = _is_touched or _is_touch(event)
	if event.is_action_pressed(&"open_world_map") and _page == _map and not _map.is_typing():
		get_viewport().set_input_as_handled()
		if not _wipe.is_busy():
			_leave_map()
		return
	if is_pause or event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		if not _wipe.is_busy():
			_step_back()


## A key or button, or the pointer on an entry, even on the one that is chosen already.
func _is_touch(event: InputEvent) -> bool:
	if _page.arrival < 1.0:
		return false
	if event is InputEventMouse:
		var under := get_viewport().gui_get_hovered_control()
		return under != null and under.focus_mode != Control.FOCUS_NONE
	return (event is InputEventKey or event is InputEventJoypadButton) and event.is_pressed()


## Hints name the buttons of whatever was touched last.
func _watch_device(event: InputEvent) -> void:
	var is_pad := InputGlyph.is_gamepad
	if event is InputEventJoypadButton or event is InputEventJoypadMotion and absf(event.axis_value) > STICK_TOUCH:
		is_pad = true
	elif event is InputEventKey or event is InputEventMouseButton:
		is_pad = false
	elif event is InputEventMouseMotion and (event as InputEventMouseMotion).relative.length() > MOUSE_TOUCH:
		is_pad = false
	if is_pad == InputGlyph.is_gamepad:
		return
	InputGlyph.is_gamepad = is_pad
	if is_open():
		_show_pointer()
		_page.queue_redraw()
		_page.propagate_call(&"queue_redraw")


func _on_focus_changed(_control: Control) -> void:
	# Opening a page also moves the focus; only the player's own moves are heard.
	if is_open() and _page.arrival >= 1.0:
		_is_touched = true
		_play(&"ui_move")


func _play(sound: StringName) -> void:
	InterfaceSound.of(self).play(sound)
