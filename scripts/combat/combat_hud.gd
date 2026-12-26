class_name CombatHud
extends CanvasLayer
## The interface in the world. What lasts stands in four groups, one in each corner, and this
## script holds the only rule for when each of them is seen; docs/interface.md has it as a
## table. The parts in scripts/ui draw themselves.

## Every blow, shot, and enemy nearby keeps the fight on the screen this much longer.
const FIGHT_TIME := 6.0
const CHANGE_TIME := 2.5
const ENEMY_NEAR := 16.0
## The way and the player's own corner go after this much standing still.
const REST_TIME := 5.0
## The weapon stays this long after its charge has changed.
const CHARGE_TIME := 3.0
const SLOW_TINT := 0.14

signal hint_learned(id: StringName)

@export var combat_path: NodePath = ^"../Combat"
@export var party_path: NodePath = ^"../Party"

## The player's settings: parts may leave when they are not needed, and hints may teach.
var does_fade: bool = true
var has_hints: bool = true

var _vitals := HudVitals.new()
var _skills := HudSkills.new()
var _weapons := HudWeapons.new()
var _rack := HudRack.new()
var _targets := HudTargets.new()
var _leader := HudLeader.new()
var _combo := HudCombo.new()
var _party := HudParty.new()
var _notice := HudNotice.new()
var _compass := HudCompass.new()
var _minimap := HudMinimap.new()
var _guide := HudGuide.new()
var _quest := HudQuest.new()
var _quest_guide := HudQuestGuide.new()
var _talk_guide := HudQuestGuide.new()
var _hints := HudHints.new()
var _banner := AreaBanner.new()
var _quest_banner := QuestBanner.new()
var _way := HudGroup.new(Vector2.ZERO, [_compass, _minimap, _quest])
var _self := HudGroup.new(Vector2(0.0, 1.0), [_party, _vitals, _hints])
var _arms := HudGroup.new(Vector2.ONE, [_weapons, _skills])
var _foe := HudGroup.new(Vector2(1.0, 0.0), [_leader])
var _tint := ColorRect.new()
var _fight_left: float = 0.0
var _change_left: float = 0.0
var _charge_left: float = 0.0
var _rest_left: float = REST_TIME
var _aside_left: float = 0.0
var _last_heading: float = 0.0

@onready var _combat: PlayerCombat = get_node(combat_path) as PlayerCombat


func _ready() -> void:
	_tint.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tint.color = Color(UiStyle.VIOLET, 0.0)
	add_child(_tint)
	for part: HudPart in parts():
		part.combat = _combat
	for piece: Control in [_talk_guide, _quest_guide, _guide, _targets, _way, _self, _arms, _foe, _rack, _combo, _notice]:
		add_child(piece)
	_party.party = get_node_or_null(party_path) as Party
	if _party.party != null:
		_party.party.switched.connect(func(_index: int) -> void: _vitals.settle())
	add_child(_banner)
	add_child(_quest_banner)
	_talk_guide.is_nearby = true
	_hints.learned.connect(hint_learned.emit)
	_combat.dodged_perfectly.connect(func() -> void: _notice.say("PERFECT DODGE", UiStyle.VIOLET_LIGHT))
	_combat.parried.connect(func() -> void: _notice.say("PARRY", UiStyle.GOLD))
	_combat.fell.connect(func() -> void:
		_notice.say("DOWN", UiStyle.RED)
		_combo.drop()
	)
	_combat.weapon_changed.connect(func(_weapon: WeaponData) -> void: _change_left = CHANGE_TIME)
	_combat.energy_changed.connect(func(_energy: float) -> void: _charge_left = CHARGE_TIME)
	_combat.damageable.damaged.connect(_on_hurt)
	_combat.strike.landed.connect(_mark_hit)
	_combat.gunplay.landed.connect(_mark_hit)
	_targets.enemy_struck.connect(func(amount: float, _was_open: bool) -> void: _combo.add(amount))
	_watch_area.call_deferred()


## Every part, in a group or free.
func parts() -> Array[HudPart]:
	return [_talk_guide, _quest_guide, _guide, _quest, _targets, _compass, _minimap, _hints, _vitals, _weapons, _rack, _skills, _party, _leader, _combo, _notice]


## A world without named areas has no tracker.
func _watch_area() -> void:
	var tracker := get_tree().get_first_node_in_group(AreaTracker.GROUP) as AreaTracker
	if tracker != null:
		tracker.entered.connect(announce)
		_compass.area = tracker.area
		_minimap.area = tracker.area
	var atlas := WorldAtlas.of(self)
	if atlas != null:
		atlas.found.connect(_on_found)
	# The effects say when a great moment begins and how long it lasts.
	var overlay := CombatEffects.of(self).overlay
	if overlay.has_signal(&"great_moment"):
		overlay.connect(&"great_moment", step_aside)
	var story := StoryDirector.of(self)
	if story != null:
		story.opened.connect(_tell_quest.bind("NEW TASK", &"map_found"))
		story.finished.connect(_tell_quest.bind("TASK DONE", &"energy_full"))


func _tell_quest(quest: StoryQuest, label: String, sound: StringName) -> void:
	_quest_banner.tell(label, DialogueBook.shared().text(quest.title()), sound)


func announce(area: String) -> void:
	_banner.announce(area)
	if visible and not area.is_empty():
		InterfaceSound.of(self).play(&"area_enter")
	_compass.area = area
	_minimap.area = area
	_rest_left = REST_TIME


