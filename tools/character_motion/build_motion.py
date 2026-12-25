"""Builds the character's animations and display weapons in Blender 5.

blender --background --factory-startup --python tools/character_motion/build_motion.py

Reads the two Quaternius libraries in .asset_cache/character, applies the recipes in clips.py,
and writes motion.glb (a bare skeleton with one action per clip) and one GLB per weapon beside
them. tools/fit_character_motion.gd fits them to the character.
"""

import json
import os
import sys

import bpy
import numpy as np
from bpy_extras import anim_utils  # noqa: F401  (layered actions need Blender 4.4 or later)

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import library  # noqa: E402
import moves  # noqa: E402
import rig  # noqa: E402
import weapons  # noqa: E402

OUTPUT = library.CACHE
TO_BLENDER = library.TO_RIG.T


def build_armature(bones):
    data = bpy.data.armatures.new("Motion")
    body = bpy.data.objects.new("Motion", data)
    bpy.context.scene.collection.objects.link(body)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.mode_set(mode="EDIT")
    for name, (parent, place) in bones.items():
        bone = data.edit_bones.new(name)
        bone.head = TO_BLENDER @ np.array(place)
        bone.tail = bone.head + rig.Vector((0, 0, 0.04))
        bone.roll = 0
        bone.parent = data.edit_bones[parent] if parent else None
    bpy.ops.object.mode_set(mode="OBJECT")
    for bone in body.pose.bones:
        bone.rotation_mode = "QUATERNION"
    return body


def bake(body, bones, clip):
    """One layered action with a slot for the skeleton and a key on every frame."""
    motion = clip["motion"]
    action = bpy.data.actions.new(clip["name"])
    slot = action.slots.new(id_type="OBJECT", name="Motion")
    bag = action.layers.new("Base").strips.new(type="KEYFRAME").channelbag(slot, ensure=True)
    frames = np.arange(len(motion))
    turned = {rig.bone_name(name): q for name, q in motion.rot.items()}
    turned[rig.WEAPON_BONE] = clip.get("held", turned[rig.bone_name("Hand.R")])

    def write(path, index, group, numbers):
        points = bag.fcurves.new(path, index=index, group_name=group).keyframe_points
        points.add(len(frames))
        points.foreach_set("co", np.stack((frames, numbers), -1).ravel())
        points.foreach_set("interpolation", [1] * len(frames))

    for name, (parent, _) in bones.items():
        local = library.mul(library.inv(turned[parent]), turned[name]) if parent else turned[name]
        # Our Y up space to Blender's Z up space, then into the bone's own resting axes.
        local = np.stack((local[:, 0], local[:, 1], -local[:, 3], local[:, 2]), -1)
        axes = np.broadcast_to(np.array(body.data.bones[name].matrix_local.to_quaternion()), local.shape)
        local = library.steady(library.mul(library.mul(library.inv(axes), local), axes))
        for index in range(4):
            write('pose.bones["%s"].rotation_quaternion' % name, index, name, local[:, index])
    hips = rig.bone_name("Hips")
    offset = (motion.hips - library.REST["Hips"]) @ TO_BLENDER.T
    axes = np.broadcast_to(np.array(body.data.bones[hips].matrix_local.to_quaternion()), (len(frames), 4))
    offset = library.rotate(library.inv(axes), offset)
    for index in range(3):
        write('pose.bones["%s"].location' % hips, index, hips, offset[:, index])
    action.use_fake_user = True
    return action, slot


def export_weapons():
    for make in weapons.ALL:
        made = make()
        bpy.ops.object.select_all(action="DESELECT")
        for part in (made, *made.children):
            part.select_set(True)
        bpy.ops.export_scene.gltf(
            filepath=os.path.join(OUTPUT, "weapon_%s.glb" % made.name), use_selection=True, export_animations=False,
        )
        for part in (*made.children, made):
            bpy.data.objects.remove(part)


def export(recipes):
    bpy.context.scene.render.fps = rig.FRAME_RATE
    bones = rig.skeleton()
    body = build_armature(bones)
    body.animation_data_create()
    for clip in recipes:
        if clip["weapon"] and "held" not in clip:
            clip["held"] = moves.held(clip["motion"], clip["weapon"])[0]
        action, slot = bake(body, bones, clip)
    body.animation_data.action = action
    body.animation_data.action_slot = slot
    bpy.ops.export_scene.gltf(
        filepath=os.path.join(OUTPUT, "motion.glb"), export_animation_mode="ACTIONS", export_force_sampling=False,
        export_optimize_animation_size=True, export_rest_position_armature=True,
    )
    with open(os.path.join(OUTPUT, "motion.json"), "w", encoding="utf-8") as file:
        json.dump({clip["name"]: {
            "frames": len(clip["motion"]) - 1, "loop": clip["loop"], "weapon": clip["weapon"], "note": clip["note"],
            "hits": clip.get("hits", []), "speed": clip.get("speed", 0), **{key: clip[key] for key in ("magazine", "road") if key in clip},
        } for clip in recipes}, file, indent="\t")
    print("Built %d animations" % len(recipes))


def main():
    import clips

    bpy.ops.wm.read_factory_settings(use_empty=True)
    os.makedirs(OUTPUT, exist_ok=True)
    export_weapons()
    export(clips.build(library.load()))


if __name__ == "__main__":
    main()
