class_name ListPage
extends MenuPage
## A page with a cut headline and a short list of entries on the ink left of the great cut.
## The world stays to be seen at the right. Headline and list start on the same line and at
## the same height on every page, so the eye never has to look for them.

const HEAD := UiStyle.MARGIN + 44.0
const LIST := 200.0
const WIDE := 360.0

## Share of the width where the cut crosses.
var share: float = 0.4
## A few words above the headline.
var kicker: String = ""

var _word: CutWord


## `choices` are pairs of a label and the target sent with `chosen`.
func _init(headline: PackedStringArray, choices: Array[Array]) -> void:
	super()
	_word = _make_word(headline)
	add_child(_word)
	for choice in choices:
		var button := SlantButton.new(choice[0])
		button.pressed.connect(chosen.emit.bind(choice[1]))
		add_entry(button)


func _ready() -> void:
	link_entries()


## The headline of the page; the title page puts the logo here.
func _make_word(headline: PackedStringArray) -> CutWord:
	return CutWord.new(headline)


func edge() -> float:
	return clampf(size.x * share, 560.0, 800.0)


func _layout() -> void:
	if _word == null:
		return
	_word.position = Vector2(UiStyle.LEFT, HEAD)
	var top := _list_top()
	for index in range(_entries.size()):
		_entries[index].position = Vector2(UiStyle.MARGIN, top + index * SlantButton.HIGH)
		_entries[index].size = Vector2(WIDE, SlantButton.HIGH)


func _list_top() -> float:
	return LIST


func _on_arrival() -> void:
	if _word != null:
		_word.open = arrival


func _draw() -> void:
	UiStyle.great_cut(self, size, cut())
	draw_hints()
	UiStyle.write(self, Vector2(UiStyle.LEFT, UiStyle.MARGIN + 18.0), kicker, UiStyle.TEXT, Color(UiStyle.GRAY, arrival))
