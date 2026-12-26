class_name DialoguePage
extends Control
## The interface of a conversation: the name and the words on an ink slab at the foot of the
## picture, answers to choose from, the log, and the hints. It draws and measures; what a press
## means is decided by DialogueDirector.
##
## Everything is laid out from the left and mirrored for languages that read from the right.

## A few letters appeared.
signal lettered

enum Speed { SLOW, NORMAL, FAST, AT_ONCE }

## Letters in a second for each speed. The player's setting, kept by GameSettings.
const PACES: Array[float] = [24.0, 45.0, 90.0, INF]
## Signs that make a voice stop for a moment, in seconds at normal speed.
const RESTS := {",": 0.1, ";": 0.14, ":": 0.14, ".": 0.24, "!": 0.24, "?": 0.24, "\u2026": 0.3, "\u060c": 0.1, "\u061f": 0.24}
const LETTERS_PER_TICK := 3
const WIDE := 880.0
## The slab is as high as its lines need, so a short one leaves the picture free.
const LINE := 40.0
const AROUND := 56.0
const FOOT := MenuPage.FOOT + UiStyle.UNIT * 2.0
const INDENT := 72.0
const NAME_HIGH := 40.0
const ANSWER := Vector2(560.0, 48.0)
const ANSWER_PITCH := 56.0
const APPEAR_SPEED := 1.0 / UiStyle.SHORT
const TONES: Dictionary[String, Color] = {
	"lime": UiStyle.LIME, "white": UiStyle.PAPER, "gold": UiStyle.GOLD, "violet": UiStyle.VIOLET_LIGHT, "red": UiStyle.RED,
}

static var text_speed: int = Speed.NORMAL

var book: DialogueBook
var is_auto: bool = false
## How far the button to skip has been held, 0 to 1.
var skip_share: float = 0.0
var answers: Array[DialogueStep] = []
var chosen: int = 0

var _words := Label.new()
var _name: String = ""
var _line_count: int = 1
var _tone := UiStyle.PAPER
var _shown: float = 0.0
var _rest: float = 0.0
var _ticks: int = 0
var _clock: float = 0.0
var _presence: float = 0.0
var _wanted: float = 0.0
var _answer_age: float = 0.0
var _hover: int = -1
var _log := ScrollContainer.new()
var _log_rows := VBoxContainer.new()
var _is_log_open: bool = false


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_words.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING
	_words.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_style(_words, UiStyle.LEAD, UiStyle.PAPER, UiStyle.plain())
	_words.add_theme_constant_override(&"line_spacing", 2)
	add_child(_words)
	_log.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_log.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_log.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_log.visible = false
	_log_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_rows.add_theme_constant_override(&"separation", 2)
	_log.add_child(_log_rows)
	add_child(_log)


static func _style(label: Label, letters: int, tone: Color, font: Font) -> void:
	label.add_theme_font_override(&"font", font)
	label.add_theme_font_size_override(&"font_size", letters)
	label.add_theme_color_override(&"font_color", tone)


func open(with: DialogueBook) -> void:
	book = with
	_words.text = ""
	_name = ""
	answers.clear()
	is_auto = false
	skip_share = 0.0
	_presence = 0.0
	_wanted = 0.0
	_set_log(false)
	visible = true


func close() -> void:
	visible = false
	answers.clear()
	_set_log(false)
	for row in _log_rows.get_children():
		_log_rows.remove_child(row)
		row.queue_free()


func _is_mirrored() -> bool:
	return book != null and book.is_right_to_left()


# --- What is shown ----------------------------------------------------------------


func show_line(speaker: StringName, words: String) -> void:
	_name = book.name_of(speaker)
	_tone = TONES.get(book.speakers.get(speaker, {}).get("tone", "white"), UiStyle.PAPER)
	_words.text_direction = Control.TEXT_DIRECTION_AUTO
	_words.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if _is_mirrored() else HORIZONTAL_ALIGNMENT_LEFT
	_words.text = words
	_line_count = _count_lines(words)
	_words.visible_characters = 0
	_shown = 0.0
	_rest = 0.0
	_ticks = 0
	_wanted = 1.0
	answers.clear()
	if PACES[text_speed] == INF:
		finish_line()
	_write_down(_name, words, _tone, false)
	queue_redraw()


