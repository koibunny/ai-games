extends VBoxContainer

signal tile_pressed(tile_index)

const REGION_NAMES = {"novia": "诺维亚本土", "astra": "阿斯特拉本土", "sairen": "赛伦本土", "neutral": "中立核心区"}

var tile_buttons = []
var grid = GridContainer.new()
var scroll = ScrollContainer.new()
var route_label = Label.new()
var routes = HFlowContainer.new()


func _ready():
	add_theme_constant_override("separation", 8)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	scroll.add_child(grid)
	scroll.resized.connect(_resize_grid)
	route_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(route_label)
	add_child(routes)


func refresh():
	while tile_buttons.size() > GameState.map_tiles.size():
		var button = tile_buttons.pop_back()
		grid.remove_child(button)
		button.queue_free()
	while tile_buttons.size() < GameState.map_tiles.size():
		var index = tile_buttons.size()
		var button = Button.new()
		button.custom_minimum_size = Vector2(96, 80)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", 14)
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.pressed.connect(func(): tile_pressed.emit(index))
		grid.add_child(button)
		tile_buttons.append(button)
	_resize_grid()
	var position = GameState.get_current_player()["position"]
	var neighbors = GameState.map_tiles[position]["neighbors"]
	var moving = GameState.is_human_turn() and GameState.phase == "move"
	for i in range(tile_buttons.size()):
		var tile = GameState.map_tiles[i]
		var definition = GameState.tile_defs[tile["type"]]
		var owner = "中立" if tile["owner"] == -1 else GameState.players[tile["owner"]]["short_name"]
		var markers = ""
		for player in GameState.players:
			if player["position"] == i:
				markers += player["symbol"]
		var button = tile_buttons[i]
		button.text = "%02d %s\n%s Lv%d %s" % [i, tile["name"], owner, tile["level"], markers]
		if GameState.players[0]["position"] == i:
			button.text = "%02d %s\n%s Lv%d · 你在此" % [i, tile["name"], owner, tile["level"]]
		button.tooltip_text = "%s | %s\n%s\n相邻：%s" % [REGION_NAMES.get(tile.get("region", ""), "旧版棋盘"), definition["name"], tile["name"], str(tile["neighbors"])]
		var style = StyleBoxFlat.new()
		style.bg_color = Color("292c32")
		style.border_color = Color.html(definition.get("color", "#ffffff"))
		style.set_border_width_all(1)
		if i == GameState.selected_tile_index:
			style.set_border_width_all(3)
		if moving and neighbors.has(i):
			style.bg_color = Color("244538")
		style.set_content_margin_all(5)
		button.add_theme_stylebox_override("normal", style)
		button.add_theme_stylebox_override("disabled", style)
		button.disabled = moving and not neighbors.has(i)
	var route_tile = GameState.map_tiles[position] if moving else GameState.get_selected_tile()
	for child in routes.get_children():
		routes.remove_child(child)
		child.queue_free()
	if route_tile.is_empty():
		return
	route_label.text = "%s · %s" % [route_tile["name"], "可移动路线" if moving else "相邻地块"]
	for neighbor in route_tile["neighbors"]:
		var button = Button.new()
		button.text = "%s %02d %s" % ["前往" if moving else "查看", neighbor, GameState.map_tiles[neighbor]["name"]]
		button.pressed.connect(func(): tile_pressed.emit(neighbor))
		routes.add_child(button)


func _resize_grid():
	grid.columns = clampi(int((scroll.size.x - 14) / 102), 1, 8)
