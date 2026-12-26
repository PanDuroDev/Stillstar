class_name HudHints
extends HudPart
## What the player could do here, with the right button, above the characters. A hint that
## teaches goes away for good once its action has been used a few times.

const ROW := 36.0
const MOST := 3
## Between enemies there is little time to read.
const MOST_IN_FIGHT := 2
const EXTENT := Vector2(336.0, ROW * MOST)
const ABOVE := HudParty.ABOVE + HudParty.TILE.y + UiStyle.UNIT * 2.0
const USES_TO_LEARN := 2

## An action was used often enough; its hint does not come again.
signal learned(id: StringName)

## Each hint: its name, what it says, and its actions.
const HINTS: Dictionary[StringName, Array] = {
	&"move": ["Walk", [&"move_forward", &"move_left", &"move_backward", &"move_right"]],
	&"dodge": ["Dodge, hold to run", [&"sprint"]],
	&"jump": ["Jump", [&"jump"]],
	&"dive": ["Hold to dive", [&"crouch"]],
	&"draw": ["Draw a weapon", [&"weapon_1", &"next_weapon"]],
	&"lock": ["Lock on", [&"lock_on"]],
	&"attack": ["Attack", [&"primary_action"]],
	&"heavy": ["Hold for a heavy blow", [&"secondary_action"]],
	&"guard": ["Hold to guard", [&"guard"]],
	&"aim": ["Hold to aim", [&"secondary_action"]],
	&"reload": ["Reload", [&"reload"]],
}

var _uses: Dictionary[StringName, int] = {}
var _shown: Array[StringName] = []


func _init() -> void:
	super()
	pin(Vector2(0.0, 1.0), Vector2(UiStyle.MARGIN, -EXTENT.y - ABOVE - UiStyle.MARGIN), EXTENT)


## `is_enemy_near` and `can_lock` come from the interface, which already knows the enemies.
func wanted_hints(is_enemy_near: bool) -> Array[StringName]:
	var found: Array[StringName] = []
	var weapon := combat.weapon
	if combat.body.is_swimming():
		found.append(&"dive")
	elif weapon == null:
		if is_enemy_near:
			found.append(&"draw")
		else:
			found.append_array([&"move", &"dodge", &"jump"] as Array[StringName])
	else:
		if weapon.is_gun() and combat.gunplay.rounds() == 0 and not combat.gunplay.is_reloading():
			return [&"reload"]
		if is_enemy_near:
			found.append(&"attack")
			found.append(&"aim" if weapon.is_gun() else &"heavy")
			if not weapon.guard_clip.is_empty():
				found.append(&"guard")
			if combat.lock_target == null:
				found.append(&"lock")
	found = found.filter(func(id: StringName) -> bool: return _uses.get(id, 0) < USES_TO_LEARN)
	return found.slice(0, MOST_IN_FIGHT if is_enemy_near else MOST)


## The hints that were learned in earlier games; all others start anew.
func remember(ids: PackedStringArray) -> void:
	_uses.clear()
	for id in ids:
		_uses[StringName(id)] = USES_TO_LEARN


## True while there is something to teach.
func update(delta: float, is_allowed: bool, is_enemy_near: bool) -> bool:
	var now := wanted_hints(is_enemy_near) if is_allowed else ([] as Array[StringName])
	for id in now:
		var actions: Array = HINTS[id][1]
		if actions.any(func(action: StringName) -> bool: return Input.is_action_just_pressed(action)):
			_uses[id] = _uses.get(id, 0) + 1
			if _uses[id] == USES_TO_LEARN:
				learned.emit(id)
	if not now.is_empty():
		_shown = now
	refresh(delta, 0.0 if now.is_empty() else 1.0, [_shown.duplicate(), InputGlyph.is_gamepad])
	return not now.is_empty()


func _draw() -> void:
	for index in range(mini(_shown.size(), MOST)):
		var hint: Array = HINTS[_shown[index]]
		var y := EXTENT.y - ROW * (mini(_shown.size(), MOST) - index) + ROW - UiStyle.KEY
		var actions: Array = hint[1]
		# On a keyboard one key draws a weapon; the gamepad goes through them.
		if _shown[index] == &"draw":
			actions = [&"next_weapon"] if InputGlyph.is_gamepad else [&"weapon_1"]
		var wide := InputGlyph.draw_row(self, Vector2(0.0, y), actions)
		UiStyle.write(self, Vector2(wide + 12.0, UiStyle.baseline(y, UiStyle.KEY, UiStyle.TEXT)), hint[0], UiStyle.TEXT, UiStyle.PAPER, UiStyle.RIM, UiStyle.plain())
