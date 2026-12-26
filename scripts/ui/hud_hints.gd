class_name HudHints
extends HudPart
## What the player could do here, with the right button, in the lower left corner. A hint that
## teaches goes away for good once its action has been used a few times.

const ROW := 40.0
const MOST := 4
const EXTENT := Vector2(336.0, ROW * MOST)
const USES_TO_LEARN := 2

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
	pin(Vector2(0.0, 1.0), Vector2(UiStyle.MARGIN, -EXTENT.y - UiStyle.MARGIN), EXTENT)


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
	return found.filter(func(id: StringName) -> bool: return _uses.get(id, 0) < USES_TO_LEARN)


func update(delta: float, wanted: float, is_enemy_near: bool) -> void:
	var now := wanted_hints(is_enemy_near)
	for id in now:
		var actions: Array = HINTS[id][1]
		if actions.any(func(action: StringName) -> bool: return Input.is_action_just_pressed(action)):
			_uses[id] = _uses.get(id, 0) + 1
	if not now.is_empty():
		_shown = now
	refresh(delta, wanted if not now.is_empty() else 0.0, [_shown.duplicate(), InputGlyph.is_gamepad])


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
