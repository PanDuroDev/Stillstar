extends SceneTree
## Shows a film without playing the game up to it, or saves pictures of it:
##   godot --path . --script res://tools/show_film.gd -- ending
##   godot --path . --script res://tools/show_film.gd -- opening <folder> [seconds between pictures]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var wanted := OS.get_cmdline_user_args()
	change_scene_to_file("res://scenes/world/world.tscn")
	for _frame in range(60):
		await process_frame
	var theatre := FilmTheatre.of(current_scene)
	theatre.play(StringName(wanted[0]) if not wanted.is_empty() else &"opening")
	var folder := wanted[1] if wanted.size() > 1 else ""
	var gap := float(wanted[2]) if wanted.size() > 2 else 2.0
	var number := 0
	var began := Time.get_ticks_msec()
	var next := 0.0
	while theatre.is_playing():
		await process_frame
		var now := (Time.get_ticks_msec() - began) * 0.001
		if folder.is_empty() or now < next:
			continue
		next = now + gap
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_jpg(folder.path_join("%03d_%05.1f.jpg" % [number, now]), 0.85)
		number += 1
	print("The film took %.1f seconds." % ((Time.get_ticks_msec() - began) * 0.001))
	for _frame in range(90):
		await process_frame
	quit()
