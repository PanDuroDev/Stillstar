extends SceneTree
## Prints talks with their words, as a script to read, and every mistake in the files.
##   godot --headless --path . --script res://tools/read_dialogue.gd [-- rain sovra_gate]


func _initialize() -> void:
	var book := DialogueBook.new()
	book.read(DialogueBook.FOLDER)
	var wanted := OS.get_cmdline_user_args()
	for id in book.talks:
		if wanted.is_empty() or String(id) in wanted:
			_print_talk(book, book.talks[id])
	if wanted.is_empty():
		for remark in book.remarks:
			var said := remark.lines.map(func(line: DialogueStep) -> String: return "%s: %s" % [book.name_of(line.who), book.text(line.line)])
			print("  [%s %s] %s" % [remark.event, JSON.stringify(remark.when) if not remark.when.is_empty() else "", " / ".join(said)])
	var problems := DialogueCheck.problems(book, FilmReel.names(), StoryQuest.all().values())
	for problem in problems:
		printerr("PROBLEM: " + problem)
	print("%d talks, %d remarks, %d problems" % [book.talks.size(), book.remarks.size(), problems.size()])
	quit(0 if problems.is_empty() else 1)


func _print_talk(book: DialogueBook, talk: DialogueTalk) -> void:
	print("\n=== %s  %s" % [talk.id, JSON.stringify(talk.when)])
	for part in talk.parts:
		print("-- " + part)
		for step: DialogueStep in talk.parts[part]:
			match step.kind:
				DialogueStep.Kind.LINE:
					print("  %s: %s" % [book.name_of(step.who), book.text(step.line)])
				DialogueStep.Kind.CHOICE:
					for option in step.options:
						print("    > %s  (to %s)" % [book.text(option.line), option.to])
				DialogueStep.Kind.GO:
					print("  to " + step.to)
				DialogueStep.Kind.EVENT:
					print("  event " + step.event)
				DialogueStep.Kind.END:
					print("  end")
