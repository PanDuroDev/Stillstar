# Wildlife

Fish, birds, ducks, cats, dogs, and rabbits that live around the player. The node `Actors/Wildlife` in `scenes/world/world.tscn` places them; nothing about them is saved or set by hand.

## Where they live

| Animal | Place | At most |
| --- | --- | --- |
| Koi, darters | Lakes and rivers; darters also in the sea | 4 schools |
| Discus | Sea | in the same 4 schools |
| Ducks | Lakes | 2 rafts |
| Sparrows, bluebirds, doves | Grass and soil below 70 m, outside the cities | 3 flocks |
| Gulls | Beaches | 1 flock of their own |
| Two cats and a dog | Within 95 m of the start | 5 pets |
| Rabbits | Any grassland | in the same 5 pets |
| Stray cats | Ruined cities | 2 |

`wildlife.gd` tries one kind of animal every 0.35 s, near the player and out of view, and lets a group go when the player is far away. `habitat.gd` answers where an animal may stand, with rays and shapes, only while something is being planned.

## How they move

- **Fish** (`fish_school.gd`) and **ducks** (`duck_raft.gd`) stay in the water that `water_room.gd` measured once around them. The school follows a lead and scatters from a swimmer.
- **Birds** (`bird_flock.gd`) hop, peck, and look about. The flock takes off together, flaps and glides, and lands elsewhere. `skyline.gd` measures how high trees, rocks, and buildings stand around it, a little per frame while the birds feed. The flock circles above all of that and comes down along a line that is clear, and each bird looks ahead for its own way.
- **Pets** (`pet.gd`) wander, sit, and look about. A cat or dog may come to a calm player and follow for a while; a rabbit runs. `pet_rig.gd` plants each paw on the ground and moves the body over it, so the steps fit any speed.

An attack, a shot, or a hurt player calls `raise_alarm`, and every animal in reach runs. Animals have no collider and are not in the target group, so they cannot be hit, aimed at, or bumped into.

Birds, ducks, and fish are drawn as one MultiMesh per group. `wildlife.gdshaderinc` bends them in the vertex shader from four numbers per animal, the pose in `INSTANCE_CUSTOM`. Pets have a skeleton each.

## Sounds

`Wildlife.sounded(species, sound, place)` reports the moments that want one: `call`, `greet`, `happy`, `alarm`, `take_off`, and `splash`. `Wildlife.VOICES` names the recording for each. `Wildlife.speak` plays it at the animal and moves it along with the animal. tools/build_sounds.py makes them like every other sound: a buzz with all its overtones goes through a mouth whose resonances move, so a meow opens and closes. Rabbits are silent.

## Building the models

    blender --background --factory-startup --python tools/build_animals.py
    godot --headless --path . --import
    godot --headless --path . --script res://tools/build_animal_assets.gd

Add `-- cat koi` to the first command to build only those; `faces` builds the pictures of the eyes and mouths. `animal_shapes.py` turns rounded parts that melt into each other into one mesh and paints the coats.

To add a coat, add a painter to the species in `build_animals.py`. A pet's coat also needs its name in `Pet.COATS` and its row of eyes in `build_animal_assets.gd`.

## Tests

    godot --headless --path . --script res://tests/godot/wildlife_tests.gd

A number after `--` is the seed of the random choices.
