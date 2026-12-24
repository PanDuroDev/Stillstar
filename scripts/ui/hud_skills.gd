class_name HudSkills
extends HudPart
## What the hands can do now, in the lower right corner. Size is weight: the ultimate leads,
## then the two attacks, then dodging and reloading. A clear picture on a white foot can be
## used; one that is struck out cannot, and what refills rises in its tile.

const GREAT := Vector2(138.0, 112.0)
const ATTACK := Vector2(94.0, 78.0)
const HELPER := Vector2(76.0, 62.0)
const GAP := 6.0
const HINT := 30.0
const HINT_GAP := 8.0
const EXTENT := Vector2(430.0, GREAT.y + HINT_GAP + HINT)

var _lit: Dictionary[StringName, float] = {}


func _init() -> void:
	super()
	pin(Vector2.ONE, Vector2(-EXTENT.x - 40.0, -EXTENT.y - 28.0), EXTENT)


## The skills of the weapon in hand, from the corner inwards: picture, action, and size.
func skills() -> Array[Array]:
	var weapon := combat.weapon
	if weapon == null:
		return [[&"dodge", &"sprint", HELPER]]
	if weapon.is_gun():
		return [
			[&"ultimate", &"ultimate", GREAT], [&"aim", &"secondary_action", ATTACK],
			[&"fire", &"primary_action", ATTACK], [&"dodge", &"sprint", HELPER], [&"reload", &"reload", HELPER],
		]
	return [
		[&"ultimate", &"ultimate", GREAT], [&"heavy", &"secondary_action", ATTACK],
		[&"light", &"primary_action", ATTACK], [&"dodge", &"sprint", HELPER],
	]


func update(delta: float, wanted: float) -> void:
	for skill in skills():
		var id: StringName = skill[0]
		var goal := 1.0 if _is_used(id) else 0.0
		_lit[id] = move_toward(_lit.get(id, 0.0), goal, delta * (20.0 if goal > 0.0 else 6.0))
	var gun := combat.gunplay
	var pulse := roundi(fposmod(Time.get_ticks_msec() * 0.001, 1.2) * 20.0) if _is_ultimate_ready() else -1
	refresh(delta, wanted, [
		combat.weapon, _lit.values(), roundi(combat.energy), combat.dodges_left(), roundi(combat.dodge_rest_share() * 40.0), pulse,
		roundi(combat.strike.charge * 40.0), roundi(gun.reload_share() * 60.0), gun.rounds(), InputGlyph.is_gamepad,
	])


func _is_used(id: StringName) -> bool:
	var strike := combat.strike
	var is_striking := combat.action == PlayerCombat.Action.STRIKING and strike.attack != null
	match id:
		&"light":
			return is_striking and strike.attack.impact < 2
		&"heavy":
			return is_striking and combat.weapon != null and strike.attack in [combat.weapon.heavy, combat.weapon.plunge]
		&"fire":
			return combat.gunplay.is_shooting()
		&"aim":
			return combat.gunplay.is_aiming
		&"dodge":
			return combat.action == PlayerCombat.Action.DODGING
		&"reload":
			return combat.gunplay.is_reloading()
	return false


func _is_ultimate_ready() -> bool:
	return combat.weapon != null and combat.energy >= PlayerCombat.MAXIMUM_ENERGY


## All tiles stand on one line, and the gaps between their feet are even.
func _draw() -> void:
	var foot := GREAT.y
	var right := EXTENT.x - GREAT.y * UiStyle.SLANT
	for skill in skills():
		var id: StringName = skill[0]
		var extent: Vector2 = skill[2]
		var wide := extent.x - extent.y * UiStyle.SLANT
		var box := Rect2(Vector2(right - wide, foot - extent.y), extent)
		if id == &"ultimate":
			_draw_ultimate(box)
		else:
			_draw_tile(id, box)
		var hint := InputGlyph.draw(null, Vector2.ZERO, skill[1], HINT)
		InputGlyph.draw(self, Vector2(right - wide * 0.5 - hint * 0.5, foot + HINT_GAP), skill[1], HINT)
		right -= wide + GAP


