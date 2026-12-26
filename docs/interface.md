# Interface

One idea carries the menus and the interface in the world: **the cut**. A blade's stroke, always at the same lean, parts ink from the picture and leaves a thin lime trim, like the trims of the heroine's coat. Everything is drawn in code from the engine's own font. `scripts/ui/ui_style.gd` holds the colours, the lean, and the shapes; use it for every new part.

| Colour | Meaning |
|---|---|
| Lime | Ready, chosen, yours to use now |
| Violet | Energy on its way |
| Gold | An opening: in the enemy, daze and parry, or in the story, the way of a task |
| Red | Danger |
| White | Plain reading |

## In the world

`scripts/combat/combat_hud.gd` decides when each part is wanted. The parts extend `HudPart`, fade by themselves, and are drawn again only when their facts change. The rule for a part: it stays away until the player needs it.

| Part | Place | When it is seen |
|---|---|---|
| `HudVitals` | Upper left | In a fight, or while health is not full. The number comes only below full health |
| `HudWeapons` | Lower right | With a weapon in hand, in a fight or just after a change. The reload button comes when the magazine runs low |
| `HudSkills` | Lower right corner | With the weapon. Dodge and ultimate only, because they have to be waited for |
| `HudRack` | Above the weapon | While the player changes weapons, or stands unarmed near an enemy |
| `HudParty` | Middle of the right edge | Always, with two or more characters: a picture of each, health when it is not full, and the button beside the next one |
| `HudHints` | Lower left | Until an action has been used twice |
| `HudRemark` | Left, above the hints | Somebody says a few words; [dialogue.md](dialogue.md) |
| `HudPrompt` | Below the character | A talk is offered |
| `HudMinimap` | Upper right | While walking, looking around, or fighting. It carries north, the area, and the target, so the compass is not needed beside it |
| `HudCompass` | Top | In place of the small map when the player switches that off, and not in a fight |
| `HudGuide` | At the target, or at the edge of the screen | While a target is chosen on the map |
| `HudQuest` | Beside the small map, or in its corner | While walking or looking around, and for a moment when the goal is new: the followed task and what to do next; [quests.md](quests.md) |
| `HudQuestGuide` | At the goal of the followed task, and at a talk that waits nearby | Outside a fight |
| `QuestBanner` | Below the name of an area | A task opens or ends |
| `HudTargets`, `HudCombo`, `HudNotice`, `HudEdges` | At enemies, upper right, below the character, screen edges | When something happens |

On an enemy's bar `HudTargets` also shows a stone for an elite, a crown and a wider bar for a leader, and a spike that fills during a warning: gold can be parried, red only dodged. An arrow points to a warning outside the view.

While `Gunplay.is_scoped()` is true, the crosshair, rack, skills, characters, small map, compass, target, and hints leave at once, because a scope brings its own picture.

The first design of the lower corners, with plates and all skills, is kept on the branch `ui-hud-plates`.

## Menus

`GameMenu` holds the pages by name, remembers the way back, pauses the game, and hands over the mouse. `MenuView` shows the character beside the page: it looks for a free place in front of her, turns her head to the camera and, once the player touches an entry, to that entry (`MenuGaze`), and softens the far land. In water, in the air, or during an action it keeps the game's own view. `MenuBackdrop` blurs the world, but only below the ink.

To add a page:

1. Extend `ListPage` (a headline and a list), `WidePage` (tabs and a wide field), or `MenuPage`.
2. Register it: `add_page(&"characters", CharacterPage.new())` in `GameMenu._ready()`.
3. Open it from an entry: `["CHARACTERS", &"characters"]` in the list of another page.

A page with steps of its own overrides `step_back()`. The map (`MapPage`) covers the screen, so the world behind it is not drawn; [world_map.md](world_map.md) has the rest.

Focus, going back, the hints at the foot, and the entrance come with the base class.

The title page shows the logo in place of a cut headline (`TitleLogo`). Without the picture it writes the name as a cut headline. [branding.md](branding.md) has the rest.

## Hints for buttons

`InputGlyph.draw(canvas, place, action, height)` draws the key, mouse button, or gamepad part bound to an action. It reads the Input Map, so a changed binding needs no other change. `InputGlyph.is_gamepad` follows the device that was used last.

## Characters to switch between

`Party` in the player scene holds the list. All characters share the player's skeleton and clips, so a switch exchanges only the meshes, hair springs, cloth, and face on it; the controller and the energy stay. Each character has her own weapons (`weapon_ids`): the heroine has the sword, the greatsword, and the spear, and Maren has the pistol, the rifle, and the sniper. The keys count within her own weapons, and an armed character hands over to an armed one. A lone character has every weapon. Each also has her own health, which heals slowly while she waits. A press during an attack waits a moment for its end.

To add a character, make a `PartyMember` in `resources/party/` with an id, the path of her scene, and her weapons, and add it to `members` in `scenes/player/player.tscn`. A member whose scene is missing is left out. `PortraitStudio` takes the pictures from the scenes when the game opens, so there are no picture files.

## Weapon outlines

`WeaponShapes.SHAPES` holds a side view of each weapon as polygons one unit long, with the muzzle or tip to the right: `solid` is the whole outline without holes, `light` the bright plates, `glow` the lime parts. Leave out details smaller than about 1% of the length; they only flicker at this size. Until a weapon has an entry, a plain shape stands for it. A new weapon needs an entry there and its relative length in `SIZES`, both under the id of its `WeaponData`.

## Settings

`GameSettings` keeps the values, their limits, and their groups, and applies them. The file is `user://settings.cfg`. A new setting needs a variable, a place in `GROUPS` (and `LIMITS` for a number), its effect in `apply()`, and a row in `settings_page.gd`. It is then saved and restored with the others.

The 2D picture is drawn with 4x MSAA (`anti_aliasing/quality/msaa_2d`), because leaning edges show every pixel step without it. The player's EDGE SMOOTHING setting is only for the 3D world.

## Checks

```
godot --headless --path . --script res://tests/godot/interface_tests.gd
godot --headless --path . --script res://tests/godot/map_tests.gd
```

The first opens every page, follows the focus, changes settings, switches devices, and checks that no parts overlap or leave the screen at six window sizes and three interface sizes. It never writes the player's own settings.
