class_name AttackData
extends Resource
## One melee attack: a section of an animation, when its blade cuts, and what a cut does.
## Times are frames at 60 per second, as listed in the clip notes.

const FRAME_RATE := 60.0

@export var clip: StringName
@export var start_frame: float = 0.0
@export var end_frame: float = 60.0
## The next attack in the chain may take over from here on.
@export var chain_frame: float = 30.0
@export_range(0.1, 3.0, 0.05) var speed: float = 1.0
## Pairs of frames between which the blade cuts. Each pair can hit a target once.
@export var cuts: PackedVector2Array
## One value per cut.
@export var damage: PackedFloat32Array
@export var daze: PackedFloat32Array
## 1 flinches a target, 2 also interrupts its attack.
@export_range(0, 2) var impact: int = 1
@export var knockback: float = 1.0
@export_range(0.0, 0.5, 0.01) var hit_stop: float = 0.05
## The view shakes by the square of this when the blow lands: 0.3 is barely felt.
@export_range(0.0, 1.0, 0.05) var shake: float = 0.2
## The wind-up frame that holds while the button is held; negative cannot charge.
@export var charge_frame: float = -1.0
## The bone that strikes instead of a weapon: a hand or a foot.
@export var limb: StringName
## Extra distance the attack may cover to reach its target.
@export_range(0.0, 6.0, 0.1) var reach_assist: float = 1.5
## How grand the blow looks: 0 only the blade's trail, 1 a crescent, 2 the greatest one.
@export_range(0, 2) var power: int = 0
## The frame inside a cut when the blade shakes the ground; negative never does.
@export var slam_frame: float = -1.0
## Everyone this near to that point is struck as if by the blade.
@export_range(0.0, 8.0, 0.1) var slam_radius: float = 0.0
## A falling attack waits at this frame until the feet touch the ground.
@export var fall_frame: float = -1.0
## Shows the way back to the guard when no other blow follows; it starts in the pose of end_frame.
@export var rest_clip: StringName
## The clip itself runs at the target, so its path is made shorter or longer to end in front of it.
@export var lunges: bool = false


func cut_index_at(frame: float) -> int:
	for index in range(cuts.size()):
		if frame >= cuts[index].x and frame <= cuts[index].y:
			return index
	return -1


func is_valid() -> bool:
	if clip.is_empty() or cuts.is_empty() or end_frame <= start_frame or speed <= 0.0:
		return false
	if damage.size() != cuts.size() or daze.size() != cuts.size():
		return false
	var last := start_frame
	for cut in cuts:
		if cut.x < last or cut.y <= cut.x:
			return false
		last = cut.y
	var charge_fits := charge_frame < cuts[0].x and (charge_frame < 0.0 or charge_frame > start_frame)
	if slam_frame >= 0.0 and cut_index_at(slam_frame) < 0:
		return false
	if fall_frame >= 0.0 and (fall_frame <= start_frame or fall_frame >= cuts[0].x):
		return false
	return chain_frame >= last and chain_frame <= end_frame and charge_fits
