class_name EffectTone
extends Resource
## The colours of one fighter's effects, and the motif that its shots and pieces are drawn with.
## Every shape is drawn with these four colours and nothing else.

## effect_bolt.gdshader draws a projectile for each, and EnemyEffects.PIECES says what flies off.
enum Motif { PLAIN, THORN, FLAME, GLASS, PETAL, SICKLE, SHADE, CROWN, IRON, SPARK }

## The body of a shape; it decides which colour the effect "has".
@export var base := Color(0.8, 0.8, 0.8)
## The hot heart, nearly white. It stays small.
@export var core := Color(0.97, 0.97, 0.97)
## What the body turns into along its hollow side and as it cools.
@export var edge := Color(0.5, 0.5, 0.55)
## The ink around a shape, which keeps it readable on bright ground.
@export var dark := Color(0.08, 0.08, 0.1)
@export var motif := Motif.PLAIN


## Shapes read these by instance, so one material serves all fighters.
func give(sheet: GeometryInstance3D) -> void:
	sheet.set_instance_shader_parameter(&"tone_base", base)
	sheet.set_instance_shader_parameter(&"tone_core", core)
	sheet.set_instance_shader_parameter(&"tone_edge", edge)
	sheet.set_instance_shader_parameter(&"tone_dark", dark)


func problems() -> PackedStringArray:
	var found := PackedStringArray()
	if core.get_luminance() <= base.get_luminance() - 0.02:
		found.append("its core is darker than its body")
	if dark.get_luminance() > 0.2:
		found.append("its ink is too bright to hold a shape together")
	if maxf(base.r, maxf(base.g, base.b)) > 1.0 or maxf(core.r, maxf(core.g, core.b)) > 1.0:
		found.append("a colour above 1 turns into another colour on the screen")
	return found
