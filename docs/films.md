# Films

Films are the scenes that tell the story without the player: black bands above and below, the picture across the whole width between them, and the words in the lower band with the name plate and the letters of the conversations in [dialogue.md](dialogue.md). They are shown in the real world with the real characters; nothing is recorded.

| Film | When | About |
| --- | --- | --- |
| `opening` | The first START | What everybody believes, told by Maren, and the light that Vela does not explain |
| `lift` | On the first free road, before the talk `the_truth`; it has no music and no title | What the Tree does to those who walk alone |
| `ending` | After the talk at the World Tree, see [quests.md](quests.md) | The Tree lets go, and the lights come down |

The opening is shown once. SETTINGS > INTERFACE > OPENING FILM turns it on again for the next start. It is a preference in `settings.cfg`, not game progress.

A press of interact, accept, jump, or the left mouse button completes a line, and the next one ends it. Holding `ui_cancel` skips the film. A film ends in the same state whether it was watched, skipped, or stopped.

## Parts

| File | What it does |
| --- | --- |
| `resources/story/films/<id>.json` | One film: its music and its shots |
| `scripts/story/film_reel.gd` | Reads and checks the file |
| `scripts/story/film_shot.gd` | One shot: camera, sky, people, lights, lines |
| `scripts/story/film_theatre.gd` | Plays it: borrows the world and gives it back |
| `scripts/story/film_page.gd` | Bands, words, title cards, the skip hint |
| `scripts/story/film_glow.gd` | Lamps, the falling star, and the lights that come home |

`FilmTheatre.of(node).play(&"opening")` shows a film and returns when the player has the picture back. The game is paused meanwhile; only the land, the sky, the weather, and the animals live on. Everything that is borrowed is written down with the way to put it back, so new borrowings belong into `_hold_world`.

## A shot

All points are metres from the `point` of a place in `resources/world/places.tres`. With a `subject`, heights are measured from the ground under that person instead, and the face is lit as in a conversation.

| Key | Meaning |
| --- | --- |
| `place`, `subject` | Where the shot is, and who it is about |
| `from`, `to`, `look`, `look_to`, `fov`, `fov_to` | The way of the camera and of what it looks at |
| `hour`, `weather`, `seconds` | The sky, and the least length; a line is always finished |
| `enter` | `cut`, `black`, or `white`; far jumps always pass through black while the plants grow |
| `fade_in`, `fade_out` | Seconds |
| `cast` | `who`, `at`, `to`, `facing` in degrees (0 looks towards +Z), `clip`, `face`, `gaze` or `watches`, `armed`, `flies`: heights are above the ground |
| `lights` | `from`, `to`, `size`, `tone`, `start`, `seconds`, and for a group `count` and `spread`; `tail` for a star |
| `lines` | `who`, `line`, `at` in seconds, `face`, `clip` |
| `sounds` | A name of the combat folder and its second |
| `card` | Text keys of a title card instead of a picture |

Words live in `resources/dialogue/text/en.json` under `film_<id>`. A line has one row, better below 60 letters, and somebody who is not in the picture may speak. `tools/read_dialogue.gd` checks films together with the talks.

## Checks

```text
godot --path . --script res://tools/show_film.gd -- ending
godot --path . --script res://tools/show_film.gd -- opening <folder> 2
godot --headless --fixed-fps 60 --path . --script res://tests/godot/film_tests.gd
```

The second line saves a picture every two seconds. Look at every shot after a change of the land near it.
