extends SceneTree

func _initialize():
	call_deferred("_run")

func _run():
	var kinds = ["worker", "soldier", "archer", "cavalry", "siege", "mercenary", "guard", "raider", "headquarters", "barracks", "market", "tower", "tree", "ore", "farm"]
	var cell = Vector2(160, 150)
	var img = Image.create(int(cell.x) * 5, int(cell.y) * 3, false, Image.FORMAT_RGBA8)
	for cy in range(3):
		for cx in range(5):
			img.fill_rect(Rect2i(cx * int(cell.x), cy * int(cell.y), int(cell.x), int(cell.y)), Color(0.22, 0.26, 0.22) if (cx + cy) % 2 == 0 else Color(0.12, 0.15, 0.13))
	for i in range(kinds.size()):
		var src = FileAccess.get_file_as_string("res://assets/rts/%s.svg" % kinds[i])
		var sprite = Image.new()
		if sprite.load_svg_from_string(src, 2.0) != OK:
			printerr("load failed: " + kinds[i])
			continue
		var ox = int((i % 5) * cell.x + (cell.x - sprite.get_width()) / 2)
		var oy = int(i / 5) * int(cell.y) + int(cell.y - sprite.get_height()) - 10
		img.blend_rect(sprite, Rect2i(0, 0, sprite.get_width(), sprite.get_height()), Vector2i(ox, oy))
	img.save_png("user://sprite_sheet.png")
	print("sheet saved")
	quit(0)
