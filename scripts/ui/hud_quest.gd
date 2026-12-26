class_name HudQuest
extends HudPart
## The task that is followed, below the small map: its name and what to do next.

const EXTENT := Vector2(376.0, 88.0)
const INDENT := UiStyle.INSET
## A new goal is shown this long, even to somebody who stands still.
const NEWS := 10.0

var story: StoryDirector

var _title: String = ""
var _goal := TextParagraph.new()
var _news_left: float = 0.0


func _init() -> void:
	super()
	_place(false)


## Below the small map, or in its corner while that is off.
func _place(is_map_off: bool) -> void:
	var down := 0.0 if is_map_off else HudMinimap.EXTENT.y + UiStyle.UNIT * 2.0
	pin(Vector2.ZERO, Vector2(UiStyle.MARGIN, UiStyle.MARGIN + down), EXTENT)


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
		_place(is_map_off)
		_title = words[0]
		_news_left = NEWS
		_goal.clear()
		_goal.width = EXTENT.x - INDENT
		_goal.max_lines_visible = 2
		_goal.add_string(words[1], UiStyle.plain(), UiStyle.TEXT)
	var wanted := is_quiet and (is_watched or _news_left > 0.0) and not words[1].is_empty()
	if is_quiet:
		_news_left = maxf(_news_left - delta, 0.0)
	refresh(delta, 1.0 if wanted else 0.0, [_title, words[1], is_map_off])


func _draw() -> void:
	UiStyle.rimmed(self, HudMinimap.diamond(Vector2(8.0, 10.0), 6.0), UiStyle.GOLD)
	var title := UiStyle.trim(_title.to_upper(), EXTENT.x - INDENT, UiStyle.SMALL)
	UiStyle.write(self, Vector2(INDENT, 17.0), title, UiStyle.SMALL, UiStyle.GOLD, UiStyle.RIM)
	_goal.draw_outline(get_canvas_item(), Vector2(INDENT, 24.0), UiStyle.RIM, Color(UiStyle.INK, 0.9))
	_goal.draw(get_canvas_item(), Vector2(INDENT, 24.0), UiStyle.PAPER)
