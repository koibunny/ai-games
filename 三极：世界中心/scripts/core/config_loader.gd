extends Node

const CONFIG_FILES = {
	"resources": "res://data/resources.json",
	"countries": "res://data/countries.json",
	"tiles": "res://data/tiles.json",
	"map": "res://data/map.json",
	"cards": "res://data/cards.json",
	"tech": "res://data/tech.json",
	"battle": "res://data/battle.json",
	"auction": "res://data/auction.json",
	"ai": "res://data/ai.json",
	"victory": "res://data/victory.json"
}

var configs = {}


func _ready():
	load_all()


func load_all():
	configs.clear()
	for config_name in CONFIG_FILES.keys():
		configs[config_name] = _load_json(CONFIG_FILES[config_name])


func get_config(config_name):
	return configs.get(config_name, {})


func get_items(config_name):
	var config = get_config(config_name)
	return config.get("items", [])


func _load_json(path):
	if not FileAccess.file_exists(path):
		push_error("Missing config: %s" % path)
		return {}

	var file = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Cannot open config: %s" % path)
		return {}

	var text = file.get_as_text()
	var parsed = JSON.parse_string(text)
	if parsed == null:
		push_error("Invalid JSON: %s" % path)
		return {}

	return parsed

