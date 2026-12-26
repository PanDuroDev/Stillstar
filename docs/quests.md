# Tasks

[story.md](story.md) has the story itself. It is told in tasks: the main ones, act by act, and side tasks that wait at their places. Everything they need exists elsewhere already: talks in [dialogue.md](dialogue.md), films in [films.md](films.md), fights in [enemies.md](enemies.md), and places in [world_places.md](world_places.md). `StoryDirector`, the node `Story` in `world.tscn`, only leads from one to the next.

| Main task | Act | Opens |
| --- | --- | --- |
| `first_road` | 1 | From the start, with the talk at the house |
| `seven_masks`, and `mask_<name>` for each of the seven | 2 | After the first road, all at once and in any order |
| `crown` | 3 | When all seven are beaten |
| `open_road` | 4 | After Sovra; it shows the film `lift` |
| `her_voice` | 5 | |
| `let_them_walk` | 6 | It shows the film `ending` |

Side tasks: `blue_door`, `cups`, `the_way_they_went`, `late_star`, `three_bells`, `star_iron`, `three_hundred`, `catch`, and `clean_air`.

## For the player

- The followed task stands below the small map, and at the foot of the pause page. A golden sign shows the way to its goal, in the world, on both maps, and on the compass.
- A golden sign with a mark is a talk that waits. Side tasks begin with one.
- PAUSE > TASKS lists what is open and what is done. Pressing a task follows it.
- The seven masks and Sovra do not come back to their camps once the story has beaten them, because some of them are met again elsewhere. Whoever is beaten before the story asks for her does come back.
- A talk with a guest needs whoever has a part in it. She comes into play by herself.
- A step that belongs to the night lets the hours run by while the player waits at its place.

## A file

`resources/story/quests/<id>.json`. Its words are in `resources/dialogue/text/en.json`, group `quest_<id>`: `title`, `about`, and one text for each goal.

| Key | Meaning |
| --- | --- |
| `about` | For the reader |
| `kind`, `act` | `main` or `side`; the act sorts the main ones |
| `lead` | The task over several others of its act; only it is called out, and it is followed first |
| `after` | Tasks that must be done before |
| `closes_with` | When that task is over, this one makes no sense any more and goes |
| `begin` | The talk that opens it. Without one it opens by itself |
| `steps` | What to do, in order |

| Step | Keys |
| --- | --- |
| `go` | `at`: a place or several, `count` of them, `reach` in metres |
| `beat` | `who`: names, and `count` of them; or `at`: a camp, and `count` of its soldiers. Earlier victories count |
| `talk` | `talk`; `at`, or anywhere without it; `spot`, metres from the middle of the place; `reach`; `guest`, who stands there; `hours`; `sudden`, begins by itself |
| `film` | `film` |

Every step but a film has a `goal`, the key of its words. The talks are `called`, have no `when`, and are heard once.

## Parts

| File | What it does |
| --- | --- |
| `scripts/story/story_quest.gd` | Reads a task |
| `scripts/story/story_log.gd` | How far the story has come, and its file |
| `scripts/story/story_director.gd` | Opens tasks, watches their steps, offers their talks |
| `scripts/story/story_guest.gd` | Somebody who stands at a place and waits |
| `scripts/ui/hud_quest.gd`, `hud_quest_guide.gd`, `quest_banner.gd` | The task in the world |
| `scripts/ui/quests_page.gd`, `quest_row.gd` | The page |

`user://story.json` keeps open and finished tasks, who was beaten, and the followed task. It is written at every step and only by the launched game. Deleting it starts the story again.

## Checks

```text
godot --headless --path . --script res://tools/read_dialogue.gd
godot --headless --fixed-fps 60 --path . --script res://tests/godot/quest_tests.gd
```

The first finds missing words, places, talks, people, and films. The second goes to every place, hears every talk there, and plays the main story to its end. Run it after a change of the land.