func _count_lines(words: String) -> int:
	var lines := TextParagraph.new()
	lines.width = box().size.x - INDENT * 2.0
	lines.add_string(words, UiStyle.plain(), UiStyle.LEAD)
	return clampi(lines.get_line_count(), 1, 4)


## Between two lines the slab goes, so that a silence is seen.
func hide_line() -> void:
	_wanted = 0.0


func is_writing() -> bool:
	return _words.visible_characters >= 0 and _words.visible_characters < _words.get_total_character_count()


func finish_line() -> void:
	_words.visible_characters = -1
	queue_redraw()


func show_answers(options: Array[DialogueStep]) -> void:
	answers = options
	chosen = 0
	_hover = -1
	_answer_age = 0.0


func answer_text(index: int) -> String:
	return book.text(answers[index].line)


## Leaves only the chosen words behind, in the log.
func take_answer(speaker: StringName) -> void:
	_write_down(book.name_of(speaker), answer_text(chosen), UiStyle.LIME, true)
	answers.clear()


func move_choice(way: int) -> void:
	chosen = posmod(chosen + way, answers.size())
	queue_redraw()


func answer_box(index: int) -> Rect2:
	var top := size.y * 0.5 - answers.size() * ANSWER_PITCH * 0.5 + index * ANSWER_PITCH - 16.0
	return _placed(Rect2(size.x - ANSWER.x - UiStyle.MARGIN * 2.0, top, ANSWER.x, ANSWER.y))


## The answer below the pointer, or -1.
func answer_at(point: Vector2) -> int:
	for index in range(answers.size()):
		if answer_box(index).has_point(point):
			return index
	return -1


func box() -> Rect2:
	var wide := minf(WIDE, size.x - UiStyle.MARGIN * 2.0)
	var high := AROUND + LINE * _line_count
	return Rect2((size.x - wide) * 0.5, size.y - FOOT - high, wide, high)


func _placed(rect: Rect2) -> Rect2:
	return Rect2(size.x - rect.end.x, rect.position.y, rect.size.x, rect.size.y) if _is_mirrored() else rect


# --- The log ----------------------------------------------------------------------


func is_log_open() -> bool:
	return _is_log_open


func toggle_log() -> void:
	_set_log(not _is_log_open)


func _set_log(is_open: bool) -> void:
	_is_log_open = is_open
	_log.visible = is_open
	_words.visible = not is_open
	if is_open:
		_layout()
		# The rows find their height in the next frame; the newest line stands at the foot.
		await get_tree().process_frame
		await get_tree().process_frame
		_log.scroll_vertical = int(_log_rows.size.y)
	queue_redraw()


func scroll_log(way: float) -> void:
	_log.scroll_vertical += int(way)


func log_length() -> int:
	return _log_rows.get_child_count()


func _write_down(who: String, words: String, tone: Color, is_answer: bool) -> void:
	var row := VBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", -2)
	for part: Array in [[("\u25b8 " if is_answer else "") + who, UiStyle.SMALL, tone, UiStyle.strong()], [words, UiStyle.TEXT, UiStyle.PAPER if not is_answer else UiStyle.LIME, UiStyle.plain()], [" ", int(UiStyle.UNIT), tone, UiStyle.plain()]]:
		var label := Label.new()
		label.text = part[0]
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.horizontal_alignment = _words.horizontal_alignment
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_style(label, part[1], part[2], part[3])
		row.add_child(label)
	_log_rows.add_child(row)


# --- Time and place ---------------------------------------------------------------


func _process(delta: float) -> void:
	if not visible:
		return
	_clock += delta
	_answer_age += delta
	_presence = move_toward(_presence, _wanted, delta * APPEAR_SPEED)
	if _wanted > 0.0 and is_writing() and not _is_log_open:
		_write_on(delta)
	_layout()
	queue_redraw()


