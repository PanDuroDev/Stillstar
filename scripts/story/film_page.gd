class_name FilmPage
extends DialoguePage
## The page of a conversation in the form of a film: a black band above and below a wide
## picture, and the words in the middle of the lower one, under the speaker's name plate.

## The shape of the picture that is left between the bands: wide, as in a cinema.
const SHAPE := 2.35
const LEAST_BAND := 104.0
const BANDS_TIME := 0.9
const WIDTH := 1120.0
const PLATE_HIGH := 34.0
const PLATE_LETTERS := 21
const SKIP_SHOWN := 4.0
const CARD_LETTERS := 74
const CARD_SMALL := 24

## 0 is the whole screen and 1 the wide picture.
var bands: float = 0.0
var bands_wanted: float = 0.0
## What covers the picture between the bands.
var cover := Color(0, 0, 0, 0)
var card: PackedStringArray = []
var card_share: float = 0.0

var _hint_left: float = 0.0


func open(with: DialogueBook) -> void:
	super(with)
	bands = 0.0
	bands_wanted = 1.0
	card.clear()
	_hint_left = SKIP_SHOWN


func show_line(speaker: StringName, words: String) -> void:
	super(speaker, words)
	_words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


## Shows for a while how to skip.
func remind() -> void:
	_hint_left = SKIP_SHOWN


func band() -> float:
	return maxf((size.y - size.x / SHAPE) * 0.5, LEAST_BAND)


func box() -> Rect2:
	var wide := minf(WIDTH, size.x - 80.0)
	return Rect2((size.x - wide) * 0.5, size.y - band(), wide, band())


func _process(delta: float) -> void:
	bands = move_toward(bands, bands_wanted, delta / BANDS_TIME)
	_hint_left = maxf(_hint_left - delta, 0.0)
	super(delta)


func _layout() -> void:
	var foot := box()
	_words.position = foot.position + Vector2(0.0, PLATE_HIGH * 0.5 + 2.0)
	_words.size = foot.size - Vector2(0.0, PLATE_HIGH * 0.5 + 6.0)
	_words.modulate.a = clampf(_presence * 2.0 - 1.0, 0.0, 1.0)


func _draw() -> void:
	if book == null:
		return
	if cover.a > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), cover)
	var high := band() * smoothstep(0.0, 1.0, bands)
	draw_rect(Rect2(0.0, 0.0, size.x, high), Color.BLACK)
	draw_rect(Rect2(0.0, size.y - high, size.x, high), Color.BLACK)
	if card_share > 0.0 and not card.is_empty():
		_draw_card()
	if _presence > 0.01:
		_draw_plate()
	if _hint_left > 0.0 or skip_share > 0.0:
		_draw_skip()


## The name leans on the edge of the lower band.
func _draw_plate() -> void:
	var foot := box()
	var wide := UiStyle.text_width(_name, PLATE_LETTERS) + 52.0
	var plate := Rect2((size.x - wide) * 0.5, foot.position.y - PLATE_HIGH * 0.5, wide, PLATE_HIGH)
	UiStyle.slab(self, plate, Color(_tone, _presence))
	UiStyle.write(self, plate.position + Vector2(26.0, PLATE_HIGH * 0.5 + 7.0), _name, PLATE_LETTERS, Color(UiStyle.INK, _presence))


func _draw_card() -> void:
	var middle := size * 0.5
	var small := UiStyle.text_width(card[0], CARD_SMALL)
	UiStyle.write(self, middle + Vector2(-small * 0.5, -58.0), card[0], CARD_SMALL, Color(UiStyle.LIME, card_share))
	if card.size() > 1:
		var large := UiStyle.text_width(card[1], CARD_LETTERS)
		UiStyle.write(self, middle + Vector2(-large * 0.5, 34.0), card[1], CARD_LETTERS, Color(UiStyle.PAPER, card_share))


func _draw_skip() -> void:
	var words := book.text(&"ui.skip")
	var shown := maxf(minf(_hint_left, 1.0), 1.0 if skip_share > 0.0 else 0.0)
	var wide := UiStyle.text_width(words, 18, UiStyle.plain())
	var at := Vector2(size.x - 48.0 - wide, (band() - HINT) * 0.5)
	InputGlyph.draw(self, at - Vector2(InputGlyph.draw(null, Vector2.ZERO, &"ui_cancel", HINT) + 10.0, 0.0), &"ui_cancel", HINT)
	UiStyle.write(self, at + Vector2(0.0, 19.0), words, 18, Color(UiStyle.PAPER, shown), 0, UiStyle.plain())
	if skip_share > 0.0:
		var bar := Rect2(at.x, at.y + 27.0, wide, 5.0)
		UiStyle.meter(self, bar, 1.0, UiStyle.INK)
		UiStyle.fill(self, bar, skip_share, UiStyle.LIME)
