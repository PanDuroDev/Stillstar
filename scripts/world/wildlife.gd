class_name Wildlife
extends Node3D
## Keeps animals around the player, each kind where it belongs: fish and ducks in the water,
## birds on open ground and the beach, pets in the meadow, and stray cats in the cities.
## They appear out of sight and leave when the player is far, so their number never grows.

## Every sound an animal could make goes through here. Species, then one of: call, greet, happy,
## alarm, take_off, splash; and the place.
signal sounded(species: StringName, sound: StringName, place: Vector3)

const GROUP := &"wildlife"
const MODELS := "res://assets/animals"
const PLAN_INTERVAL := 0.35
const MOST_SCHOOLS := 4
const MOST_FLOCKS := 3
## Gulls have places of their own, or songbirds inland would keep them from the beach.
const MOST_GULLS := 1
const MOST_RAFTS := 2
const MOST_PETS := 5
## Where animals of each sort appear, and how far away they are let go, in metres.
const SCHOOL_RING := Vector2(7.0, 34.0)
const FLOCK_RING := Vector2(11.0, 40.0)
const RAFT_RING := Vector2(14.0, 60.0)
const PET_RING := Vector2(7.0, 28.0)
const SCHOOL_END := 60.0
## Beyond this their calls are too faint to hear, and other birds may take their place.
const FLOCK_END := 80.0
const RAFT_END := 95.0
const PET_END := 70.0
## Nearer than this, an animal only appears behind the camera's back.
const UNSEEN := 32.0
## The pets of the starting meadow live this near the place where the game begins.
const START_RADIUS := 95.0
const GULL_TRIES := 6
const COAST_HEIGHT := 9.0
## Birds do not live on the high mountains.
const HIGHEST_HOME := 70.0
const BLADE_ALARM := 22.0
const SHOT_ALARM := 48.0
const ALARM_TIME := 2.5

## The recording for each moment of each animal. What is not listed is silent.
const VOICES: Dictionary[StringName, Dictionary] = {
	&"cat": {&"call": &"cat_meow", &"greet": &"cat_greet", &"happy": &"cat_purr", &"alarm": &"cat_alarm"},
	&"dog": {&"call": &"dog_bark", &"greet": &"dog_bark", &"happy": &"dog_happy", &"alarm": &"dog_alarm"},
	&"duck": {&"call": &"duck_quack", &"take_off": &"wing_flutter", &"splash": &"small_splash"},
	&"sparrow": {&"call": &"bird_chirp", &"take_off": &"wing_flutter"},
	&"bluebird": {&"call": &"bird_song", &"take_off": &"wing_flutter"},
	&"dove": {&"call": &"dove_coo", &"take_off": &"wing_flutter"},
	&"gull": {&"call": &"gull_cry", &"take_off": &"wing_flutter"},
	&"koi": {&"splash": &"small_splash"}, &"darter": {&"splash": &"small_splash"},
	&"discus": {&"splash": &"small_splash"},
}
## A whole raft or school that flees is heard once.
const VOICE_GAP_MSEC := 300

static var _models: Dictionary[String, Resource] = {}

## The player, as animals sense it: feet, speed, and how much its movement frightens.
var threat := Vector3(0, -1000, 0)
var threat_speed: float = 0.0
var threat_loudness: float = 1.0
var eye := Vector3.ZERO
var alarm_place := Vector3.ZERO
var random := RandomNumberGenerator.new()
## Tests set a place for the player here.
var player: Node3D

var schools: Array[FishSchool] = []
var flocks: Array[BirdFlock] = []
var rafts: Array[DuckRaft] = []
var pets: Array[Pet] = []

@export var spawn_point_path: NodePath

## Sounds that are playing: the player, its stream, the animal, and where its mouth is.
var _speaking: Array[Array] = []
var _alarm_left: float = 0.0
var _alarm_reach: float = 0.0
var _until_plan: float = 0.6
var _turn: int = 0
var _combat: PlayerCombat
var _last_voice: Dictionary[StringName, int] = {}
var _last_threat := Vector3.INF
## The first animals may appear in view, while the world itself is still appearing.
var _first_looks: int = 24