func _write_on(delta: float) -> void:
	_rest -= delta
	if _rest > 0.0:
		return
	var before := int(_shown)
	_shown += delta * PACES[text_speed]
	var words := _words.text
	for index in range(before, mini(int(_shown), words.length())):
		var letter := words[index]
		if letter != " ":
			_ticks += 1
			if _ticks % LETTERS_PER_TICK == 1:
				lettered.emit()
		# A sign inside a number or before another sign does not stop the voice.
		if RESTS.has(letter) and index + 1 < words.length() and words[index + 1] == " ":
			_shown = index + 1.0
			_rest = RESTS[letter] * PACES[Speed.NORMAL] / PACES[text_speed]
			break
	_words.visible_characters = mini(int(_shown), _words.get_total_character_count())


func _layout() -> void:
	var slab := box()
	var inner := Rect2(slab.position + Vector2(INDENT, 16.0), slab.size - Vector2(INDENT * 2.0, 24.0))
	_words.position = inner.position
	_words.size = inner.size
	_words.modulate.a = clampf(_presence * 2.0 - 1.0, 0.0, 1.0)
	var panel := _placed(Rect2(UiStyle.LEFT, 128.0, minf(size.x * 0.5, 820.0), size.y - 128.0 - FOOT))
	_log.position = panel.position
	_log.size = panel.size


# --- Drawing ----------------------------------------------------------------------


func _draw() -> void:
	if book == null:
		return
	if _is_log_open:
		_draw_log()
		return
	if _presence > 0.01:
		_draw_slab(1.0 - pow(1.0 - _presence, 3.0))
	for index in range(answers.size()):
		_draw_answer(index)
	_draw_hints()


func _draw_slab(open_share: float) -> void:
	var slab := box()
	slab.size.x *= open_share
	if _is_mirrored():
		slab.position.x = size.x - slab.end.x
	if slab.size.x < slab.size.y:
		return
	UiStyle.slab(self, slab, Color(UiStyle.INK, UiStyle.INK_COVER))
	UiStyle.blade(self, slab, _is_mirrored(), _tone)
	if open_share < 0.95:
		return
	var wide := UiStyle.text_width(_name, UiStyle.TEXT) + 56.0
	var plate := _placed(Rect2(slab.position.x + INDENT - 28.0, slab.position.y - NAME_HIGH * 0.62, wide, NAME_HIGH))
	UiStyle.slab(self, plate, _tone)
	UiStyle.write(self, plate.position + Vector2(28.0, UiStyle.baseline(0.0, NAME_HIGH, UiStyle.TEXT)), _name, UiStyle.TEXT, UiStyle.INK)
	if not is_writing() and answers.is_empty() and _wanted > 0.0:
		_draw_next(slab)


## A small blade that dips: the line is over, and a press goes on.
func _draw_next(slab: Rect2) -> void:
	var dip := absf(sin(_clock * 3.2)) * 6.0
	var at := _placed(Rect2(slab.end.x - 82.0, slab.end.y - 36.0 + dip, 22.0, 16.0))
	draw_colored_polygon(PackedVector2Array([at.position, at.position + Vector2(at.size.x, 0.0), at.position + Vector2(at.size.x * 0.36, at.size.y)]), UiStyle.LIME)


