class_name HudRemark
extends HudPart
## Somebody's words while the game goes on: a small plate at the left edge with her picture and
## name. It takes no input and stands clear of the hints below and the health above.

const EXTENT := Vector2(580.0, 106.0)
const TILE := Vector2(84.0, 86.0)
const NAME_LETTERS := 19
const LETTERS := 21
const ENTER := 26.0

var _name: String = ""
var _tone := UiStyle.PAPER
var _portrait: Texture2D
var _is_mirrored: bool = false
var _lines := TextParagraph.new()


func _init() -> void:
	super()
	pin(Vector2(0.0, 1.0), Vector2(34.0, -312.0), EXTENT)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func say(who: String, words: String, tone: Color, portrait: Texture2D, is_mirrored: bool) -> void:
	_name = who
	_tone = tone
	_portrait = portrait
	_is_mirrored = is_mirrored
	_lines.clear()
	_lines.width = EXTENT.x - TILE.x - 58.0
	_lines.max_lines_visible = 3
	_lines.direction = TextServer.DIRECTION_AUTO
	_lines.alignment = HORIZONTAL_ALIGNMENT_RIGHT if is_mirrored else HORIZONTAL_ALIGNMENT_LEFT
	_lines.add_string(words, UiStyle.plain(), LETTERS)
	presence = 0.0
	_facts = []


## A picture that was still being taken when the words came.
func show_portrait(portrait: Texture2D) -> void:
	_portrait = portrait


func update(delta: float, is_wanted: bool) -> void:
	refresh(delta, 1.0 if is_wanted else 0.0, [_name, _lines, _portrait, snappedf(presence, 0.02)])


func _draw() -> void:
	var slide := (1.0 - presence) * -ENTER
	draw_set_transform(Vector2(slide, 0.0))
	var plate := Rect2(TILE.x * 0.55, 6.0, EXTENT.x - TILE.x * 0.55, EXTENT.y - 12.0)
	UiStyle.slab(self, plate, UiStyle.SHADE)
	var tile := Rect2(0.0, 8.0, TILE.x, TILE.y)
	UiStyle.slab(self, tile.grow(2.0), _tone)
	UiStyle.slab(self, tile, UiStyle.SHADE.lerp(UiStyle.PAPER, 0.35))
	if _portrait != null:
		HudParty.draw_portrait(self, _portrait, tile, Color.WHITE)
	else:
		var letter := _name.left(1)
		UiStyle.write(self, tile.get_center() + Vector2(-UiStyle.text_width(letter, 38) * 0.5, 13.0), letter, 38, _tone)
	var left := TILE.x + 14.0
	var wide := UiStyle.text_width(_name, NAME_LETTERS)
	var start := left + _lines.width - wide if _is_mirrored else left
	UiStyle.write(self, Vector2(start, 27.0), _name, NAME_LETTERS, _tone)
	_lines.draw(get_canvas_item(), Vector2(left, 31.0), UiStyle.PAPER)
	draw_set_transform(Vector2.ZERO)