static func mesh_of(species: StringName) -> Mesh:
	return _model("%s/%s.res" % [MODELS, species]) as Mesh


static func pet_model(species: StringName) -> PackedScene:
	return _model("%s/%s.tscn" % [MODELS, species]) as PackedScene


static func _model(path: String) -> Resource:
	if not _models.has(path):
		_models[path] = load(path)
	return _models[path]


func _ready() -> void:
	add_to_group(GROUP)
	random.randomize()
	_open_sounds.call_deferred()
	# Animals react to where the player is now, so they move after it.
	process_priority = 5


## The first sound of the world sets all of them up, which would hold the picture as a flock
## takes off.
func _open_sounds() -> void:
	if is_inside_tree():
		CombatEffects.of(self)


func _exit_tree() -> void:
	# A static cache would hold the models past the end of the game.
	_models.clear()


func _process(delta: float) -> void:
	_sense(delta)
	_carry_voices()
	_until_plan -= delta
	if _until_plan > 0.0 or player == null:
		return
	_until_plan = PLAN_INTERVAL if _first_looks <= 0 else 0.05
	_first_looks -= 1
	_let_go()
	# One sort of animal per turn spreads the search over frames.
	_turn = (_turn + 1) % 4
	match _turn:
		0:
			if schools.size() < MOST_SCHOOLS:
				_add_school()
		1:
			if flocks.size() < MOST_FLOCKS + MOST_GULLS:
				_add_flock()
		2:
			if rafts.size() < MOST_RAFTS:
				_add_raft()
		3:
			if pets.size() < MOST_PETS:
				_add_pet()


func _sense(delta: float) -> void:
	if not is_instance_valid(player):
		player = get_tree().get_first_node_in_group(&"player") as Node3D
		if player == null:
			return
		_listen_to(player)
	threat = player.global_position
	if _last_threat.is_finite() and delta > 0.0:
		threat_speed = lerpf(threat_speed, minf(threat.distance_to(_last_threat) / delta, 30.0), 1.0 - exp(-delta * 6.0))
	_last_threat = threat
	var is_low := player is PlayerController and (player as PlayerController).is_crouching()
	threat_loudness = 0.55 if is_low else lerpf(0.8, 1.6, clampf(threat_speed / 7.0, 0.0, 1.0))
	var camera := get_viewport().get_camera_3d()
	eye = camera.global_position if camera != null else threat
	_alarm_left -= delta


func _listen_to(body: Node3D) -> void:
	_combat = body.get_node_or_null(^"Combat") as PlayerCombat
	if _combat == null:
		return
	_combat.strike.cut_began.connect(func(_cut: int) -> void: raise_alarm(threat, BLADE_ALARM))
	_combat.strike.slammed.connect(func(place: Vector3, _power: float) -> void: raise_alarm(place, SHOT_ALARM))
	_combat.gunplay.fired.connect(func(from: Vector3, _to: Vector3) -> void: raise_alarm(from, SHOT_ALARM))
	_combat.damageable.damaged.connect(func(_hit: CombatHit, _amount: float) -> void: raise_alarm(threat, BLADE_ALARM))


## Tells every animal within reach to run from a place.
func raise_alarm(place: Vector3, reach: float) -> void:
	alarm_place = place
	_alarm_reach = maxf(reach, _alarm_reach if _alarm_left > 0.0 else 0.0)
	_alarm_left = ALARM_TIME


func is_alarmed_at(place: Vector3) -> bool:
	return _alarm_left > 0.0 and place.distance_to(alarm_place) < _alarm_reach


func animal_count() -> int:
	var total := pets.size()
	for group: WildlifeSwarm in schools + flocks + rafts:
		total += group.count()
	return total


## Removes a group whose place turned out not to suit it.
func give_up(group: WildlifeSwarm) -> void:
	if group is FishSchool:
		schools.erase(group)
	elif group is BirdFlock:
		flocks.erase(group)
	elif group is DuckRaft:
		rafts.erase(group)
	group.queue_free()


func clear() -> void:
	for group: WildlifeSwarm in schools + flocks + rafts:
		group.queue_free()
	for pet in pets:
		pet.queue_free()
	schools.clear()
	flocks.clear()
	rafts.clear()
	pets.clear()


