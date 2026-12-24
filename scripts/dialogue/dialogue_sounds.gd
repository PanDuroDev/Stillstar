class_name DialogueSounds
extends Node
## The sounds of a conversation, by moment. Each moment has a name of its own and, until a file
## with that name exists in assets/audio/combat, a sound of the menu in its place. To give one
## its own sound, add <name>_1.wav there; nothing here has to change.

## Moment: the sound that is wanted, the one that stands in, and the level of the stand-in.
const MOMENTS: Dictionary[StringName, Array] = {
	&"open": [&"talk_open", &"ui_accept", -6.0],
	&"advance": [&"talk_advance", &"ui_move", -4.0],
	&"point": [&"talk_point", &"ui_move", 0.0],
	&"choose": [&"talk_choose", &"ui_accept", 0.0],
	&"close": [&"talk_close", &"ui_move", -2.0],
	&"letter": [&"talk_letter", &"ui_move", -20.0],
	&"remark": [&"talk_remark", &"ui_move", -8.0],
}
const BUS := &"Interface"
const VOICES := 4

var _takes: Dictionary[StringName, AudioStream] = {}
var _levels: Dictionary[StringName, float] = {}
var _voices: Array[AudioStreamPlayer] = []
var _next: int = 0


static func file_exists(sound: StringName) -> bool:
	return ResourceLoader.exists(SoundBank.FOLDER % [sound, 1])


func _ready() -> void:
	for moment in MOMENTS:
		var choice: Array = MOMENTS[moment]
		var has_own := file_exists(choice[0])
		_takes[moment] = SoundBank.load_takes(choice[0] if has_own else choice[1])
		_levels[moment] = 0.0 if has_own else choice[2]
	for _index in range(VOICES):
		var voice := AudioStreamPlayer.new()
		voice.bus = BUS
		add_child(voice)
		_voices.append(voice)


func play(moment: StringName, pitch: float = 1.0) -> void:
	if _takes.get(moment) == null:
		return
	var voice := _voices[_next]
	_next = (_next + 1) % VOICES
	voice.stream = _takes[moment]
	voice.volume_db = _levels[moment]
	voice.pitch_scale = pitch
	voice.play()
