class_name HudParty
extends HudPart
## The characters to switch between, at the middle of the right edge. The one in play stands
## out to the left with a lime edge; the button stands beside the one who comes next.

const TILE := Vector2(66.0, 54.0)
const PITCH := TILE.y + 12.0
const STEP_OUT := 12.0
const HINT := 24.0
const WIDE := TILE.x + STEP_OUT + 56.0
const SPEED := 7.0

var party: Party

var _lit := PackedFloat32Array()


func _init() -> void:
	super()
	# The portraits are drawn much smaller than they were taken.
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func _fit() -> void:
	var high := PITCH * party.members.size()
	pin(Vector2(1.0, 0.5), Vector2(-WIDE - 40.0, 20.0 - high * 0.5), Vector2(WIDE, high))


func update(delta: float) -> void:
	if party == null or party.members.size() < 2:
		return
	if _lit.size() != party.members.size():
		_lit.resize(party.members.size())
		_lit[party.active] = 1.0
		_fit()
	var shares: Array[int] = []
	for index in range(_lit.size()):
		_lit[index] = move_toward(_lit[index], 1.0 if index == party.active else 0.0, delta * SPEED)
		shares.append(roundi(party.health_of(index) * 60.0))
	refresh(delta, 1.0, [_lit.duplicate(), shares, party.portraits.duplicate(), InputGlyph.is_gamepad])


func _draw() -> void:
	for index in range(_lit.size()):
		_draw_member(index, smoothstep(0.0, 1.0, _lit[index]))
	var next := (party.active + 1) % _lit.size()
	var wide := InputGlyph.draw(null, Vector2.ZERO, Party.ACTION, HINT)
	InputGlyph.draw(self, Vector2(WIDE - TILE.x - 10.0 - wide, next * PITCH + (TILE.y - HINT) * 0.5), Party.ACTION, HINT)


func _draw_member(index: int, lit: float) -> void:
	var box := Rect2(Vector2(WIDE - TILE.x - lit * STEP_OUT, index * PITCH), TILE)
	UiStyle.slab(self, box.grow(1.0 + lit), Color(UiStyle.INK, 0.8).lerp(UiStyle.LIME, lit))
	UiStyle.slab(self, box, UiStyle.SHADE.lerp(UiStyle.PAPER, 0.35))
	var tone := Color(0.78, 0.78, 0.82).lerp(Color.WHITE, lit)
	var portrait := party.portraits[index]
	if portrait != null:
		draw_portrait(self, portrait, box, tone)
	else:
		var letter := String(party.members[index].id).left(1).to_upper()
		UiStyle.write(self, box.get_center() + Vector2(-UiStyle.text_width(letter, 28) * 0.5, 10.0), letter, 28, UiStyle.PAPER)
	var share := party.health_of(index)
	if share < 1.0:
		var bar := Rect2(box.position.x + 2.0, box.end.y - 5.0, TILE.x - TILE.y * UiStyle.SLANT - 2.0, 4.0)
		UiStyle.meter(self, bar, 1.0, UiStyle.SHADE)
		UiStyle.fill(self, bar, share, UiStyle.RED if share < HudVitals.LOW else UiStyle.PAPER)


## The picture is cut along the leaning edges of its tile.
static func draw_portrait(canvas: CanvasItem, portrait: Texture2D, box: Rect2, tone: Color) -> void:
	var points := UiStyle.corners(box)
	var spots := PackedVector2Array()
	for point in points:
		var spot := (point - box.position) / box.size.x
		spots.append(spot + Vector2(0.0, (1.0 - box.size.y / box.size.x) * 0.35))
	canvas.draw_colored_polygon(points, tone, spots, portrait)