func _let_go() -> void:
	for school: FishSchool in schools.duplicate():
		if school.center().distance_to(threat) > SCHOOL_END:
			give_up(school)
	for flock: BirdFlock in flocks.duplicate():
		if flock.center().distance_to(threat) > FLOCK_END:
			give_up(flock)
	for raft: DuckRaft in rafts.duplicate():
		if raft.center().distance_to(threat) > RAFT_END:
			give_up(raft)
	for pet: Pet in pets.duplicate():
		if pet.global_position.distance_to(threat) > PET_END:
			pets.erase(pet)
			pet.queue_free()


# --- Where animals belong -------------------------------------------------------


## Whether birds of a species live at a place.
func suits(species: StringName, place: Vector3) -> bool:
	if AreaTracker.city_at(get_tree(), place) != null:
		return false
	var terrain := GroundKind.find_terrain(get_tree())
	if terrain == null:
		return false
	place.y = Habitat.terrain_height(terrain, place)
	if is_nan(place.y) or place.y > HIGHEST_HOME:
		return false
	var ground := GroundKind.of_terrain(get_tree(), place)
	if species == &"gull":
		var climate := ClimateField.strongest(ClimateField.shares(ClimateField.sample(place)))
		return (
			ground == GroundKind.Kind.SAND and climate != ClimateField.Climate.DESERT
			and place.y - LandscapeBuilder.SEA_LEVEL < COAST_HEIGHT
		)
	return ground == GroundKind.Kind.GRASS or ground == GroundKind.Kind.SOIL


func _pick(ring: Vector2) -> Vector3:
	var turn := random.randf() * TAU
	var reach := lerpf(ring.x, ring.y, sqrt(random.randf()))
	return Vector3(threat.x + cos(turn) * reach, threat.y, threat.z + sin(turn) * reach)


func _is_seen(place: Vector3) -> bool:
	if _first_looks > 0 or eye.distance_to(place) > UNSEEN:
		return false
	var camera := get_viewport().get_camera_3d()
	return camera != null and camera.is_position_in_frustum(place + Vector3.UP * 0.3)


## Open water near the player at least this deep, at the height of its surface, or INF.
func _find_water(ring: Vector2, depth: float) -> Vector3:
	var terrain := GroundKind.find_terrain(get_tree())
	if terrain == null:
		return Vector3.INF
	for _attempt in range(5):
		var place := _pick(ring)
		var level := WaterSurface.highest_level_at(get_tree(), place)
		if is_finite(level) and level - Habitat.terrain_height(terrain, place) > depth and absf(level - threat.y) < 16.0:
			return Vector3(place.x, level, place.z)
	return Vector3.INF


func _add_school() -> void:
	var home := _find_water(SCHOOL_RING, 1.0)
	if not home.is_finite() or _is_seen(home):
		return
	for other in schools:
		if other.center().distance_to(home) < 9.0:
			return
	var is_sea := absf(home.y - LandscapeBuilder.SEA_LEVEL) < 0.5
	var species: StringName = &"darter"
	if random.randf() < 0.55:
		species = &"discus" if is_sea else &"koi"
	var school := FishSchool.new()
	add_child(school)
	schools.append(school)
	school.start(species, home, self)


## Gulls first: where there is a beach and none are on it, the search looks for sand only.
func _add_flock() -> void:
	var gulls := flocks.filter(func(flock: BirdFlock) -> bool: return flock.species == &"gull").size()
	if gulls < MOST_GULLS:
		for _attempt in range(GULL_TRIES):
			var place := _pick(FLOCK_RING)
			if suits(&"gull", place) and _settle(&"gull", place):
				return
	if flocks.size() - gulls >= MOST_FLOCKS:
		return
	var home := _pick(FLOCK_RING)
	if not suits(&"sparrow", home):
		return
	var species: StringName = [&"sparrow", &"dove", &"bluebird"][random.randi() % 3]
	# Neighbouring flocks are of different kinds.
	for other in flocks:
		if other.species == species:
			return
	_settle(species, home)