## The map learned a place. Cities are announced when they are entered.
func _on_found(mark: MapMark) -> void:
	if mark.kind != &"city" and visible and not is_fighting():
		_notice.say("FOUND: " + mark.title.to_upper(), UiStyle.PAPER)
		InterfaceSound.of(self).play(&"map_found")


## Chooses between the small map and the compass strip, which would say the same twice.
func set_minimap(mode: HudMinimap.Mode) -> void:
	_minimap.mode = mode


func _on_hurt(hit: CombatHit, _amount: float) -> void:
	_fight_left = FIGHT_TIME
	_vitals.strike()
	_targets.mark_hurt(hit.source)


func _mark_hit(hit: CombatHit, result: Damageable.Result) -> void:
	_fight_left = FIGHT_TIME
	if result == Damageable.Result.LANDED:
		_targets.mark_hit(hit.is_weak_point)


func remember_hints(ids: PackedStringArray) -> void:
	_hints.remember(ids)


## Leaves the picture to a great moment. All corners go at once and come back together.
func step_aside(seconds: float) -> void:
	_aside_left = maxf(_aside_left, seconds)


func is_fighting() -> bool:
	return _fight_left > 0.0


func _process(delta: float) -> void:
	if not visible:
		return
	var is_armed := _combat.weapon != null
	var is_enemy_near := _targets.enemy_within(ENEMY_NEAR) != null
	if is_armed and (is_enemy_near or _combat.action == PlayerCombat.Action.STRIKING or _combat.gunplay.is_raised()):
		_fight_left = FIGHT_TIME
	_fight_left = maxf(_fight_left - delta, 0.0)
	_change_left = maxf(_change_left - delta, 0.0)
	_charge_left = maxf(_charge_left - delta, 0.0)
	# An ultimate may have several great moments: the corners come back once, after the last.
	if not _combat.is_in_ultimate():
		_aside_left = maxf(_aside_left - delta, 0.0)
	# The targets come first, because they find the leader.
	_targets.update(delta)
	_update_groups(delta, is_armed, is_enemy_near)
	_rack.update(delta, 1.0 if _change_left > 0.0 or is_enemy_near and not is_armed else 0.0)
	_combo.update(delta, _foe.visible)
	_notice.update(delta)
	if _is_aside():
		_rack.hide_now()
		_combo.hide_now()
		_targets.visible = false
		_notice.visible = false
	_make_room_for_scope()
	var tint := 1.0 if CombatClock.enemy_scale() < 1.0 else 0.0
	_tint.color.a = move_toward(_tint.color.a, tint * SLOW_TINT, delta * 0.7)
	_tint.visible = _tint.color.a > 0.0


func _is_aside() -> bool:
	return _aside_left > 0.0


## Who is seen when. Parts of one group never decide for themselves.
func _update_groups(delta: float, is_armed: bool, is_enemy_near: bool) -> void:
	var heading := _watch_movement(delta)
	var is_scoped: bool = _combat.camera_rig.scope_blend() > 0.0
	var is_busy := is_fighting() or not does_fade
	var is_watched := is_busy or _rest_left > 0.0
	var life := _combat.damageable
	var is_teaching := _hints.update(delta, has_hints and not is_scoped, is_enemy_near)
	var is_aside := _is_aside()
	_way.update(delta, is_watched or _quest.has_news(), is_aside)
	_self.update(delta, is_watched or is_teaching or life.health < life.maximum_health, is_aside)
	var is_weapon_changing := _change_left > 0.0 or _charge_left > 0.0 or _weapons.is_running_low() or _combat.gunplay.is_reloading()
	_arms.update(delta, is_armed and (is_busy or is_weapon_changing), is_aside)
	_foe.update(delta, _targets.leader != null, is_aside)
	_minimap.update(delta, heading)
	_quest.update(delta, _minimap.is_off(), not is_fighting())
	if _minimap.is_off():
		_compass.goal = _guide._goal if _guide._goal != null else _quest_guide._goal
		_compass.update(heading, _combat.body.global_position)
	else:
		_compass.hide_now()
	_vitals.update(delta)
	_party.update(delta)
	# Put away, the last weapon stays in the picture until the group is gone.
	if is_armed:
		_weapons.update(delta)
		_skills.update()
	_leader.update(_targets.leader, _targets.late_of(_targets.leader) if _targets.leader != null else 0.0)
	_guide.update(delta, 1.0)
	_quest_guide.update(delta, 0.0 if is_fighting() else 1.0)
	_talk_guide.update(delta, 0.0 if is_fighting() or _talk_guide._goal == _quest_guide._goal else 1.0)


## A scope fills the picture with its own marks; the player's health and weapon stay beside it.
func _make_room_for_scope() -> void:
	var is_scoped: bool = _combat.camera_rig.scope_blend() > 0.0
	_targets.is_scoped = is_scoped
	if is_scoped:
		_way.hide_now()
		for part: HudPart in [_rack, _guide, _quest_guide, _talk_guide, _hints]:
			part.hide_now()


## Walking or looking around starts the rest anew. Returns where the view looks.
func _watch_movement(delta: float) -> float:
	var camera := get_viewport().get_camera_3d()
	var heading := HudCompass.heading_of(-camera.global_basis.z) if camera != null else _last_heading
	var pace := Vector2(_combat.body.velocity.x, _combat.body.velocity.z).length()
	_rest_left = maxf(_rest_left - delta, 0.0)
	if absf(wrapf(heading - _last_heading, -180.0, 180.0)) > 0.3 or pace > 0.5:
		_rest_left = REST_TIME
	_last_heading = heading
	return heading
