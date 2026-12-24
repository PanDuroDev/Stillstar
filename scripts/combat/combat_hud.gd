class_name CombatHud
extends CanvasLayer
## The interface in the world. It decides when each part is wanted; the parts in scripts/ui
## draw themselves. While the player only walks about, it steps back and leaves the picture.

## Every blow, shot, and enemy nearby keeps the fight on the screen this much longer.
const FIGHT_TIME := 6.0
const CHANGE_TIME := 2.5
const ENEMY_NEAR := 16.0
## The compass goes after this much standing still.
const REST_TIME := 5.0
const SLOW_TINT := 0.14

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
var _tint := ColorRect.new()
var _edges := HudEdges.new()
var _fight_left: float = 0.0
var _change_left: float = 0.0
var _rest_left: float = REST_TIME
var _last_heading: float = 0.0
## A line for developers that needs the place of the compass while it is shown.
var _weather_keys: WeatherKeys

@onready var _combat: PlayerCombat = get_node(combat_path) as PlayerCombat


func _ready() -> void:
	_tint.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tint.color = Color(UiStyle.VIOLET, 0.0)
	add_child(_tint)
	for part: HudPart in parts():
		part.combat = _combat
		add_child(part)
	_party.party = get_node_or_null(party_path) as Party
	if _party.party != null:
		_party.party.switched.connect(func(_index: int) -> void: _vitals.settle())
	add_child(_banner)
	add_child(_quest_banner)
	_talk_guide.is_nearby = true
	_combat.dodged_perfectly.connect(func() -> void: _notice.say("PERFECT DODGE", UiStyle.VIOLET_LIGHT))
	_combat.parried.connect(func() -> void: _notice.say("PARRY", UiStyle.GOLD))
	_combat.fell.connect(func() -> void:
		_notice.say("DOWN", UiStyle.RED)
		_combo.drop()
	)
	_combat.weapon_changed.connect(func(_weapon: WeaponData) -> void: _change_left = CHANGE_TIME)
	_combat.damageable.damaged.connect(_on_hurt)
	_combat.strike.landed.connect(_mark_hit)
	_combat.gunplay.landed.connect(_mark_hit)
	_targets.enemy_struck.connect(func(amount: float, _was_open: bool) -> void: _combo.add(amount))
	_watch_area.call_deferred()


## Every part, from the back to the front.
func parts() -> Array[HudPart]:
	return [_edges, _talk_guide, _quest_guide, _guide, _quest, _targets, _compass, _minimap, _hints, _vitals, _weapons, _rack, _skills, _party, _combo, _notice]


## A world without named areas has no tracker.
func _watch_area() -> void:
	for keys: WeatherKeys in get_tree().root.find_children("*", "WeatherKeys", true, false):
		_weather_keys = keys
	var tracker := get_tree().get_first_node_in_group(AreaTracker.GROUP) as AreaTracker
	if tracker != null:
		tracker.entered.connect(announce)
		_compass.area = tracker.area
		_minimap.area = tracker.area
	var atlas := WorldAtlas.of(self)
	if atlas != null:
		atlas.found.connect(_on_found)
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
	_edges.strike()
	_targets.mark_hurt(hit.source)


func _mark_hit(hit: CombatHit, result: Damageable.Result) -> void:
	_fight_left = FIGHT_TIME
	if result == Damageable.Result.LANDED:
		_targets.mark_hit(hit.is_weak_point)


func is_fighting() -> bool:
	return _fight_left > 0.0


func _process(delta: float) -> void:
	if not visible:
		return
	var life := _combat.damageable
	var is_armed := _combat.weapon != null
	var is_enemy_near := _targets.enemy_within(ENEMY_NEAR) != null
	if is_armed and (is_enemy_near or _combat.action == PlayerCombat.Action.STRIKING or _combat.gunplay.is_raised()):
		_fight_left = FIGHT_TIME
	_fight_left = maxf(_fight_left - delta, 0.0)
	_change_left = maxf(_change_left - delta, 0.0)
	var is_kept := not does_fade
	var is_busy := is_fighting() or is_kept
	var is_recent := _change_left > 0.0
	_vitals.update(delta, _as_share(is_busy or life.health < life.maximum_health))
	_skills.update(delta, _as_share((is_busy or is_recent) and is_armed))
	_weapons.update(delta, _as_share((is_busy or is_recent) and is_armed))
	_rack.update(delta, _as_share(is_recent or is_enemy_near and not is_armed))
	_targets.update(delta)
	_combo.update(delta)
	_party.update(delta)
	_notice.update(delta)
	_edges.update(delta, life.health / life.maximum_health)
	_hints.update(delta, _as_share(has_hints and not _banner.visible), is_enemy_near)
	_update_compass(delta, is_kept)
	_make_room_for_scope()
	var tint := 1.0 if CombatClock.enemy_scale() < 1.0 else 0.0
	_tint.color.a = move_toward(_tint.color.a, tint * SLOW_TINT, delta * 0.7)
	_tint.visible = _tint.color.a > 0.0


## A scope fills the picture with its own marks; only health and the rounds stay beside it.
func _make_room_for_scope() -> void:
	var is_scoped: bool = _combat.camera_rig.scope_blend() > 0.0
	_targets.is_scoped = is_scoped
	if is_scoped:
		for part: HudPart in [_rack, _skills, _party, _compass, _minimap, _guide, _quest, _quest_guide, _talk_guide, _hints]:
			part.hide_now()


func _update_compass(delta: float, is_kept: bool) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var heading := HudCompass.heading_of(-camera.global_basis.z)
	var pace := Vector2(_combat.body.velocity.x, _combat.body.velocity.z).length()
	if absf(wrapf(heading - _last_heading, -180.0, 180.0)) > 0.3 or pace > 0.5:
		_rest_left = REST_TIME
	_last_heading = heading
	_rest_left = maxf(_rest_left - delta, 0.0)
	var is_watched := _rest_left > 0.0 or is_kept
	_minimap.update(delta, _as_share(is_watched or is_fighting()), heading)
	_guide.update(delta, 1.0)
	_quest_guide.update(delta, _as_share(not is_fighting()))
	_talk_guide.update(delta, _as_share(not is_fighting() and _talk_guide._goal != _quest_guide._goal))
	_quest.update(delta, _as_share(is_watched and not is_fighting()), _minimap.is_off())
	_compass.goal = _guide._goal if _guide._goal != null else _quest_guide._goal
	var is_wanted: bool = is_watched and _minimap.is_off() and not is_fighting() and not _banner.visible
	is_wanted = is_wanted and (_weather_keys == null or not _weather_keys.visible)
	_compass.update(delta, _as_share(is_wanted), heading, _combat.body.global_position)


static func _as_share(is_wanted: bool) -> float:
	return 1.0 if is_wanted else 0.0