func _settle(species: StringName, home: Vector3) -> bool:
	for other in flocks:
		if other.center().distance_to(home) < 14.0:
			return false
	home.y = Habitat.terrain_height(GroundKind.find_terrain(get_tree()), home)
	if _is_seen(home):
		return false
	var flock := BirdFlock.new()
	add_child(flock)
	if not flock.start(species, home, self):
		# At once: it was never set up, so it must not run even for one frame.
		flock.free()
		return false
	flocks.append(flock)
	return true


func _add_raft() -> void:
	var home := _find_water(RAFT_RING, 0.7)
	if not home.is_finite() or _is_seen(home) or not _is_on_lake(home):
		return
	for other in rafts:
		if other.center().distance_to(home) < 18.0:
			return
	var raft := DuckRaft.new()
	add_child(raft)
	rafts.append(raft)
	raft.start(home, self)


static func _is_on_lake(place: Vector3) -> bool:
	for lake in LandscapeBuilder.LAKES:
		if Vector2(place.x - lake.x, place.z - lake.y).length() < lake.z * LandscapeBuilder.LAKE_REACH:
			return true
	return false


## The pet that is missing where the player is now, or "" when all are there.
func _missing_pet(place: Vector3) -> StringName:
	var number := {&"cat": 0, &"dog": 0, &"rabbit": 0}
	for pet in pets:
		number[pet.species] += 1
	if AreaTracker.city_at(get_tree(), place) != null:
		return &"cat" if number[&"cat"] < 2 else &""
	if not suits(&"sparrow", place):
		return &""
	var start := get_node_or_null(spawn_point_path) as Node3D
	if start != null and Vector2(place.x - start.global_position.x, place.z - start.global_position.z).length() < START_RADIUS:
		if number[&"cat"] < 2:
			return &"cat"
		if number[&"dog"] < 1:
			return &"dog"
	return &"rabbit" if number[&"rabbit"] < 2 else &""


func _add_pet() -> void:
	var place := _pick(PET_RING)
	var species := _missing_pet(place)
	if species.is_empty():
		return
	var ground := Habitat.drop_to_ground(self, place)
	if not ground.is_finite() or _is_seen(ground) or not Habitat.is_outdoors(self, ground):
		return
	# Somewhere it can walk about, not a gap between walls.
	var ways := 0
	for turn in range(4):
		var along := Vector3.FORWARD.rotated(Vector3.UP, turn * PI * 0.5)
		ways += 1 if Habitat.way(self, ground, ground + along * 2.4).size() >= 4 else 0
	if ways < 2:
		return
	var taken: Array = pets.map(func(pet: Pet) -> String: return "%s %s" % [pet.species, pet.coat])
	var coats: Array = Pet.COATS[species].filter(func(coat: String) -> bool: return not taken.has("%s %s" % [species, coat]))
	var pet := Pet.new()
	add_child(pet)
	pet.start(species, coats[random.randi() % coats.size()], ground, self)
	pets.append(pet)


## An animal is heard from where it is, and its voice goes with it while it sounds. `mouth`
## tells where that is now.
func speak(animal: Node3D, species: StringName, sound: StringName, mouth: Callable) -> void:
	var place: Vector3 = mouth.call()
	sounded.emit(species, sound, place)
	var voice: StringName = VOICES.get(species, {}).get(sound, &"")
	var now := Time.get_ticks_msec()
	if voice.is_empty() or now - _last_voice.get(voice, -VOICE_GAP_MSEC) < VOICE_GAP_MSEC:
		return
	_last_voice[voice] = now
	var speaker := CombatEffects.of(self).play_sound(voice, place)
	if speaker != null:
		_speaking.append([speaker, speaker.stream, animal, mouth])


func _carry_voices() -> void:
	for index in range(_speaking.size() - 1, -1, -1):
		var speaker: AudioStreamPlayer3D = _speaking[index][0]
		# The player may have gone on to another sound, or the animal may be gone.
		if not speaker.playing or speaker.stream != _speaking[index][1] or not is_instance_valid(_speaking[index][2]):
			_speaking.remove_at(index)
		else:
			speaker.global_position = (_speaking[index][3] as Callable).call()
