class_name HudQuest
extends HudPart
## The task that is followed, beside the small map: its name and what to do next.

const EXTENT := Vector2(300.0, 84.0)
const TITLE_LETTERS := 20
const LETTERS := 19
const ROW := 23.0
## Beside the small map, or in its corner while that is off.
const BESIDE := 224.0
const CORNER := 34.0
## A new goal is shown this long, even to somebody who stands still.
const NEWS := 10.0

var story: StoryDirector

var _title: String = ""
var _goal := TextParagraph.new()
var _news_left: float = 0.0


func _init() -> void:
	super()
	_place(BESIDE)


func _place(right: float) -> void:
	pin(Vector2(1.0, 0.0), Vector2(-EXTENT.x - right, 26.0), EXTENT)


## Name of the followed task and its goal, or two empty texts.
static func words_of(of: StoryDirector) -> PackedStringArray:
	var quest := of.followed()
	if quest == null:
		return ["", ""]
	var book := DialogueBook.shared()
	return [book.text(quest.title()), goal_text(of, quest.id)]


static func goal_text(of: StoryDirector, id: StringName) -> String:
	var book := DialogueBook.shared()
	var step := of.step_of(id)
	if step == null or step.kind == StoryQuest.Step.Kind.FILM:
		return ""
	if of.is_waiting(id):
		return book.text(&"ui.quest_begin")
	var text := book.text(step.goal)
	return "%s  %d/%d" % [text, of.progress(id), step.count] if step.count > 1 else text


func update(delta: float, is_quiet: bool, is_watched: bool, is_map_off: bool) -> void:
	if story == null:
		story = StoryDirector.of(self)
	if story == null:
		return
	var words := words_of(story)
	if not words[1].is_empty() and [_title, words[1], is_map_off] != _facts:
		_place(CORNER if is_map_off else BESIDE)
		_title = words[0]
		_news_left = NEWS
		_goal.clear()
		_goal.width = EXTENT.x
		_goal.max_lines_visible = 2
		_goal.alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_goal.add_string(words[1], UiStyle.plain(), LETTERS)
	var wanted := is_quiet and (is_watched or _news_left > 0.0) and not words[1].is_empty()
	if is_quiet:
		_news_left = maxf(_news_left - delta, 0.0)
	refresh(delta, 1.0 if wanted else 0.0, [_title, words[1], is_map_off])


func _draw() -> void:
	var wide := UiStyle.text_width(_title.to_upper(), TITLE_LETTERS)
	UiStyle.rimmed(self, HudMinimap.diamond(Vector2(EXTENT.x - wide - 16.0, 13.0), 6.0), UiStyle.GOLD)
	UiStyle.write(self, Vector2(EXTENT.x - wide, 20.0), _title.to_upper(), TITLE_LETTERS, UiStyle.GOLD, 7)
	_goal.draw_outline(get_canvas_item(), Vector2(0.0, 28.0), 7, Color(UiStyle.INK, 0.9))
	_goal.draw(get_canvas_item(), Vector2(0.0, 28.0), UiStyle.PAPER)
