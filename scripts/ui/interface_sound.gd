class_name InterfaceSound
extends Node
## The sounds of the interface, which come from no place in the world. They play on a bus of
## their own, and go on while the world stands still.

const GROUP := &"interface_sound"
const BUS := &"Interface"
const VOICES := 4
## Moving from entry to entry says nothing when the same press did something else.
const MOVE := &"ui_move"
const MOVE_GAP_MSEC := 90

var _voices: Array[AudioStreamPlayer] = []
var _next: int = 0
var _takes: Dictionary[StringName, AudioStream] = {}
var _last: int = -MOVE_GAP_MSEC


## Finds the shared one, or adds it beside the running scene.
static func of(node: Node) -> InterfaceSound:
	var tree := node.get_tree()
	var found := tree.get_first_node_in_group(GROUP) as InterfaceSound
	if found == null:
		found = InterfaceSound.new()
		found.name = "InterfaceSound"
		found.add_to_group(GROUP)
		var home: Node = tree.current_scene if tree.current_scene != null else tree.root
		home.add_child(found)
	return found


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for _index in range(VOICES):
		var voice := AudioStreamPlayer.new()
		voice.bus = BUS
		add_child(voice)
		_voices.append(voice)


## True when it is heard.
func play(sound: StringName) -> bool:
	var now := Time.get_ticks_msec()
	if now - _last < MOVE_GAP_MSEC and sound == MOVE:
		return false
	if not _takes.has(sound):
		_takes[sound] = SoundBank.load_takes(sound)
	if _takes[sound] == null:
		return false
	_last = now
	var voice := _voices[_next]
	_next = (_next + 1) % VOICES
	voice.stream = _takes[sound]
	voice.play()
	return true
