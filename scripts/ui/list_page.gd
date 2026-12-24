class_name ListPage
extends MenuPage
## A page with a cut headline and a short list of entries on the ink left of the great cut.
## The world stays to be seen at the right.

const LEFT := 84.0
const PITCH := 58.0
const HEAD_GAP := 46.0

## Share of the width where the cut crosses.
var share: float = 0.42

var _word: CutWord
var _base_letters: int


## `choices` are pairs of a label and the target sent with `chosen`.
func _init(headline: PackedStringArray, letters: int, choices: Array[Array]) -> void:
	_base_letters = letters
	super()
	_word = _make_word(headline, letters)
	add_child(_word)
	for choice in choices:
		var button := SlantButton.new(choice[0])
		button.pressed.connect(chosen.emit.bind(choice[1]))
		add_entry(button)


func _ready() -> void:
	link_entries()


## The headline of the page; the title page puts the logo here.
func _make_word(headline: PackedStringArray, letters: int) -> CutWord:
	return CutWord.new(headline, letters)


func edge() -> float:
	return clampf(size.x * share, 540.0, 860.0)


## Room above the headline for a page's own words.
func _head_room() -> float:
	return 0.0


func _layout() -> void:
	if _word == null:
		return
	_word.letters = roundi(_base_letters * clampf(minf(size.y / 900.0, edge() / 672.0), 0.8, 1.15))
	var list := PITCH * _entries.size()
	var high := _head_room() + _word.size.y + HEAD_GAP + list
	var top := maxf((size.y - FOOT - high) * 0.45, 24.0) + _head_room()
	_word.position = Vector2(LEFT, top)
	var first := size.y - FOOT - 40.0 - list if _is_list_low() else top + _word.size.y + HEAD_GAP
	for index in range(_entries.size()):
		# The list follows the lean of the cut.
		var entry := _entries[index]
		entry.position = Vector2(LEFT - 2.0 + (_entries.size() - 1 - index) * PITCH * UiStyle.SLANT, first + index * PITCH)
		entry.size = entry.custom_minimum_size


func _is_list_low() -> bool:
	return false


func _on_arrival() -> void:
	if _word != null:
		_word.open = arrival


func _draw() -> void:
	UiStyle.great_cut(self, size, cut())
	draw_hints(LEFT)
