# Conversations

Two people stand in front of each other and talk, and the characters say a few words while the game goes on. The first is a talk, the second a remark. Everything that is said is a file in `resources/dialogue`; no words are in the code.

All texts are first drafts and easy to replace. The heroine is called Vela. Her id stays `heroine`, and `name.heroine` in `text/en.json` is the only place that holds her name.

## Add a conversation

1. Copy a file in `resources/dialogue/talks`, for example `rain.json`, and give it a new name. The name is the id of the talk.
2. Set `cast` to the two speakers, and `when` to the moment it belongs to. Leave `when` out for any calm moment.
3. Write the steps of the part `start`. Each part ends with `{"go": "part"}`, a choice, or `{"end": true}`.
4. Add the words to `resources/dialogue/text/en.json`, in a group with the id of the talk, under the keys that the steps use.
5. Run the check. It prints every talk with its words, and everything that is wrong.

```
godot --headless --path . --script res://tools/read_dialogue.gd
```

Without a gesture, a shot, or a look, a line still has all three; the scene chooses them.

### Steps

| Step | Meaning |
| --- | --- |
| `{"who": "maren", "line": "01"}` | A line. Its text is `<talk>.01` |
| `{"who": "heroine", "choose": [{"line": "a", "to": "part"}]}` | Up to four answers |
| `{"go": "part"}`, `{"end": true}` | Another part, or the end |
| `{"event": "fight"}` | Tells the game something; `fight` lets the enemy who took part fight |

A line may also have:

| Key | Values |
| --- | --- |
| `face` | Calm, Smile, Angry, Surprise, Sad, Joy |
| `clip` | A gesture of `assets/animations/talk.res`: Fist, Heart, Laugh, Nod, Open, Palm_Up, Point, Shake, Shrug, Sweep, Talk_Long, Talk_One, Talk_Two, Think, Tilt, Wave |
| `stand` | Stand_Folded, Stand_Hip, or Plain; it lasts until the next one |
| `shot` | close, shoulder, two, wide, low, listener; without it the camera chooses |
| `look` | partner, away, up, down, viewer |
| `pause` | Seconds of silence before the line |
| `when` | The step is left out when this is not true |

### Conditions

`DialogueFacts` reads the world. The same keys work for talks, steps, answers, and remarks:

| Key | Example |
| --- | --- |
| `player` | `"heroine"` |
| `area` | `"city"`, or a list of meadow, snow, desert, coast, city |
| `place` | The name that a `DialogueSpot` gives |
| `hours` | `[21, 5]`, also over midnight |
| `weather`, `season` | `["rain", "heavy_rain"]`, `"winter"` |
| `times` | `"first"` or `"again"` in this session |
| `heard`, `fallen` | Talks heard, and enemies beaten, in this session; all of a list are needed |
| `health_below`, `armed` | `0.5`, `true` |
| `enemy` | Whom a remark is about |

Of all talks that fit, one that was not heard yet comes first, then the one with the most conditions. Nothing of this is saved.

### Remarks

`resources/dialogue/remarks/<group>.json` holds entries like `"rain": {"on": "weather", "when": {"weather": "rain"}, "say": ["maren", "heroine"]}`. The first speaker's words are `<group>.rain`, and an answer is `<group>.rain_2`. `DialogueRemarks.EVENTS` lists the moments with their urgency, their rest in seconds, and their chance.

### Another language

Copy `text/en.json` to `text/<language>.json`, translate the words, and set `DialogueBook.language`. A missing line falls back to English. For `ar`, `he`, `fa`, and `ur` the boxes turn round. The project's own text is English for now, so no second file exists, and there is no setting for the language yet. The interface font needs the letters of the language.

## Begin a talk

- **By calling.** Stand still for a moment and the offer "Talk with Maren" appears; press `interact`. A talk that was not heard yet is offered after 2.5 seconds, others after 12.
- **At a place.** Put a `DialogueSpot` into a scene. `talks` limits what is said there, `place` names it for conditions, and `is_sudden` begins without a press. `guest_path` names somebody who stands there already.
- **From code.**

```gdscript
var talking := DialogueDirector.of(self)
if talking != null and talking.refusal(sovra).is_empty():
	talking.start(&"sovra_gate", sovra)
```

`start` returns an empty text, or why no talk began. `event_reached` and `ended` tell how it goes on. `called: true` in a talk keeps it for spots and code. An enemy who talks must be passive (`is_passive`); after the event `fight` he stays so for one more second.

`scenes/dialogue/dialogue_test_ground.tscn` has Sovra waiting north of the player.

## What happens in a talk

`DialogueDirector` is one node in a world, before the menu. It refuses in a fight, near an enemy, in the air, in water, while crouching, and when there is no room. Then it pauses the game, so that nothing can strike; only the weather, the sounds of the land, and the animals go on. All blows are turned away as well.

`DialogueStage` looks for free and level ground for the other character, who is loaded from her own scene, and `DialogueActor` borrows each body. `DialogueCamera` stays on one side of the two and leaves out places behind walls, trees, or ground. `DialogueGaze` turns eyes, head, and chest; it holds the tilt of the head within 20 degrees up and 24 down. A light without a shadow stands where the face points, stronger at night.

Whatever was changed is written down as a debt and paid back at the end, also after `stop()`, when somebody disappears, and when the scene is left.

## Buttons

| Action | Keyboard / gamepad | Use |
| --- | --- | --- |
| `interact`, `ui_accept`, `jump`, left click | E, Enter, Space / X, A | Whole line, then the next |
| `ui_up`, `ui_down`, 1 to 4, mouse | Arrows, W, S / D-pad, stick | Choose an answer |
| `dialogue_auto` | F / Y | Go on by itself |
| `dialogue_log` | Tab / LB | What was said |
| `ui_cancel`, held | Esc / B | Skip to the end; the first answer is taken |

TEXT SPEED and SMALL TALK are on the interface page of the settings.

## Sounds

`DialogueSounds.MOMENTS` names a sound for each moment: `talk_open`, `talk_advance`, `talk_point`, `talk_choose`, `talk_close`, `talk_letter`, `talk_remark`. Until a file `assets/audio/combat/<name>_1.wav` exists, a menu sound stands in. `voice` in `speakers.json` is the pitch of a speaker's letters.

## Checks

```
godot --headless --fixed-fps 60 --path . --script res://tests/godot/dialogue_tests.gd
```

It walks every way through every talk, and tries the buttons, the interruptions, and the rests of the remarks. It does not judge pictures: look at a new talk in the game.
