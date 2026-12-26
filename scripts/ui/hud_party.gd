class_name HudParty
extends HudPart
## The characters to switch between, in a row above the health. The one in play has a lime
## edge and full colours; the button for the next one ends the row.

const TILE := Vector2(56.0, 44.0)
const PITCH := TILE.x - TILE.y * UiStyle.SLANT + UiStyle.UNIT
const ABOVE := HudVitals.EXTENT.y + UiStyle.UNIT
const SPEED := 1.0 / UiStyle.SHORT

var party: Party

var _lit := PackedFloat32Array()


func _init() -> void:
	super()
	# The portraits are drawn much smaller than they were taken.
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func _fit() -> void:
	var wide := PITCH * party.members.size() + UiStyle.KEY * 2.0
	pin(Vector2(0.0, 1.0), Vector2(UiStyle.MARGIN, -TILE.y - ABOVE - UiStyle.MARGIN), Vector2(wide, TILE.y))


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
	show_facts([_lit.duplicate(), shares, party.portraits.duplicate(), InputGlyph.is_gamepad])


func _draw() -> void:
	for index in range(_lit.size()):
		_draw_member(index, smoothstep(0.0, 1.0, _lit[index]))
	InputGlyph.draw(self, Vector2(PITCH * _lit.size() + UiStyle.UNIT, (TILE.y - UiStyle.KEY) * 0.5), Party.ACTION)


func _draw_member(index: int, lit: float) -> void:
	var box := Rect2(Vector2(index * PITCH, 0.0), TILE)
	UiStyle.slab(self, box.grow(2.0 + lit), Color(UiStyle.INK, 0.8).lerp(UiStyle.LIME, lit))
	UiStyle.slab(self, box, UiStyle.SHADE.lerp(UiStyle.PAPER, 0.35))
	var tone := Color(0.6, 0.6, 0.66).lerp(Color.WHITE, lit)
	var portrait := party.portraits[index]
	if portrait != null:
		draw_portrait(self, portrait, box, tone)
	else:
		var letter := String(party.members[index].id).left(1).to_upper()
		UiStyle.write(self, box.get_center() + Vector2(-UiStyle.text_width(letter, UiStyle.LEAD) * 0.5, 10.0), letter, UiStyle.LEAD, UiStyle.PAPER)
	var share := party.health_of(index)
	# The bar below is already hers who is in play.
	if share < 1.0 and index != party.active:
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
