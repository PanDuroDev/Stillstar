# Interface

One idea carries the menus and the interface in the world: **the cut**. A blade's stroke, always at the same lean, parts ink from the picture and leaves a thin lime trim, like the trims of the heroine's coat. Everything is drawn in code. `scripts/ui/ui_style.gd` holds the colours, the lean, the shapes, and every size.

## The rules

`UiStyle` is the only place with sizes. `interface_tests.gd` fails when a screen brings letters of its own.

| Rule | Values, at the design height of 900 |
|---|---|
| Grid | `UNIT` 8, half of it inside a part |
| Margin | `MARGIN` 48 to every edge of the screen, in the world and in the menus. Words of a page start at `LEFT` 72, on slabs that start at 48 |
| Letters | `SMALL` 18 labels, `TEXT` 22 reading, `LEAD` 28 what leads, `TITLE` 40 titles and great numbers, `GREAT` 88 one headline for a page |
| Hands | `plain()` for sentences, `strong()` for labels and entries, `heavy()`, leaning, for headlines, great names, and numbers of a fight |
| Buttons | `KEY` 28 high, everywhere |
| Lean | `SLANT` 0.28 for each pixel of height. What is chosen or belongs to a fight leans; plates to read from stand upright |
| Time | `QUICK` 0.1 s for a choice, `SHORT` 0.18 s for a part or an entry, `LONG` 0.28 s for a page. A page answers from the first moment |
| Contrast | At least 4.5 to 1 for words on ink, even with snow behind it, and 3 to 1 for red, which is only for bars and large numbers |

The largest shape is the thing that matters now. Equal things have equal size and one shared edge. A text that may be too long goes through `size_for()` and `trim()`.

The letters are Barlow (`assets/fonts/barlow`). `UiStyle.FACES` names three files, for reading, labels, and headlines; put others there to change the font everywhere.

| Colour | Meaning |
|---|---|
| Lime | Ready, chosen, yours to use now |
| Violet | Energy on its way |
| Gold | An opening: in the enemy, daze and parry, or in the story, the way of a task |
| Red | Danger |
| White | Plain reading |

## In the world

What lasts stands in the four corners, one subject in each, so that a glance has one place to go and the middle stays free. `scripts/combat/combat_hud.gd` holds the only rule for when a corner is seen. A `HudGroup` fades and moves its parts as one, towards its own corner; a part in a group never fades by itself, except the task, which leaves a fight to the map. Parts extend `HudPart` and are drawn again only when their facts change.

| Corner | Group | Parts | Why there |
|---|---|---|---|
| Upper left | The way | `HudMinimap`, or `HudCompass` in its place; `HudQuest` | Where most open-world games of this kind keep map and task |
| Lower left | Yourself | `HudParty`, `HudVitals`, `HudHints` while there is something to learn | Health and characters are one question: who can go on? |
| Lower right | The weapon | `HudWeapons` with rounds and charge, `HudSkills` | Where the skills are in most games, and near the hand that uses them |
| Upper right | The foe | `HudLeader` | Far from the own health, so the two bars are never mixed up |

The places follow what players know, looked up in guides and store pictures: Genshin Impact and Honkai: Star Rail keep the map at the upper left and the skills at the lower right, and Persona 5 Strikers the own health and the team at the lower left. The edge of the eye notices brightness, size, and movement but not fine shapes, so what matters there changes in those three ways, and neighbours stay apart.

| Group | Standing still | Walking, looking around | Fight | Scope | Dialogue, menu |
|---|---|---|---|---|---|
| The way | no; a new goal for 10 s | yes | the map without the task | no | no |
| Yourself | while health is not full or a hint is wanted | yes | yes | yes | no |
| The weapon | armed, after a change, while the charge moves, the rounds run low, or it is reloaded | the same | yes | yes | no |
| The foe | no | no | with a leader | with a leader | no |

Every blow, shot, or enemy nearby keeps the fight going for `FIGHT_TIME`; standing still ends after `REST_TIME`. After any reason has ended a group waits for `HudGroup.LINGER`, so a quick change back shows nothing. The setting that keeps the interface on counts as a fight. `CombatHud.step_aside(seconds)` clears the whole interface at once for a great moment and brings the corners back together; the signal `great_moment` of `EffectScreen` calls it.

On a screen wider than `HudGroup.WIDEST` the corners move in; at 21:9 they are the real corners.

A hint goes for good once its action has been used twice; `GameSettings.learned_hints` keeps that, and RESTORE THIS PAGE forgets it. In a fight there are two hints at most.

These come for a moment or belong to a place in the world, and stand elsewhere:

| Part | Place | When it is seen |
|---|---|---|
| `HudRack` | Above the weapon | While the player changes weapons, or stands unarmed near an enemy |
| `HudCombo` | Upper right, below a leader's life | During a row of blows |
| `HudRemark` | Left, above the hints | Somebody says a few words; [dialogue.md](dialogue.md) |
| `HudPrompt`, `HudNotice` | Below the character | A talk is offered; one word about the fight |
| `AreaBanner`, `QuestBanner` | Upper middle | An area is entered; a task opens or ends |
| `HudGuide`, `HudQuestGuide` | At the target or goal, or at the edge of the screen | A target is chosen; a task is followed, outside a fight |
| `HudTargets` | At enemies | Bars, marks, the crosshair, and arrows to dangers |

On an enemy's bar `HudTargets` also shows a stone for an elite, and a spike that fills during a warning: gold can be parried, red only dodged. Arrows point to a warning outside the view and to where a blow came from; what a blow does to the whole picture belongs to [effects.md](effects.md). Bars that would cover each other move up. An enemy who has noticed something (`NOTICING`, `SEARCHING`: a question mark; `ALARMED`: an exclamation mark) shows it over the head within 60 m. `HudTargets.SIGNS` looks the states up by name, so one that `Enemy.State` does not have is left out.

While `Gunplay.is_scoped()` is true, the crosshair, rack, the way, targets, and hints leave at once, because a scope brings its own picture.

The first design of the lower corners, with plates and all skills, is kept on the branch `ui-hud-plates`.

## Menus

`GameMenu` holds the pages by name, remembers the way back, pauses the game, and hands over the mouse. `MenuView` shows the character beside the page: it looks for a free place in front of her, turns her head to the camera and, once the player touches an entry, to that entry (`MenuGaze`), and softens the far land. In water, in the air, or during an action it keeps the game's own view. `MenuBackdrop` blurs the world, but only below the ink.

To add a page:

1. Extend `ListPage` (a headline and a list), `WidePage` (tabs and a wide field), or `MenuPage`.
2. Register it: `add_page(&"characters", CharacterPage.new())` in `GameMenu._ready()`.
3. Open it from an entry: `["CHARACTERS", &"characters"]` in the list of another page.

A page with steps of its own overrides `step_back()`. The map (`MapPage`) covers the screen, so the world behind it is not drawn; [world_map.md](world_map.md) has the rest.

Focus, going back, the hints at the foot, and the entrance come with the base class. Headline, tabs, and list stand at the same places on every page, and the cut of one page moves on to the next. The chosen entry grows, leans, and stands on lime, so it is found without a search.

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

The first opens every page, follows the focus, changes settings, switches devices, checks the rules above, that the parts of a corner have one opacity at every moment, and that no parts overlap or leave the margin at six window sizes and three interface sizes. It never writes the player's own settings.
