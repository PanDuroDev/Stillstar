class_name CombatHit
extends RefCounted
## What one blow carries to whoever it lands on.

var damage: float = 0.0
var daze: float = 0.0
var impact: int = 1
var hit_stop: float = 0.0
var knockback: Vector3
var point: Vector3
## The way the blow moved, for sparks.
var sweep: Vector3
var source: Node3D
var is_melee: bool = false
var is_weak_point: bool = false