func _draw_answer(index: int) -> void:
	var share := clampf((_answer_age - index * 0.05) * 6.0, 0.0, 1.0)
	share = 1.0 - pow(1.0 - share, 3.0)
	var plate := answer_box(index)
	if plate.size.x * share < plate.size.y:
		return
	var is_lit := index == chosen
	var push := 18.0 if is_lit else 0.0
	plate.position.x += push if _is_mirrored() else -push
	var hidden := plate.size.x * (1.0 - share)
	plate.size.x -= hidden
	if not _is_mirrored():
		plate.position.x += hidden
	UiStyle.slab(self, plate, UiStyle.LIME if is_lit else Color(UiStyle.INK, UiStyle.INK_COVER))
	if share < 0.9:
		return
	var words := answer_text(index)
	var tone := UiStyle.INK if is_lit else UiStyle.PAPER
	var wide := UiStyle.text_width(words, UiStyle.TEXT, UiStyle.plain())
	var left := plate.end.x - 34.0 - wide if _is_mirrored() else plate.position.x + 34.0
	UiStyle.write(self, Vector2(left, UiStyle.baseline(plate.position.y, ANSWER.y, UiStyle.TEXT)), words, UiStyle.TEXT, tone, 0, UiStyle.plain())
	if not InputGlyph.is_gamepad:
		var number := str(index + 1)
		var beside := plate.position.x + 24.0 if _is_mirrored() else plate.end.x - 40.0
		UiStyle.write(self, Vector2(beside, UiStyle.baseline(plate.position.y, ANSWER.y, UiStyle.SMALL)), number, UiStyle.SMALL, Color(tone, 0.75))


func hints() -> Array[Array]:
	var auto := book.text(&"ui.auto_on" if is_auto else &"ui.auto")
	if _is_log_open:
		return [[&"dialogue_log", book.text(&"ui.log_close")]]
	var first := book.text(&"ui.next" if answers.is_empty() else &"ui.choose")
	return [[&"interact", first], [&"dialogue_auto", auto], [&"dialogue_log", book.text(&"ui.log")], [&"ui_cancel", book.text(&"ui.skip")]]


## One quiet row below the slab.
func _draw_hints() -> void:
	var room := 0.0
	var list := hints()
	for hint in list:
		room += InputGlyph.draw(null, Vector2.ZERO, hint[0]) + UiStyle.UNIT + UiStyle.text_width(hint[1], UiStyle.SMALL, UiStyle.plain()) + UiStyle.INSET
	var at := Vector2((size.x - room + UiStyle.INSET) * 0.5, size.y - MenuPage.FOOT)
	if not _is_log_open:
		# On bright ground the outline of the letters alone is not enough.
		UiStyle.slab(self, Rect2(at.x - UiStyle.INSET, at.y - UiStyle.UNIT * 0.5, room + UiStyle.INSET, UiStyle.KEY + UiStyle.UNIT), UiStyle.SHADE)
	if _is_log_open:
		at.x = size.x - UiStyle.LEFT - room + UiStyle.INSET if _is_mirrored() else UiStyle.LEFT
	for hint in list:
		at.x += InputGlyph.draw(self, at, hint[0]) + UiStyle.UNIT
		var is_lit: bool = hint[0] == &"dialogue_auto" and is_auto
		var wide := UiStyle.text_width(hint[1], UiStyle.SMALL, UiStyle.plain())
		UiStyle.write(self, Vector2(at.x, UiStyle.baseline(at.y, UiStyle.KEY, UiStyle.SMALL)), hint[1], UiStyle.SMALL, UiStyle.LIME if is_lit else UiStyle.PAPER, UiStyle.RIM, UiStyle.plain())
		if hint[0] == &"ui_cancel" and skip_share > 0.0:
			_draw_skip_bar(Rect2(at.x, at.y + UiStyle.KEY, wide, 4.0))
		at.x += wide + UiStyle.INSET


func _draw_skip_bar(bar: Rect2) -> void:
	UiStyle.meter(self, bar, 1.0, UiStyle.INK)
	UiStyle.fill(self, bar, skip_share, UiStyle.LIME)


func _draw_log() -> void:
	if _is_mirrored():
		draw_set_transform(Vector2(size.x, 0.0), 0.0, Vector2(-1.0, 1.0))
	UiStyle.great_cut(self, size, minf(size.x * 0.5, 820.0) + 190.0)
	draw_set_transform(Vector2.ZERO)
	var title := book.text(&"ui.log").to_upper()
	var left := size.x - UiStyle.LEFT - UiStyle.text_width(title, UiStyle.TITLE, UiStyle.heavy()) if _is_mirrored() else UiStyle.LEFT
	UiStyle.write(self, Vector2(left, 96.0), title, UiStyle.TITLE, UiStyle.PAPER, 0, UiStyle.heavy())
	_draw_hints()
