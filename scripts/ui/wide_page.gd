class_name WidePage
extends MenuPage
## The frame of a page with much to read: a cut headline, tabs, and a wide field of ink. The
## character stands at the right, so a change to the picture is seen at once.

const LEFT := 84.0
const WIDEST := 1240.0
const LETTERS := 76

var _word: CutWord
var _tabs: MenuTabs


func _init(headline: String, tabs: PackedStringArray, do_tabs_take_focus: bool = false) -> void:
	super()
	_word = CutWord.new([headline], LETTERS)
	add_child(_word)
	_tabs = MenuTabs.new(tabs, do_tabs_take_focus)
	add_child(_tabs)


func edge() -> float:
	return minf(size.x * 0.66, WIDEST)


## The field below the tabs; its right side keeps clear of the leaning cut.
func field() -> Rect2:
	var top := 226.0 + rise()
	var right := edge() - size.y * UiStyle.SLANT * 0.5 - 24.0
	return Rect2(LEFT, top, right - LEFT, size.y - FOOT - 16.0 - top)


## A tall screen moves everything down a little.
func rise() -> float:
	return maxf(size.y - 750.0, 0.0) * 0.2


func _layout() -> void:
	if _tabs == null:
		return
	_word.position = Vector2(LEFT, 44.0 + rise() * 0.7)
	_tabs.position = Vector2(LEFT, 158.0 + rise())


func _on_arrival() -> void:
	if _word != null:
		_word.open = arrival


func _draw() -> void:
	UiStyle.great_cut(self, size, cut())
	draw_hints(LEFT)
