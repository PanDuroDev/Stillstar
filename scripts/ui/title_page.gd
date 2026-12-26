class_name TitlePage
extends ListPage
## The first screen: the logo of the game on ink, beside the living world. The list stands
## low, so that the logo has the room to itself.

const LETTERS := 148


func _init() -> void:
	super(["STILL", "STAR"], [
		["START", &"start"], ["SETTINGS", &"settings"], ["CONTROLS", &"controls"], ["QUIT", &"quit"],
	])
	share = 0.42


func _make_word(headline: PackedStringArray) -> CutWord:
	return TitleLogo.new(headline, LETTERS)


func _layout() -> void:
	super()
	if _word != null:
		_word.letters = roundi(LETTERS * clampf(minf(size.y / 900.0, edge() / 672.0), 0.8, 1.15))
		_word.position.y = UiStyle.LEFT


func _list_top() -> float:
	return size.y - FOOT - UiStyle.UNIT * 4.0 - SlantButton.HIGH * _entries.size()


func hints() -> Array[Array]:
	return [[[&"ui_up", &"ui_down"], "Choose"], [[&"ui_accept"], "Select"]]
