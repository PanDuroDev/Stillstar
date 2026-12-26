class_name QuestsPage
extends WidePage
## The tasks of the story: a list at the left, and the words and goals of the chosen one
## beside it.

const PITCH := MenuRow.HIGH
## The list takes this share of the field.
const LIST := 0.45
const GAP := 48.0
const EMPTY: PackedStringArray = [
	"The main story has no open task.", "Other tasks wait at golden signs on the map.", "Nothing is finished yet.",
]

var _list := ScrollContainer.new()
var _column := VBoxContainer.new()
var _rows: Array[QuestRow] = []


func _init() -> void:
	super("TASKS", ["MAIN", "SIDE", "DONE"], true)
	_list.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_list.follow_focus = true
	_column.add_theme_constant_override(&"separation", int(PITCH - MenuRow.HIGH))
	_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_child(_column)
	add_child(_list)
	_tabs.picked.connect(_show_tab)


func open() -> void:
	var story := StoryDirector.of(self)
	var quest := story.followed() if story != null else null
	_tabs.pick(1 if quest != null and quest.kind == StoryQuest.Kind.SIDE else 0, true)
	_fill()
	super()


func _show_tab(_index: int) -> void:
	_fill()
	_layout()
	take_focus()
	queue_redraw()


func _fill() -> void:
	for row in _rows:
		_column.remove_child(row)
		row.queue_free()
	_rows.clear()
	_last_focus = null
	var story := StoryDirector.of(self)
	for quest: StoryQuest in story.quests.values() if story != null else []:
		var is_done := quest.id in story.record.done
		var is_shown := is_done
		if _tabs.index < 2:
			is_shown = story.is_open(quest.id) and quest.kind == _tabs.index and (_tabs.index == 0 or not story.is_waiting(quest.id))
		if not is_shown:
			continue
		var row := QuestRow.new(quest)
		row.is_followed = quest.id == story.record.followed
		row.focus_entered.connect(queue_redraw)
		row.picked.connect(_follow.bind(quest))
		_column.add_child(row)
		_rows.append(row)
	_entries.assign(_rows)
	if _rows.is_empty():
		_entries.append(_tabs)
	link_entries()


## A tab is stepped to with the shoulders, so the rows keep the focus.
func _follow(quest: StoryQuest) -> void:
	var story := StoryDirector.of(self)
	if not story.is_open(quest.id):
		return
	story.follow(quest.id)
	InterfaceSound.of(self).play(&"target_set")
	for row in _rows:
		row.is_followed = row.quest == quest
	queue_redraw()


func _layout() -> void:
	super()
	if _list == null:
		return
	var box := field()
	_list.position = box.position
	_list.size = Vector2(box.size.x * LIST, box.size.y)


func hints() -> Array[Array]:
	if _tabs.index == 2 or _rows.is_empty():
		return [[[&"ui_cancel"], "Back"]]
	return [[[&"ui_accept"], "Follow"], [[&"ui_cancel"], "Back"]]


func _draw() -> void:
	super()
	var story := StoryDirector.of(self)
	var box := field()
	var tone := Color(UiStyle.PAPER, arrival)
	if _rows.is_empty() or story == null:
		UiStyle.write(self, box.position + Vector2(UiStyle.INSET, 32.0), EMPTY[_tabs.index], UiStyle.TEXT, tone, 0, UiStyle.plain())
		return
	var focused := get_viewport().gui_get_focus_owner() as QuestRow
	var quest := focused.quest if focused != null and focused in _rows else _rows[0].quest
	var book := DialogueBook.shared()
	var at := box.position + Vector2(box.size.x * LIST + GAP, 0.0)
	var wide := box.end.x - at.x
	var title := book.text(quest.title()).to_upper()
	var letters := UiStyle.size_for(title, wide, [UiStyle.TITLE, UiStyle.LEAD], UiStyle.heavy())
	UiStyle.write(self, at + Vector2(0.0, UiStyle.TITLE - 4.0), UiStyle.trim(title, wide, letters, UiStyle.heavy()), letters, Color(UiStyle.GOLD, arrival), 0, UiStyle.heavy())
	at.y += UiStyle.UNIT * 7.0
	at.y += _write_text(at, book.text(quest.about()), wide, tone) + UiStyle.INSET
	for line in goals(story, quest):
		var mark := Vector2(at.x + 8.0, at.y + 16.0)
		if line[1]:
			draw_polyline(PackedVector2Array([mark + Vector2(-6.0, 0.0), mark + Vector2(-1.0, 6.0), mark + Vector2(8.0, -6.0)]), Color(UiStyle.LIME, arrival), 3.0, true)
		else:
			UiStyle.rimmed(self, HudMinimap.diamond(mark, 6.0), Color(UiStyle.GOLD, arrival))
		at.y += _write_text(at + Vector2(UiStyle.INSET, 0.0), line[0], wide - UiStyle.INSET, Color(UiStyle.GRAY, arrival) if line[1] else tone) + 8.0
	if quest.closes_with in story.quests and story.is_open(quest.id):
		var last := "Do this before \"%s\" is over." % book.text(story.quests[quest.closes_with].title())
		_write_text(at + Vector2(0.0, 12.0), last, wide, Color(UiStyle.GRAY, arrival))


## Every goal so far as pairs of its words and whether it is done; what comes later stays out.
static func goals(story: StoryDirector, quest: StoryQuest) -> Array[Array]:
	var found: Array[Array] = []
	var is_done := quest.id in story.record.done
	var now: int = quest.steps.size() if is_done else story.record.steps.get(quest.id, 0)
	for index in range(maxi(now, 0)):
		if not quest.steps[index].goal.is_empty():
			found.append([DialogueBook.shared().text(quest.steps[index].goal), true])
	var next := HudQuest.goal_text(story, quest.id)
	if not next.is_empty():
		found.append([next, false])
	return found


## Returns how high the text became.
func _write_text(at: Vector2, words: String, wide: float, tone: Color) -> float:
	var lines := TextParagraph.new()
	lines.width = wide
	lines.add_string(words, UiStyle.plain(), UiStyle.TEXT)
	lines.draw(get_canvas_item(), at, tone)
	return lines.get_size().y
