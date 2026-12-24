class_name DialogueFacts
## What is true now, as a dictionary, and whether conditions agree with it. Every condition is
## one key of `when` in a talk, a step, or a remark:
##   player: who is in play          area: meadow, snow, desert, coast, city
##   place: a name given by a DialogueSpot      hours: [from, to], also over midnight
##   weather, season: names          times: first, again
##   heard: talks of this session    fallen: enemies beaten in this session
##   enemy: whom a remark is about   health_below: share from 0 to 1
##   armed: true or false
## A list means any of its names, except for heard and fallen, which want all of them.

const AREAS: Dictionary[String, StringName] = {
	"Meadow": &"meadow", "Snowfields": &"snow", "Desert": &"desert", "Coast": &"coast",
}
const CITY := &"city"
const SEASONS: Array[StringName] = [&"spring", &"summer", &"autumn", &"winter"]
const TIMES: Array[StringName] = [&"first", &"again"]
## Keys whose value is one name or a list of names.
const NAMES: Array[StringName] = [&"player", &"area", &"place", &"weather", &"season", &"times", &"heard", &"fallen", &"enemy"]
const KEYS: Array[StringName] = [
	&"player", &"area", &"place", &"hours", &"weather", &"season", &"times", &"heard", &"fallen", &"enemy", &"health_below", &"armed",
]


## From the kind of an area, as AreaTracker.kind gives it; its name may be anything.
static func area_kind(area: String) -> StringName:
	return &"" if area.is_empty() else AREAS.get(area, CITY)


static func fits(when: Dictionary, facts: Dictionary) -> bool:
	for key: String in when:
		if not _agrees(StringName(key), when[key], facts):
			return false
	return true


## The more a talk or a remark asks for, the better it suits the moment when all of it holds.
static func weight(when: Dictionary) -> int:
	return when.size()


static func names_in(value: Variant) -> Array[StringName]:
	var found: Array[StringName] = []
	for name: Variant in value if value is Array else [value]:
		found.append(StringName(str(name)))
	return found


static func _agrees(key: StringName, wanted: Variant, facts: Dictionary) -> bool:
	match key:
		&"hours":
			var hour: float = facts.get(key, 12.0)
			var from: float = wanted[0]
			var to: float = wanted[1]
			return hour >= from and hour < to if from <= to else hour >= from or hour < to
		&"health_below":
			return facts.get(&"health", 1.0) < float(wanted)
		&"armed":
			return facts.get(key, false) == wanted
		&"heard", &"fallen":
			var had: Array = facts.get(key, [])
			return names_in(wanted).all(func(name: StringName) -> bool: return name in had)
	return facts.get(key, &"") in names_in(wanted)


## Reads the world around the player. What a scene lacks is left out, and conditions on it fail.
static func gather(player: PlayerController) -> Dictionary:
	var facts := {}
	var party := player.get_node_or_null(^"Party") as Party
	if party != null and not party.members.is_empty():
		facts[&"player"] = party.members[party.active].id
	var combat := player.get_node_or_null(^"Combat") as PlayerCombat
	if combat != null:
		facts[&"armed"] = combat.weapon != null
		facts[&"health"] = combat.damageable.health / combat.damageable.maximum_health
	var tree := player.get_tree()
	var tracker := tree.get_first_node_in_group(AreaTracker.GROUP) as AreaTracker
	if tracker != null:
		facts[&"area"] = area_kind(tracker.kind)
	var clock := DayClock.of(player)
	if clock != null:
		facts[&"hours"] = clock.hour
		facts[&"season"] = SEASONS[clock.season()]
	var weather := weather_of(player)
	if weather != null:
		facts[&"weather"] = weather.spell_here()
	return facts


static func weather_of(node: Node) -> BiomeWeather:
	var scene := node.get_tree().current_scene
	return scene.get_node_or_null(^"BiomeWeather") as BiomeWeather if scene != null else null
