class_name WidePage
extends MenuPage
## The frame of a page with much to read: a cut headline, tabs, and a wide field of ink. The
## character stands at the right, so a change to the picture is seen at once.

const WIDEST := 1240.0
const TABS := 184.0
const FIELD := 240.0

var _word: CutWord
var _tabs: MenuTabs


func _init(headline: String, tabs: PackedStringArray, do_tabs_take_focus: bool = false) -> void:
	super()
	_word = CutWord.new([headline])
	add_child(_word)
	_tabs = MenuTabs.new(tabs, do_tabs_take_focus)
	add_child(_tabs)


func edge() -> float:
	return minf(size.x * 0.66, WIDEST)


## The field below the tabs, from the margin on; words in it stand one inset further in. Its
## right side keeps clear of the leaning cut.
func field() -> Rect2:
	var right := edge() - size.y * UiStyle.SLANT * 0.5 - UiStyle.INSET
	return Rect2(UiStyle.MARGIN, FIELD, right - UiStyle.MARGIN, size.y - FOOT - UiStyle.UNIT * 2.0 - FIELD)


func _layout() -> void:
	if _tabs == null:
		return
	_word.position = Vector2(UiStyle.LEFT, ListPage.HEAD)
	_tabs.position = Vector2(UiStyle.LEFT, TABS)


func _on_arrival() -> void:
	if _word != null:
		_word.open = arrival


func _draw() -> void:
	UiStyle.great_cut(self, size, cut())
	draw_hints()