func _draw_tile(id: StringName, box: Rect2) -> void:
	var lit: float = _lit.get(id, 0.0)
	var is_ready := true
	var share := 0.0
	var tone := UiStyle.PAPER
	match id:
		&"dodge":
			is_ready = combat.dodges_left() > 0
			share = 1.0 - combat.dodge_rest_share() if not is_ready else 0.0
		&"heavy":
			share = combat.strike.charge
		&"reload":
			is_ready = combat.gunplay.rounds() < combat.weapon.magazine_size
			share = combat.gunplay.reload_share()
		&"fire":
			is_ready = combat.gunplay.rounds() > 0
			tone = UiStyle.PAPER if is_ready else UiStyle.RED
	UiStyle.slab(self, box, UiStyle.SHADE.lerp(UiStyle.PAPER, lit * 0.9))
	if share > 0.0:
		_rise(box, share, Color(UiStyle.LIME, 0.75) if id == &"heavy" else Color(UiStyle.GRAY, 0.75))
	var ink := tone.lerp(UiStyle.INK, lit)
	var is_dim := not is_ready and lit < 0.5
	HudIcon.draw(self, id, box.get_center(), box.size.y * 0.33, Color(ink, 0.45 if is_dim else 1.0))
	if is_dim:
		# The cut again: a picture struck through is not to be had now.
		var half := Vector2(box.size.y * 0.36, -box.size.y * 0.26)
		draw_line(box.get_center() - half, box.get_center() + half, UiStyle.INK, 7.0, true)
		draw_line(box.get_center() - half, box.get_center() + half, tone, 2.5, true)
	if id == &"dodge":
		_draw_charges(box)
	elif is_ready:
		_line_foot(box, UiStyle.PAPER)


## Marks what can be used, along the foot of its tile.
func _line_foot(box: Rect2, color: Color) -> void:
	var wide := box.size.x - (box.size.y - 5.0) * UiStyle.SLANT
	UiStyle.slab(self, Rect2(box.position.x, box.end.y - 5.0, wide, 5.0), color)


func _draw_charges(box: Rect2) -> void:
	var count := PlayerCombat.DODGES_IN_A_ROW
	var wide := (box.size.x - (box.size.y - 5.0) * UiStyle.SLANT - (count - 1) * 4.0) / count
	for index in range(count):
		var charge := Rect2(box.position.x + index * (wide + 4.0), box.end.y - 5.0, wide, 5.0)
		UiStyle.slab(self, charge, UiStyle.PAPER if index < combat.dodges_left() else Color(UiStyle.PAPER, 0.25))


## Fills a tile from its foot, along the leaning sides.
func _rise(box: Rect2, share: float, color: Color) -> void:
	var high := box.size.y * clampf(share, 0.0, 1.0)
	if high > 1.0:
		UiStyle.slab(self, Rect2(box.position.x, box.end.y - high, box.size.x - (box.size.y - high) * UiStyle.SLANT, high), color)


func _draw_ultimate(box: Rect2) -> void:
	var share := combat.energy / PlayerCombat.MAXIMUM_ENERGY
	var is_ready := _is_ultimate_ready()
	if is_ready:
		var pulse := fposmod(Time.get_ticks_msec() * 0.001, 1.2) / 1.2
		UiStyle.outline(self, box.grow(3.0 + pulse * 7.0), Color(UiStyle.LIME, 1.0 - pulse), 3.0)
	UiStyle.slab(self, box, UiStyle.LIME if is_ready else UiStyle.SHADE)
	if is_ready:
		HudIcon.draw(self, &"ultimate", box.get_center(), box.size.y * 0.4, UiStyle.INK)
		return
	_rise(box, share, UiStyle.VIOLET)
	HudIcon.draw(self, &"ultimate", box.get_center() - Vector2(-4.0, 14.0), box.size.y * 0.29, Color(UiStyle.PAPER, 0.55))
	# Until it is ready, the number says how far away it is.
	var count := "%d%%" % floori(share * 100.0)
	UiStyle.write(self, Vector2(box.get_center().x - 10.0 - UiStyle.text_width(count, 26) * 0.5, box.end.y - 13.0), count, 26, UiStyle.PAPER)
