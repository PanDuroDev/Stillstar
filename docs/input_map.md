# Project Input Map

The project defines named input actions before implementing gameplay systems. Runtime scripts reference action names rather than hard-coding keyboard or mouse events.

Every gameplay action also has a standard gamepad binding (Xbox-style button names below; Godot maps other controllers to the same layout). Change bindings at any time through **Project > Project Settings > Input Map**.

## Movement

| Action | Default binding | Intended use |
|---|---|---|
| move_forward | W / Up Arrow / Left stick up | Move forward relative to the camera orbit |
| move_backward | S / Down Arrow / Left stick down | Move backward relative to the camera orbit |
| move_left | A / Left Arrow / Left stick left | Move left relative to the camera orbit |
| move_right | D / Right Arrow / Left stick right | Move right relative to the camera orbit |
| jump | Space / A | Jump while grounded, or climb the edge of a wall ahead |
| sprint | Left or Right Shift / Left stick click | Sprint modifier |
| crouch | Left or Right Ctrl / B | Crouch modifier |
| rest | X / Share, where a pad has it | Sit down on the nearest seat or on the ground, and stand up again |

## Interaction

| Action | Default binding | Intended use |
|---|---|---|
| interact | E / X | Accept the offer of a talk, and go on in it |
| dialogue_auto | F / Y | In a talk: lines go on by themselves |
| dialogue_log | Tab / LB | In a talk: what was said |

## Combat

| Action | Default binding | Intended use |
|---|---|---|
| weapon_1 to weapon_5 | 1, 2, 3, 4, 5 | Draw a weapon of the character in play, in the order shown above the weapon; the same key puts it away |
| next_weapon | Tab / RB | Draw the next weapon |
| next_character | C / D-pad right | Switch to the next character |
| primary_action | Left Mouse Button / RT | Light combo, on the ground or in the air, or fire |
| secondary_action | Right Mouse Button / LT | Heavy attack, held to charge; a falling attack in the air; or aim a gun |
| sprint | Shift / Left stick click | Dodges first, once more in each jump, and then keeps sprinting |
| ultimate | Q / LB | Ultimate, at full energy |
| guard | F / Y | Hold up a blade or the spear against blows |
| reload | R / Y | Reload the gun |
| lock_on | Middle Mouse Button / D-pad left | Keep the camera on a target |

## Weather and Time

| Action | Default binding | Intended use |
|---|---|---|
| skip_time | T | Debug builds only: let three hours of the day run by |
| next_weather | Y | Debug builds only: the next weather of the climate around the camera |
| next_season | U | Debug builds only: run on to the middle of the next season |

## Enemies

| Action | Default binding | Intended use |
|---|---|---|
| show_enemies | F3 | Debug builds only: states, senses, turns, and budget of the enemies |

## Menus and World Navigation

| Action | Default binding | Intended use |
|---|---|---|
| pause_game | Escape / Start | Open or close the pause menu |
| menu_previous, menu_next | Q, E / LB, RB | Previous and next tab of a menu page |
| open_inventory | I | Reserved for a future inventory |
| open_world_map | M / View (Back) | Open or close the world map |
| map_zoom_in, map_zoom_out | =, - or Page Up, Page Down / RT, LT | Zoom of the open map; the wheel and the D-pad do it too |

On the open map the movement keys and the left stick move the land, `ui_accept` or the left mouse button chooses, `interact` or the right mouse button places a pin, `camera_reset` returns to the player, and `menu_previous` goes to the legend.

## Camera

| Action | Default binding | Intended use |
|---|---|---|
| camera_zoom_in | Mouse Wheel Up / D-pad up | Decrease camera distance; in a scope, magnify more |
| camera_zoom_out | Mouse Wheel Down / D-pad down | Increase camera distance; in a scope, magnify less |
| camera_reset | Home / Right stick click | Reset orbit behind the player's facing, pitch, and zoom |
| camera_look_left | Right stick left | Orbit the camera left |
| camera_look_right | Right stick right | Orbit the camera right |
| camera_look_up | Right stick up | Raise the camera view |
| camera_look_down | Right stick down | Lower the camera view |

## Mouse Capture

- The title and the pause menu show the pointer; starting or resuming captures it.
- A left click in the game viewport captures the pointer for camera orbit.
- Escape opens the pause menu, which releases the pointer.
- Losing application focus also releases the pointer.
- Mouse motion affects the camera only while captured.

## Conventions

- Use Input.get_vector("move_left", "move_right", "move_forward", "move_backward") for four-direction movement.
- Use Input.is_action_pressed() for continuous modifiers such as sprint and crouch.
- Use Input.is_action_just_pressed() for one-shot actions such as jump and camera reset.
- Handle camera zoom in _unhandled_input(): mouse-wheel actions are one-frame press events, so polling Input.is_action_pressed() misses them.
- Read analog camera look with Input.get_vector() on the camera_look_* actions; it works without mouse capture.
- Mouse motion for camera look is handled through input events and mouse-capture state, not represented as a keyboard action.
- These bindings are defaults, not permanent design decisions. A future settings screen may add user rebinding and saved preferences.
- Keep gameplay scripts independent of physical key codes.
