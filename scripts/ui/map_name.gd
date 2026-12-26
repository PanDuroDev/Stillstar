class_name MapName
extends LineEdit
## The name of a pin, to be typed over.

const HIGH := 48.0


func _init() -> void:
	name = "Name"
	max_length = MapJournal.LONGEST_NAME
	custom_minimum_size = Vector2(300.0, HIGH)
	caret_blink = true
	select_all_on_focus = true
	context_menu_enabled = false
	add_theme_font_override(&"font", UiStyle.strong())
	add_theme_font_size_override(&"font_size", UiStyle.TEXT)
	for key: StringName in [&"font_color", &"font_selected_color", &"caret_color"]:
		add_theme_color_override(key, UiStyle.PAPER)
	add_theme_color_override(&"selection_color", Color(UiStyle.LIME, 0.35))
	for style: StringName in [&"normal", &"focus", &"read_only"]:
		var box := StyleBoxFlat.new()
		box.bg_color = Color(UiStyle.PAPER, 0.1 if style == &"focus" else 0.0)
		box.border_color = UiStyle.LIME if style == &"focus" else Color(UiStyle.PAPER, 0.35)
		box.border_width_bottom = 3 if style == &"focus" else 1
		box.content_margin_left = UiStyle.INSET
		box.content_margin_right = UiStyle.INSET
		add_theme_stylebox_override(style, box)
