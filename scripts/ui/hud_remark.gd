class_name HudRemark
extends HudPart
## Somebody's words while the game goes on: a small plate at the left edge with her picture and
## name. It takes no input and stands clear of the hints below and the task above.

const EXTENT := Vector2(560.0, 104.0)
const TILE := Vector2(88.0, 88.0)
const ENTER := 26.0

var _name: String = ""
var _tone := UiStyle.PAPER
var _portrait: Texture2D
var _is_mirrored: bool = false
var _lines := TextParagraph.new()


func _init() -> void:
	super()
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func say(who: String, words: String, tone: Color, portrait: Texture2D, is_mirrored: bool) -> void:
	# In line with the corner below it, also on a very wide screen.
	var left := UiStyle.MARGIN + HudGroup.inset_of(get_parent_area_size())
	pin(Vector2(0.0, 1.0), Vector2(left, -EXTENT.y - UiStyle.MARGIN - HudHints.ABOVE - HudHints.EXTENT.y - UiStyle.UNIT * 2.0), EXTENT)
	_name = who
	_tone = tone
	_portrait = portrait
	_is_mirrored = is_mirrored
	_lines.clear()
	_lines.width = EXTENT.x - TILE.x - 58.0
	_lines.max_lines_visible = 2
	_lines.direction = TextServer.DIRECTION_AUTO
	_lines.alignment = HORIZONTAL_ALIGNMENT_RIGHT if is_mirrored else HORIZONTAL_ALIGNMENT_LEFT
	_lines.add_string(words, UiStyle.plain(), UiStyle.TEXT)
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
		UiStyle.write(self, tile.get_center() + Vector2(-UiStyle.text_width(letter, UiStyle.TITLE) * 0.5, 14.0), letter, UiStyle.TITLE, _tone)
	var left := TILE.x + 14.0
	var wide := UiStyle.text_width(_name, UiStyle.SMALL)
	var start := left + _lines.width - wide if _is_mirrored else left
	UiStyle.write(self, Vector2(start, 28.0), _name, UiStyle.SMALL, _tone)
	_lines.draw(get_canvas_item(), Vector2(left, 32.0), UiStyle.PAPER)
	draw_set_transform(Vector2.ZERO)
