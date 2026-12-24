class_name TitleLogo
extends CutWord
## The logo on the title page. It takes the room of the cut headline, and is that headline
## when the picture cannot be loaded.

const PICTURE := "res://assets/branding/logo_compact.png"
## Height of the logo for each unit of letter size, so that its end stays on the ink.
const TALL := 1.7
const SLIDE := 60.0

var _picture: Texture2D


func _init(words: PackedStringArray = [], size_of_letters: int = 120, path: String = PICTURE) -> void:
	if ResourceLoader.exists(path, "Texture2D"):
		_picture = load(path) as Texture2D
	super(words, size_of_letters)
	accessibility_name = "".join(words).capitalize()
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func has_picture() -> bool:
	return _picture != null


func _arrange() -> void:
	if _picture == null:
		super()
		return
	size = _picture.get_size() * (letters * TALL / _picture.get_height())
	for half in _halves:
		half.visible = false
	queue_redraw()


func _draw() -> void:
	if _picture == null:
		super()
	else:
		draw_texture_rect(_picture, Rect2(Vector2((open - 1.0) * SLIDE, 0.0), size), false, Color(1.0, 1.0, 1.0, open))
