extends VBoxContainer

const CATEGORIES = {"": "全部类别", "turn": "回合", "move": "移动", "economy": "经济", "card": "卡牌", "battle": "战斗", "auction": "竞标", "tech": "科技", "event": "事件", "victory": "胜利", "system": "系统"}

var category_selector = OptionButton.new()
var round_selector = OptionButton.new()
var search = LineEdit.new()
var entries = ItemList.new()
var detail = RichTextLabel.new()
var count_label = Label.new()
var filtered_entries = []
var selected_source_index = -1


func _ready():
	var filters = HBoxContainer.new()
	add_child(filters)
	category_selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for key in CATEGORIES:
		category_selector.add_item(CATEGORIES[key])
		category_selector.set_item_metadata(category_selector.item_count - 1, key)
	filters.add_child(category_selector)
	round_selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	filters.add_child(round_selector)
	search.placeholder_text = "搜索战报"
	search.clear_button_enabled = true
	add_child(search)
	add_child(count_label)
	entries.size_flags_vertical = Control.SIZE_EXPAND_FILL
	entries.custom_minimum_size.y = 160
	entries.auto_height = false
	add_child(entries)
	detail.custom_minimum_size.y = 145
	detail.selection_enabled = true
	add_child(detail)
	category_selector.item_selected.connect(func(_index): refresh())
	round_selector.item_selected.connect(func(_index): _filter_entries())
	search.text_changed.connect(func(_text): _filter_entries())
	entries.item_selected.connect(_select_entry)


func reset_filters():
	category_selector.select(0)
	search.text = ""
	round_selector.clear()
	selected_source_index = -1
	refresh()


func refresh():
	var previous_round = round_selector.get_selected_metadata() if round_selector.item_count else -1
	round_selector.clear()
	round_selector.add_item("全部回合", -1)
	# OptionButton auto-assigns negative IDs; metadata keeps the all-round sentinel.
	round_selector.set_item_metadata(0, -1)
	var rounds = []
	for entry in GameState.log:
		var round_number = int(entry.get("round", 0)) if entry is Dictionary else 0
		if not rounds.has(round_number):
			rounds.append(round_number)
	rounds.sort()
	for round_number in rounds:
		round_selector.add_item("旧记录" if round_number == 0 else "第 %d 回合" % round_number, round_number)
		round_selector.set_item_metadata(round_selector.item_count - 1, round_number)
		if round_number == previous_round:
			round_selector.select(round_selector.item_count - 1)
	_filter_entries()


func _filter_entries():
	var category = category_selector.get_selected_metadata()
	var round_filter = round_selector.get_selected_metadata()
	var query = search.text.strip_edges().to_lower()
	entries.clear()
	filtered_entries.clear()
	detail.text = ""
	for i in range(GameState.log.size() - 1, -1, -1):
		var raw = GameState.log[i]
		var entry = raw if raw is Dictionary else {"category": "system", "message": str(raw)}
		if category != "" and entry.get("category", "system") != category:
			continue
		if round_filter != null and round_filter != -1 and int(entry.get("round", 0)) != round_filter:
			continue
		if query != "" and not str(entry.get("message", "")).to_lower().contains(query):
			continue
		filtered_entries.append({"source": i, "entry": entry})
		entries.add_item(_format_entry(entry))
		entries.set_item_tooltip(entries.item_count - 1, _format_entry(entry))
	count_label.text = "%d / %d 条记录" % [filtered_entries.size(), GameState.log.size()]
	if filtered_entries.is_empty():
		detail.text = "暂无匹配战报"
		return
	var selected = 0
	for i in range(filtered_entries.size()):
		if filtered_entries[i]["source"] == selected_source_index:
			selected = i
	entries.select(selected)
	_select_entry(selected)


func _select_entry(index):
	selected_source_index = filtered_entries[index]["source"]
	detail.text = _format_entry(filtered_entries[index]["entry"])


func _format_entry(entry):
	var round_number = int(entry.get("round", 0))
	var round_text = "旧记录" if round_number == 0 else "第 %d 回合" % round_number
	return "%s [%s] %s" % [round_text, CATEGORIES.get(entry.get("category", "system"), "系统"), entry.get("message", "")]
