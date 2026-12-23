"""Builds the character's hand-made animations and display weapons in Blender 5.

blender --background --factory-startup --python tools/character_motion/build_motion.py

Writes .asset_cache/character/motion.glb (a bare skeleton with one action per clip) and
one GLB per weapon beside it. tools/fit_character_motion.gd fits them to the character.
"""

import json
import os
import sys

import bpy
from bpy_extras import anim_utils
from mathutils import Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import clips  # noqa: E402
import rig  # noqa: E402
import weapons  # noqa: E402

OUTPUT = os.path.join(HERE, "..", "..", ".asset_cache", "character")
TO_BLENDER = Matrix(((1, 0, 0), (0, 0, -1), (0, 1, 0)))


def to_blender(rotation):
    return (TO_BLENDER @ rotation.to_matrix() @ TO_BLENDER.transposed()).to_quaternion()


def build_armature(bones):
    data = bpy.data.armatures.new("Motion")
    body = bpy.data.objects.new("Motion", data)
    bpy.context.scene.collection.objects.link(body)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.mode_set(mode="EDIT")
    for name, (parent, place) in bones.items():
        bone = data.edit_bones.new(name)
        bone.head = TO_BLENDER @ place
        bone.tail = bone.head + TO_BLENDER @ rig.Y * 0.04
        bone.roll = 0
        bone.parent = data.edit_bones[parent] if parent else None
    bpy.ops.object.mode_set(mode="OBJECT")
    for bone in body.pose.bones:
        bone.rotation_mode = "QUATERNION"
    return body


def bake(body, bones, solver, clip):
    """One layered action with a slot for the skeleton and a key on every frame."""
    action = bpy.data.actions.new(clip.name)
    slot = action.slots.new(id_type="OBJECT", name="Motion")
    strip = action.layers.new("Base").strips.new(type="KEYFRAME")
    bag = strip.channelbag(slot, ensure=True)
    frames = list(range(clip.frames + 1))
    values = {name: [] for name in bones}
    places = []
    hips = rig.bone_name("Hips")
    for number in frames:
        rotations, hip_place, weapon = solver.solve(clip, number)
        turned = {rig.bone_name(name): rotation for name, rotation in rotations.items()}
        turned[rig.WEAPON_BONE] = (
            rig.align(rig.Y, rig.Z, weapon[1], weapon[2]) if weapon else turned[rig.bone_name("Hand.R")]
        )
        for name, (parent, _) in bones.items():
            local = turned[parent].inverted() @ turned[name] if parent else turned[name]
            local = to_blender(local)
            # Every bone rests upright with the same axes.
            axes = body.data.bones[name].matrix_local.to_quaternion()
            local = axes.inverted() @ local @ axes
            if values[name] and values[name][-1].dot(local) < 0:
                local.negate()
            values[name].append(local)
        offset = TO_BLENDER @ (hip_place - bones[hips][1])
        places.append(body.data.bones[hips].matrix_local.to_quaternion().inverted() @ offset)

    def write(path, index, group, numbers):
        curve = bag.fcurves.new(path, index=index, group_name=group)
        curve.keyframe_points.add(len(frames))
        curve.keyframe_points.foreach_set("co", [part for pair in zip(frames, numbers) for part in pair])
        curve.keyframe_points.foreach_set("interpolation", [1] * len(frames))
        curve.update()

    for name in bones:
        for index in range(4):
            write('pose.bones["%s"].rotation_quaternion' % name, index, name, [q[index] for q in values[name]])
    for index in range(3):
        write('pose.bones["%s"].location' % hips, index, hips, [place[index] for place in places])
    action.use_fake_user = True
    return action, slot


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.fps = rig.FRAME_RATE
    os.makedirs(OUTPUT, exist_ok=True)

    for make in weapons.ALL:
        made = make()
        bpy.ops.object.select_all(action="DESELECT")
        made.select_set(True)
        bpy.ops.export_scene.gltf(
            filepath=os.path.join(OUTPUT, "weapon_%s.glb" % made.name), use_selection=True, export_animations=False,
        )
        bpy.data.objects.remove(made)

    bones, solver = rig.skeleton(), rig.Solver()
    body = build_armature(bones)
    body.animation_data_create()
    for clip in clips.ALL:
        action, slot = bake(body, bones, solver, clip)
    body.animation_data.action = action
    body.animation_data.action_slot = slot
    bpy.ops.export_scene.gltf(
        filepath=os.path.join(OUTPUT, "motion.glb"), export_animation_mode="ACTIONS", export_force_sampling=False,
        export_optimize_animation_size=True, export_rest_position_armature=True,
    )
    with open(os.path.join(OUTPUT, "motion.json"), "w", encoding="utf-8") as file:
        json.dump({clip.name: {
            "frames": clip.frames, "loop": clip.loop, "weapon": clip.weapon or "", "note": clip.note,
        } for clip in clips.ALL}, file, indent="\t")
    for name, miss in solver.misses.items():
        if miss > 0.02:
            print("The left hand misses its grip by %.3f m in %s" % (miss, name))
    print("Built %d animations" % len(clips.ALL))


main()
